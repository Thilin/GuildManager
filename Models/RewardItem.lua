---@class RewardItem
---@field private _id string
---@field private _name string
---@field private _type string @"GAIN"|"EXPENSE"
---@field private _value number
---@field private _description string
---@field private _createdAt number
---@field private _updatedAt number
RewardItem = {}
RewardItem.__index = RewardItem

RewardItem.TYPE_GAIN = "GAIN"
RewardItem.TYPE_EXPENSE = "EXPENSE"

-- IDs fixos e determinísticos das 5 recompensas padrão com contabilização automática
RewardItem.DEFAULT_ID_DUNGEON       = "SYS_DUNGEON"
RewardItem.DEFAULT_ID_RECRUITMENT   = "SYS_RECRUITMENT"
RewardItem.DEFAULT_ID_QUESTS_DONE   = "SYS_QUESTS_DONE"
RewardItem.DEFAULT_ID_QUESTS_HELPED = "SYS_QUESTS_HELPED"
RewardItem.DEFAULT_ID_GOLD          = "SYS_GOLD"

RewardItem.DEFAULT_DEFS = {
    {
        id = RewardItem.DEFAULT_ID_DUNGEON,
        order = 1,
        type = RewardItem.TYPE_GAIN,
        defaultValue = 1,
        nameKey = "REWARDS_DEFAULT_DUNGEON_NAME",
        fallbackName = "Masmorra",
        descKey = "REWARDS_DEFAULT_DUNGEON_DESC",
        fallbackDesc = "Contabilização automática de todas as masmorras feitas em grupo da guilda (Guild Activity).",
    },
    {
        id = RewardItem.DEFAULT_ID_RECRUITMENT,
        order = 2,
        type = RewardItem.TYPE_GAIN,
        defaultValue = 1,
        nameKey = "REWARDS_DEFAULT_RECRUITMENT_NAME",
        fallbackName = "Recrutamento",
        descKey = "REWARDS_DEFAULT_RECRUITMENT_DESC",
        fallbackDesc = "Contabilização automática de todos os recrutamentos registrados (Guild Activity).",
    },
    {
        id = RewardItem.DEFAULT_ID_QUESTS_DONE,
        order = 3,
        type = RewardItem.TYPE_GAIN,
        defaultValue = 1,
        nameKey = "REWARDS_DEFAULT_QUESTS_DONE_NAME",
        fallbackName = "Quests Feitas",
        descKey = "REWARDS_DEFAULT_QUESTS_DONE_DESC",
        fallbackDesc = "Contabilização automática de todas as quests entregues em grupo da guilda (Guild Activity).",
    },
    {
        id = RewardItem.DEFAULT_ID_QUESTS_HELPED,
        order = 4,
        type = RewardItem.TYPE_GAIN,
        defaultValue = 1,
        nameKey = "REWARDS_DEFAULT_QUESTS_HELPED_NAME",
        fallbackName = "Quests Ajudadas",
        descKey = "REWARDS_DEFAULT_QUESTS_HELPED_DESC",
        fallbackDesc = "Contabilização automática de todas as quests ajudadas em grupo da guilda (Guild Activity).",
    },
    {
        id = RewardItem.DEFAULT_ID_GOLD,
        order = 5,
        type = RewardItem.TYPE_GAIN,
        defaultValue = 1,
        nameKey = "REWARDS_DEFAULT_GOLD_NAME",
        fallbackName = "Gold",
        descKey = "REWARDS_DEFAULT_GOLD_DESC",
        fallbackDesc = "Contabilização automática de cada moeda de ouro depositada no Banco da Guilda (apenas ouro).",
    },
}

RewardItem.DEFAULT_BY_ID = {}
for _, def in ipairs(RewardItem.DEFAULT_DEFS) do
    RewardItem.DEFAULT_BY_ID[def.id] = def
end

--- Verifica se um ID corresponde a uma recompensa padrão do sistema (automática).
---@param id string|nil
---@return boolean
function RewardItem.isDefaultId(id)
    return id ~= nil and RewardItem.DEFAULT_BY_ID[tostring(id)] ~= nil
end

--- Retorna a definição canônica de uma recompensa padrão (ou nil se customizada).
---@param id string|nil
---@return table|nil
function RewardItem.getDefaultDef(id)
    return id ~= nil and RewardItem.DEFAULT_BY_ID[tostring(id)] or nil
end

