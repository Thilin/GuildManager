---@alias GroupType
---| "DUNGEON"
---| "RAID"
---| "MISC"
---| "FARM"
---| "QUESTS"
---| "PVP"

---@alias GroupRole
---| "TANK"
---| "HEALER"
---| "DPS"
---| "NONE"

--- Enum dos tipos de grupos suportados
local RAW_GROUP_TYPES = {
    DUNGEON = "DUNGEON",
    RAID = "RAID",
    MISC = "MISC",
    FARM = "FARM",
    QUESTS = "QUESTS",
    PVP = "PVP",
}

--- Enum das funções nos grupos
local RAW_GROUP_ROLES = {
    TANK = "TANK",
    HEALER = "HEALER",
    DPS = "DPS",
    NONE = "NONE",
}

local enumMetaTypes = {
    __index = RAW_GROUP_TYPES,
    __newindex = function(_, k)
        error(string.format("GroupType é imutável. Tentativa de atribuir a '%s'.", tostring(k)), 2)
    end,
}

local enumMetaRoles = {
    __index = RAW_GROUP_ROLES,
    __newindex = function(_, k)
        error(string.format("GroupRole é imutável. Tentativa de atribuir a '%s'.", tostring(k)), 2)
    end,
}

GroupType = setmetatable({}, enumMetaTypes)
GroupRole = setmetatable({}, enumMetaRoles)

---@class GroupMemberData
---@field name string @Nome do personagem
---@field role GroupRole @Função do membro no grupo (TANK, HEALER, DPS, NONE)
---@field class string|nil @Token da classe do personagem (ex: "WARRIOR")
---@field level number|nil @Nível do personagem
---@field addedAt number|nil @Timestamp de adição

---@class Group
---@field private _id string @Identificador único do grupo
---@field private _name string @Nome/Título descritivo do grupo
---@field private _type GroupType @Tipo: DUNGEON, RAID, MISC, FARM, QUESTS, PVP
---@field private _leader string @Nome do membro líder do grupo
---@field private _creator string @Nome do criador do grupo (nome e sobrenome)
---@field private _creatorGuid string @GUID do criador do grupo (opcional)
---@field private _time string @Horário previsto do grupo
---@field private _description string @Descrição detalhada do grupo
---@field private _note string @Anotação legada / compatibilidade
---@field private _createdAt number @Timestamp do servidor de criação
---@field private _updatedAt number @Timestamp do servidor da última alteração
---@field private _members GroupMemberData[] @Lista de membros do grupo
Group = {}
Group.__index = Group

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

--- Construtor da entidade Group.
---@param data table|nil @Tabela com os atributos iniciais do grupo
---@return Group
function Group:new(data)
    local instance = setmetatable({}, self)
    data = data or {}
    local now = getServerNow()

    instance._id = data.id or (string.format("grp_%d_%d", now, math.random(1000, 9999)))
    instance._name = data.name or "Novo Grupo"
    instance._type = data.type or GroupType.DUNGEON
    instance._leader = data.leader or ""
    instance._creator = data.creator or instance._leader or ""
    instance._creatorGuid = data.creatorGuid or ""
    instance._time = data.time or data.note or ""
    instance._description = data.description or ""
    instance._note = data.note or instance._time or ""
    instance._createdAt = tonumber(data.createdAt) or now
    instance._updatedAt = tonumber(data.updatedAt) or instance._createdAt or now
    instance._members = {}

    if type(data.members) == "table" then
        for _, m in ipairs(data.members) do
            if type(m) == "table" and m.name and m.name ~= "" then
                table.insert(instance._members, {
                    name = m.name,
                    role = m.role or GroupRole.NONE,
                    class = m.class or "",
                    level = tonumber(m.level) or 1,
                    addedAt = tonumber(m.addedAt) or now,
                })
            end
        end
    end

    return instance
end

function Group:getId() return self._id end
function Group:setId(id) if type(id) == "string" and id ~= "" then self._id = id end end

