---@class CraftOrderRepository
--- Repositório para persistência e recuperação de pedidos de fabricação (CraftOrder) no SavedVariables (GM_DB).
---@field private _db table @Referência à tabela raiz GM_DB
---@field private _cache table<string, CraftOrder>
CraftOrderRepository = {}
CraftOrderRepository.__index = CraftOrderRepository

-- Pedidos concluídos (COMPLETED) expiram automaticamente após 7 dias
local COMPLETED_EXPIRATION_SECONDS = 7 * 86400

local function getCurrentTimestamp()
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

local function shouldPurgeRawOrder(raw, now)
    if type(raw) ~= "table" then return true end
    local status = raw.status or raw._status
    if status == "CANCELLED" then
        return true
    end
    if status == "COMPLETED" then
        local ts = tonumber(raw.updatedAt or raw._updatedAt or raw.createdAt or raw._createdAt) or 0
        if now > 0 and ts > 0 and (now - ts) >= COMPLETED_EXPIRATION_SECONDS then
            return true
        end
    end
    return false
end

---@param db table @Tabela raiz GM_DB
---@return CraftOrderRepository
function CraftOrderRepository:new(db)
    local instance = setmetatable({}, self)
    instance._db = db or {}
    if type(instance._db.craftOrders) ~= "table" then
        instance._db.craftOrders = {}
    end
    instance._cache = {}
    instance:purgeExpired()
    return instance
end

--- Atualiza a referência de banco de dados do repositório (ex: na troca de guilda).
---@param db table
function CraftOrderRepository:setDatabase(db)
    self._db = db or {}
    if type(self._db.craftOrders) ~= "table" then
        self._db.craftOrders = {}
    end
    self._cache = {}
    self:purgeExpired()
end

--- Remove pedidos cancelados e pedidos COMPLETED expirados (mais antigos que 7 dias).
---@return number @Quantidade de pedidos removidos
function CraftOrderRepository:purgeExpired()
    if type(self._db.craftOrders) ~= "table" then return 0 end
    local now = getCurrentTimestamp()
    local removed = 0
    for id, raw in pairs(self._db.craftOrders) do
        if shouldPurgeRawOrder(raw, now) then
            self._db.craftOrders[id] = nil
            self._cache[id] = nil
            removed = removed + 1
        end
    end
    return removed
end

--- Salva ou atualiza um pedido no banco de dados
---@param order CraftOrder
---@return boolean
function CraftOrderRepository:save(order)
    if not order or type(order.getId) ~= "function" or type(order.serialize) ~= "function" then
        return false
    end
    local id = order:getId()
    if not id or id == "" then return false end

    if type(self._db.craftOrders) ~= "table" then
        self._db.craftOrders = {}
    end

    local serialized = order:serialize()
    if shouldPurgeRawOrder(serialized, getCurrentTimestamp()) then
        self._db.craftOrders[id] = nil
        self._cache[id] = nil
        return true
    end

    self._db.craftOrders[id] = serialized
    self._cache[id] = order
    return true
end

--- Busca um pedido pelo identificador
---@param id string
---@return CraftOrder|nil
function CraftOrderRepository:findById(id)
    if not id or id == "" or type(self._db.craftOrders) ~= "table" then return nil end

    local raw = self._db.craftOrders[id]
    if not raw then
        self._cache[id] = nil
        return nil
    end

    if shouldPurgeRawOrder(raw, getCurrentTimestamp()) then
        self._db.craftOrders[id] = nil
        self._cache[id] = nil
        return nil
    end

    if self._cache[id] then return self._cache[id] end

    local order = CraftOrder:new(raw)
    self._cache[id] = order
    return order
end

--- Retorna todos os pedidos de fabricação cadastrados
--- Ordenados decrescente pela data de criação/atualização
---@return CraftOrder[]
function CraftOrderRepository:findAll()
    local result = {}
    if type(self._db.craftOrders) ~= "table" then
        return result
    end

    local now = getCurrentTimestamp()
    for id, raw in pairs(self._db.craftOrders) do
        if shouldPurgeRawOrder(raw, now) then
            -- Remove pedidos cancelados e COMPLETED expirados (> 7 dias) do banco persistente
            self._db.craftOrders[id] = nil
            self._cache[id] = nil
        else
            local order = self._cache[id]
            if not order then
                order = CraftOrder:new(raw)
                self._cache[id] = order
            end
            table.insert(result, order)
        end
    end

    table.sort(result, function(a, b)
        return (a:getUpdatedAt() or 0) > (b:getUpdatedAt() or 0)
    end)

    return result
end

--- Remove um pedido do banco
---@param id string
---@return boolean
function CraftOrderRepository:delete(id)
    if not id or type(self._db.craftOrders) ~= "table" or not self._db.craftOrders[id] then
        return false
    end
    self._db.craftOrders[id] = nil
    self._cache[id] = nil
    return true
end

--- Retorna a quantidade total de pedidos
---@return number
function CraftOrderRepository:count()
    if type(self._db.craftOrders) ~= "table" then return 0 end
    local now = getCurrentTimestamp()
    local count = 0
    for _, raw in pairs(self._db.craftOrders) do
        if not shouldPurgeRawOrder(raw, now) then
            count = count + 1
        end
    end
    return count
end
