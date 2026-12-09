---@class LFGRepository
---@field private _db table @Referência à tabela do banco de dados persistente (GM_DB)
LFGRepository = {}
LFGRepository.__index = LFGRepository

--- Duração de validade de um card de LFG e dos tombstones de exclusão: 72 horas (em segundos)
local LFG_CARD_LIFETIME = 72 * 3600

local function getServerNow()
    if GetServerTime then
        local st = GetServerTime()
        if st and st > 0 then return st end
    end
    if time then
        local t = time()
        if t and t > 0 then return t end
    end
    if os and os.time then
        return os.time()
    end
    return 0
end

--- Construtor do repositório de cards de procura de grupo (LFG).
---@param db table
---@return LFGRepository
function LFGRepository:new(db)
    local instance = setmetatable({}, self)

    instance._db = db or {}
    if type(instance._db.lfgCards) ~= "table" then
        instance._db.lfgCards = {}
    end
    if type(instance._db.lfgDeleted) ~= "table" then
        instance._db.lfgDeleted = {}
    end

    return instance
end

--- Atualiza a referência de banco de dados do repositório (ex: na troca de guilda).
---@param db table
function LFGRepository:setDatabase(db)
    self._db = db or {}
    if type(self._db.lfgCards) ~= "table" then
        self._db.lfgCards = {}
    end
    if type(self._db.lfgDeleted) ~= "table" then
        self._db.lfgDeleted = {}
    end
end

--- Registra o tombstone de exclusão de um card (evita ressurreição em syncs futuros).
---@param id string
---@param deletedAt number|nil
function LFGRepository:markDeleted(id, deletedAt)
    if not id or id == "" then return end
    if type(self._db.lfgDeleted) ~= "table" then
        self._db.lfgDeleted = {}
    end
    local ts = tonumber(deletedAt) or getServerNow()
    local existing = tonumber(self._db.lfgDeleted[id]) or 0
    if ts >= existing then
        self._db.lfgDeleted[id] = ts
    end
    if type(self._db.lfgCards) == "table" then
        self._db.lfgCards[id] = nil
    end
end

--- Verifica se um card já foi marcado como excluído (tombstone ativo dentro de 72h).
---@param id string
---@return boolean
function LFGRepository:isDeleted(id)
    if not id or id == "" or type(self._db.lfgDeleted) ~= "table" then
        return false
    end
    local ts = tonumber(self._db.lfgDeleted[id])
    if not ts then return false end
    local now = getServerNow()
    if now > 0 and (now - ts) >= LFG_CARD_LIFETIME then
        self._db.lfgDeleted[id] = nil
        return false
    end
    return true
end

--- Retorna o mapa de tombstones ativos ([cardId] = deletedAt).
---@return table<string, number>
function LFGRepository:getDeletedMap()
    if type(self._db.lfgDeleted) ~= "table" then
        self._db.lfgDeleted = {}
    end
    self:cleanExpired()
    return self._db.lfgDeleted
end

--- Persiste ou atualiza uma entidade LFGCard no banco de dados (respeita tombstones e LWW por updatedAt).
---@param card LFGCard
---@return boolean
function LFGRepository:save(card)
    if not card or type(card.getId) ~= "function" or type(card.serialize) ~= "function" then
        return false
    end

    local id = card:getId()
    if not id or id == "" then
        return false
    end

    -- Nunca ressuscita um card já excluído
    if self:isDeleted(id) then
        return false
    end

    if type(self._db.lfgCards) ~= "table" then
        self._db.lfgCards = {}
    end

    local incoming = card:serialize()
    local existing = self._db.lfgCards[id]
    if type(existing) == "table" then
        local existingUpd = tonumber(existing.updatedAt or existing.createdAt) or 0
        local incomingUpd = tonumber(incoming.updatedAt or incoming.createdAt) or 0
        if incomingUpd > 0 and existingUpd > 0 and incomingUpd < existingUpd then
            return false
        end
    end

    self._db.lfgCards[id] = incoming
    return true
end

--- Deleta um card do banco de dados pelo ID e grava o tombstone de exclusão.
---@param id string
---@param deletedAt number|nil
---@return boolean
function LFGRepository:delete(id, deletedAt)
    if not id or id == "" then
        return false
    end
    if type(self._db.lfgCards) ~= "table" then
        self._db.lfgCards = {}
    end

    local existed = (self._db.lfgCards[id] ~= nil)
    self:markDeleted(id, deletedAt)
    return existed
