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
    return true
end

--- Remove um item pelo ID e registra tombstone para sincronização P2P.
---@param id string
---@param deletedAt number|nil
---@return boolean
function RewardRepository:delete(id, deletedAt)
    if not id or id == "" then return false end
    if type(self._db.rewards) ~= "table" then
        self._db.rewards = {}
    end
    if type(self._db.rewardsDeleted) ~= "table" then
        self._db.rewardsDeleted = {}
    end

    local existed = (self._db.rewards[id] ~= nil)
    self._db.rewards[id] = nil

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

--- Busca um item por ID.
---@param id string
---@return RewardItem|nil
function RewardRepository:findById(id)
    if not id or id == "" or type(self._db.rewards) ~= "table" then
        return nil
    end
    local raw = self._db.rewards[id]
    if type(raw) == "table" then
        return RewardItem:new(raw)
    end
    return nil
end

--- Retorna todos os RewardItems ordenados (Ganhos primeiro, depois Despesas, ordem alfabética).
---@return RewardItem[]
function RewardRepository:findAll()
    local list = {}
    if type(self._db.rewards) ~= "table" then
        return list
    end
    for id, raw in pairs(self._db.rewards) do
        if type(raw) == "table" then
            if not raw.id or raw.id == "" then
                raw.id = id
            end
            table.insert(list, RewardItem:new(raw))
        end
    end
    table.sort(list, function(a, b)
        local aExp = a:isExpense() and 1 or 0
        local bExp = b:isExpense() and 1 or 0
        if aExp ~= bExp then
            return aExp < bExp
        end
        local an = (a:getName() or ""):lower()
        local bn = (b:getName() or ""):lower()
        if an ~= bn then
            return an < bn
        end
        return (a:getId() or "") < (b:getId() or "")
    end)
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
    table.insert(list, record)
    self._historyIdIndex[id] = true

    -- Mantém ordenação cronológica decrescente (mais recente primeiro) quando necessário
    if #list > 1 and (record.timestamp or 0) > (list[1].timestamp or 0) then
        table.sort(list, function(a, b)
            local ta = tonumber(a.timestamp) or 0
            local tb = tonumber(b.timestamp) or 0
            if ta ~= tb then return ta > tb end
            return (a.id or "") > (b.id or "")
        end)
    elseif #list > 1 and (list[#list - 1].timestamp or 0) < (record.timestamp or 0) then
        table.sort(list, function(a, b)
            local ta = tonumber(a.timestamp) or 0
            local tb = tonumber(b.timestamp) or 0
            if ta ~= tb then return ta > tb end
            return (a.id or "") > (b.id or "")
        end)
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
