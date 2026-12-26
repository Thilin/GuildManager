---@class RewardRepository
---@field private _db table
RewardRepository = {}
RewardRepository.__index = RewardRepository

--- Construtor do repositório de Ganhos e Despesas (Rewards).
---@param db table
---@return RewardRepository
function RewardRepository:new(db)
    local instance = setmetatable({}, self)
    instance:setDatabase(db)
    return instance
end

--- Atualiza a referência da partição de banco da guilda ativa.
---@param db table
function RewardRepository:setDatabase(db)
    self._db = db or {}
    if type(self._db.rewards) ~= "table" then
        self._db.rewards = {}
    end
    if type(self._db.rewardsDeleted) ~= "table" then
        self._db.rewardsDeleted = {}
    end
    if type(self._db.rewardsHistory) ~= "table" then
        self._db.rewardsHistory = {}
    end
    self._historyIdIndex = nil
    self._itemsCache = {}
    self._sortedListCache = nil
    self:ensureDefaultRewards()
end

--- Garante que as 5 recompensas padrão automáticas existam na partição da guilda ativa (sem sobrescrever valores já editados).
function RewardRepository:ensureDefaultRewards()
    if not RewardItem or type(RewardItem.DEFAULT_DEFS) ~= "table" then return end
    if type(self._db.rewards) ~= "table" then
        self._db.rewards = {}
    end
    if type(self._db.rewardsDeleted) ~= "table" then
        self._db.rewardsDeleted = {}
    end

    local mutated = false
    for _, def in ipairs(RewardItem.DEFAULT_DEFS) do
        -- Recompensas padrão nunca podem ficar em tombstone de exclusão
        if self._db.rewardsDeleted[def.id] ~= nil then
            self._db.rewardsDeleted[def.id] = nil
        end
        local raw = self._db.rewards[def.id]
        if type(raw) ~= "table" then
            -- Seed inicial com updatedAt = 0 para que qualquer valor configurado por Oficial/Líder vença no LWW via P2P
            local item = RewardItem:new({
                id = def.id,
                type = def.type,
                value = def.defaultValue or 1,
                createdAt = 0,
                updatedAt = 0,
            })
            self._db.rewards[def.id] = item:serialize()
            self._itemsCache = self._itemsCache or {}
            self._itemsCache[def.id] = item
            mutated = true
        else
            -- Garante consistência do tipo canônico (GAIN) e id
            if raw.id ~= def.id or raw.type ~= def.type then
                raw.id = def.id
                raw.type = def.type
                if self._itemsCache then self._itemsCache[def.id] = nil end
                mutated = true
            end
        end
    end

    if mutated then
        self._sortedListCache = nil
    end
end

--- Salva ou atualiza um RewardItem no banco da guilda.
---@param item RewardItem
---@return boolean
function RewardRepository:save(item)
    if not item or type(item.getId) ~= "function" then return false end
    local id = item:getId()
    if not id or id == "" then return false end

    if type(self._db.rewards) ~= "table" then
        self._db.rewards = {}
    end
    if type(self._db.rewardsDeleted) == "table" then
        self._db.rewardsDeleted[id] = nil
    end

    self._db.rewards[id] = item:serialize()
    self._itemsCache = self._itemsCache or {}
    self._itemsCache[id] = item
    self._sortedListCache = nil
    return true
end

--- Remove um item pelo ID e registra tombstone para sincronização P2P.
---@param id string
---@param deletedAt number|nil
---@return boolean
function RewardRepository:delete(id, deletedAt)
    if not id or id == "" then return false end
    if RewardItem and RewardItem.isDefaultId and RewardItem.isDefaultId(id) then
        return false
    end
    if type(self._db.rewards) ~= "table" then
        self._db.rewards = {}
    end
    if type(self._db.rewardsDeleted) ~= "table" then
        self._db.rewardsDeleted = {}
    end

    local existed = (self._db.rewards[id] ~= nil)
    self._db.rewards[id] = nil
    if self._itemsCache then
        self._itemsCache[id] = nil
    end
    self._sortedListCache = nil

    local ts = tonumber(deletedAt)
    if not ts or ts <= 0 then
        ts = (GetServerTime and GetServerTime()) or (time and time()) or 1
    end
    local prevDel = tonumber(self._db.rewardsDeleted[id]) or 0
    if ts > prevDel then
        self._db.rewardsDeleted[id] = ts
    end
    return existed
end

--- Verifica se um ID possui tombstone de exclusão.
---@param id string
---@return boolean
function RewardRepository:isDeleted(id)
    if not id or id == "" or type(self._db.rewardsDeleted) ~= "table" then
        return false
    end
    return self._db.rewardsDeleted[id] ~= nil
end

--- Retorna o timestamp de exclusão de um ID (ou 0 se não excluído).
---@param id string
---@return number
function RewardRepository:getDeletedAt(id)
    if not id or id == "" or type(self._db.rewardsDeleted) ~= "table" then
        return 0
    end
    return tonumber(self._db.rewardsDeleted[id]) or 0
end

--- Retorna o mapa de tombstones de exclusão.
---@return table<string, number>
function RewardRepository:getDeletedMap()
    if type(self._db.rewardsDeleted) ~= "table" then
        self._db.rewardsDeleted = {}
    end
    return self._db.rewardsDeleted
end