end

--- Remove cards e tombstones que já ultrapassaram o tempo limite de 72 horas.
---@param currentTime number|nil
---@return number @Quantidade de cards expirados removidos
function LFGRepository:cleanExpired(currentTime)
    local now = currentTime or getServerNow()
    local removedCount = 0

    if type(self._db.lfgCards) == "table" then
        for id, raw in pairs(self._db.lfgCards) do
            local createdAt = tonumber(raw.createdAt) or 0
            if (now - createdAt) >= LFG_CARD_LIFETIME then
                self._db.lfgCards[id] = nil
                removedCount = removedCount + 1
            end
        end
    end

    if type(self._db.lfgDeleted) == "table" then
        for id, delTs in pairs(self._db.lfgDeleted) do
            local ts = tonumber(delTs) or 0
            if (now - ts) >= LFG_CARD_LIFETIME then
                self._db.lfgDeleted[id] = nil
            end
        end
    end

    return removedCount
end

--- Busca um card pelo ID.
---@param id string
---@return LFGCard|nil
function LFGRepository:findById(id)
    if not id or id == "" or type(self._db.lfgCards) ~= "table" then
        return nil
    end

    local raw = self._db.lfgCards[id]
    if raw then
        local card = LFGCard:new(raw)
        if card:isExpired() then
            self._db.lfgCards[id] = nil
            return nil
        end
        return card
    end
    return nil
end

--- Retorna todos os cards de procura de grupo cadastrados (expira automaticamente após 72h).
---@return LFGCard[]
function LFGRepository:findAll()
    local result = {}
    if type(self._db.lfgCards) ~= "table" then
        return result
    end

    self:cleanExpired()

    for _, raw in pairs(self._db.lfgCards) do
        local card = LFGCard:new(raw)
        if not card:isExpired() then
            table.insert(result, card)
        end
    end

    table.sort(result, function(a, b)
        return (a:getCreatedAt() or 0) > (b:getCreatedAt() or 0)
    end)

    return result
end

--- Retorna cards filtrados por tipo de grupo.
---@param groupType string|nil
---@return LFGCard[]
function LFGRepository:findByType(groupType)
    local all = self:findAll()
    if not groupType or groupType == "ALL" or groupType == "" then
        return all
    end

    local filtered = {}
    for _, card in ipairs(all) do
        if card:getType() == groupType then
            table.insert(filtered, card)
        end
    end
    return filtered
end

--- Retorna todos os cards ativos criados pelo personagem informado (até 5).
---@param creatorName string
---@return LFGCard[]
function LFGRepository:findAllByCreator(creatorName)
    local result = {}
    if not creatorName or creatorName == "" or type(self._db.lfgCards) ~= "table" then
        return result
    end

    self:cleanExpired()

    for _, raw in pairs(self._db.lfgCards) do
        local card = LFGCard:new(raw)
        if not card:isExpired() and card:isCreator(creatorName) then
            table.insert(result, card)
        end
    end

    table.sort(result, function(a, b)
        return (a:getCreatedAt() or 0) > (b:getCreatedAt() or 0)
    end)

    return result
end

--- Retorna a quantidade de cards ativos de determinado criador.
---@param creatorName string
---@return number
function LFGRepository:countByCreator(creatorName)
    local list = self:findAllByCreator(creatorName)
    return #list
end

--- Busca um card criado por determinado personagem.
---@param creatorName string
---@return LFGCard|nil
function LFGRepository:findByCreator(creatorName)
    if not creatorName or creatorName == "" or type(self._db.lfgCards) ~= "table" then
        return nil
    end

    self:cleanExpired()

    for _, raw in pairs(self._db.lfgCards) do
        local card = LFGCard:new(raw)
        if not card:isExpired() and card:isCreator(creatorName) then
            return card
        end
    end
    return nil
end

--- Deleta card criado pelo personagem informado.
---@param creatorName string
---@return boolean
function LFGRepository:deleteByCreator(creatorName)
    local card = self:findByCreator(creatorName)
    if card then
        return self:delete(card:getId())
    end
    return false
end

_G.LFGRepository = LFGRepository