local function resolveLocaleText(key, fallback)
    if _G.GM and _G.GM.L and _G.GM.L[key] then
        return _G.GM.L[key]
    end
    if _G.L and _G.L[key] then
        return _G.L[key]
    end
    return fallback or key
end

--- Normaliza o tipo de item de Reward ("GAIN" ou "EXPENSE").
---@param t string|nil
---@return string
function RewardItem.normalizeType(t)
    local u = type(t) == "string" and t:upper():match("^%s*(.-)%s*$") or ""
    if u == "EXPENSE" or u == "DESPESA" then
        return RewardItem.TYPE_EXPENSE
    end
    return RewardItem.TYPE_GAIN
end

--- Construtor da entidade RewardItem (Ganho ou Despesa).
---@param data table|nil
---@return RewardItem
function RewardItem:new(data)
    local instance = setmetatable({}, self)
    data = data or {}

    instance._id = tostring(data.id or "")
    local def = RewardItem.DEFAULT_BY_ID[instance._id]
    instance._isDefault = (def ~= nil)

    if def then
        instance._name = resolveLocaleText(def.nameKey, def.fallbackName)
        instance._type = def.type
        local numVal = tonumber(data.value)
        if numVal == nil then numVal = def.defaultValue or 0 end
        if numVal < 0 then numVal = math.abs(numVal) end
        instance._value = numVal
        instance._description = resolveLocaleText(def.descKey, def.fallbackDesc)
    else
        instance._name = tostring(data.name or "")
        instance._type = RewardItem.normalizeType(data.type)
        local numVal = tonumber(data.value) or 0
        if numVal < 0 then numVal = math.abs(numVal) end
        instance._value = numVal
        instance._description = tostring(data.description or "")
    end

    instance._createdAt = tonumber(data.createdAt) or 0
    instance._updatedAt = tonumber(data.updatedAt) or instance._createdAt or 0

    return instance
end

function RewardItem:getId() return self._id end
function RewardItem:setId(id)
    self._id = tostring(id or "")
    self._isDefault = (RewardItem.DEFAULT_BY_ID[self._id] ~= nil)
end

function RewardItem:isDefault()
    return self._isDefault == true or RewardItem.isDefaultId(self._id)
end

function RewardItem:getDefaultOrder()
    local def = RewardItem.DEFAULT_BY_ID[self._id]
    return def and def.order or 999
end

function RewardItem:getName()
    local def = RewardItem.DEFAULT_BY_ID[self._id]
    if def then
        return resolveLocaleText(def.nameKey, def.fallbackName)
    end
    return self._name
end
function RewardItem:setName(name)
    if self:isDefault() then return end
    if type(name) == "string" then
        self._name = name:match("^%s*(.-)%s*$") or ""
    end
end

function RewardItem:getType() return self._type end
function RewardItem:setType(t)
    if self:isDefault() then return end
    self._type = RewardItem.normalizeType(t)
end
function RewardItem:isGain() return self._type == RewardItem.TYPE_GAIN end
function RewardItem:isExpense() return self._type == RewardItem.TYPE_EXPENSE end

function RewardItem:getValue() return self._value or 0 end
function RewardItem:setValue(val)
    local n = tonumber(val)
    if n and n >= 0 then
        self._value = n
    end
end

function RewardItem:getDescription()
    local def = RewardItem.DEFAULT_BY_ID[self._id]
    if def then
        return resolveLocaleText(def.descKey, def.fallbackDesc)
    end
    return self._description or ""
end
function RewardItem:setDescription(desc)
    if self:isDefault() then return end
    self._description = type(desc) == "string" and (desc:match("^%s*(.-)%s*$") or "") or ""
end

function RewardItem:getCreatedAt() return self._createdAt or 0 end
function RewardItem:setCreatedAt(ts) self._createdAt = tonumber(ts) or 0 end

function RewardItem:getUpdatedAt() return self._updatedAt or 0 end
function RewardItem:setUpdatedAt(ts) self._updatedAt = tonumber(ts) or 0 end

--- Serializa a entidade para persistência no GM_DB.
---@return table
function RewardItem:serialize()
    return {
        id = self._id,
        name = self:getName(),
        type = self._type,
        value = self._value,
        description = self:getDescription(),
        isDefault = self:isDefault() or nil,
        createdAt = self._createdAt,
        updatedAt = self._updatedAt,
    }
end

_G.RewardItem = RewardItem
