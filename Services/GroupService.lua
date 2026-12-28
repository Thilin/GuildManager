---@class GroupService
---@field private _groupRepository GroupRepository
---@field private _memberService MemberService|nil
---@field private _guildRosterService GuildRosterService|nil
---@field private _lfgRepository LFGRepository|nil
---@field private _syncService SyncService|nil
GroupService = {}
GroupService.__index = GroupService

local LFG_MAX_TIME_CHARS = 40
local LFG_MAX_DESC_CHARS = 120
local GROUP_MAX_NAME_CHARS = 40
local GROUP_MAX_TIME_CHARS = 40
local GROUP_MAX_DESC_CHARS = 120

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

local function sanitizeTextField(str, maxChars)
    if type(str) ~= "string" then return "" end
    local s = str:gsub("[\r\n\t]+", " "):gsub("~", "-"):gsub("|", "/")
    s = s:gsub("%s+", " "):match("^%s*(.-)%s*$") or ""
    if maxChars and maxChars > 0 then
        local charCount = 0
        local byteEnd = 0
        local len = #s
        local i = 1
        while i <= len do
            local b = string.byte(s, i)
            local step = 1
            if b >= 240 then step = 4
            elseif b >= 224 then step = 3
            elseif b >= 192 then step = 2
            end
            charCount = charCount + 1
            if charCount > maxChars then
                break
            end
            byteEnd = math.min(i + step - 1, len)
            i = i + step
        end
        if charCount > maxChars then
            s = s:sub(1, byteEnd)
        end
    end
    return s
end

--- Construtor do serviço de grupos.
---@param groupRepository GroupRepository
---@param memberService MemberService|nil
---@param guildRosterService GuildRosterService|nil
---@param lfgRepository LFGRepository|nil
---@param syncService SyncService|nil
---@return GroupService
function GroupService:new(groupRepository, memberService, guildRosterService, lfgRepository, syncService)
    local instance = setmetatable({}, self)

    instance._groupRepository = groupRepository
    instance._memberService = memberService
    instance._guildRosterService = guildRosterService
    instance._lfgRepository = lfgRepository
    instance._syncService = syncService

    return instance
end

function GroupService:setLFGRepository(lfgRepository)
    self._lfgRepository = lfgRepository
end

function GroupService:setSyncService(syncService)
    self._syncService = syncService
end

--- Resolve o nome completo (nome e sobrenome) do personagem informado ou do jogador atual.
---@param explicitName string|nil
---@return string
function GroupService:resolveCreatorName(explicitName)
    if explicitName and explicitName ~= "" then
        local clean = (explicitName:match("^[^-]+") or explicitName):match("^%s*(.-)%s*$")
        if clean:find("%s") then
            return clean
        end
        if self._memberService and self._memberService.resolveFullName then
            local resolved = self._memberService:resolveFullName(clean)
            if resolved and resolved ~= "" and resolved:find("%s") then
                return resolved
            end
        end
        return clean
    end

    if self._memberService and self._memberService.resolvePlayerFullName then
        local pFull = self._memberService:resolvePlayerFullName()
        if pFull and pFull ~= "" then
            return pFull
        end
    end

    local myName = UnitName and UnitName("player")
    if myName and myName ~= "" then
        if self._memberService and self._memberService.resolveFullName then
            local resolved = self._memberService:resolveFullName(myName)
            if resolved and resolved ~= "" then
                return resolved
            end
        end
        return myName
    end

    return ""
end