function Group:getName() return self._name end
function Group:setName(name) if type(name) == "string" and name ~= "" then self._name = name end end

function Group:getType() return self._type end
function Group:setType(gType)
    if RAW_GROUP_TYPES[gType] then
        self._type = gType
    end
end

function Group:getLeader() return self._leader end
function Group:setLeader(leaderName)
    if type(leaderName) == "string" then
        self._leader = leaderName
    end
end

function Group:getCreator()
    if self._creator and self._creator ~= "" then
        return self._creator
    end
    return self._leader or ""
end

function Group:setCreator(creatorName)
    if type(creatorName) == "string" then
        self._creator = creatorName
        self._updatedAt = getServerNow()
    end
end

function Group:getCreatorGuid() return self._creatorGuid or "" end
function Group:setCreatorGuid(g) self._creatorGuid = g or "" end

function Group:getTime()
    if self._time and self._time ~= "" then
        return self._time
    end
    return self._note or ""
end

function Group:setTime(timeStr)
    self._time = timeStr or ""
    self._note = self._time
    self._updatedAt = getServerNow()
end

function Group:getDescription() return self._description or "" end
function Group:setDescription(desc)
    self._description = desc or ""
    self._updatedAt = getServerNow()
end

function Group:getNote() return self:getTime() end
function Group:setNote(note)
    self._note = note or ""
    self._time = note or ""
    self._updatedAt = getServerNow()
end

function Group:getCreatedAt() return self._createdAt end
function Group:setCreatedAt(ts) self._createdAt = tonumber(ts) or getServerNow() end
function Group:getUpdatedAt() return self._updatedAt or self._createdAt or getServerNow() end
function Group:setUpdatedAt(ts) self._updatedAt = tonumber(ts) or getServerNow() end

function Group:getMembers() return self._members end

function Group:hasMember(name)
    if not name or name == "" then return false end
    local lower = name:lower()
    for _, m in ipairs(self._members) do
        if m.name:lower() == lower then
            return true
        end
    end
    return false
end

function Group:getMember(name)
    if not name or name == "" then return nil end
    local lower = name:lower()
    for _, m in ipairs(self._members) do
        if m.name:lower() == lower then
            return m
        end
    end
    return nil
end

function Group:addMember(name, role, class, level)
    if not name or name == "" then return false end

    role = role or GroupRole.NONE
    if not RAW_GROUP_ROLES[role] then
        role = GroupRole.NONE
    end

    local existing = self:getMember(name)
    if existing then
        existing.role = role
        if class and class ~= "" then existing.class = class end
        if level and level > 0 then existing.level = level end
        return true
    end

    table.insert(self._members, {
        name = name,
        role = role,
        class = class or "",
        level = tonumber(level) or 1,
        addedAt = getServerNow(),
    })
    return true
end

function Group:removeMember(name)
    if not name or name == "" then return false, false end
    local lower = name:lower()
    local wasLeader = (self._leader:lower() == lower)

    for i, m in ipairs(self._members) do
        if m.name:lower() == lower then
            table.remove(self._members, i)
            if wasLeader then
                if #self._members > 0 then
                    self._leader = self._members[1].name
                else
                    self._leader = ""
                end
            end
            return true, wasLeader
        end
    end
    return false, false
end

function Group:setMemberRole(name, role)
    local member = self:getMember(name)
    if not member then return false end

    if RAW_GROUP_ROLES[role] then
        member.role = role
        return true
    end
    return false
end

function Group:updateMemberClass(name, class)
    local member = self:getMember(name)
    if not member or not class or class == "" then return false end
    member.class = class
    return true
end

