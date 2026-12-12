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
    instance._name = tostring(data.name or "")
    instance._type = RewardItem.normalizeType(data.type)
    local numVal = tonumber(data.value) or 0
    if numVal < 0 then numVal = math.abs(numVal) end
    instance._value = numVal
    instance._description = tostring(data.description or "")
    instance._createdAt = tonumber(data.createdAt) or 0
    instance._updatedAt = tonumber(data.updatedAt) or instance._createdAt or 0

    return instance
end

function RewardItem:getId() return self._id end
function RewardItem:setId(id) self._id = tostring(id or "") end

function RewardItem:getName() return self._name end
function RewardItem:setName(name)
    if type(name) == "string" then
        self._name = name:match("^%s*(.-)%s*$") or ""
    end
end

function RewardItem:getType() return self._type end
function RewardItem:setType(t) self._type = RewardItem.normalizeType(t) end
function RewardItem:isGain() return self._type == RewardItem.TYPE_GAIN end
function RewardItem:isExpense() return self._type == RewardItem.TYPE_EXPENSE end

function RewardItem:getValue() return self._value or 0 end
function RewardItem:setValue(val)
    local n = tonumber(val)
    if n and n >= 0 then
        self._value = n
    end
end

function RewardItem:getDescription() return self._description or "" end
function RewardItem:setDescription(desc)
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
        name = self._name,
        type = self._type,
        value = self._value,
        description = self._description,
        createdAt = self._createdAt,
        updatedAt = self._updatedAt,
    }
end

_G.RewardItem = RewardItem