local function compareRewardItems(a, b)
    local aExp = a:isExpense() and 1 or 0
    local bExp = b:isExpense() and 1 or 0
    if aExp ~= bExp then
        return aExp < bExp
    end
    local aOrd = (a.getDefaultOrder and a:getDefaultOrder()) or 999
    local bOrd = (b.getDefaultOrder and b:getDefaultOrder()) or 999
    if aOrd ~= bOrd then
        return aOrd < bOrd
    end
    local an = (a:getName() or ""):lower()
    local bn = (b:getName() or ""):lower()
    if an ~= bn then
        return an < bn
    end
    return (a:getId() or "") < (b:getId() or "")
end

local function compareHistoryEntries(a, b)
    local ta = tonumber(a.timestamp) or 0
    local tb = tonumber(b.timestamp) or 0
    if ta ~= tb then return ta > tb end
    return (a.id or "") > (b.id or "")
end

--- Busca um item por ID (com cache em memória).
---@param id string
---@return RewardItem|nil
function RewardRepository:findById(id)
    if not id or id == "" or type(self._db.rewards) ~= "table" then
        return nil
    end
    if self._itemsCache and self._itemsCache[id] then
        return self._itemsCache[id]
    end
    local raw = self._db.rewards[id]
    if type(raw) == "table" then
        local item = RewardItem:new(raw)
        self._itemsCache = self._itemsCache or {}
        self._itemsCache[id] = item
        return item
    end
    return nil
end

--- Retorna todos os RewardItems ordenados (Ganhos primeiro, depois Despesas, ordem alfabética) com cache em memória.
---@return RewardItem[]
function RewardRepository:findAll()
    self:ensureDefaultRewards()
    if self._sortedListCache then
        return self._sortedListCache
    end
    local list = {}
    if type(self._db.rewards) ~= "table" then
        self._sortedListCache = list
        return list
    end
    self._itemsCache = self._itemsCache or {}
    for id, raw in pairs(self._db.rewards) do
        if type(raw) == "table" then
            if not raw.id or raw.id == "" then
                raw.id = id
            end
            local item = self._itemsCache[id]
            if not item then
                item = RewardItem:new(raw)
                self._itemsCache[id] = item
            end
            list[#list + 1] = item
        end
    end
    table.sort(list, compareRewardItems)
    self._sortedListCache = list
    return list
end

local MAX_HISTORY_ENTRIES = 1000

function RewardRepository:_ensureHistoryIndex()
    if self._historyIdIndex then return end
    self._historyIdIndex = {}
    if type(self._db.rewardsHistory) ~= "table" then
        self._db.rewardsHistory = {}
        return
    end
    for _, entry in ipairs(self._db.rewardsHistory) do
        if type(entry) == "table" and entry.id and entry.id ~= "" then
            self._historyIdIndex[entry.id] = true
        end
    end
end

--- Registra uma entrada no histórico de alterações de pontos (deduplicada por ID, máx. 1000 entradas).
---@param entry table
---@return boolean
function RewardRepository:addHistoryEntry(entry)
    if type(entry) ~= "table" then return false end
    local id = tostring(entry.id or "")
    if id == "" then return false end

    if type(self._db.rewardsHistory) ~= "table" then
        self._db.rewardsHistory = {}
    end
    self:_ensureHistoryIndex()

    if self._historyIdIndex[id] then
        return false
    end

    local record = {
        id = id,
        timestamp = tonumber(entry.timestamp) or 0,
        date = tostring(entry.date or ""),
        actor = tostring(entry.actor or ""),
        actorClass = tostring(entry.actorClass or ""),
        target = tostring(entry.target or ""),
        targetClass = tostring(entry.targetClass or ""),
        rewardId = tostring(entry.rewardId or ""),
        rewardName = tostring(entry.rewardName or ""),
        rewardType = RewardItem.normalizeType(entry.rewardType),
        unitValue = tonumber(entry.unitValue) or 0,
        oldMult = tonumber(entry.oldMult) or 0,
        newMult = tonumber(entry.newMult) or 0,
        oldTotal = tonumber(entry.oldTotal) or 0,
        newTotal = tonumber(entry.newTotal) or 0,
    }

    local list = self._db.rewardsHistory
    self._historyIdIndex[id] = true

    -- Mantém ordenação cronológica decrescente (mais recente primeiro) sem sort desnecessário no caso comum
    local recTs = record.timestamp or 0
    if #list == 0 then
        list[1] = record
    elseif recTs > (tonumber(list[1].timestamp) or 0) or (recTs == (tonumber(list[1].timestamp) or 0) and id > (list[1].id or "")) then
        table.insert(list, 1, record)
    elseif recTs <= (tonumber(list[#list].timestamp) or 0) then
        list[#list + 1] = record
    else
        list[#list + 1] = record
        table.sort(list, compareHistoryEntries)
    end

    -- Aplica teto máximo de entradas para evitar crescimento infinito do SavedVariables
    while #list > MAX_HISTORY_ENTRIES do
        local removed = table.remove(list)
        if removed and removed.id then
            self._historyIdIndex[removed.id] = nil
        end
    end

    return true
end

--- Retorna todas as entradas do histórico de alterações de pontos (mais recentes primeiro).
---@return table[]
function RewardRepository:getHistory()
    if type(self._db.rewardsHistory) ~= "table" then
        self._db.rewardsHistory = {}
    end
    return self._db.rewardsHistory
end

_G.RewardRepository = RewardRepository