--- Busca informações de um membro (classe, nível) a partir do MemberService ou do Roster.
---@param memberName string
---@return string, number @classToken, level
function GroupService:getMemberDetails(memberName)
    local classToken = ""
    local level = 1
    if not memberName or memberName == "" then return classToken, level end

    local cleanName = memberName:match("^[^-]+") or memberName
    cleanName = cleanName:match("^%s*(.-)%s*$") or cleanName
    local cleanLower = cleanName:lower()

    if self._memberService then
        local member = nil
        if self._memberService.getMember then
            member = self._memberService:getMember(memberName) or self._memberService:getMember(cleanName)
        end
        if not member and self._memberService.getAllMembers then
            for _, m in ipairs(self._memberService:getAllMembers() or {}) do
                local mName = (m:getName() or ""):match("^[^-]+") or (m:getName() or "")
                if mName:lower() == cleanLower then
                    member = m
                    break
                end
            end
        end
        if member then
            classToken = member:getClass() or ""
            level = member:getLevel() or 1
        end
    end

    if (not classToken or classToken == "") and self._guildRosterService and self._guildRosterService.getActiveMemberList then
        local activeList = self._guildRosterService:getActiveMemberList() or {}
        for _, m in ipairs(activeList) do
            if m and m.getName then
                local mRaw = m:getName() or ""
                local mClean = (mRaw:match("^[^-]+") or mRaw):match("^%s*(.-)%s*$") or mRaw
                if mClean:lower() == cleanLower or mRaw == memberName then
                    classToken = (m.getClass and m:getClass()) or ""
                    level = (m.getLevel and tonumber(m:getLevel())) or level
                    break
                end
            end
        end
    end

    if (not classToken or classToken == "") and GetNumGuildMembers and GetGuildRosterInfo then
        local num = GetNumGuildMembers() or 0
        for i = 1, num do
            local gName, _, _, gLevel, _, _, _, _, _, _, gClass = GetGuildRosterInfo(i)
            if gName then
                local gClean = (gName:match("^[^-]+") or gName):match("^%s*(.-)%s*$")
                if gClean:lower() == cleanLower then
                    classToken = gClass or ""
                    level = tonumber(gLevel) or level
                    break
                end
            end
        end
    end

    return classToken, level
end

--- Cria um novo grupo.
---@param name string @Nome do grupo
---@param groupType GroupType @Tipo (DUNGEON, RAID, MISC, FARM, QUESTS, PVP)
---@param leaderName string @Nome do líder (obrigatório)
---@param leaderRole GroupRole|nil @Função do líder (obrigatório para Masmorra e Raide)
---@param timeStr string|nil @Horário previsto
---@param descStr string|nil @Descrição do grupo
---@param creatorName string|nil @Nome do criador (resolvido automaticamente com nome e sobrenome)
---@return Group|nil, string|nil @grupoCriado, mensagemErro
function GroupService:createGroup(name, groupType, leaderName, leaderRole, timeStr, descStr, creatorName)
    local curL = (_G.GM and _G.GM.L) or _G.L or setmetatable({}, { __index = function(_, k) return k end })
    if not name or name:match("^%s*$") then
        return nil, curL["GROUP_SVC_ERR_EMPTY_NAME"] or "O nome do grupo não pode ser vazio."
    end

    if not leaderName or leaderName:match("^%s*$") then
        return nil, curL["GROUP_SVC_ERR_NO_LEADER"] or "Cada grupo precisa obrigatoriamente ter um líder da guilda."
    end

    groupType = groupType or GroupType.DUNGEON
    if groupType == GroupType.DUNGEON or groupType == GroupType.RAID then
        if not leaderRole or leaderRole == GroupRole.NONE or (leaderRole ~= GroupRole.TANK and leaderRole ~= GroupRole.HEALER and leaderRole ~= GroupRole.DPS) then
            leaderRole = GroupRole.DPS
        end
    else
        leaderRole = leaderRole or GroupRole.NONE
    end

    local cleanName = sanitizeTextField(name, GROUP_MAX_NAME_CHARS)
    if cleanName == "" then
        return nil, curL["GROUP_SVC_ERR_EMPTY_NAME"] or "O nome do grupo não pode ser vazio."
    end
    local cleanLeader = sanitizeTextField(leaderName, 40)
    local fullCreator = self:resolveCreatorName(creatorName)
    local classToken, level = self:getMemberDetails(cleanLeader)
    local creatorGuid = (UnitGUID and UnitGUID("player")) or ""
    if self._memberService and self._memberService.getMember then
        local m = self._memberService:getMember(fullCreator)
        if m and m.getGuid and m:getGuid() ~= "" then
            creatorGuid = m:getGuid()
        end
    end

    local now = getServerNow()
    local cleanTime = sanitizeTextField(timeStr or "", GROUP_MAX_TIME_CHARS)
    local cleanDesc = sanitizeTextField(descStr or "", GROUP_MAX_DESC_CHARS)

    local group = Group:new({
        name = cleanName,
        type = groupType,
        leader = cleanLeader,
        creator = fullCreator,
        creatorGuid = creatorGuid,
        time = cleanTime,
        description = cleanDesc,
        note = cleanTime,
        createdAt = now,
        updatedAt = now,
    })

    group:addMember(cleanLeader, leaderRole, classToken, level)

    local saved = self._groupRepository:save(group, true)
    if not saved then
        return nil, curL["GROUP_SVC_ERR_SAVE"] or "Falha ao persistir o grupo no banco de dados."
    end

    -- Se o líder possuía card de LFG ativo, remove na hora
    pcall(function()
        self:deleteLFGCardByCreator(cleanLeader)
    end)

    -- Dispara sincronização P2P (fragmentada para suportar até 40 membros)
    if self._syncService and self._syncService.syncGroup then
        self._syncService:syncGroup(group, "CREATE")
    end

    return group, nil