function Group:getRoleCounts()
    local counts = { total = #self._members, tank = 0, healer = 0, dps = 0, none = 0 }
    for _, m in ipairs(self._members) do
        if m.role == GroupRole.TANK then
            counts.tank = counts.tank + 1
        elseif m.role == GroupRole.HEALER then
            counts.healer = counts.healer + 1
        elseif m.role == GroupRole.DPS then
            counts.dps = counts.dps + 1
        else
            counts.none = counts.none + 1
        end
    end
    return counts
end

--- Helper interno para comparar se dois nomes de personagem representam a mesma pessoa (evitando colisão de primeiro nome).
---@param nameA string|nil
---@param nameB string|nil
---@return boolean
local function isSameCharacterName(nameA, nameB)
    if not nameA or nameA == "" or not nameB or nameB == "" then
        return false
    end

    local function normalize(n)
        local c = (n:match("^[^-]+") or n):match("^%s*(.-)%s*$")
        return c:lower()
    end

    local aNorm = normalize(nameA)
    local bNorm = normalize(nameB)
    if aNorm == bNorm then return true end

    local aResolved = aNorm
    local bResolved = bNorm
    if _G.GM and _G.GM.memberService and _G.GM.memberService.resolveFullName then
        local aRes = normalize(_G.GM.memberService:resolveFullName(nameA) or "")
        local bRes = normalize(_G.GM.memberService:resolveFullName(nameB) or "")
        if aRes ~= "" then aResolved = aRes end
        if bRes ~= "" then bResolved = bRes end
        if aResolved == bResolved or aResolved == bNorm or bResolved == aNorm then
            return true
        end
    end

    -- Se qualquer lado possui sobrenome após resolução e não bateu exatamente, NÃO são a mesma pessoa (evita colisão de homônimos)
    local aHasSurname = aResolved:find("%s") ~= nil
    local bHasSurname = bResolved:find("%s") ~= nil
    if aHasSurname or bHasSurname then
        return false
    end

    local aFirst = aResolved:match("^(%S+)") or aResolved
    local bFirst = bResolved:match("^(%S+)") or bResolved
    return aFirst == bFirst
end

function Group:isLeader(playerName, playerGuid)
    local leader = self:getLeader()
    if not leader or leader == "" then
        return false
    end
    if playerGuid and playerGuid ~= "" and _G.GM and _G.GM.memberService and _G.GM.memberService.getMember then
        local m = _G.GM.memberService:getMember(leader)
        if m and m.getGuid and m:getGuid() ~= "" then
            return playerGuid == m:getGuid()
        end
    end
    return isSameCharacterName(playerName, leader)
end

function Group:isCreator(playerName, playerGuid)
    if playerGuid and playerGuid ~= "" and self._creatorGuid and self._creatorGuid ~= "" then
        return playerGuid == self._creatorGuid
    end
    local creator = self:getCreator()
    if not creator or creator == "" then
        return false
    end
    return isSameCharacterName(playerName, creator)
end

--- Verifica se o jogador pode editar/gerenciar o grupo.
--- Regra: SOMENTE o líder atual do grupo criado pode editar o grupo.
--- (Fallback apenas se o grupo estiver órfão sem líder definido.)
---@param playerName string|nil
---@param _isGuildLeader boolean|nil @Ignorado — apenas o líder do grupo pode editar
---@param playerGuid string|nil
---@return boolean
function Group:canEdit(playerName, _isGuildLeader, playerGuid)
    local leader = self:getLeader()
    if leader and leader ~= "" then
        return self:isLeader(playerName, playerGuid)
    end
    return self:isCreator(playerName, playerGuid)
end

function Group:serialize()
    local serializedMembers = {}
    for _, m in ipairs(self._members) do
        table.insert(serializedMembers, {
            name = m.name,
            role = m.role,
            class = m.class,
            level = m.level,
            addedAt = m.addedAt,
        })
    end

    return {
        id = self._id,
        name = self._name,
        type = self._type,
        leader = self._leader,
        creator = self:getCreator(),
        creatorGuid = self._creatorGuid or "",
        time = self:getTime(),
        description = self:getDescription(),
        note = self._note,
        createdAt = self._createdAt,
        updatedAt = self:getUpdatedAt(),
        members = serializedMembers,
    }
end

_G.Group = Group
