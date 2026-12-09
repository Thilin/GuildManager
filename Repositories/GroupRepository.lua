---@class GroupRepository
---@field private _db table @Referência à tabela raiz do banco de dados persistente (GM_DB)
GroupRepository = {}
GroupRepository.__index = GroupRepository

--- Retenção de tombstones de exclusão de grupos: 30 dias (em segundos)
local GROUP_TOMBSTONE_LIFETIME = 30 * 86400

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

--- Construtor do repositório de grupos.
---@param db table @Tabela raiz do banco de dados persistente (GM_DB)
---@return GroupRepository
function GroupRepository:new(db)
    local instance = setmetatable({}, self)

    instance._db = db or {}
    if type(instance._db.groups) ~= "table" then
        instance._db.groups = {}
    end
    if type(instance._db.groupsDeleted) ~= "table" then
        instance._db.groupsDeleted = {}
    end

    return instance
end

--- Atualiza a referência de banco de dados do repositório (ex: na troca de guilda).
---@param db table
function GroupRepository:setDatabase(db)
    self._db = db or {}
    if type(self._db.groups) ~= "table" then
        self._db.groups = {}
    end
    if type(self._db.groupsDeleted) ~= "table" then
        self._db.groupsDeleted = {}
    end
end

--- Remove tombstones expirados (> 30 dias).
---@param currentTime number|nil
function GroupRepository:cleanExpiredTombstones(currentTime)
    if type(self._db.groupsDeleted) ~= "table" then return end
    local now = currentTime or getServerNow()
    if now <= 0 then return end
    for id, ts in pairs(self._db.groupsDeleted) do
        if (now - (tonumber(ts) or 0)) >= GROUP_TOMBSTONE_LIFETIME then
            self._db.groupsDeleted[id] = nil
        end
    end
end

--- Registra o tombstone de exclusão de um grupo (evita ressurreição em syncs futuros).
---@param id string
---@param deletedAt number|nil
function GroupRepository:markDeleted(id, deletedAt)
    if not id or id == "" then return end
    if type(self._db.groupsDeleted) ~= "table" then
        self._db.groupsDeleted = {}
    end
    local ts = tonumber(deletedAt) or getServerNow()
    local existing = tonumber(self._db.groupsDeleted[id]) or 0
    if ts >= existing then
        self._db.groupsDeleted[id] = ts
    end
    if type(self._db.groups) == "table" then
        self._db.groups[id] = nil
    end
end

--- Verifica se um grupo já possui tombstone ativo de exclusão.
---@param id string
---@return boolean
function GroupRepository:isDeleted(id)
    if not id or id == "" or type(self._db.groupsDeleted) ~= "table" then
        return false
    end
    local ts = tonumber(self._db.groupsDeleted[id])
    if not ts then return false end
    local now = getServerNow()
    if now > 0 and (now - ts) >= GROUP_TOMBSTONE_LIFETIME then
        self._db.groupsDeleted[id] = nil
        return false
    end
    return true
end

--- Retorna o mapa de tombstones ativos ([groupId] = deletedAt).
---@return table<string, number>
function GroupRepository:getDeletedMap()
    if type(self._db.groupsDeleted) ~= "table" then
        self._db.groupsDeleted = {}
    end
    self:cleanExpiredTombstones()
    return self._db.groupsDeleted
end

--- Persiste ou atualiza uma entidade Group no banco de dados (respeita tombstones e Last-Write-Wins por updatedAt).
---@param group Group @Instância da entidade a ser gravada
---@param forceSave boolean|nil @Se true, ignora checagem de LWW (usado em edição local)
---@return boolean @true se a gravação for bem-sucedida
function GroupRepository:save(group, forceSave)
    if not group or type(group.getId) ~= "function" or type(group.serialize) ~= "function" then
        return false
    end

    local id = group:getId()
    if not id or id == "" then
        return false
    end

    if self:isDeleted(id) then
        return false
    end

    if type(self._db.groups) ~= "table" then
        self._db.groups = {}
    end

    local incoming = group:serialize()
    local existing = self._db.groups[id]
    if not forceSave and type(existing) == "table" then
        local existingUpd = tonumber(existing.updatedAt or existing.createdAt) or 0
        local incomingUpd = tonumber(incoming.updatedAt or incoming.createdAt) or 0
        if incomingUpd > 0 and existingUpd > 0 and incomingUpd < existingUpd then
            return false
        end
    end

    self._db.groups[id] = incoming
    return true
end

--- Deleta um grupo do banco de dados pelo ID e grava o tombstone de exclusão.
---@param id string @Identificador do grupo
---@param deletedAt number|nil
---@return boolean @true se o grupo foi removido
function GroupRepository:delete(id, deletedAt)
    if not id or id == "" then
        return false
    end
    if type(self._db.groups) ~= "table" then
        self._db.groups = {}
    end

    local existed = (self._db.groups[id] ~= nil)
    self:markDeleted(id, deletedAt)
    return existed
end

--- Busca um grupo no banco de dados pelo ID.
---@param id string
---@return Group|nil
function GroupRepository:findById(id)
    if not id or id == "" or type(self._db.groups) ~= "table" then
        return nil
    end

    local raw = self._db.groups[id]
    if raw then
        return Group:new(raw)
    end
    return nil
end

--- Retorna todos os grupos cadastrados.
---@return Group[]
function GroupRepository:findAll()
    local result = {}
    if type(self._db.groups) ~= "table" then
        return result
    end

    for _, raw in pairs(self._db.groups) do
        table.insert(result, Group:new(raw))
    end

    -- Ordena por data de criação decrescente
    table.sort(result, function(a, b)
        return (a:getCreatedAt() or 0) > (b:getCreatedAt() or 0)
    end)

    return result
end

--- Retorna grupos filtrados por tipo (DUNGEON, RAID, MISC).
---@param groupType GroupType
---@return Group[]
function GroupRepository:findByType(groupType)
    local result = {}
    if type(self._db.groups) ~= "table" then
        return result
    end

    for _, raw in pairs(self._db.groups) do
        if raw.type == groupType then
            table.insert(result, Group:new(raw))
        end
    end

    table.sort(result, function(a, b)
        return (a:getCreatedAt() or 0) > (b:getCreatedAt() or 0)
    end)

    return result
end

--- Retorna a quantidade total de grupos cadastrados.
---@return number
function GroupRepository:count()
    local count = 0
    if type(self._db.groups) == "table" then
        for _ in pairs(self._db.groups) do
            count = count + 1
        end
    end
    return count
end

--- Limpa todos os grupos do banco de dados.
function GroupRepository:wipe()
    if self._db then
        self._db.groups = {}
    end
end

-- Exportação/Alias de compatibilidade
_G.GroupRepository = GroupRepository