end

--- Deleta um grupo existente.
--- Apenas o criador do grupo (ou líder da guilda) pode excluir o grupo.
---@param groupId string
---@param requesterName string|nil
---@return boolean, string|nil
function GroupService:deleteGroup(groupId, requesterName)
    if not groupId or groupId == "" then return false, "ID inválido." end
    local group = self._groupRepository:findById(groupId)
    if not group then return false, "Grupo não encontrado." end

    local myGuid = (UnitGUID and UnitGUID("player")) or ""
    if requesterName and not group:canEdit(requesterName, nil, myGuid) then
        return false, "Apenas o líder do grupo pode excluí-lo."
    end

    local deletedAt = getServerNow()
    local ok = self._groupRepository:delete(groupId, deletedAt)
    if ok and self._syncService and self._syncService.syncGroupDelete then
        self._syncService:syncGroupDelete(groupId, deletedAt)
    end
    return ok, nil
end

--- Atualiza informações do grupo (nome, tipo, líder, horário e descrição).
--- Apenas o criador do grupo (ou líder da guilda) pode editá-lo.
---@param groupId string
---@param name string|nil
---@param groupType GroupType|nil
---@param leaderName string|nil
---@param timeStr string|nil
---@param descStr string|nil
---@param requesterName string|nil
---@return boolean, string|nil
function GroupService:updateGroupDetails(groupId, name, groupType, leaderName, timeStr, descStr, requesterName)
    local curL = (_G.GM and _G.GM.L) or _G.L or setmetatable({}, { __index = function(_, k) return k end })
    local group = self._groupRepository:findById(groupId)
    if not group then return false, curL["GROUP_SVC_ERR_NOT_FOUND"] or "Grupo não encontrado." end

    local myGuid = (UnitGUID and UnitGUID("player")) or ""
    if requesterName and not group:canEdit(requesterName, nil, myGuid) then
        return false, "Apenas o líder do grupo tem permissão para editá-lo."
    end

    if name and not name:match("^%s*$") then
        local cleanName = sanitizeTextField(name, GROUP_MAX_NAME_CHARS)
        if cleanName ~= "" then
            group:setName(cleanName)
        end
    end

    if groupType and GroupType and GroupType[groupType] then
        group:setType(groupType)
    end

    if timeStr ~= nil then
        group:setTime(sanitizeTextField(timeStr, GROUP_MAX_TIME_CHARS))
    end

    if descStr ~= nil then
        group:setDescription(sanitizeTextField(descStr, GROUP_MAX_DESC_CHARS))
    end

    if leaderName and not leaderName:match("^%s*$") then
        local cleanLeader = sanitizeTextField(leaderName, 40)
        if cleanLeader ~= "" then
            if not group:hasMember(cleanLeader) then
                local classToken, level = self:getMemberDetails(cleanLeader)
                local defaultRole = (group:getType() ~= GroupType.MISC) and GroupRole.DPS or GroupRole.NONE
                group:addMember(cleanLeader, defaultRole, classToken, level)
            end
            group:setLeader(cleanLeader)
        end
    end

    group:setUpdatedAt(getServerNow())

    local ok = self._groupRepository:save(group, true)
    if ok and self._syncService and self._syncService.syncGroup then
        self._syncService:syncGroup(group, "UPDATE")
    end

    return ok, ok and nil or (curL["GROUP_SVC_ERR_SAVE"] or "Erro ao salvar alterações do grupo.")
end

--- Adiciona um membro ao grupo.
--- Apenas o criador do grupo pode adicionar membros.
--- Se o membro adicionado tiver um card no Procurando Grupo, o card é automaticamente excluído.
---@param groupId string
---@param memberName string
---@param role GroupRole|nil
---@param requesterName string|nil
---@return boolean, string|nil
function GroupService:addMemberToGroup(groupId, memberName, role, requesterName)
    local curL = (_G.GM and _G.GM.L) or _G.L or setmetatable({}, { __index = function(_, k) return k end })
    if not groupId or not memberName or memberName:match("^%s*$") then
        return false, curL["GROUP_SVC_ERR_INVALID"] or "Dados inválidos."
    end

    local group = self._groupRepository:findById(groupId)
    if not group then
        return false, curL["GROUP_SVC_ERR_NOT_FOUND"] or "Grupo não encontrado."
    end

    local myGuid = (UnitGUID and UnitGUID("player")) or ""
    if requesterName and not group:canEdit(requesterName, nil, myGuid) then
        return false, "Apenas o líder do grupo tem permissão para adicionar membros."
    end

    local cleanName = memberName:match("^%s*(.-)%s*$")
    if group:hasMember(cleanName) then
        return false, curL["GROUP_SVC_ERR_ALREADY_IN"] or "Este membro já faz parte do grupo."
    end

    local gType = group:getType()
    if gType == GroupType.DUNGEON or gType == GroupType.RAID then
        if not role or role == GroupRole.NONE or (role ~= GroupRole.TANK and role ~= GroupRole.HEALER and role ~= GroupRole.DPS) then
            role = GroupRole.DPS
        end
    else
        role = role or GroupRole.NONE
    end

    local classToken, level = self:getMemberDetails(cleanName)
    group:addMember(cleanName, role, classToken, level)
    group:setUpdatedAt(getServerNow())

    local ok = self._groupRepository:save(group, true)
    if ok then
        -- REQUISITO: Se o membro entrar no grupo, a atualização deve acontecer na hora!
        -- 1. Se o membro possuía card no Procurando Grupo, exclui e sincroniza a remoção imediatamente
        pcall(function()
            self:deleteLFGCardByCreator(cleanName)
        end)

        -- 2. Sincroniza a alteração do grupo imediatamente
        if self._syncService and self._syncService.syncGroup then
            self._syncService:syncGroup(group, "UPDATE")
        end

        -- 3. Atualiza as telas na hora
        if self._syncService and self._syncService.refreshActiveViews then
            self._syncService:refreshActiveViews()
        end

        return true, nil
    end

    return false, curL["GROUP_SVC_ERR_SAVE"] or "Erro ao salvar alterações no grupo."
end

--- Remove um membro do grupo.
--- O criador pode remover qualquer membro. Um membro pode se remover do grupo.
---@param groupId string
---@param memberName string
---@param requesterName string|nil
---@return boolean, string|nil
function GroupService:removeMemberFromGroup(groupId, memberName, requesterName)
    local curL = (_G.GM and _G.GM.L) or _G.L or setmetatable({}, { __index = function(_, k) return k end })
    if not groupId or not memberName then return false, curL["GROUP_SVC_ERR_INVALID"] or "Dados inválidos." end

    local group = self._groupRepository:findById(groupId)
    if not group then return false, curL["GROUP_SVC_ERR_NOT_FOUND"] or "Grupo não encontrado." end

    local myGuid = (UnitGUID and UnitGUID("player")) or ""
    if requesterName then
        local reqClean = (requesterName:match("^[^-]+") or requesterName):match("^%s*(.-)%s*$"):lower()
        local memClean = (memberName:match("^[^-]+") or memberName):match("^%s*(.-)%s*$"):lower()
        if reqClean ~= memClean and not group:canEdit(requesterName, nil, myGuid) then
            return false, "Apenas o líder do grupo pode remover outros membros."
        end
    end

    local removed, wasLeader = group:removeMember(memberName)
    if not removed then
        return false, curL["GROUP_SVC_ERR_MEMBER_NOT_IN"] or "Membro não encontrado no grupo."
    end

    group:setUpdatedAt(getServerNow())
    self._groupRepository:save(group, true)

    if self._syncService and self._syncService.syncGroup then
        self._syncService:syncGroup(group, "UPDATE")
    end

    return true, nil
end

--- Promove um membro a líder do grupo.
---@param groupId string
---@param newLeaderName string
---@param requesterName string|nil
---@return boolean, string|nil
function GroupService:setGroupLeader(groupId, newLeaderName, requesterName)
    local curL = (_G.GM and _G.GM.L) or _G.L or setmetatable({}, { __index = function(_, k) return k end })
    if not groupId or not newLeaderName then return false, curL["GROUP_SVC_ERR_INVALID"] or "Dados inválidos." end

    local group = self._groupRepository:findById(groupId)
    if not group then return false, curL["GROUP_SVC_ERR_NOT_FOUND"] or "Grupo não encontrado." end

    local myGuid = (UnitGUID and UnitGUID("player")) or ""
    if requesterName and not group:canEdit(requesterName, nil, myGuid) then
        return false, "Apenas o líder do grupo pode alterar o líder."
    end

    if not group:hasMember(newLeaderName) then
        return false, curL["GROUP_SVC_ERR_LEADER_MUST_IN"] or "O líder deve ser um membro pertencente ao grupo."
    end

    group:setLeader(newLeaderName)
    group:setUpdatedAt(getServerNow())
    self._groupRepository:save(group, true)

    if self._syncService and self._syncService.syncGroup then
        self._syncService:syncGroup(group, "UPDATE")
    end

    return true, nil
end

--- Altera a função de um membro no grupo.
---@param groupId string
---@param memberName string
---@param role GroupRole
---@param requesterName string|nil
---@return boolean, string|nil
function GroupService:setMemberRole(groupId, memberName, role, requesterName)
    local curL = (_G.GM and _G.GM.L) or _G.L or setmetatable({}, { __index = function(_, k) return k end })
    if not groupId or not memberName or not role then return false, curL["GROUP_SVC_ERR_INVALID"] or "Dados inválidos." end

    local group = self._groupRepository:findById(groupId)
    if not group then return false, curL["GROUP_SVC_ERR_NOT_FOUND"] or "Grupo não encontrado." end

    local myGuid = (UnitGUID and UnitGUID("player")) or ""
    if requesterName then
        local reqClean = (requesterName:match("^[^-]+") or requesterName):match("^%s*(.-)%s*$"):lower()
        local memClean = (memberName:match("^[^-]+") or memberName):match("^%s*(.-)%s*$"):lower()
        if reqClean ~= memClean and not group:canEdit(requesterName, nil, myGuid) then
            return false, "Sem permissão para alterar função deste membro."
        end
    end

    local ok = group:setMemberRole(memberName, role)
    if ok then
        group:setUpdatedAt(getServerNow())
        self._groupRepository:save(group, true)
        if self._syncService and self._syncService.syncGroup then
            self._syncService:syncGroup(group, "UPDATE")
        end
        return true, nil
    end
    return false, curL["GROUP_SVC_ERR_INVALID_ROLE"] or "Função inválida."
end

--- Busca um grupo pelo ID.
---@param groupId string
---@return Group|nil
function GroupService:getGroupById(groupId)
    if not groupId or groupId == "" then return nil end
    return self._groupRepository:findById(groupId)
end

--- Retorna todos os grupos.
---@return Group[]
function GroupService:getAllGroups()
    return self._groupRepository:findAll()
end

--- Retorna grupos filtrados por tipo.
---@param groupType GroupType
---@return Group[]
function GroupService:getGroupsByType(groupType)
    return self._groupRepository:findByType(groupType)
end

-- =========================================================================
-- MÉTODOS DE PROCURANDO GRUPO (LFG DASHBOARD)
-- =========================================================================

local function sanitizeLFGField(str, maxChars)
    return sanitizeTextField(str, maxChars)
end

--- Cria um card de Procurando Grupo (LFG).
--- O nome do criador é fixo e validado automaticamente com nome e sobrenome.
---@param groupType string
---@param timeStr string
---@param descStr string
---@param creatorName string|nil
---@return LFGCard|nil, string|nil
function GroupService:createLFGCard(groupType, timeStr, descStr, creatorName)
    if not self._lfgRepository then
        return nil, "Repositório de Procurando Grupo indisponível."
    end

    local fullCreator = self:resolveCreatorName(creatorName)
    if not fullCreator or fullCreator == "" then
        return nil, "Nome do personagem criador não identificado."
    end

    -- REQUISITO: Cada membro pode criar até 5 cards de LFG ativos
    local currentCount = 0
    if self._lfgRepository and self._lfgRepository.countByCreator then
        currentCount = self._lfgRepository:countByCreator(fullCreator)
    elseif self._lfgRepository and self._lfgRepository.findAllByCreator then
        currentCount = #(self._lfgRepository:findAllByCreator(fullCreator) or {})
    end

    if currentCount >= 5 then
        return nil, "Você já atingiu o limite de 5 cards de Procurando Grupo ativos. Exclua um card existente para poder criar um novo."
    end

    local classToken, level = self:getMemberDetails(fullCreator)
    local creatorGuid = (UnitGUID and UnitGUID("player")) or ""
    if self._memberService and self._memberService.getMember then
        local m = self._memberService:getMember(fullCreator)
        if m and m.getGuid and m:getGuid() ~= "" then
            creatorGuid = m:getGuid()
        end
    end

    local now = getServerNow()
    local card = LFGCard:new({
        type = groupType or "DUNGEON",
        time = sanitizeLFGField(timeStr or "", LFG_MAX_TIME_CHARS),
        description = sanitizeLFGField(descStr or "", LFG_MAX_DESC_CHARS),
        creator = fullCreator,
        creatorGuid = creatorGuid,
        creatorClass = classToken,
        creatorLevel = level,
        createdAt = now,
        updatedAt = now,
    })

    local ok = self._lfgRepository:save(card)
    if not ok then
        return nil, "Falha ao salvar card de Procurando Grupo."
    end

    -- Compartilha imediatamente com toda a guilda (P2P)
    if self._syncService and self._syncService.syncLFGCard then
        self._syncService:syncLFGCard(card, "CREATE")
    end

    return card, nil
end

--- Edita um card de Procurando Grupo existente e renova sua validade para +72h.
---@param cardId string
---@param groupType string
---@param timeStr string
---@param descStr string
---@param requesterName string|nil
---@param renewLifetime boolean|nil @Se nil ou true, renova createdAt para +72h
---@return LFGCard|nil, string|nil
function GroupService:updateLFGCard(cardId, groupType, timeStr, descStr, requesterName, renewLifetime)
    if not self._lfgRepository or not cardId or cardId == "" then
        return nil, "Card inválido."
    end

    local card = self._lfgRepository:findById(cardId)
    if not card then
        return nil, "Card não encontrado."
    end

    local myGuid = (UnitGUID and UnitGUID("player")) or ""
    if requesterName and not card:isCreator(requesterName, myGuid) and not (IsGuildLeader and IsGuildLeader()) then
        return nil, "Apenas o criador pode editar este card."
    end

    local now = getServerNow()
    local classToken, level = self:getMemberDetails(card:getCreator())
    if classToken and classToken ~= "" then
        card:setCreatorClass(classToken)
    end
    if level and level > 0 then
        card:setCreatorLevel(level)
    end

    card:setType(groupType or card:getType() or "DUNGEON")
    card:setTime(sanitizeLFGField(timeStr or "", LFG_MAX_TIME_CHARS))
    card:setDescription(sanitizeLFGField(descStr or "", LFG_MAX_DESC_CHARS))
    if renewLifetime ~= false then
        card:setCreatedAt(now)
    end
    card:setUpdatedAt(now)

    local ok = self._lfgRepository:save(card)
    if not ok then
        return nil, "Falha ao atualizar card de Procurando Grupo."
    end

    if self._syncService and self._syncService.syncLFGCard then
        self._syncService:syncLFGCard(card, "UPDATE")
    end

    return card, nil
end

--- Retorna todos os cards ativos do jogador informado.
---@param playerName string
---@param playerGuid string|nil
---@return LFGCard[]
function GroupService:getMyActiveLFGCards(playerName, playerGuid)
    if not self._lfgRepository or not self._lfgRepository.findAll then
        return {}
    end
    local result = {}
    local all = self._lfgRepository:findAll() or {}
    for _, card in ipairs(all) do
        if card and not (card.isExpired and card:isExpired()) and card.isCreator and card:isCreator(playerName, playerGuid) then
            table.insert(result, card)
        end
    end
    return result
end

--- Exclui um card de Procurando Grupo pelo ID.
---@param cardId string
---@param requesterName string|nil
---@return boolean, string|nil
function GroupService:deleteLFGCard(cardId, requesterName)
    if not self._lfgRepository or not cardId or cardId == "" then
        return false, "Card inválido."
    end

    local card = self._lfgRepository:findById(cardId)
    if not card then
        return false, "Card não encontrado."
    end

    local myGuid = (UnitGUID and UnitGUID("player")) or ""
    if requesterName and not card:isCreator(requesterName, myGuid) and not (IsGuildLeader and IsGuildLeader()) then
        return false, "Apenas o criador pode excluir este card."
    end

    local deletedAt = getServerNow()
    local ok = self._lfgRepository:delete(cardId, deletedAt)
    if ok and self._syncService and self._syncService.syncLFGCardDelete then
        self._syncService:syncLFGCardDelete(cardId, deletedAt)
    end
    return ok, nil
end

--- Exclui cards criados pelo membro informado.
---@param memberName string
---@return boolean
function GroupService:deleteLFGCardByCreator(memberName)
    if not self._lfgRepository or not memberName or memberName == "" then
        return false
    end

    local all = (self._lfgRepository.findAll and self._lfgRepository:findAll()) or {}
    local anyDeleted = false
    for _, card in ipairs(all) do
        if card and card.isCreator and card:isCreator(memberName) then
            local ok = self:deleteLFGCard(card:getId())
            if ok then anyDeleted = true end
        end
    end
    return anyDeleted
end

--- Limpa cards expirados (> 72 horas).
---@return number @Quantidade de cards expirados removidos
function GroupService:cleanExpiredCards()
    if self._lfgRepository and self._lfgRepository.cleanExpired then
        return self._lfgRepository:cleanExpired()
    end
    return 0
end

--- Retorna todos os cards de Procurando Grupo cadastrados.
---@return LFGCard[]
function GroupService:getAllLFGCards()
    if not self._lfgRepository then return {} end
    if self._lfgRepository.cleanExpired then
        self._lfgRepository:cleanExpired()
    end
    return self._lfgRepository:findAll()
end

--- Retorna cards filtrados por tipo.
---@param groupType string|nil
---@return LFGCard[]
function GroupService:getLFGCardsByType(groupType)
    if not self._lfgRepository then return {} end
    if self._lfgRepository.cleanExpired then
        self._lfgRepository:cleanExpired()
    end
    return self._lfgRepository:findByType(groupType)
end

--- Convida todos os membros do grupo para o grupo/raide no World of Warcraft.
---@param groupId string
---@return number @Quantidade de membros convidados
function GroupService:inviteGroupToParty(groupId)
    local group = self._groupRepository:findById(groupId)
    if not group then return 0 end

    local members = group:getMembers() or {}
    local myName = (UnitName and UnitName("player")) or ""
    local myFullName = self:resolveCreatorName() or myName
    local myFirstLower = ((myName:match("^[^-]+") or myName):match("^(%S+)") or ""):lower()
    local myFullLower = ((myFullName:match("^[^-]+") or myFullName):match("^%s*(.-)%s*$") or ""):lower()
    local invited = 0

    local totalMembers = #members
    if totalMembers > 5 and ConvertToRaid then
        local inGroup = (IsInRaid and IsInRaid()) or (IsInGroup and IsInGroup()) or (GetNumGroupMembers and GetNumGroupMembers() > 0)
        local isLeader = UnitIsGroupLeader and UnitIsGroupLeader("player")
        if inGroup and isLeader and not (IsInRaid and IsInRaid()) then
            pcall(ConvertToRaid)
        end
    end

    for _, m in ipairs(members) do
        local rawTarget = m.name
        if rawTarget and rawTarget ~= "" then
            local noRealm = (rawTarget:match("^[^-]+") or rawTarget):match("^%s*(.-)%s*$") or ""
            local firstOnly = noRealm:match("^(%S+)") or noRealm
            local isSelfTarget = (noRealm:lower() == myFullLower)
                or (myFirstLower ~= "" and firstOnly:lower() == myFirstLower)
            if not isSelfTarget and firstOnly ~= "" then
                if C_PartyInfo and C_PartyInfo.InviteUnit then
                    pcall(C_PartyInfo.InviteUnit, firstOnly)
                    invited = invited + 1
                elseif InviteUnit then
                    pcall(InviteUnit, firstOnly)
                    invited = invited + 1
                end
            end
        end
    end

    return invited
end

_G.GroupService = GroupService
