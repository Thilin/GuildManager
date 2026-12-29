---@class MemberController
---@field private _memberService MemberService
---@field private _guildRosterService GuildRosterService
---@field private _memberView MemberView
---@field private _logService LogService|nil
---@field private _eventFrame table
MemberController = {}
MemberController.__index = MemberController

local function compareEmpty(v)
    return v == ""
end

-- Tabela weak-key local para rastrear botões da Blizzard já hookados sem escrever campos neles (evita UI Taint)
local hookedBlizzardButtons = setmetatable({}, { __mode = "k" })

-- Tabelas estáticas de fallback para parsing de CHAT_MSG_SYSTEM (zero alocação por evento)
local GUILD_JOIN_FALLBACKS = {
    "^(.+) entrou para a guilda",
    "^(.+) entrou na guilda",
    "^(.+) entra na guilda",
    "^(.+) ingressou na guilda",
    "^(.+) juntou%-se à guilda",
    "^(.+) has joined the guild",
}

local GUILD_INVITE_FALLBACKS = {
    "Você convidou (.+) para a guilda",
    "Você convidou (.+) para entrar na guilda",
    "You have invited (.+) to join the guild",
}

local GUILD_KICK_FALLBACKS = {
    -- Voz passiva com "por" (ex: "X foi expulso da guilda por Y" / "X has been kicked out of the guild by Y"):
    { pattern = "^(.-)%s+foi%s+expulso%s+da%s+guilda%s+por%s+(.+)", kickedIdx = 1, kickerIdx = 2 },
    { pattern = "^(.-)%s+foi%s+expulsa%s+da%s+guilda%s+por%s+(.+)", kickedIdx = 1, kickerIdx = 2 },
    { pattern = "^(.-)%s+foi%s+removido%s+da%s+guilda%s+por%s+(.+)", kickedIdx = 1, kickerIdx = 2 },
    { pattern = "^(.-)%s+foi%s+removida%s+da%s+guilda%s+por%s+(.+)", kickedIdx = 1, kickerIdx = 2 },

    -- Voz passiva sem "por" (ex: "X foi expulso da guilda  Y" no cliente PT-BR Classic):
    { pattern = "^(.-)%s+foi%s+expulso%s+da%s+guilda%s+(.+)", kickedIdx = 1, kickerIdx = 2 },
    { pattern = "^(.-)%s+foi%s+expulsa%s+da%s+guilda%s+(.+)", kickedIdx = 1, kickerIdx = 2 },
    { pattern = "^(.-)%s+foi%s+removido%s+da%s+guilda%s+(.+)", kickedIdx = 1, kickerIdx = 2 },
    { pattern = "^(.-)%s+foi%s+removida%s+da%s+guilda%s+(.+)", kickedIdx = 1, kickerIdx = 2 },

    { pattern = "^(.-)%s+has%s+been%s+kicked%s+out%s+of%s+the%s+guild%s+by%s+(.+)", kickedIdx = 1, kickerIdx = 2 },
    { pattern = "^(.-)%s+has%s+been%s+kicked%s+from%s+the%s+guild%s+by%s+(.+)", kickedIdx = 1, kickerIdx = 2 },
    { pattern = "^(.-)%s+has%s+been%s+removed%s+from%s+the%s+guild%s+by%s+(.+)", kickedIdx = 1, kickerIdx = 2 },

    -- Mensagens em primeira pessoa quando o próprio jogador expulsa alguém:
    { pattern = "^Você%s+removeu%s+(.+)%s+da%s+guilda", kickedIdx = 1, isSelfKicker = true },
    { pattern = "^Você%s+expulsou%s+(.+)%s+da%s+guilda", kickedIdx = 1, isSelfKicker = true },
    { pattern = "^You%s+have%s+kicked%s+(.+)%s+from%s+the%s+guild", kickedIdx = 1, isSelfKicker = true },
    { pattern = "^You%s+have%s+removed%s+(.+)%s+from%s+the%s+guild", kickedIdx = 1, isSelfKicker = true },

    -- Voz ativa (ex: "Y removeu X da guilda"):
    { pattern = "^(.-)%s+removeu%s+(.+)%s+da%s+guilda", kickerIdx = 1, kickedIdx = 2 },
    { pattern = "^(.-)%s+expulsou%s+(.+)%s+da%s+guilda", kickerIdx = 1, kickedIdx = 2 },
    { pattern = "^(.-)%s+has%s+kicked%s+(.+)%s+from%s+the%s+guild", kickerIdx = 1, kickedIdx = 2 },
    { pattern = "^(.-)%s+removed%s+(.+)%s+from%s+the%s+guild", kickerIdx = 1, kickedIdx = 2 },
}

local GUILD_LEAVE_FALLBACKS = {
    "^(.+) saiu da guilda",
    "^(.+) deixou a guilda",
    "^(.+) has left the guild",
}

local GUILD_PROMOTE_FALLBACKS = {
    -- Primeira pessoa PT:
    { pattern = "^Você promoveu (.+) ao cargo de (.+)", isSelf = true, promotedIdx = 1, rankIdx = 2 },
    { pattern = "^Você promoveu (.+) a (.+)", isSelf = true, promotedIdx = 1, rankIdx = 2 },
    { pattern = "^Você promoveu (.+) para (.+)", isSelf = true, promotedIdx = 1, rankIdx = 2 },

    -- Primeira pessoa EN:
    { pattern = "^You have promoted (.+) to the rank of (.+)", isSelf = true, promotedIdx = 1, rankIdx = 2 },
    { pattern = "^You have promoted (.+) to (.+)", isSelf = true, promotedIdx = 1, rankIdx = 2 },

    -- Terceira pessoa PT:
    { pattern = "^(.-) promoveu (.+) ao cargo de (.+)", promoterIdx = 1, promotedIdx = 2, rankIdx = 3 },
    { pattern = "^(.-) promoveu (.+) a (.+)", promoterIdx = 1, promotedIdx = 2, rankIdx = 3 },
    { pattern = "^(.-) promoveu (.+) para (.+)", promoterIdx = 1, promotedIdx = 2, rankIdx = 3 },

    -- Terceira pessoa EN:
    { pattern = "^(.-) has promoted (.+) to the rank of (.+)", promoterIdx = 1, promotedIdx = 2, rankIdx = 3 },
    { pattern = "^(.-) has promoted (.+) to (.+)", promoterIdx = 1, promotedIdx = 2, rankIdx = 3 },
}

local GUILD_DEMOTE_FALLBACKS = {
    -- Primeira pessoa PT:
    { pattern = "^Você rebaixou (.+) ao cargo de (.+)", isSelf = true, demotedIdx = 1, rankIdx = 2 },
    { pattern = "^Você rebaixou (.+) a (.+)", isSelf = true, demotedIdx = 1, rankIdx = 2 },
    { pattern = "^Você rebaixou (.+) para (.+)", isSelf = true, demotedIdx = 1, rankIdx = 2 },

    -- Primeira pessoa EN:
    { pattern = "^You have demoted (.+) to the rank of (.+)", isSelf = true, demotedIdx = 1, rankIdx = 2 },
    { pattern = "^You have demoted (.+) to (.+)", isSelf = true, demotedIdx = 1, rankIdx = 2 },

    -- Terceira pessoa PT:
    { pattern = "^(.-) rebaixou (.+) ao cargo de (.+)", demoterIdx = 1, demotedIdx = 2, rankIdx = 3 },
    { pattern = "^(.-) rebaixou (.+) a (.+)", demoterIdx = 1, demotedIdx = 2, rankIdx = 3 },
    { pattern = "^(.-) rebaixou (.+) para (.+)", demoterIdx = 1, demotedIdx = 2, rankIdx = 3 },

    -- Terceira pessoa EN:
    { pattern = "^(.-) has demoted (.+) to the rank of (.+)", demoterIdx = 1, demotedIdx = 2, rankIdx = 3 },
    { pattern = "^(.-) has demoted (.+) to (.+)", demoterIdx = 1, demotedIdx = 2, rankIdx = 3 },
}

-- Cache lazy de padrões compilados a partir das GlobalStrings ERR_GUILD_* da Blizzard (compilado 1 única vez)
local compiledGuildPatterns = nil

local function buildSingleArgCompiled(templateStr)
    if not templateStr or type(templateStr) ~= "string" or templateStr == "" then
        return nil
    end
    local s = templateStr
    s = s:gsub("%%1%$s", "___GM_TARGET___")
    s = s:gsub("%%s", "___GM_TARGET___")
    s = s:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
    s = s:gsub("___GM_TARGET___", "(.+)")
    local sNoDot = s:gsub("%%%.$", "")
    return {
        exact = "^" .. s .. "$",
        plain = s,
        exactNoDot = (sNoDot ~= s) and ("^" .. sNoDot .. "$") or nil,
        plainNoDot = (sNoDot ~= s) and sNoDot or nil,
    }
end

local function buildKickCompiled(removeTpl)
    if not removeTpl or type(removeTpl) ~= "string" or removeTpl == "" then
        return nil
    end
    local cleanTpl = removeTpl:gsub("^[OoAa]%s+[Pp]ersonagem%s+", "")
    local templates = (cleanTpl ~= removeTpl) and { cleanTpl, removeTpl } or { removeTpl }
    local compiled = {}
    for _, tplToTry in ipairs(templates) do
        local tplLower = tplToTry:lower()
        local isPassive = tplLower:find(" foi ", 1, true) or tplLower:find(" has been ", 1, true)
            or tplLower:find(" was ", 1, true) or tplLower:find(" por ", 1, true) or tplLower:find(" by ", 1, true)

        local s = tplToTry
        local hasPositional = s:find("%%1%$s") or s:find("%%2%$s")
        if hasPositional then
            if isPassive then
                s = s:gsub("%%1%$s", "___GM_TARGET___"):gsub("%%2%$s", "___GM_KICKER___")
            else
                s = s:gsub("%%1%$s", "___GM_KICKER___"):gsub("%%2%$s", "___GM_TARGET___")
            end
        else
            if isPassive then
                s = s:gsub("%%s", "___GM_TARGET___", 1):gsub("%%s", "___GM_KICKER___", 1)
            else
                s = s:gsub("%%s", "___GM_KICKER___", 1):gsub("%%s", "___GM_TARGET___", 1)
            end
        end
        s = s:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
        s = s:gsub("%s+", "%%s+")

        local targetPos = s:find("___GM_TARGET___", 1, true)
        local kickerPos = s:find("___GM_KICKER___", 1, true)
        if targetPos and kickerPos then
            local targetFirst = (targetPos < kickerPos)
            if targetFirst then
                s = s:gsub("___GM_TARGET___", "(.-)"):gsub("___GM_KICKER___", "(.+)")
            else
                s = s:gsub("___GM_KICKER___", "(.-)"):gsub("___GM_TARGET___", "(.+)")
            end
            local sNoDot = s:gsub("%%%.$", "")
            compiled[#compiled + 1] = {
                exact = "^" .. s .. "$",
                plain = s,
                exactNoDot = (sNoDot ~= s) and ("^" .. sNoDot .. "$") or nil,
                plainNoDot = (sNoDot ~= s) and sNoDot or nil,
                targetFirst = targetFirst,
            }
        end
    end
    return (#compiled > 0) and compiled or nil
end

local function buildTripleArgCompiled(tpl, actorToken, targetToken)
    if not tpl or type(tpl) ~= "string" or tpl == "" then
        return nil
    end
    local s = tpl
    local hasPositional = s:find("%%1%$s") or s:find("%%2%$s") or s:find("%%3%$s")
    if hasPositional then
        s = s:gsub("%%1%$s", actorToken):gsub("%%2%$s", targetToken):gsub("%%3%$s", "___GM_RANK___")
    else
        s = s:gsub("%%s", actorToken, 1):gsub("%%s", targetToken, 1):gsub("%%s", "___GM_RANK___", 1)
    end
    s = s:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")

    local pActor = s:find(actorToken, 1, true)
    local pTarget = s:find(targetToken, 1, true)
    local pRank = s:find("___GM_RANK___", 1, true)
    if not (pActor and pTarget and pRank) then
        return nil
    end

    local order = {
        { pos = pActor,  token = actorToken,      role = "actor" },
        { pos = pTarget, token = targetToken,     role = "target" },
        { pos = pRank,   token = "___GM_RANK___", role = "rank" },
    }
    table.sort(order, function(a, b) return a.pos < b.pos end)
    s = s:gsub(order[1].token, "(.-)"):gsub(order[2].token, "(.-)"):gsub(order[3].token, "(.+)")
    local sNoDot = s:gsub("%%%.$", "")

    local actorIdx, targetIdx, rankIdx = 1, 2, 3
    for i = 1, 3 do
        if order[i].role == "actor" then actorIdx = i
        elseif order[i].role == "target" then targetIdx = i
        elseif order[i].role == "rank" then rankIdx = i
        end
    end

    return {
        exact = "^" .. s .. "$",
        plain = s,
        exactNoDot = (sNoDot ~= s) and ("^" .. sNoDot .. "$") or nil,
        plainNoDot = (sNoDot ~= s) and sNoDot or nil,
        actorIdx = actorIdx,
        targetIdx = targetIdx,
        rankIdx = rankIdx,
    }
end

local function getCompiledGuildPatterns()
    if compiledGuildPatterns then
        return compiledGuildPatterns
    end
    compiledGuildPatterns = {
        join    = buildSingleArgCompiled(_G.ERR_GUILD_JOIN_S),
        invite  = buildSingleArgCompiled(_G.ERR_GUILD_INVITE_S),
        leave   = buildSingleArgCompiled(_G.ERR_GUILD_LEAVE_S),
        kick    = buildKickCompiled(_G.ERR_GUILD_REMOVE_SS),
        promote = buildTripleArgCompiled(_G.ERR_GUILD_PROMOTE_SSS, "___GM_PROMOTER___", "___GM_PROMOTED___"),
        demote  = buildTripleArgCompiled(_G.ERR_GUILD_DEMOTE_SSS, "___GM_DEMOTER___", "___GM_DEMOTED___"),
    }
    return compiledGuildPatterns
end

local function matchSingleCompiled(clean, pat)
    if not pat then return nil end
    local v = clean:match(pat.exact) or clean:match(pat.plain)
    if not v and pat.exactNoDot then
        v = clean:match(pat.exactNoDot) or clean:match(pat.plainNoDot)
    end
    return v
end

local function matchTripleCompiled(clean, pat)
    if not pat then return nil, nil, nil end
    local v1, v2, v3 = clean:match(pat.exact)
    if not v1 then
        v1, v2, v3 = clean:match(pat.plain)
    end
    if not v1 and pat.exactNoDot then
        v1, v2, v3 = clean:match(pat.exactNoDot)
        if not v1 then
            v1, v2, v3 = clean:match(pat.plainNoDot)
        end
    end
    if not (v1 and v2 and v3 and v1 ~= "" and v2 ~= "" and v3 ~= "") then
        return nil, nil, nil
    end
    local actor  = (pat.actorIdx == 1) and v1 or ((pat.actorIdx == 2) and v2 or v3)
    local target = (pat.targetIdx == 1) and v1 or ((pat.targetIdx == 2) and v2 or v3)
    local rank   = (pat.rankIdx == 1) and v1 or ((pat.rankIdx == 2) and v2 or v3)
    return target, actor, rank
end

--- Verifica com segurança se um valor é um "Secret Value" (WoW 11.0+ / 12.0+ / Classic Beta)
--- Valores secretos geram erro Lua se comparados ou manipulados diretamente sob execução tainted.
---@param val any
---@return boolean
local function isSecretValue(val)
    if not val then
        return false
    end
    local isSecret = _G.issecretvalue or issecretvalue
    if isSecret then
        return isSecret(val) == true
    end
    local ok = pcall(compareEmpty, val)
    if not ok then
        return true
    end
    return false
end

--- Obtém o timestamp sincronizado do servidor (ou relógio local como fallback)
---@return number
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

--- Construtor do Controller de membros no padrão MVC.
---@param memberService MemberService @Serviço de membros
---@param guildRosterService GuildRosterService @Serviço de comunicação com o roster da Blizzard
---@param memberView MemberView @Camada de visualização da ficha do membro
---@param logService LogService|nil @Serviço de gerenciamento de logs
---@return MemberController
function MemberController:new(memberService, guildRosterService, memberView, logService)
    local instance = setmetatable({}, self)

    instance._memberService = memberService
    instance._guildRosterService = guildRosterService
    instance._memberView = memberView
    instance._logService = logService
    instance._eventFrame = nil
    instance._debounceTimer = nil
    instance._tooltipHooked = false
    instance._communitiesHooked = false
    instance._guildFrameHooked = false
    instance._pendingInvites = {}
    instance._awaitingRecruiterFromEventLog = {}
    instance._latestEventLogInvite = {}
    instance._lastPlayerInvite = nil
    instance._guildInviteHooked = false
    instance._cGuildInviteHooked = false
    instance._rosterTicker = nil
    instance._processedEventLogKeys = {}

    return instance
end

--- Define ou atualiza o serviço de logs.
---@param logService LogService
function MemberController:setLogService(logService)
    self._logService = logService
end

--- Obtém o serviço de logs.
---@return LogService|nil
function MemberController:getLogService()
    return self._logService
end

--- Registra ganchos (hooks) e ouvintes de eventos da Blizzard para capturar e persistir
--- as informações dos membros e controlar a abertura e trava da tela de membro.
function MemberController:initHooks()
    -- Vincula o callback de salvamento da View ao Serviço de persistência
    if self._memberView and self._memberView.setOnSaveCallback then
        self._memberView:setOnSaveCallback(function(member, updatedFields)
            if not member or not updatedFields then
                return
            end

            local canOfficer = false
            if self._guildRosterService and self._guildRosterService.isPlayerOfficerOrLeader then
                canOfficer = self._guildRosterService:isPlayerOfficerOrLeader()
            elseif IsGuildLeader and IsGuildLeader() then
                canOfficer = true
            elseif CanEditOfficerNote and CanEditOfficerNote() then
                canOfficer = true
            end

            local hasCustomFieldChanged = false
            if updatedFields.customNote ~= nil and member:getCustomNote() ~= updatedFields.customNote then
                member:setCustomNote(updatedFields.customNote)
            end
            if updatedFields.birthday ~= nil and member:getBirthday() ~= updatedFields.birthday then
                member:setBirthday(updatedFields.birthday)
                hasCustomFieldChanged = true
            end
            if canOfficer and updatedFields.dateJoin ~= nil and member:getDateJoin() ~= updatedFields.dateJoin then
                member:setDateJoin(updatedFields.dateJoin)
                hasCustomFieldChanged = true
            end
            if updatedFields.isMain ~= nil and member:isMain() ~= updatedFields.isMain then
                member:setMain(updatedFields.isMain)
                hasCustomFieldChanged = true
            end
            if updatedFields.role ~= nil and member:getRole() ~= updatedFields.role then
                member:setRole(updatedFields.role)
                local isLeader = (IsGuildLeader and IsGuildLeader() == true) or false
                if member.setRolePendingLeaderConfirm then
                    member:setRolePendingLeaderConfirm(false)
                end
                hasCustomFieldChanged = true
            end
            if canOfficer and updatedFields.recruiter ~= nil and member:getRecruiter() ~= updatedFields.recruiter then
                member:setRecruiter(updatedFields.recruiter)
                hasCustomFieldChanged = true
                if self._logService then
                    self._logService:updateRecruiterForMember(member:getName(), updatedFields.recruiter)
                end
            end

            if hasCustomFieldChanged then
                local nextTs = math.max(getCurrentTimestamp(), (member:getCustomDataTimestamp() or 0) + 1)
                member:setCustomDataTimestamp(nextTs)
                self._memberService:saveMember(member, true)
            else
                self._memberService:saveMember(member, false)
            end
        end)
    end

    -- Fornece a lista de membros e callback de busca para a seleção de recrutador na View
    if self._memberView and self._memberView.setGuildMembersProvider then
        self._memberView:setGuildMembersProvider(function()
            local all = self._memberService:getAllMembers()
            if #all == 0 and IsInGuild and IsInGuild() then
                self._guildRosterService:scanRoster()
                all = self._memberService:getAllMembers()
            end
            local guildMembers = {}
            for _, m in ipairs(all) do
                if m:isInGuild() then
                    table.insert(guildMembers, m)
                end
            end
            table.sort(guildMembers, function(a, b)
                return (a:getName() or ""):lower() < (b:getName() or ""):lower()
            end)
            return guildMembers
        end)
    end

    if self._memberView and self._memberView.setMemberLookupCallback then
        self._memberView:setMemberLookupCallback(function(name)
            return self._memberService:getMember(name)
        end)
    end

    -- Criação do Frame de eventos
    if not self._eventFrame then
        local frame = CreateFrame("Frame")
        self._eventFrame = frame

        frame:RegisterEvent("ADDON_LOADED")
        frame:RegisterEvent("PLAYER_LOGIN")
        frame:RegisterEvent("PLAYER_ENTERING_WORLD")
        frame:RegisterEvent("GUILD_ROSTER_UPDATE")
        frame:RegisterEvent("PLAYER_GUILD_UPDATE")
        frame:RegisterEvent("CHAT_MSG_SYSTEM")
        frame:RegisterEvent("CHAT_MSG_ADDON")
        frame:RegisterEvent("GUILD_EVENT_LOG_UPDATE")
        frame:RegisterEvent("PLAYER_REGEN_ENABLED")

        frame:SetScript("OnEvent", function(_, event, arg1, arg2, arg3, arg4)
            if event == "ADDON_LOADED" then
                local loadedAddon = arg1
                if loadedAddon == "Blizzard_Communities" or loadedAddon == "Blizzard_GuildUI" then
                    self:registerAllHooks()
                end
            elseif event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_GUILD_UPDATE" then
                if event == "PLAYER_GUILD_UPDATE" and arg1 and arg1 ~= "player" then
                    return
                end
                local inCombat = (InCombatLockdown and InCombatLockdown()) or false
                local inInstance = (IsInInstance and IsInInstance()) or false
                if event == "PLAYER_GUILD_UPDATE" and inCombat then
                    self._pendingRosterScanAfterCombat = true
                    self._pendingEventLogAfterCombat = true
                    return
                end
                if _G.GM and _G.GM.switchActiveGuild then
                    _G.GM.switchActiveGuild()
                end
                if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
                    pcall(C_ChatInfo.RegisterAddonMessagePrefix, "GuildManager")
                elseif RegisterAddonMessagePrefix then
                    pcall(RegisterAddonMessagePrefix, "GuildManager")
                end
                self:hookInviteAPIs()
                if IsInGuild and IsInGuild() then
                    if not inCombat and SetGuildRosterShowOffline and GetGuildRosterShowOffline and not GetGuildRosterShowOffline() then
                        pcall(SetGuildRosterShowOffline, true)
                    end
                    if inInstance or inCombat then
                        -- Modo Hibernação em Instância ou Combate: pausa scans de roster e event log até sair
                        if inInstance then
                            self._wasInInstance = true
                        end
                        self._pendingRosterScanAfterCombat = true
                        self._pendingEventLogAfterCombat = true
                    elseif self._wasInInstance then
                        -- Saiu de instância: nada pesado roda em t = 0s; escalona com folga ampla (t = 10s roster, t = 45s event log)
                        self._wasInInstance = false
                        self._pendingRosterScanAfterCombat = false
                        self._pendingEventLogAfterCombat = false
                        self._postInstanceToken = (self._postInstanceToken or 0) + 1
                        local tok = self._postInstanceToken
                        if C_Timer and C_Timer.After then
                            C_Timer.After(10.0, function()
                                if self._postInstanceToken ~= tok then return end
                                if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                                    self._pendingRosterScanAfterCombat = true
                                    return
                                end
                                if IsInGuild and IsInGuild() then
                                    self._guildRosterService:requestRosterUpdate()
                                    if GetNumGuildMembers and GetNumGuildMembers() > 0 then
                                        self._guildRosterService:scanRoster()
                                    end
                                end
                            end)
                            C_Timer.After(45.0, function()
                                if self._postInstanceToken ~= tok then return end
                                if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                                    self._pendingEventLogAfterCombat = true
                                    return
                                end
                                if IsInGuild and IsInGuild() then
                                    self:requestGuildEventLog(true)
                                end
                            end)
                        end
                    else
                        self._pendingRosterScanAfterCombat = false
                        self._pendingEventLogAfterCombat = false
                        self._guildRosterService:requestRosterUpdate()
                        self:requestGuildEventLog(true)
                        if GetNumGuildMembers and GetNumGuildMembers() > 0 then
                            self._guildRosterService:scanRoster()
                        end

                        -- Varreduras de confirmação com delay após login no mundo aberto
                        if C_Timer and C_Timer.After then
                            C_Timer.After(2.0, function()
                                if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then return end
                                if IsInGuild and IsInGuild() then
                                    self:requestGuildEventLog()
                                end
                            end)
                            C_Timer.After(5.0, function()
                                if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then return end
                                if IsInGuild and IsInGuild() then
                                    self:requestGuildEventLog()
                                end
                            end)
                        end
                    end

                    -- Inicia varredura periódica do log de eventos a cada 60 segundos (pausa em combate e instâncias)
                    if not self._eventLogTicker and C_Timer and C_Timer.NewTicker then
                        self._eventLogTicker = C_Timer.NewTicker(60, function()
                            if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                                self._pendingEventLogAfterCombat = true
                                return
                            end
                            if IsInGuild and IsInGuild() then
                                self:requestGuildEventLog()
                            end
                        end)
                    end

                    -- Inicia varredura periódica do Roster da guilda para capturar eventos de LEVELED a cada 60 segundos (pausa em combate e instâncias)
                    if not self._rosterTicker and C_Timer and C_Timer.NewTicker then
                        self._rosterTicker = C_Timer.NewTicker(60, function()
                            if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                                self._pendingRosterScanAfterCombat = true
                                return
                            end
                            self:onPeriodicRosterScan()
                        end)
                    end
                    if not (C_Timer and C_Timer.NewTicker) then
                        local elapsedAccum = 0
                        frame:SetScript("OnUpdate", function(_, elapsed)
                            if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then return end
                            elapsedAccum = elapsedAccum + (elapsed or 0)
                            if elapsedAccum >= 60 then
                                elapsedAccum = 0
                                self:onPeriodicRosterScan()
                            end
                        end)
                    end
                end
                if not inCombat then
                    self:registerAllHooks()
                end
            elseif event == "GUILD_ROSTER_UPDATE" then
                if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                    self._pendingRosterScanAfterCombat = true
                    return
                end
                if _G.GM and _G.GM.switchActiveGuild then
                    _G.GM.switchActiveGuild()
                end
                if not self._rosterDebouncePending then
                    if C_Timer and C_Timer.After then
                        self._rosterDebouncePending = true
                        C_Timer.After(0.5, function()
                            self._rosterDebouncePending = false
                            if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                                self._pendingRosterScanAfterCombat = true
                                return
                            end
                            if IsInGuild and IsInGuild() then
                                self._guildRosterService:scanRoster()
                                self:requestGuildEventLog()
                                if _G.GM and _G.GM.auditController and _G.GM.auditController.refreshAudit and _G.GM.auditView and _G.GM.auditView.isShown and _G.GM.auditView:isShown() then
                                    _G.GM.auditController:refreshAudit(true)
                                end
                            end
                        end)
                    else
                        if IsInGuild and IsInGuild() then
                            self._guildRosterService:scanRoster()
                            self:requestGuildEventLog()
                            if _G.GM and _G.GM.auditController and _G.GM.auditController.refreshAudit and _G.GM.auditView and _G.GM.auditView.isShown and _G.GM.auditView:isShown() then
                                _G.GM.auditController:refreshAudit(true)
                            end
                        end
                    end
                end
            elseif event == "CHAT_MSG_SYSTEM" then
                if not (InCombatLockdown and InCombatLockdown()) and arg1 and not isSecretValue(arg1) then
                    self:handleSystemChatMessage(arg1)
                end
            elseif event == "CHAT_MSG_ADDON" then
                if not (InCombatLockdown and InCombatLockdown()) and not (IsInInstance and IsInInstance())
                    and arg1 and not isSecretValue(arg1) and arg1 == "GuildManager"
                    and arg2 and not isSecretValue(arg2) then
                    self:handleAddonChatMessage(arg1, arg2, arg3, arg4)
                end
            elseif event == "GUILD_EVENT_LOG_UPDATE" then
                if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                    self._pendingEventLogAfterCombat = true
                else
                    self:checkGuildEventLog()
                end
            elseif event == "PLAYER_REGEN_ENABLED" then
                if IsInInstance and IsInInstance() then
                    return
                end
                if self._pendingRosterScanAfterCombat or self._pendingEventLogAfterCombat then
                    local runRoster = self._pendingRosterScanAfterCombat
                    local runEventLog = self._pendingEventLogAfterCombat
                    self._pendingRosterScanAfterCombat = false
                    self._pendingEventLogAfterCombat = false
                    -- Escalona as rotinas pós-combate em frames separados para evitar picos de CPU
                    if runRoster then
                        local execRoster = function()
                            if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                                self._pendingRosterScanAfterCombat = true
                                return
                            end
                            if IsInGuild and IsInGuild() then
                                self._guildRosterService:scanRoster()
                                self:requestGuildEventLog()
                            end
                        end
                        if C_Timer and C_Timer.After then
                            C_Timer.After(3.0, execRoster)
                        else
                            execRoster()
                        end
                    end
                    if runEventLog then
                        local execEventLog = function()
                            if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                                self._pendingEventLogAfterCombat = true
                                return
                            end
                            self:checkGuildEventLog()
                        end
                        if C_Timer and C_Timer.After then
                            C_Timer.After(5.0, execEventLog)
                        else
                            execEventLog()
                        end
                    end
                end
            end
        end)
    end

    -- Registra todos os ganchos nos painéis disponíveis
    self:registerAllHooks()

    -- Comando de chat /gm
    SLASH_GUILDMANAGER1 = "/gm"
    SLASH_GUILDMANAGER2 = "/guildmanager"
    SlashCmdList["GUILDMANAGER"] = function(msg)
        local arg = (msg or ""):lower():match("^%s*(.-)%s*$")
        if arg == "audit" or arg == "auditoria" then
            if _G.GM and _G.GM.auditController then
                _G.GM.auditController:toggle()
                return
            end
        elseif arg == "logs" or arg == "log" then
            if _G.GM and _G.GM.logController then
                _G.GM.logController:toggle()
                return
            end
        elseif arg == "grupos" or arg == "grupo" or arg == "groups" or arg == "group" then
            if _G.GM and _G.GM.groupController then
                _G.GM.groupController:toggle()
                return
            end
        elseif arg == "agenda" or arg == "events" or arg == "eventos" or arg == "calendar" or arg == "calendario" then
            if _G.GM and _G.GM.agendaController then
                _G.GM.agendaController:toggle()
                return
            end
        elseif arg == "prof" or arg == "profs" or arg == "profissoes" or arg == "profissões" or arg == "craft" or arg == "crafting" or arg == "pedidos" or arg == "pedido" then
            if _G.GM and _G.GM.professionController then
                _G.GM.professionController:toggle()
                return
            end
        elseif arg == "config" or arg == "settings" or arg == "opcoes" or arg == "opções" then
            if _G.GM and _G.GM.settingsController then
                _G.GM.settingsController:toggle()
                return
            end
        elseif arg == "testpeer" or arg == "test" or arg == "loc" then
            if _G.GM and _G.GM.locationService then
                _G.GM.locationService:toggleTestPeer()
                return
            end
        elseif arg == "sync" or arg == "sincronizar" then
            if SlashCmdList["GUILDMANAGER_SYNC"] then
                SlashCmdList["GUILDMANAGER_SYNC"]("force")
                return
            end
        elseif arg == "tutorial" or arg == "intro" or arg == "apresentacao" or arg == "apresentação" or arg == "guiado" then
            if _G.GM and _G.GM.introController then
                _G.GM.introController:showTutorial(false)
                return
            end
        elseif arg == "changelog" or arg == "novidades" or arg == "whatsnew" or arg == "update" or arg == "patchnotes" then
            if _G.GM and _G.GM.changelogView then
                _G.GM.changelogView:show()
                return
            end
        end

        if IsInGuild and IsInGuild() then
            if InCombatLockdown and InCombatLockdown() then
                print("|cffff9900[GuildManager]|r Não é possível abrir o painel de guilda durante combate.")
                return
            end
            local count = self._guildRosterService:scanRoster()
            local curL = (_G.GM and _G.GM.L) or _G.L or setmetatable({}, { __index = function(_, k) return k end })
            print(string.format(curL["MEMBER_ROSTER_SYNCED_FMT"] or "|cff00ff00[GuildManager]|r Roster synchronized! %d member(s) in database.", count))

            -- Tenta abrir a interface de guilda apropriada
            if CommunitiesFrame and ToggleCommunitiesFrame then
                ToggleCommunitiesFrame()
            elseif ToggleFriendsFrame then
                ToggleFriendsFrame(3)
            end
        else
            if _G.GM and _G.GM.introView and _G.GM.introView.showNoGuildDialog then
                _G.GM.introView:showNoGuildDialog()
            else
                local curL = (_G.GM and _G.GM.L) or _G.L or setmetatable({}, { __index = function(_, k) return k end })
                print("|cffff0000[GuildManager]|r " .. (curL["NOT_IN_GUILD"] or "You are not in a guild."))
            end
        end
    end
end

--- Tenta registrar os ganchos em todas as interfaces de guilda conhecidas do WoW
--- (CommunitiesFrame, GuildFrame, FriendsFrame e GameTooltip).
function MemberController:registerAllHooks()
    self:hookGameTooltip()
    self:hookCommunitiesUI()
    self:hookClassicGuildFrame()
    self:hookInviteAPIs()
end

--- Registra hooks universais no GameTooltip.
--- Quando o jogador passa o mouse sobre qualquer membro da guilda (seja na interface moderna ou clássica),
--- o GameTooltip é exibido e dispara a abertura da nossa tela de membro.
function MemberController:hookGameTooltip()
    if self._tooltipHooked or not GameTooltip then
        return
    end
    self._tooltipHooked = true

    GameTooltip:HookScript("OnShow", function(tooltip)
        if InCombatLockdown and InCombatLockdown() then
            return
        end
        if self._memberView:isLocked() then
            return
        end

        local owner = tooltip:GetOwner()
        if not owner or not self:isGuildRelatedFrame(owner) then
            return
        end

        -- 1. Verifica se o botão possui memberInfo (CommunitiesFrame)
        local memberInfo = owner.memberInfo or (owner.GetMemberInfo and owner:GetMemberInfo())
        if memberInfo and memberInfo.name then
            self:handleMemberHoverByName(memberInfo.name)
            return
        end

        -- 2. Verifica se o botão possui guildIndex (GuildFrame clássico)
        local guildIndex = self:getButtonRosterIndex(owner)
        if guildIndex and guildIndex > 0 then
            self:handleMemberHover(guildIndex)
            return
        end

        -- Botões genéricos (abas, fechar, convidar, listas de Amigos/Quem) não possuem memberInfo nem guildIndex:
        -- retorna imediatamente sem disparar scans O(N) em DB/Roster/C_Club.
    end)

    GameTooltip:HookScript("OnHide", function()
        if InCombatLockdown and InCombatLockdown() then
            return
        end
        if not self._memberView:isLocked() then
            self._memberView:hide()
        end
    end)
end

--- Verifica se um determinado frame pertence à interface de guilda ou comunidades.
---@param frame table
---@return boolean
function MemberController:isGuildRelatedFrame(frame)
    local current = frame
    for _ = 1, 6 do
        if not current then break end
        if current.IsForbidden and current:IsForbidden() then
            return false
        end
        local name = current.GetName and current:GetName() or ""
        if name:find("Guild") or name:find("Communities") or name:find("FriendsFrame") then
            return true
        end
        current = current.GetParent and current:GetParent() or nil
    end
    return false
end

--- Registra hooks para a interface moderna de Guildas/Comunidades (CommunitiesFrame).
function MemberController:hookCommunitiesUI()
    if not CommunitiesFrame then
        return
    end

    if not self._communitiesHooked then
        self._communitiesHooked = true

        CommunitiesFrame:HookScript("OnShow", function()
            self:registerAllHooks()
            if IsInGuild and IsInGuild() then
                self._guildRosterService:scanRoster()
            end
        end)

        CommunitiesFrame:HookScript("OnHide", function()
            if not self._memberView:isLocked() then
                self._memberView:hide()
            end
        end)

        -- Ao abrir os detalhes do membro ao clicar
        if CommunitiesFrame.OpenGuildMemberDetailFrame then
            hooksecurefunc(CommunitiesFrame, "OpenGuildMemberDetailFrame", function(_, _, memberInfo)
                if InCombatLockdown and InCombatLockdown() then return end
                if memberInfo and memberInfo.name then
                    self:handleMemberClickByName(memberInfo.name)
                end
            end)
        end
    end

    -- Hook na configuração das linhas da lista de membros do CommunitiesFrame (usando tabela weak-key local sem taint)
    if CommunitiesMemberListEntry_SetUp and not self._communitiesEntryHooked then
        self._communitiesEntryHooked = true
        hooksecurefunc("CommunitiesMemberListEntry_SetUp", function(button, memberInfo)
            if button and not hookedBlizzardButtons[button] then
                hookedBlizzardButtons[button] = true

                button:HookScript("OnEnter", function(b)
                    if InCombatLockdown and InCombatLockdown() then return end
                    local info = b.memberInfo or (b.GetMemberInfo and b:GetMemberInfo())
                    if info and info.name then
                        self:handleMemberHoverByName(info.name)
                    end
                end)

                button:HookScript("OnLeave", function()
                    if InCombatLockdown and InCombatLockdown() then return end
                    self:handleMemberLeave()
                end)

                button:HookScript("OnClick", function(b)
                    if InCombatLockdown and InCombatLockdown() then return end
                    local info = b.memberInfo or (b.GetMemberInfo and b:GetMemberInfo())
                    if info and info.name then
                        self:handleMemberClickByName(info.name)
                    end
                end)
            end
        end)
    end
end

--- Registra hooks para a interface clássica de guilda (GuildFrame / FriendsFrame).
function MemberController:hookClassicGuildFrame()
    if GuildFrame and not self._guildFrameHooked then
        self._guildFrameHooked = true

        GuildFrame:HookScript("OnShow", function()
            self:hookGuildRosterButtons()
            if IsInGuild and IsInGuild() then
                self._guildRosterService:scanRoster()
            end
        end)

        GuildFrame:HookScript("OnHide", function()
            if not self._memberView:isLocked() then
                self._memberView:hide()
            end
        end)
    end

    if FriendsFrame and not self._friendsFrameHooked then
        self._friendsFrameHooked = true

        FriendsFrame:HookScript("OnShow", function()
            self:hookGuildRosterButtons()
        end)

        FriendsFrame:HookScript("OnHide", function()
            if not self._memberView:isLocked() then
                self._memberView:hide()
            end
        end)
    end

    if GuildFrame_Update and not self._guildFrameUpdateHooked then
        self._guildFrameUpdateHooked = true
        hooksecurefunc("GuildFrame_Update", function()
            self:hookGuildRosterButtons()
        end)
    end

    if SetGuildRosterSelection and not self._rosterSelectionHooked then
        self._rosterSelectionHooked = true
        hooksecurefunc("SetGuildRosterSelection", function(index)
            if InCombatLockdown and InCombatLockdown() then return end
            if index and index > 0 then
                self:handleMemberClick(index)
            end
        end)
    end

    -- Detalhes ao clicar no membro clássico
    if GuildMemberDetailFrame and not self._detailFrameHooked then
        self._detailFrameHooked = true
        GuildMemberDetailFrame:HookScript("OnShow", function(frame)
            if InCombatLockdown and InCombatLockdown() then return end
            local index = GetGuildRosterSelection and GetGuildRosterSelection()
            if index and index > 0 then
                self:handleMemberClick(index)
            end
            if frame and frame.Hide then
                frame:Hide()
            end
        end)
    end

    self:hookGuildRosterButtons()
end

local GUILD_BTN_NAMES = {}
local GUILD_STATUS_BTN_NAMES = {}
for i = 1, 25 do
    GUILD_BTN_NAMES[i] = "GuildFrameButton" .. i
    GUILD_STATUS_BTN_NAMES[i] = "GuildFrameGuildStatusButton" .. i
end

--- Hooka os botões visíveis de membros do painel clássico da Blizzard (usando tabela weak-key sem escrever no frame).
function MemberController:hookGuildRosterButtons()
    if self._allClassicButtonsHooked then return end
    local hookedCount = 0
    for i = 1, 25 do
        local btn = _G[GUILD_BTN_NAMES[i]]
        if btn then
            hookedCount = hookedCount + 1
            if not hookedBlizzardButtons[btn] then
                hookedBlizzardButtons[btn] = true

                btn:HookScript("OnEnter", function(b)
                    if InCombatLockdown and InCombatLockdown() then return end
                    local index = self:getButtonRosterIndex(b)
                    if index and index > 0 then
                        self:handleMemberHover(index)
                    end
                end)

                btn:HookScript("OnLeave", function()
                    if InCombatLockdown and InCombatLockdown() then return end
                    self:handleMemberLeave()
                end)

                btn:HookScript("OnClick", function(b)
                    if InCombatLockdown and InCombatLockdown() then return end
                    local index = self:getButtonRosterIndex(b)
                    if index and index > 0 then
                        self:handleMemberClick(index)
                    end
                end)
            end
        end

        local statusBtn = _G[GUILD_STATUS_BTN_NAMES[i]]
        if statusBtn then
            hookedCount = hookedCount + 1
            if not hookedBlizzardButtons[statusBtn] then
                hookedBlizzardButtons[statusBtn] = true

                statusBtn:HookScript("OnEnter", function(b)
                    if InCombatLockdown and InCombatLockdown() then return end
                    local index = self:getButtonRosterIndex(b)
                    if index and index > 0 then
                        self:handleMemberHover(index)
                    end
                end)

                statusBtn:HookScript("OnLeave", function()
                    if InCombatLockdown and InCombatLockdown() then return end
                    self:handleMemberLeave()
                end)

                statusBtn:HookScript("OnClick", function(b)
                    if InCombatLockdown and InCombatLockdown() then return end
                    local index = self:getButtonRosterIndex(b)
                    if index and index > 0 then
                        self:handleMemberClick(index)
                    end
                end)
            end
        end
    end
    if hookedCount >= 26 then
        self._allClassicButtonsHooked = true
    end
end

--- Obtém o índice do membro a partir do botão da lista da guilda.
---@param button table
---@return number|nil
function MemberController:getButtonRosterIndex(button)
    if not button then return nil end

    if button.guildIndex and button.guildIndex > 0 then
        return button.guildIndex
    end

    local offset = 0
    if FauxScrollFrame_GetOffset and GuildListScrollFrame then
        offset = FauxScrollFrame_GetOffset(GuildListScrollFrame) or 0
    end

    local id = button:GetID() or 0
    local index = offset + id

    return index > 0 and index or nil
end

--- Trata a ação de passar o cursor sobre um membro pelo índice.
---@param index number
function MemberController:handleMemberHover(index)
    if not self._memberView or self._memberView:isLocked() then
        return
    end

    local member = self:resolveMemberByIndex(index)
    if member then
        self._memberView:showMember(member, false)
    end
end

--- Trata a ação de passar o cursor sobre um membro pelo nome.
---@param name string
function MemberController:handleMemberHoverByName(name)
    if not name or name == "" or not self._memberView or self._memberView:isLocked() then
        return
    end

    local member = self:resolveMemberByName(name)
    if member then
        self._memberView:showMember(member, false)
    end
end

--- Trata a ação de clicar em um membro pelo índice (trava a janela).
---@param index number
function MemberController:handleMemberClick(index)
    if not self._memberView then
        return
    end

    local member = self:resolveMemberByIndex(index)
    if member then
        self._memberView:showMember(member, true)
    end
end

--- Trata a ação de clicar em um membro pelo nome (trava a janela).
---@param name string
function MemberController:handleMemberClickByName(name)
    if not self._memberView or not name or name == "" then
        return
    end

    local member = self:resolveMemberByName(name)
    if member then
        self._memberView:showMember(member, true)
    end
end

--- Trata a saída do cursor de um membro na lista da guilda.
function MemberController:handleMemberLeave()
    if not self._memberView or self._memberView:isLocked() then
        return
    end

    self._memberView:hide()
end

--- Localiza ou processa sob demanda a entidade Member correspondente ao índice.
---@param index number
---@return Member|nil
function MemberController:resolveMemberByIndex(index)
    if not index or index <= 0 or not GetGuildRosterInfo then
        return nil
    end

    local name = GetGuildRosterInfo(index)
    if not name or name == "" then
        return nil
    end

    local cleanName = name
    if Ambiguate then
        local amb = Ambiguate(name, "none")
        if amb and amb ~= "" and not (name:find("%s") and not amb:find("%s")) then
            cleanName = amb
        end
    end

    local member = self._memberService:getMember(cleanName)
    if not member then
        member = self._guildRosterService:getAndProcessMember(index)
    end

    return member
end

--- Localiza ou processa sob demanda a entidade Member correspondente ao nome.
---@param targetName string
---@return Member|nil
function MemberController:resolveMemberByName(targetName)
    if not targetName or targetName == "" then
        return nil
    end

    local cleanName = targetName
    if Ambiguate then
        local amb = Ambiguate(targetName, "none")
        if amb and amb ~= "" and not (targetName:find("%s") and not amb:find("%s")) then
            cleanName = amb
        end
    end
    cleanName = cleanName:match("^[^-]+") or cleanName

    -- 1. Tenta buscar no banco de dados existente
    local member = self._memberService:getMember(cleanName) or self._memberService:getMember(targetName)
    if member then
        return member
    end

    -- 2. Tenta encontrar pelo índice na API clássica
    if GetNumGuildMembers and GetGuildRosterInfo then
        local num = GetNumGuildMembers() or 0
        local targetLower = cleanName:lower()
        for i = 1, num do
            local name = GetGuildRosterInfo(i)
            if name then
                local c = name
                if Ambiguate then
                    local a = Ambiguate(name, "none")
                    if a and a ~= "" and not (name:find("%s") and not a:find("%s")) then c = a end
                end
                c = c:match("^[^-]+") or c
                if c:lower() == targetLower or name:lower() == targetLower then
                    return self._guildRosterService:getAndProcessMember(i)
                end
            end
        end
    end

    -- 3. Tenta encontrar na API moderna C_Club (se disponível)
    if C_Club and C_Club.GetGuildClubId then
        local clubId = C_Club.GetGuildClubId()
        if clubId and C_Club.GetClubMembers then
            local memberIds = C_Club.GetClubMembers(clubId) or {}
            local targetLower = cleanName:lower()
            for _, memberId in ipairs(memberIds) do
                local info = C_Club.GetMemberInfo(clubId, memberId)
                if info and info.name then
                    local base = info.name:match("^[^-]+") or info.name
                    if base:lower() == targetLower or info.name:lower() == targetLower then
                        local rosterData = {
                            name = base,
                            rankName = info.guildRank or "",
                            rankIndex = info.guildRankOrder or 0,
                            level = info.level or 1,
                            classDisplayName = "",
                            zone = info.zone or "",
                            publicNote = info.memberNote or "",
                            officerNote = info.officerNote or "",
                            isOnline = (info.presence == 1),
                            status = 0,
                            class = "",
                            achievementPoints = 0,
                            achievementRank = 0,
                            guid = info.guid or "",
                            isInGuild = true,
                        }
                        return self._memberService:processRosterMember(rosterData)
                    end
                end
            end
        end
    end

    return nil
end

--- Registra hooks nas funções oficiais de convite da Blizzard (GuildInvite e C_GuildInfo.Invite).
function MemberController:hookInviteAPIs()
    if GuildInvite and not self._guildInviteHooked then
        self._guildInviteHooked = true
        hooksecurefunc("GuildInvite", function(name)
            if name and not isSecretValue(name) and name ~= "" then
                local myName = UnitName and UnitName("player") or ""
                self:recordPendingInvite(name, myName)
            end
        end)
    end

    if C_GuildInfo and C_GuildInfo.Invite and not self._cGuildInviteHooked then
        self._cGuildInviteHooked = true
        hooksecurefunc(C_GuildInfo, "Invite", function(name)
            if name and not isSecretValue(name) and name ~= "" then
                local myName = UnitName and UnitName("player") or ""
                self:recordPendingInvite(name, myName)
            end
        end)
    end
end

--- Invalida o cache do nome completo do jogador local no MemberController.
function MemberController:invalidatePlayerFullNameCache()
    self._cachedPlayerFullName = nil
    self._cachedPlayerFullNameBase = nil
    self._cachedPlayerFullNameAt = 0
end

--- Resolve o nome completo (primeiro nome e sobrenome) do jogador local (suporte ao WoW Forever).
--- Cacheia inclusive jogadores sem sobrenome (TTL 60s) e evita varreduras em GetGuildRosterInfo em combate ou quando o cache já está válido.
---@param noRosterScan boolean|nil
---@return string
function MemberController:resolvePlayerFullName(noRosterScan)
    local rawMyName = UnitName and UnitName("player") or ""
    local myName = (rawMyName:match("^[^-]+") or rawMyName):match("^%s*(.-)%s*$") or ""
    if myName == "" then return "" end

    local now = (GetTime and GetTime()) or 0
    if myName:find("%s") then
        self._cachedPlayerFullName = myName
        self._cachedPlayerFullNameBase = myName
        self._cachedPlayerFullNameAt = now
        return myName
    end

    if self._cachedPlayerFullName and self._cachedPlayerFullName ~= "" and self._cachedPlayerFullNameBase == myName then
        if self._cachedPlayerFullName:find("%s") then
            return self._cachedPlayerFullName
        end
        if (now - (self._cachedPlayerFullNameAt or 0)) < 60.0 or (InCombatLockdown and InCombatLockdown()) then
            return self._cachedPlayerFullName
        end
    end

    -- 1. Tenta resolver via MemberService (validação por GUID e nome completo em O(1))
    if self._memberService and self._memberService.resolvePlayerFullName then
        local resolved = self._memberService:resolvePlayerFullName(noRosterScan)
        if resolved and resolved ~= "" and resolved:find("%s") then
            self._cachedPlayerFullName = resolved
            self._cachedPlayerFullNameBase = myName
            self._cachedPlayerFullNameAt = now
            return resolved
        end
    end

    -- 2. Tenta resolver via MemberService:resolveFullName (O(1) sem tocar GetGuildRosterInfo)
    if self._memberService and self._memberService.resolveFullName then
        local resolved = self._memberService:resolveFullName(myName)
        if resolved and resolved ~= "" and resolved:find("%s") then
            self._cachedPlayerFullName = resolved
            self._cachedPlayerFullNameBase = myName
            self._cachedPlayerFullNameAt = now
            return resolved
        end
    end

    -- 3. Fallback no Roster da guilda somente fora de combate, quando explicitamente permitido e sem roster cacheado
    local hasRosterCache = self._guildRosterService and self._guildRosterService._activeMemberList ~= nil
    if not noRosterScan and not hasRosterCache and not (InCombatLockdown and InCombatLockdown())
        and GetNumGuildMembers and GetGuildRosterInfo then
        local myGUID = UnitGUID and UnitGUID("player")
        local num = GetNumGuildMembers() or 0
        local myNameLower = myName:lower()
        for i = 1, num do
            local gName, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, guid = GetGuildRosterInfo(i)
            if gName then
                local clean = gName:match("^[^-]+") or gName
                clean = clean:match("^%s*(.-)%s*$") or clean
                if clean ~= "" and clean:find("%s") then
                    if guid and myGUID and guid == myGUID then
                        self._cachedPlayerFullName = clean
                        self._cachedPlayerFullNameBase = myName
                        self._cachedPlayerFullNameAt = now
                        return clean
                    end
                    local first = clean:match("^(%S+)") or clean
                    if myNameLower ~= "" and first:lower() == myNameLower then
                        self._cachedPlayerFullName = clean
                        self._cachedPlayerFullNameBase = myName
                        self._cachedPlayerFullNameAt = now
                        return clean
                    end
                end
            end
        end
    end

    -- Cacheia também nomes sem sobrenome para não repetir a resolução
    self._cachedPlayerFullName = myName
    self._cachedPlayerFullNameBase = myName
    self._cachedPlayerFullNameAt = now
    return myName
end

local function getNow()
    if GetTime then return GetTime() end
    if time then return time() end
    if os and os.time then return os.time() end
    return 0
end

local function extractFirstNameLower(name)
    if type(name) ~= "string" or name == "" then return nil end
    local first = name:match("^(%S+)")
    return first and first:lower() or nil
end

--- Limpa caches em memória de convites/recrutadores para um membro (usado ao sair/ser expulso).
---@param memberName string
function MemberController:clearStaleRecruiterCache(memberName)
    local cleanName = self:sanitizeCharacterName(memberName)
    if not cleanName or cleanName == "" then
        return
    end
    local lowerName = cleanName:lower()
    local firstLower = extractFirstNameLower(cleanName)

    if self._pendingInvites then
        self._pendingInvites[lowerName] = nil
        if firstLower and firstLower ~= lowerName then
            local entry = self._pendingInvites[firstLower]
            if entry then
                local eTarget = (entry.target or ""):lower()
                if eTarget == lowerName or eTarget == firstLower then
                    self._pendingInvites[firstLower] = nil
                end
            end
        end
    end
    if self._awaitingRecruiterFromEventLog then
        self._awaitingRecruiterFromEventLog[lowerName] = nil
        if firstLower then self._awaitingRecruiterFromEventLog[firstLower] = nil end
    end
    if self._latestEventLogInvite then
        self._latestEventLogInvite[lowerName] = nil
        if firstLower and firstLower ~= lowerName then
            local entry = self._latestEventLogInvite[firstLower]
            if entry then
                local eTarget = (entry.target or ""):lower()
                if eTarget == lowerName or eTarget == firstLower then
                    self._latestEventLogInvite[firstLower] = nil
                end
            end
        end
    end
    if self._lastPlayerInvite then
        local lastTarget = (self._lastPlayerInvite.target or ""):lower()
        local lastFirst = extractFirstNameLower(self._lastPlayerInvite.target or "")
        if lastTarget == lowerName or (firstLower and (lastTarget == firstLower or lastFirst == firstLower)) then
            self._lastPlayerInvite = nil
        end
    end
    if self._memberService and self._memberService.clearPendingRecruiter then
        self._memberService:clearPendingRecruiter(cleanName)
    end
end

--- Marca que um membro entrou/retornou sem recrutador conhecido e aguarda confirmação do Log de Eventos da Blizzard.
---@param memberName string
function MemberController:markAwaitingRecruiterFromEventLog(memberName)
    local cleanName = self:sanitizeCharacterName(memberName)
    if not cleanName or cleanName == "" then return end
    local lowerName = cleanName:lower()
    local firstLower = extractFirstNameLower(cleanName)
    local nowServer = getCurrentTimestamp()

    self._awaitingRecruiterFromEventLog = self._awaitingRecruiterFromEventLog or {}
    self._awaitingRecruiterFromEventLog[lowerName] = nowServer
    if firstLower and firstLower ~= lowerName then
        self._awaitingRecruiterFromEventLog[firstLower] = nowServer
    end

    if QueryGuildEventLog then
        pcall(QueryGuildEventLog)
        if C_Timer and C_Timer.After then
            C_Timer.After(2.0, function()
                if IsInGuild and IsInGuild() and self._awaitingRecruiterFromEventLog and self._awaitingRecruiterFromEventLog[lowerName] then
                    pcall(QueryGuildEventLog)
                end
            end)
        end
    end
end

--- Registra um convite emitido em memória e o transmite aos demais membros da guilda.
---@param targetName string @Nome do jogador convidado
---@param recruiterName string @Nome de quem emitiu o convite
function MemberController:recordPendingInvite(targetName, recruiterName)
    local cleanTarget = self:sanitizeCharacterName(targetName)
    if not cleanTarget or cleanTarget == "" then
        return
    end

    local rawRecruiter = self:sanitizeCharacterName(recruiterName)
    local recruiter = rawRecruiter
    if not recruiter or recruiter == "" then
        recruiter = self:resolvePlayerFullName()
    elseif self._memberService and self._memberService.resolveRecruiterFullName then
        recruiter = self._memberService:resolveRecruiterFullName(recruiter)
    end

    local currentTime = getNow()
    -- Poda convites pendentes expirados (TTL 5 min) para manter a tabela estritamente limitada
    if self._pendingInvites then
        local pCount = 0
        for k, v in pairs(self._pendingInvites) do
            if type(v) ~= "table" or (currentTime - (v.time or 0)) > 300 then
                self._pendingInvites[k] = nil
            else
                pCount = pCount + 1
            end
        end
        if pCount > 200 then
            self._pendingInvites = {}
        end
    end
    local targetLower = cleanTarget:lower()
    local targetFirst = extractFirstNameLower(cleanTarget)
    local entry = {
        target = cleanTarget,
        recruiter = recruiter,
        time = currentTime,
    }
    self._pendingInvites[targetLower] = entry
    if targetFirst and targetFirst ~= targetLower then
        self._pendingInvites[targetFirst] = entry
    end

    local myName = self:sanitizeCharacterName(UnitName and UnitName("player") or "")
    local myFull = (self.resolvePlayerFullName and self:resolvePlayerFullName()) or myName
    local myNameLower = myName:lower()
    local myFullLower = myFull:lower()
    local recLower = (recruiter or ""):lower()
    local recFirst = extractFirstNameLower(recruiter) or ""
    local rawLower = (rawRecruiter or ""):lower()

    local isSelf = (myNameLower ~= "" and (
        recLower == myNameLower
        or recLower == myFullLower
        or recFirst == myNameLower
        or rawLower == myNameLower
        or rawLower == myFullLower
    ))

    if isSelf then
        self._lastPlayerInvite = {
            target = cleanTarget,
            recruiter = recruiter,
            time = currentTime,
        }
        self:broadcastInvite(cleanTarget, recruiter)
    end
end

--- Transmite a informação do convite via canal de AddOn da guilda para sincronização entre membros.
---@param targetName string
---@param recruiterName string
function MemberController:broadcastInvite(targetName, recruiterName)
    if not IsInGuild or not IsInGuild() then
        return
    end
    if InCombatLockdown and InCombatLockdown() then
        return
    end
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
        return
    end
    local payload = string.format("INVITE:%s:%s", targetName, recruiterName)
    if _G.ChatThrottleLib and _G.ChatThrottleLib.SendAddonMessage then
        pcall(_G.ChatThrottleLib.SendAddonMessage, _G.ChatThrottleLib, "NORMAL", "GuildManager", payload, "GUILD")
        return
    end
    local Send = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or _G.SendAddonMessage
    if Send then
        pcall(Send, "GuildManager", payload, "GUILD")
    end
end

--- Sanitiza uma mensagem de sistema do WoW uma única vez (remove cores, links e prefixo "O personagem ").
---@param message string
---@return string|nil
local function sanitizeSystemChatMessage(message)
    if not message or isSecretValue(message) or type(message) ~= "string" or message == "" then
        return nil
    end
    local clean = message:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1")
    clean = clean:match("^%s*(.-)%s*$") or ""
    clean = clean:gsub("^[OoAa]%s+[Pp]ersonagem%s+", "")
    return (clean ~= "") and clean or nil
end

--- Processa mensagens do sistema procurando por novos membros recrutados (ERR_GUILD_JOIN_S)
--- e convites emitidos (ERR_GUILD_INVITE_S).
---@param message string
function MemberController:handleSystemChatMessage(message)
    if not message or isSecretValue(message) then
        return
    end
    if type(message) ~= "string" or message == "" then
        return
    end

    -- Pré-filtro ultraleve: ignora imediatamente mensagens do sistema que não têm relação com eventos de guilda
    -- (evita rodar qualquer gsub ou regex em mensagens de combate, loot e leilão)
    local msgLower = message:lower()
    if not (msgLower:find("guild", 1, true)
        or msgLower:find("promov", 1, true)
        or msgLower:find("promot", 1, true)
        or msgLower:find("rebaix", 1, true)
        or msgLower:find("demot", 1, true)
        or msgLower:find("expuls", 1, true)
        or msgLower:find("kick", 1, true)
        or msgLower:find("convid", 1, true)
        or msgLower:find("invit", 1, true)) then
        return
    end

    -- Sanitiza a mensagem uma única vez por evento e reutiliza em todos os matchers
    local clean = sanitizeSystemChatMessage(message)
    if not clean then
        return
    end

    -- 1. Verifica se um novo membro ingressou na guilda
    local joinedMemberName = self:matchGuildJoin(clean, true)
    if joinedMemberName then
        self:handleGuildJoin(joinedMemberName)
        return
    end

    -- 2. Verifica se um membro foi removido/expulso da guilda por outro membro
    local kickedName, kickerName = self:matchGuildKick(clean, true)
    if kickedName then
        self:handleGuildKick(kickedName, kickerName)
        return
    end

    -- 3. Verifica se um membro saiu voluntariamente da guilda
    local leftMemberName = self:matchGuildLeave(clean, true)
    if leftMemberName then
        self:handleGuildLeave(leftMemberName)
        return
    end

    -- 4. Verifica se um membro foi promovido para um cargo maior
    local promotedName, promoterName, newRank = self:matchGuildPromote(clean, true)
    if promotedName and newRank then
        self:handleGuildPromote(promotedName, promoterName, newRank)
        return
    end

    -- 5. Verifica se um membro foi rebaixado para um cargo menor
    local demotedName, demoterName, newDemoRank = self:matchGuildDemote(clean, true)
    if demotedName and newDemoRank then
        self:handleGuildDemote(demotedName, demoterName, newDemoRank)
        return
    end

    -- 6. Verifica se o jogador local convidou alguém (confirmação do sistema)
    local invitedTarget = self:matchGuildInvite(clean, true)
    if invitedTarget then
        local myName = UnitName and UnitName("player") or ""
        self:recordPendingInvite(invitedTarget, myName)
    end
end

--- Converte uma string formatada oficial da Blizzard (ex: ERR_GUILD_JOIN_S) em um padrão regex do Lua.
---@param templateStr string|nil
---@return string|nil
function MemberController:buildPatternFromTemplate(templateStr)
    if not templateStr or isSecretValue(templateStr) or type(templateStr) ~= "string" or templateStr == "" then
        return nil
    end

    local s = templateStr
    -- Substitui marcadores posicionais (%1$s) e normais (%s) por token temporário seguro
    s = s:gsub("%%1%$s", "___GM_TARGET___")
    s = s:gsub("%%s", "___GM_TARGET___")

    -- Escapa caracteres mágicos do Lua: ^ $ ( ) % . [ ] * + - ?
    s = s:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")

    -- Substitui o token temporário pelo grupo de captura
    s = s:gsub("___GM_TARGET___", "(.+)")

    return s
end

--- Normaliza e sanitiza o nome de um personagem, removendo códigos de cores, sufixos de reino e pontuação.
---@param rawName string
---@return string
function MemberController:sanitizeCharacterName(rawName)
    if not rawName or isSecretValue(rawName) or type(rawName) ~= "string" then
        return ""
    end

    local name = rawName:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1")
    name = name:gsub("[%.,!]+$", "") -- remove pontuação residual no final
    name = name:match("^%s*(.-)%s*$") or name -- trim

    -- Remove prefixos comuns de mensagens de sistema em PT-BR como "O personagem ", "A personagem "
    name = name:gsub("^[OoAa]%s+[Pp]ersonagem%s+", "")
    name = name:gsub("[%.,!]+$", "")
    name = name:match("^%s*(.-)%s*$") or name

    if Ambiguate then
        local amb = Ambiguate(name, "none")
        if amb and amb ~= "" and not (name:find("%s") and not amb:find("%s")) then
            name = amb
        end
    end

    name = name:match("^[^-]+") or name -- remove nome do reino se presente
    return name
end

--- Extrai o nome do novo membro usando prioritariamente a variável global ERR_GUILD_JOIN_S da Blizzard.
---@param message string
---@param alreadySanitized boolean|nil
---@return string|nil
function MemberController:matchGuildJoin(message, alreadySanitized)
    local clean = alreadySanitized and message or sanitizeSystemChatMessage(message)
    if not clean then
        return nil
    end

    -- 1. Melhor prática oficial: padrão pré-compilado de ERR_GUILD_JOIN_S
    local patterns = getCompiledGuildPatterns()
    local name = matchSingleCompiled(clean, patterns.join)
    if name and name ~= "" then
        return self:sanitizeCharacterName(name)
    end

    -- 2. Fallbacks estáticos em PT-BR e EN-US
    for i = 1, #GUILD_JOIN_FALLBACKS do
        local fbName = clean:match(GUILD_JOIN_FALLBACKS[i])
        if fbName and fbName ~= "" then
            return self:sanitizeCharacterName(fbName)
        end
    end

    return nil
end

--- Extrai o nome do jogador convidado a partir da variável global ERR_GUILD_INVITE_S da Blizzard.
---@param message string
---@param alreadySanitized boolean|nil
---@return string|nil
function MemberController:matchGuildInvite(message, alreadySanitized)
    local clean = alreadySanitized and message or sanitizeSystemChatMessage(message)
    if not clean then
        return nil
    end

    -- 1. Padrão pré-compilado de ERR_GUILD_INVITE_S
    local patterns = getCompiledGuildPatterns()
    local target = matchSingleCompiled(clean, patterns.invite)
    if target and target ~= "" then
        return self:sanitizeCharacterName(target)
    end

    -- 2. Fallbacks estáticos em PT-BR e EN-US
    for i = 1, #GUILD_INVITE_FALLBACKS do
        local fbTarget = clean:match(GUILD_INVITE_FALLBACKS[i])
        if fbTarget and fbTarget ~= "" then
            return self:sanitizeCharacterName(fbTarget)
        end
    end

    return nil
end

--- Extrai o nome do membro expulso e de quem o expulsou a partir das mensagens do sistema da Blizzard.
---@param message string
---@param alreadySanitized boolean|nil
---@return string|nil, string|nil @kickedName, kickerName
function MemberController:matchGuildKick(message, alreadySanitized)
    local clean = alreadySanitized and message or sanitizeSystemChatMessage(message)
    if not clean then
        return nil, nil
    end

    -- 1. Padrões pré-compilados de ERR_GUILD_REMOVE_SS
    local patterns = getCompiledGuildPatterns()
    local kickCompiled = patterns.kick
    if kickCompiled then
        for i = 1, #kickCompiled do
            local pat = kickCompiled[i]
            local m1, m2 = clean:match(pat.exact)
            if not m1 then
                m1, m2 = clean:match(pat.plain)
            end
            if not m1 and pat.exactNoDot then
                m1, m2 = clean:match(pat.exactNoDot)
                if not m1 then
                    m1, m2 = clean:match(pat.plainNoDot)
                end
            end
            if m1 and m2 and m1 ~= "" and m2 ~= "" then
                if pat.targetFirst then
                    return self:sanitizeCharacterName(m1), self:sanitizeCharacterName(m2)
                else
                    return self:sanitizeCharacterName(m2), self:sanitizeCharacterName(m1)
                end
            end
        end
    end

    -- 2. Fallbacks estáticos em Português e Inglês
    for i = 1, #GUILD_KICK_FALLBACKS do
        local item = GUILD_KICK_FALLBACKS[i]
        local m1, m2 = clean:match(item.pattern)
        if m1 then
            local kicked, kicker
            if item.isSelfKicker then
                kicked = m1
                kicker = UnitName and UnitName("player") or ""
            else
                kicked = (item.kickedIdx == 1) and m1 or m2
                kicker = (item.kickerIdx == 1) and m1 or m2
            end
            if kicked and kicked ~= "" then
                return self:sanitizeCharacterName(kicked), self:sanitizeCharacterName(kicker)
            end
        end
    end

    return nil, nil
end

--- Extrai o nome do membro que saiu voluntariamente da guilda a partir das mensagens do sistema da Blizzard.
---@param message string
---@param alreadySanitized boolean|nil
---@return string|nil
function MemberController:matchGuildLeave(message, alreadySanitized)
    local clean = alreadySanitized and message or sanitizeSystemChatMessage(message)
    if not clean then
        return nil
    end

    -- 1. Padrão pré-compilado de ERR_GUILD_LEAVE_S
    local patterns = getCompiledGuildPatterns()
    local name = matchSingleCompiled(clean, patterns.leave)
    if name and name ~= "" then
        return self:sanitizeCharacterName(name)
    end

    -- 2. Fallbacks estáticos em Português e Inglês (apenas saída voluntária)
    for i = 1, #GUILD_LEAVE_FALLBACKS do
        local fbName = clean:match(GUILD_LEAVE_FALLBACKS[i])
        if fbName and fbName ~= "" then
            return self:sanitizeCharacterName(fbName)
        end
    end

    return nil
end

--- Extrai o nome do membro promovido, de quem o promoveu e o novo cargo a partir das mensagens do sistema da Blizzard.
---@param message string
---@param alreadySanitized boolean|nil
---@return string|nil, string|nil, string|nil @promotedName, promoterName, newRank
function MemberController:matchGuildPromote(message, alreadySanitized)
    local clean = alreadySanitized and message or sanitizeSystemChatMessage(message)
    if not clean then
        return nil, nil, nil
    end

    -- 1. Padrão pré-compilado de ERR_GUILD_PROMOTE_SSS
    local patterns = getCompiledGuildPatterns()
    local promoted, promoter, rank = matchTripleCompiled(clean, patterns.promote)
    if promoted and promoter and rank then
        rank = rank:gsub("[%.,!]+$", ""):match("^%s*(.-)%s*$")
        return self:sanitizeCharacterName(promoted), self:sanitizeCharacterName(promoter), rank
    end

    -- 2. Fallbacks estáticos em Português e Inglês (primeira e terceira pessoa)
    for i = 1, #GUILD_PROMOTE_FALLBACKS do
        local item = GUILD_PROMOTE_FALLBACKS[i]
        local m1, m2, m3 = clean:match(item.pattern)
        if m1 and m2 then
            local pPromoter, pPromoted, pRank
            if item.isSelf then
                pPromoter = self:resolvePlayerFullName() or (UnitName and UnitName("player")) or ""
                pPromoted = m1
                pRank = m2
            else
                pPromoter = (item.promoterIdx == 1) and m1 or ((item.promoterIdx == 2) and m2 or m3)
                pPromoted = (item.promotedIdx == 1) and m1 or ((item.promotedIdx == 2) and m2 or m3)
                pRank = (item.rankIdx == 1) and m1 or ((item.rankIdx == 2) and m2 or m3)
            end
            if pPromoted and pPromoted ~= "" and pRank and pRank ~= "" then
                pRank = pRank:gsub("[%.,!]+$", ""):match("^%s*(.-)%s*$")
                return self:sanitizeCharacterName(pPromoted), self:sanitizeCharacterName(pPromoter), pRank
            end
        end
    end

    return nil, nil, nil
end

--- Extrai os nomes do membro rebaixado, de quem o rebaixou e do novo cargo a partir de mensagens de sistema do WoW.
--- Retorna demotedName, demoterName, newRank caso compatível, ou nil, nil, nil caso contrário.
---@param message string
---@param alreadySanitized boolean|nil
---@return string|nil, string|nil, string|nil
function MemberController:matchGuildDemote(message, alreadySanitized)
    local clean = alreadySanitized and message or sanitizeSystemChatMessage(message)
    if not clean then
        return nil, nil, nil
    end

    -- 1. Padrão pré-compilado de ERR_GUILD_DEMOTE_SSS
    local patterns = getCompiledGuildPatterns()
    local demoted, demoter, rank = matchTripleCompiled(clean, patterns.demote)
    if demoted and demoter and rank then
        rank = rank:gsub("[%.,!]+$", ""):match("^%s*(.-)%s*$")
        return self:sanitizeCharacterName(demoted), self:sanitizeCharacterName(demoter), rank
    end

    -- 2. Fallbacks estáticos em Português e Inglês (primeira e terceira pessoa)
    for i = 1, #GUILD_DEMOTE_FALLBACKS do
        local item = GUILD_DEMOTE_FALLBACKS[i]
        local m1, m2, m3 = clean:match(item.pattern)
        if m1 and m2 then
            local pDemoter, pDemoted, pRank
            if item.isSelf then
                pDemoter = self:resolvePlayerFullName() or (UnitName and UnitName("player")) or ""
                pDemoted = m1
                pRank = m2
            else
                pDemoter = (item.demoterIdx == 1) and m1 or ((item.demoterIdx == 2) and m2 or m3)
                pDemoted = (item.demotedIdx == 1) and m1 or ((item.demotedIdx == 2) and m2 or m3)
                pRank = (item.rankIdx == 1) and m1 or ((item.rankIdx == 2) and m2 or m3)
            end
            if pDemoted and pDemoted ~= "" and pRank and pRank ~= "" then
                pRank = pRank:gsub("[%.,!]+$", ""):match("^%s*(.-)%s*$")
                return self:sanitizeCharacterName(pDemoted), self:sanitizeCharacterName(pDemoter), pRank
            end
        end
    end

    return nil, nil, nil
end

--- Manipula a detecção da entrada de um novo membro na guilda, associando o recrutador correspondente.
---@param newMemberName string
function MemberController:handleGuildJoin(newMemberName)
    local cleanName = self:sanitizeCharacterName(newMemberName)
    if not cleanName or cleanName == "" then
        return
    end

    if self._memberService and self._memberService.recordRecentJoin then
        self._memberService:recordRecentJoin(cleanName)
    end

    local lowerName = cleanName:lower()
    local firstLower = extractFirstNameLower(cleanName)
    local nowMonotonic = getNow()
    local nowServer = getCurrentTimestamp()
    local recruiter = ""

    -- 1. Verifica se há convite pendente recente (TTL estrito de 5 minutos) por nome completo ou primeiro nome
    if self._pendingInvites then
        local matchedKey = nil
        local pending = self._pendingInvites[lowerName]
        if pending then
            matchedKey = lowerName
        elseif firstLower and firstLower ~= lowerName and self._pendingInvites[firstLower] then
            pending = self._pendingInvites[firstLower]
            matchedKey = firstLower
        end

        if pending then
            local age = nowMonotonic - (pending.time or 0)
            if age >= -5 and age <= 300 and pending.recruiter and pending.recruiter ~= "" then
                recruiter = pending.recruiter
            end
            self._pendingInvites[lowerName] = nil
            if matchedKey then self._pendingInvites[matchedKey] = nil end
            if firstLower then
                local fEntry = self._pendingInvites[firstLower]
                if fEntry and ((fEntry.target or ""):lower() == lowerName or (fEntry.target or ""):lower() == firstLower) then
                    self._pendingInvites[firstLower] = nil
                end
            end
        end
    end

    -- 2. Verifica último convite enviado pelo jogador local (TTL de 5 minutos)
    if recruiter == "" and self._lastPlayerInvite then
        local age = nowMonotonic - (self._lastPlayerInvite.time or 0)
        if age >= -5 and age <= 300 then
            local lastTarget = (self._lastPlayerInvite.target or ""):lower()
            local lastFirst = extractFirstNameLower(self._lastPlayerInvite.target or "")
            if lastTarget == lowerName or lastTarget == "" or (firstLower and (lastTarget == firstLower or lastFirst == firstLower)) then
                recruiter = self._lastPlayerInvite.recruiter or (self.resolvePlayerFullName and self:resolvePlayerFullName()) or (UnitName and UnitName("player")) or ""
                self._lastPlayerInvite = nil
            end
        else
            self._lastPlayerInvite = nil
        end
    end

    -- 3. Verifica convite mais recente já lido no Log de Eventos da Blizzard (últimos 15 minutos)
    -- (resolve a corrida em que checkGuildEventLog processa o 'invite' segundos antes do alvo clicar em Aceitar)
    if recruiter == "" and self._latestEventLogInvite and nowServer > 0 then
        local latest = self._latestEventLogInvite[lowerName] or (firstLower and self._latestEventLogInvite[firstLower])
        if latest and latest.recruiter and latest.recruiter ~= "" and latest.time and latest.time > 0 then
            local ageServer = nowServer - latest.time
            if ageServer >= -60 and ageServer <= 900 then
                recruiter = latest.recruiter
            end
        end
    end

    -- Normaliza o nome do recrutador para incluir sobrenome, se conhecido
    if recruiter ~= "" and self._memberService and self._memberService.resolveRecruiterFullName then
        recruiter = self._memberService:resolveRecruiterFullName(recruiter)
    end

    -- Registra no serviço somente quando recrutador atual foi identificado
    if recruiter ~= "" then
        if self._memberService and self._memberService.setPendingRecruiter then
            self._memberService:setPendingRecruiter(cleanName, recruiter)
        end
        if self._awaitingRecruiterFromEventLog then
            self._awaitingRecruiterFromEventLog[lowerName] = nil
            if firstLower then self._awaitingRecruiterFromEventLog[firstLower] = nil end
        end
    end

    -- Se havia registro de saída recente (ex: desconvidado e re-convidado), limpa a restrição
    if self._memberService and self._memberService.clearRecentLeave then
        self._memberService:clearRecentLeave(cleanName)
    end

    -- 4. Atualiza ou cria a entidade no banco de dados imediatamente
    local today = (date and date("%Y-%m-%d")) or (os and os.date and os.date("%Y-%m-%d")) or ""
    local member = self._memberService:getMember(cleanName)

    local wasInGuild = true
    local previousDateLeft = ""
    local previousLastRank = ""
    local timesLeft = 0
    local isReturning = false

    if member then
        wasInGuild = member:isInGuild()
        previousDateLeft = member:getDateLeft() or ""
        previousLastRank = member:getLastRank() or ""
        if previousLastRank == "" then
            previousLastRank = member:getRankName() or ""
        end
        timesLeft = member:getTimesLeft() or 0
        if (not wasInGuild) or (timesLeft > 0) then
            isReturning = true
            if timesLeft == 0 then
                timesLeft = 1
                member:setTimesLeft(1)
            end
        end

        if not isReturning and self._logService and self._logService.getRecentLeaveOrKickDate then
            local lDate = self._logService:getRecentLeaveOrKickDate(cleanName)
            if lDate and lDate ~= "" then
                isReturning = true
                previousDateLeft = lDate
                if self._logService.getRecentRankBeforeLeave then
                    previousLastRank = self._logService:getRecentRankBeforeLeave(cleanName)
                end
                timesLeft = 1
                member:setTimesLeft(1)
            end
        end

        if recruiter ~= "" then
            member:setRecruiter(recruiter)
        elseif isReturning then
            -- Retorno sem recrutador identificado ainda: limpa o recrutador antigo para não exibir dados desatualizados
            member:setRecruiter("")
        end
        -- Membro ingressando/retornando agora: garante ativo e atualiza sempre a data de entrada para a data atual
        member:setInGuild(true)
        member:setDateLeft("")
        if today ~= "" then
            member:setDateJoin(today)
        end
        if member.setCustomDataTimestamp then
            if nowServer > 0 then
                member:setCustomDataTimestamp(nowServer)
            end
        end
        local shouldSyncJoin = (IsGuildLeader and IsGuildLeader() == true) or false
        self._memberService:saveMember(member, shouldSyncJoin)
    else
        local newMember = Member:new({
            name = cleanName,
            dateJoin = today,
            isInGuild = true,
            recruiter = recruiter,
            isMain = true,
        })
        self._memberService:saveMember(newMember)
        member = newMember

        if self._logService and self._logService.getRecentLeaveOrKickDate then
            local lDate = self._logService:getRecentLeaveOrKickDate(cleanName)
            if lDate and lDate ~= "" then
                isReturning = true
                previousDateLeft = lDate
                if self._logService.getRecentRankBeforeLeave then
                    previousLastRank = self._logService:getRecentRankBeforeLeave(cleanName)
                end
                timesLeft = 1
                member:setTimesLeft(1)
                if today ~= "" then
                    member:setDateJoin(today)
                end
                self._memberService:saveMember(member, (IsGuildLeader and IsGuildLeader() == true) or false)
            end
        end
    end

    -- Registra o log correspondente (REJOINED se for retorno de ex-membro, ou JOINED se for novo)
    if self._logService then
        local m = member or self._memberService:getMember(cleanName)
        local memberGuid = m and m:getGuid() or ""
        if isReturning then
            if previousDateLeft == "" and self._logService.getRecentLeaveOrKickDate then
                previousDateLeft = self._logService:getRecentLeaveOrKickDate(cleanName)
            end
            if previousLastRank == "" and self._logService.getRecentRankBeforeLeave then
                previousLastRank = self._logService:getRecentRankBeforeLeave(cleanName)
            end
            self._logService:logMemberRejoin(cleanName, recruiter, previousDateLeft, previousLastRank, timesLeft, memberGuid)
        else
            self._logService:logRecruitment(cleanName, recruiter, memberGuid)
        end
    end

    -- 5. Notificação no chat com destaque visual
    local curL = (_G.GM and _G.GM.L) or _G.L or setmetatable({}, { __index = function(_, k) return k end })
    if isReturning then
        if recruiter ~= "" then
            print(string.format(curL["MEMBER_REJOIN_REC_FMT"] or "|cff00ff00[GuildManager]|r Former member returned to the guild: |cffffff00%s|r (Recruiter: |cff00bfff%s|r)", cleanName, recruiter))
        else
            print(string.format(curL["MEMBER_REJOIN_FMT"] or "|cff00ff00[GuildManager]|r Former member returned to the guild: |cffffff00%s|r", cleanName))
        end
    elseif recruiter ~= "" then
        print(string.format(curL["MEMBER_JOIN_REC_FMT"] or "|cff00ff00[GuildManager]|r New member recruited: |cffffff00%s|r (Recruiter: |cff00bfff%s|r)", cleanName, recruiter))
    else
        print(string.format(curL["MEMBER_JOIN_FMT"] or "|cff00ff00[GuildManager]|r New member joined the guild: |cffffff00%s|r", cleanName))
    end

    -- Se a janela estiver aberta exibindo este membro, atualiza o botão do recrutador em tempo real
    if self._memberView and self._memberView._currentMember then
        local viewingName = self._memberView._currentMember:getName() or ""
        if viewingName:lower() == cleanName:lower() then
            if recruiter ~= "" then
                self._memberView._currentMember:setRecruiter(recruiter)
            elseif isReturning then
                self._memberView._currentMember:setRecruiter("")
            end
            if self._memberView.updateRecruiterButtonVisual then
                self._memberView:updateRecruiterButtonVisual()
            end
        end
    end

    -- 6. Dispara sincronização do roster com a Blizzard
    if C_Timer and C_Timer.After then
        C_Timer.After(1.0, function()
            if IsInGuild and IsInGuild() then
                self._guildRosterService:requestRosterUpdate()
            end
        end)
    else
        self._guildRosterService:requestRosterUpdate()
    end

    -- 7. Consulta o log oficial de eventos da guilda caso o recrutador ainda não tenha sido definido
    if recruiter == "" then
        self:markAwaitingRecruiterFromEventLog(cleanName)
    end
end

--- Manipula a saída de um membro da guilda (LEFT).
--- Atualiza a entidade no banco de dados e desvincula imediatamente da lista de alts.
---@param memberName string
---@param eventTimestamp number|nil @Timestamp Unix do evento (opcional)
function MemberController:handleGuildLeave(memberName, eventTimestamp)
    local cleanName = self:sanitizeCharacterName(memberName)
    if not cleanName or cleanName == "" then
        return
    end

    -- Se o membro foi removido (KICK), é um erro de lógica registrar que ele saiu (LEFT)
    if self._logService and self._logService.hasKickLog and self._logService:hasKickLog(cleanName, eventTimestamp) then
        return
    end

    local member = self._memberService:getMember(cleanName)
    if member and member:getName() and member:getName() ~= "" then
        cleanName = member:getName()
    end

    -- Se o evento veio da verificação do log da Blizzard (eventTimestamp presente):
    if eventTimestamp and eventTimestamp > 0 then
        -- 1. Se o membro ainda está ativo no roster oficial da Blizzard, um evento histórico
        --    de saída NUNCA pode marcá-lo como fora da guilda.
        local memberGuid = member and member.getGuid and member:getGuid() or nil
        if self._guildRosterService and self._guildRosterService.isMemberInRoster
            and self._guildRosterService:isMemberInRoster(cleanName, memberGuid) then
            return
        end
        -- 2. Se já existe log de saída (LEFT) ou expulsão (KICK) equivalente para aquele timestamp, evita duplicata.
        if self._logService then
            if self._logService.hasLeaveLog and self._logService:hasLeaveLog(cleanName, eventTimestamp) then
                return
            end
            if self._logService.hasKickLog and self._logService:hasKickLog(cleanName, eventTimestamp) then
                return
            end
        end
    end

    local today = (date and date("%Y-%m-%d %H:%M:%S")) or (os and os.date and os.date("%Y-%m-%d %H:%M:%S")) or ""
    local dateStr = today
    if eventTimestamp and eventTimestamp > 0 then
        if date then
            dateStr = date("%Y-%m-%d %H:%M:%S", eventTimestamp)
        elseif os and os.date then
            dateStr = os.date("%Y-%m-%d %H:%M:%S", eventTimestamp)
        end
    end

    if member then
        local wasInGuild = member:isInGuild()
        member:setInGuild(false)
        if member:getRankName() and member:getRankName() ~= "" then
            member:setLastRank(member:getRankName())
        end
        member:setDateLeft(dateStr)
        if wasInGuild or member:getTimesLeft() == 0 then
            member:setTimesLeft((member:getTimesLeft() or 0) + 1)
        end
        self._memberService:saveMember(member)
    else
        local newMember = Member:new({
            name = cleanName,
            isInGuild = false,
            dateLeft = dateStr,
            timesLeft = 1,
            isMain = true,
        })
        self._memberService:saveMember(newMember)
        member = newMember
    end

    -- Desvincula imediatamente da lista de alts e limpa caches de convite/recrutador antigos
    local unlinked = self._memberService:unlinkMemberOnGuildLeave(cleanName)
    self:clearStaleRecruiterCache(cleanName)
    if self._memberService and self._memberService.recordRecentLeave then
        self._memberService:recordRecentLeave(cleanName)
    end
    -- Notificação no chat do jogo apenas para eventos em tempo real
    if not eventTimestamp or eventTimestamp <= 0 then
        local curL = (_G.GM and _G.GM.L) or _G.L or setmetatable({}, { __index = function(_, k) return k end })
        if unlinked then
            print(string.format(curL["MEMBER_LEFT_UNLINKED_FMT"] or "|cffff8800[GuildManager]|r %s left the guild and was unlinked from alts.", cleanName))
        else
            print(string.format(curL["MEMBER_LEFT_FMT"] or "|cffff8800[GuildManager]|r %s left the guild.", cleanName))
        end
    end

    -- Registra o log de saída da guilda (LEFT)
    if self._logService then
        local guid = member and member:getGuid() or ""
        local memberClass = member and member:getClass() or ""
        self._logService:logGuildLeave(cleanName, guid, eventTimestamp, dateStr, memberClass)
    end

    -- Se a janela estiver aberta exibindo o membro que saiu ou seus alts, atualiza o visual
    if self._memberView and self._memberView._frame and self._memberView._frame:IsShown() and self._memberView._currentMember then
        local currentName = self._memberView._currentMember:getName()
        local refreshed = self._memberService:getMember(currentName)
        if refreshed then
            self._memberView._currentMember = refreshed
        end
        if self._memberView.updateAltsVisual then
            self._memberView:updateAltsVisual()
        end
        if self._memberView.updateMainTagVisual then
            self._memberView:updateMainTagVisual(self._memberView._currentMember:isMain())
        end
        if self._memberView._altManagerFrame and self._memberView._altManagerFrame:IsShown() and self._memberView.refreshAltManager then
            self._memberView:refreshAltManager()
        end
    end

    -- Solicita atualização do roster apenas se for evento em tempo real
    if not eventTimestamp or eventTimestamp <= 0 then
        if C_Timer and C_Timer.After then
            C_Timer.After(1.0, function()
                if IsInGuild and IsInGuild() then
                    self._guildRosterService:requestRosterUpdate()
                end
            end)
        else
            self._guildRosterService:requestRosterUpdate()
        end
    end
end

--- Manipula a expulsão/remoção de um membro da guilda por outro membro.
--- Atualiza a entidade no banco de dados, desvincula imediatamente da lista de alts e registra o log de KICK.
---@param kickedName string @Nome do personagem expulso
---@param kickerName string|nil @Nome de quem o expulsou
---@param eventTimestamp number|nil @Timestamp Unix do evento (opcional)
function MemberController:handleGuildKick(kickedName, kickerName, eventTimestamp)
    local cleanKicked = self:sanitizeCharacterName(kickedName)
    local cleanKicker = self:sanitizeCharacterName(kickerName)
    if not cleanKicked or cleanKicked == "" then
        return
    end

    -- Trava de segurança contra inversão: se o jogador local estiver ativo na guilda, ele NÃO foi expulso
    local myName = UnitName and UnitName("player") or ""
    if myName ~= "" and cleanKicked:lower() == myName:lower() and IsInGuild and IsInGuild() then
        if cleanKicker ~= "" then
            local temp = cleanKicked
            cleanKicked = cleanKicker
            cleanKicker = temp
        else
            return
        end
    end

    local member = self._memberService:getMember(cleanKicked)
    if member and member:getName() and member:getName() ~= "" then
        cleanKicked = member:getName()
    end

    -- Se o evento veio da verificação do log da Blizzard (eventTimestamp presente):
    if eventTimestamp and eventTimestamp > 0 then
        -- 1. Se o membro ainda está ativo no roster oficial da Blizzard, um kick histórico
        --    NUNCA pode desativar quem está ativo hoje.
        local memberGuid = member and member.getGuid and member:getGuid() or nil
        if self._guildRosterService and self._guildRosterService.isMemberInRoster
            and self._guildRosterService:isMemberInRoster(cleanKicked, memberGuid) then
            return
        end
        -- 2. Se já existe log de expulsão (KICK) equivalente para aquele timestamp, evita duplicata.
        if self._logService and self._logService.hasKickLog and self._logService:hasKickLog(cleanKicked, eventTimestamp) then
            return
        end
    end
    local today = (date and date("%Y-%m-%d %H:%M:%S")) or (os and os.date and os.date("%Y-%m-%d %H:%M:%S")) or ""
    local dateStr = today
    if eventTimestamp and eventTimestamp > 0 then
        if date then
            dateStr = date("%Y-%m-%d %H:%M:%S", eventTimestamp)
        elseif os and os.date then
            dateStr = os.date("%Y-%m-%d %H:%M:%S", eventTimestamp)
        end
    end

    if member then
        local wasInGuild = member:isInGuild()
        member:setInGuild(false)
        if member:getRankName() and member:getRankName() ~= "" then
            member:setLastRank(member:getRankName())
        end
        member:setDateLeft(dateStr)
        if wasInGuild or (member:getTimesLeft() or 0) == 0 then
            member:setTimesLeft((member:getTimesLeft() or 0) + 1)
        end
        self._memberService:saveMember(member)
    else
        local newMember = Member:new({
            name = cleanKicked,
            isInGuild = false,
            dateLeft = dateStr,
            timesLeft = 1,
            isMain = true,
        })
        self._memberService:saveMember(newMember)
        member = newMember
    end

    -- Desvincula imediatamente da lista de alts e limpa caches de convite/recrutador antigos
    self._memberService:unlinkMemberOnGuildLeave(cleanKicked)
    self:clearStaleRecruiterCache(cleanKicked)
    if self._memberService and self._memberService.recordRecentLeave then
        self._memberService:recordRecentLeave(cleanKicked)
    end

    -- Registra o log de expulsão (KICK)
    if self._logService then
        local guid = member and member:getGuid() or ""
        local kickedClass = member and member:getClass() or ""
        local kickerMember = cleanKicker ~= "" and self._memberService:getMember(cleanKicker)
        local kickerClass = kickerMember and kickerMember:getClass() or ""
        self._logService:logGuildKick(cleanKicked, cleanKicker, guid, eventTimestamp, dateStr, kickedClass, kickerClass)
    end

    -- Se a janela estiver aberta exibindo o membro que saiu ou seus alts, atualiza o visual
    if self._memberView and self._memberView._frame and self._memberView._frame:IsShown() and self._memberView._currentMember then
        local currentName = self._memberView._currentMember:getName()
        local refreshed = self._memberService:getMember(currentName)
        if refreshed then
            self._memberView._currentMember = refreshed
        end
        if self._memberView.updateAltsVisual then
            self._memberView:updateAltsVisual()
        end
        if self._memberView.updateMainTagVisual then
            self._memberView:updateMainTagVisual(self._memberView._currentMember:isMain())
        end
        if self._memberView._altManagerFrame and self._memberView._altManagerFrame:IsShown() and self._memberView.refreshAltManager then
            self._memberView:refreshAltManager()
        end
    end

    -- Solicita atualização do roster apenas se for evento em tempo real
    if not eventTimestamp or eventTimestamp <= 0 then
        if C_Timer and C_Timer.After then
            C_Timer.After(1.0, function()
                if IsInGuild and IsInGuild() then
                    self._guildRosterService:requestRosterUpdate()
                end
            end)
        else
            self._guildRosterService:requestRosterUpdate()
        end
    end
end

--- Manipula a detecção de promoção de um membro na guilda.
--- Obtém o cargo anterior do membro, persiste a alteração e grava o log de PROMOTION.
---@param promotedName string @Nome do personagem promovido
---@param promoterName string|nil @Nome de quem o promoveu
---@param newRank string @Nome do novo cargo
---@param eventTimestamp number|nil @Timestamp Unix do evento (opcional)
function MemberController:handleGuildPromote(promotedName, promoterName, newRank, eventTimestamp)
    local cleanPromoted = self:sanitizeCharacterName(promotedName)
    local cleanPromoter = self:sanitizeCharacterName(promoterName)
    local cleanRank = newRank and newRank:gsub("[%.,!]+$", ""):match("^%s*(.-)%s*$") or ""

    if not cleanPromoted or cleanPromoted == "" or not cleanRank or cleanRank == "" then
        return
    end

    local member = self._memberService:getMember(cleanPromoted)
    local oldRank = ""
    local oldRankIndex = nil
    local newRankIndex = nil

    if member then
        oldRank = member:getRankName() or ""
        oldRankIndex = member:getRankIndex()
    end

    -- Se o evento veio da verificação do log da Blizzard (eventTimestamp presente)
    -- e o membro já possui este cargo, evita reprocessamento
    if eventTimestamp and eventTimestamp > 0 and member and member:getRankName() == cleanRank then
        return
    end

    -- Se o membro já possui log de promoção para este cargo e mesmo período, evita reprocessamento
    if self._logService and self._logService.hasPromotionLog and self._logService:hasPromotionLog(cleanPromoted, cleanRank, eventTimestamp) then
        return
    end

    -- Registra o log através do LogService
    if self._logService then
        local dateStr = nil
        if eventTimestamp and eventTimestamp > 0 then
            if date then
                dateStr = date("%Y-%m-%d %H:%M:%S", eventTimestamp)
            elseif os and os.date then
                dateStr = os.date("%Y-%m-%d %H:%M:%S", eventTimestamp)
            end
        end
        self._logService:logMemberPromotion(member or cleanPromoted, cleanPromoter, oldRank, cleanRank, oldRankIndex, newRankIndex, eventTimestamp, dateStr)
    end

    -- Atualiza o cargo na entidade Member se o membro já existe no banco
    if member and cleanRank ~= "" and cleanRank ~= oldRank then
        member:setRankName(cleanRank)
        self._memberService:saveMember(member)
    end

    -- Notificação no chat com destaque visual apenas para eventos em tempo real
    if not eventTimestamp or eventTimestamp <= 0 then
        local curL = (_G.GM and _G.GM.L) or _G.L or setmetatable({}, { __index = function(_, k) return k end })
        local prevSuffix = (oldRank ~= "" and oldRank ~= cleanRank) and string.format(curL["MEMBER_PREV_RANK_FMT"] or " (previous: %s)", oldRank) or ""
        if prevSuffix ~= "" then prevSuffix = " |cff888888" .. prevSuffix .. "|r" end
        if cleanPromoter ~= "" and cleanPromoter ~= "Desconhecido" and cleanPromoter ~= "Unknown" then
            print(string.format(curL["MEMBER_PROMOTED_BY_FMT"] or "|cff00ff00[GuildManager]|r |cffffff00%s|r was |cff00e5ffPROMOTED|r to |cffffff00%s|r by |cff00bfff%s|r!%s",
                cleanPromoted, cleanRank, cleanPromoter, prevSuffix))
        else
            print(string.format(curL["MEMBER_PROMOTED_FMT"] or "|cff00ff00[GuildManager]|r |cffffff00%s|r was |cff00e5ffPROMOTED|r to |cffffff00%s|r!%s",
                cleanPromoted, cleanRank, prevSuffix))
        end
    end

    -- Se a janela estiver aberta exibindo o membro promovido, atualiza a interface
    if self._memberView and self._memberView._frame and self._memberView._frame:IsShown() and self._memberView._currentMember then
        local currentName = self._memberView._currentMember:getName()
        if currentName and currentName:lower() == cleanPromoted:lower() then
            local refreshed = self._memberService:getMember(currentName)
            if refreshed then
                self._memberView._currentMember = refreshed
                if self._memberView.showMember then
                    self._memberView:showMember(refreshed)
                end
            end
        end
    end

    -- Solicita atualização do roster apenas para eventos em tempo real
    if not eventTimestamp or eventTimestamp <= 0 then
        if C_Timer and C_Timer.After then
            C_Timer.After(1.0, function()
                if IsInGuild and IsInGuild() then
                    self._guildRosterService:requestRosterUpdate()
                end
            end)
        else
            self._guildRosterService:requestRosterUpdate()
        end
    end
end

--- Manipula a detecção de rebaixamento de um membro na guilda.
--- Obtém o cargo anterior do membro, persiste a alteração e grava o log de DEMOTION.
---@param demotedName string @Nome do personagem rebaixado
---@param demoterName string|nil @Nome de quem o rebaixou
---@param newRank string @Nome do novo cargo
---@param eventTimestamp number|nil @Timestamp Unix do evento (opcional)
function MemberController:handleGuildDemote(demotedName, demoterName, newRank, eventTimestamp)
    local cleanDemoted = self:sanitizeCharacterName(demotedName)
    local cleanDemoter = self:sanitizeCharacterName(demoterName)
    local cleanRank = newRank and newRank:gsub("[%.,!]+$", ""):match("^%s*(.-)%s*$") or ""

    if not cleanDemoted or cleanDemoted == "" or not cleanRank or cleanRank == "" then
        return
    end

    local member = self._memberService:getMember(cleanDemoted)
    local oldRank = ""
    local oldRankIndex = nil
    local newRankIndex = nil

    if member then
        oldRank = member:getRankName() or ""
        oldRankIndex = member:getRankIndex()
    end

    -- Se o evento veio da verificação do log da Blizzard (eventTimestamp presente)
    -- e o membro já possui este cargo, evita reprocessamento
    if eventTimestamp and eventTimestamp > 0 and member and member:getRankName() == cleanRank then
        return
    end

    -- Se o membro já possui log de rebaixamento para este cargo e mesmo período, evita reprocessamento
    if self._logService and self._logService.hasDemotionLog and self._logService:hasDemotionLog(cleanDemoted, cleanRank, eventTimestamp) then
        return
    end

    -- Registra o log através do LogService
    if self._logService then
        local dateStr = nil
        if eventTimestamp and eventTimestamp > 0 then
            if date then
                dateStr = date("%Y-%m-%d %H:%M:%S", eventTimestamp)
            elseif os and os.date then
                dateStr = os.date("%Y-%m-%d %H:%M:%S", eventTimestamp)
            end
        end
        self._logService:logMemberDemotion(member or cleanDemoted, cleanDemoter, oldRank, cleanRank, oldRankIndex, newRankIndex, eventTimestamp, dateStr)
    end

    -- Atualiza o cargo na entidade Member se o membro já existe no banco
    if member and cleanRank ~= "" and cleanRank ~= oldRank then
        member:setRankName(cleanRank)
        self._memberService:saveMember(member)
    end

    -- Notificação no chat com destaque visual apenas para eventos em tempo real
    if not eventTimestamp or eventTimestamp <= 0 then
        local curL = (_G.GM and _G.GM.L) or _G.L or setmetatable({}, { __index = function(_, k) return k end })
        local prevSuffix = (oldRank ~= "" and oldRank ~= cleanRank) and string.format(curL["MEMBER_PREV_RANK_FMT"] or " (previous: %s)", oldRank) or ""
        if prevSuffix ~= "" then prevSuffix = " |cff888888" .. prevSuffix .. "|r" end
        if cleanDemoter ~= "" and cleanDemoter ~= "Desconhecido" and cleanDemoter ~= "Unknown" then
            print(string.format(curL["MEMBER_DEMOTED_BY_FMT"] or "|cff00ff00[GuildManager]|r |cffffff00%s|r was |cffff7043DEMOTED|r to |cffffff00%s|r by |cff00bfff%s|r!%s",
                cleanDemoted, cleanRank, cleanDemoter, prevSuffix))
        else
            print(string.format(curL["MEMBER_DEMOTED_FMT"] or "|cff00ff00[GuildManager]|r |cffffff00%s|r was |cffff7043DEMOTED|r to |cffffff00%s|r!%s",
                cleanDemoted, cleanRank, prevSuffix))
        end
    end

    -- Se a janela estiver aberta exibindo o membro rebaixado, atualiza a interface
    if self._memberView and self._memberView._frame and self._memberView._frame:IsShown() and self._memberView._currentMember then
        local currentName = self._memberView._currentMember:getName()
        if currentName and currentName:lower() == cleanDemoted:lower() then
            local refreshed = self._memberService:getMember(currentName)
            if refreshed then
                self._memberView._currentMember = refreshed
                if self._memberView.showMember then
                    self._memberView:showMember(refreshed)
                end
            end
        end
    end

    -- Solicita atualização do roster apenas para eventos em tempo real
    if not eventTimestamp or eventTimestamp <= 0 then
        if C_Timer and C_Timer.After then
            C_Timer.After(1.0, function()
                if IsInGuild and IsInGuild() then
                    self._guildRosterService:requestRosterUpdate()
                end
            end)
        else
            self._guildRosterService:requestRosterUpdate()
        end
    end
end

--- Trata mensagens recebidas de outros clientes do GuildManager via CHAT_MSG_ADDON.
---@param prefix string
---@param msg string
---@param channel string
---@param sender string
function MemberController:handleAddonChatMessage(prefix, msg, channel, sender)
    if not prefix or isSecretValue(prefix) or prefix ~= "GuildManager" then
        return
    end
    if not msg or isSecretValue(msg) or type(msg) ~= "string" then
        return
    end

    if msg:find("^INVITE:") then
        local _, target, recruiter = strsplit(":", msg)
        if target and target ~= "" and recruiter and recruiter ~= "" then
            local cleanTarget = self:sanitizeCharacterName(target)
            local cleanRecruiter = self:sanitizeCharacterName(recruiter)
            if self._memberService and self._memberService.resolveRecruiterFullName then
                cleanRecruiter = self._memberService:resolveRecruiterFullName(cleanRecruiter)
            end
            local currentTime = getNow()
            -- Poda TTL / teto de segurança em _pendingInvites para evitar crescimento ilimitado via CHAT_MSG_ADDON
            local invCount = 0
            for k, v in pairs(self._pendingInvites) do
                if type(v) ~= "table" or (currentTime - (v.time or 0)) > 1800 then
                    self._pendingInvites[k] = nil
                else
                    invCount = invCount + 1
                end
            end
            if invCount >= 200 then
                self._pendingInvites = {}
            end
            local targetLower = cleanTarget:lower()
            local targetFirst = extractFirstNameLower(cleanTarget)
            local entry = {
                target = cleanTarget,
                recruiter = cleanRecruiter,
                time = currentTime,
            }
            self._pendingInvites[targetLower] = entry
            if targetFirst and targetFirst ~= targetLower then
                self._pendingInvites[targetFirst] = entry
            end
        end
    end
end

--- Verifica se há registros de eventos da guilda disponíveis na API da Blizzard.
---@return boolean
function MemberController:hasGuildEventLogEntries()
    if C_GuildInfo and C_GuildInfo.GetGuildEventLog then
        local success, entries = pcall(C_GuildInfo.GetGuildEventLog)
        if success and type(entries) == "table" and #entries > 0 then
            return true
        end
    end

    local getNum = GetNumGuildEvents or GetNumGuildEventLogEntries
    if getNum then
        local success, count = pcall(getNum)
        if success and type(count) == "number" and count > 0 then
            return true
        end
    end

    return false
end

--- Solicita à Blizzard a atualização do log de eventos da guilda com limitação de taxa (throttle).
---@param force boolean|nil @Se true, ignora o intervalo mínimo de 10 segundos
function MemberController:requestGuildEventLog(force)
    if not IsInGuild or not IsInGuild() then
        return
    end

    local now = (GetTime and GetTime()) or (time and time()) or (os and os.time and os.time()) or 0
    if not force and self._lastEventLogQuery and (now - self._lastEventLogQuery < 10) then
        return
    end

    self._lastEventLogQuery = now
    if QueryGuildEventLog then
        pcall(QueryGuildEventLog)
    end

    if self:hasGuildEventLogEntries() then
        self:checkGuildEventLog()
    end
end

--- Migra chaves legadas "tipo:p1:p2:rank:ts" = true para o formato agrupado [prefix] = { ts1, ... }
--- para eliminar milhares de chaves acumuladas no SavedVariables por oscilação de horário relativo.
---@param store table
local function migrateLegacyProcessedEvents(store)
    if type(store) ~= "table" then return end
    local legacyKeys = nil
    for k, v in pairs(store) do
        if type(v) ~= "table" then
            legacyKeys = legacyKeys or {}
            table.insert(legacyKeys, k)
        end
    end
    if not legacyKeys then return end

    for _, key in ipairs(legacyKeys) do
        store[key] = nil
        if type(key) == "string" then
            local prefix, tsStr = key:match("^(.-):(%d+)$")
            local ts = tonumber(tsStr)
            if prefix and prefix ~= "" and ts then
                store[prefix] = store[prefix] or {}
                local list = store[prefix]
                local dup = false
                for _, existingTs in ipairs(list) do
                    if math.abs(existingTs - ts) <= 7200 then
                        dup = true
                        break
                    end
                end
                if not dup and #list < 20 then
                    table.insert(list, ts)
                end
            end
        end
    end
end

--- Verifica se um evento com mesmo prefixo já foi processado dentro da janela de tolerância.
--- Usa ±2h para eventos recentes e ±3 dias para eventos com mais de 25 dias (onde a API arredonda em meses).
---@param store table
---@param prefix string
---@param eventTs number
---@param ageSeconds number|nil
---@return boolean
local function isGuildEventAlreadyProcessed(store, prefix, eventTs, ageSeconds)
    local list = store[prefix]
    if type(list) ~= "table" then return false end
    local tolerance = (ageSeconds and ageSeconds >= 25 * 86400) and (3 * 86400) or (2 * 3600)
    for _, savedTs in ipairs(list) do
        if eventTs == 0 and savedTs == 0 then
            return true
        elseif eventTs > 0 and savedTs > 0 and math.abs(savedTs - eventTs) <= tolerance then
            return true
        end
    end
    return false
end

--- Registra o timestamp de um evento de guilda processado sob seu prefixo.
---@param store table
---@param prefix string
---@param eventTs number
local function markGuildEventProcessed(store, prefix, eventTs)
    store[prefix] = store[prefix] or {}
    local list = store[prefix]
    if #list >= 20 then
        table.remove(list, 1)
    end
    table.insert(list, eventTs or 0)
end

--- Remove entradas processadas muito mais antigas do que o evento mais antigo ainda presente no log da Blizzard.
---@param store table
---@param oldestSeenTs number|nil
local function pruneProcessedGuildEvents(store, oldestSeenTs)
    if type(store) ~= "table" or not oldestSeenTs or oldestSeenTs <= 0 then return end
    local cutoff = oldestSeenTs - (7 * 86400)
    if cutoff <= 0 then return end

    local emptyPrefixes = nil
    for prefix, list in pairs(store) do
        if type(list) == "table" then
            for i = #list, 1, -1 do
                local ts = list[i]
                if type(ts) ~= "number" or (ts > 0 and ts < cutoff) then
                    table.remove(list, i)
                end
            end
            if #list == 0 then
                emptyPrefixes = emptyPrefixes or {}
                table.insert(emptyPrefixes, prefix)
            end
        else
            emptyPrefixes = emptyPrefixes or {}
            table.insert(emptyPrefixes, prefix)
        end
    end
    if emptyPrefixes then
        for _, prefix in ipairs(emptyPrefixes) do
            store[prefix] = nil
        end
    end
end

--- Verifica o registro de eventos de guilda da Blizzard para associar recrutadores,
--- registrar expulsões (KICK) e registrar saídas voluntárias do passado (LEFT).
function MemberController:checkGuildEventLog()
    self._guildEventLogLoaded = true
    -- Armazena eventos processados NA PARTIÇÃO DA GUILDA ATIVA (evita poda da Guilda A apagar histórico da Guilda B)
    local activeGuildDb = (_G.GM and _G.GM.database and _G.GM.database.getActiveDatabase and _G.GM.database:getActiveDatabase()) or nil
    if type(activeGuildDb) == "table" then
        if type(activeGuildDb.processedGuildEvents) ~= "table" then
            activeGuildDb.processedGuildEvents = {}
            -- Migra de forma não-destrutiva chaves legadas da raiz apenas na 1ª vez
            if _G.GM_DB and type(_G.GM_DB.processedGuildEvents) == "table" then
                for k, v in pairs(_G.GM_DB.processedGuildEvents) do
                    activeGuildDb.processedGuildEvents[k] = (type(v) == "table") and { unpack(v) } or v
                end
            end
        end
        self._processedEventLogKeys = activeGuildDb.processedGuildEvents
    elseif _G.GM_DB then
        _G.GM_DB.processedGuildEvents = _G.GM_DB.processedGuildEvents or {}
        self._processedEventLogKeys = _G.GM_DB.processedGuildEvents
    else
        self._processedEventLogKeys = self._processedEventLogKeys or {}
    end

    local store = self._processedEventLogKeys
    if store ~= self._migratedProcessedStore then
        self._migratedProcessedStore = store
        migrateLegacyProcessedEvents(store)
    end

    local now = (GetServerTime and GetServerTime()) or (time and time()) or (os and os.time and os.time()) or 0
    self._latestEventLogInvite = self._latestEventLogInvite or {}
    self._awaitingRecruiterFromEventLog = self._awaitingRecruiterFromEventLog or {}

    local function recordLatestInvite(latestInvites, recruitRaw, recruiterRaw, evtTs, isNew)
        local cleanRecruit = self:sanitizeCharacterName(recruitRaw)
        local cleanRecruiter = self:sanitizeCharacterName(recruiterRaw)
        if cleanRecruit == "" or cleanRecruiter == "" then return end
        local ts = tonumber(evtTs) or 0
        local rLower = cleanRecruit:lower()
        local rFirst = extractFirstNameLower(cleanRecruit)

        local prev = latestInvites[rLower]
        if not prev or ts >= (prev.time or 0) then
            latestInvites[rLower] = {
                recruit = cleanRecruit,
                recruiter = cleanRecruiter,
                time = ts,
                isNew = isNew or (prev and ts == (prev.time or 0) and prev.isNew) or false,
            }
        end

        local stored = self._latestEventLogInvite[rLower]
        if not stored or ts >= (stored.time or 0) then
            local obj = { target = cleanRecruit, recruiter = cleanRecruiter, time = ts }
            self._latestEventLogInvite[rLower] = obj
            if rFirst and rFirst ~= rLower then
                local fStored = self._latestEventLogInvite[rFirst]
                if not fStored or ts >= (fStored.time or 0) then
                    self._latestEventLogInvite[rFirst] = obj
                end
            end
        end
    end

    local function applyCollectedInvites(latestInvites)
        for rLower, info in pairs(latestInvites) do
            local rFirst = extractFirstNameLower(info.recruit)
            local isAwaiting = (self._awaitingRecruiterFromEventLog[rLower] ~= nil)
                or (rFirst ~= nil and self._awaitingRecruiterFromEventLog[rFirst] ~= nil)
            if info.isNew or isAwaiting then
                self:applyRecruiterIfEmpty(info.recruit, info.recruiter, info.time, info.isNew)
            end
        end
    end

    if C_GuildInfo and C_GuildInfo.GetGuildEventLog then
        local success, logEntries = pcall(C_GuildInfo.GetGuildEventLog)
        if success and type(logEntries) == "table" then
            local oldestSeenTs = nil
            local latestInvites = {}
            local deferredEvents = {}
            for _, entry in ipairs(logEntries) do
                if entry then
                    local evtTs = tonumber(entry.time) or 0
                    local ageSec = (now > 0 and evtTs > 0 and now > evtTs) and (now - evtTs) or 0
                    if evtTs > 0 and (not oldestSeenTs or evtTs < oldestSeenTs) then
                        oldestSeenTs = evtTs
                    end
                    local prefix = string.format("%s:%s:%s:%s",
                        tostring(entry.type):lower(),
                        tostring(entry.player1 or entry.sourceName or ""):lower(),
                        tostring(entry.player2 or entry.name or ""):lower(),
                        tostring(entry.rank or entry.rankName or ""):lower())

                    local isInvite = (entry.type == "invite" or entry.type == 1)
                    local isNew = not isGuildEventAlreadyProcessed(store, prefix, evtTs, ageSec)
                    if isNew then
                        markGuildEventProcessed(store, prefix, evtTs)
                    end

                    if isInvite then
                        -- Rastreia sempre o convite mais recente por alvo (mesmo já processado), evitando sobrescrever com convites antigos
                        local recruit = entry.player2 or entry.name
                        local recruiter = entry.player1 or entry.sourceName
                        if recruit and recruiter and recruit ~= "" and recruiter ~= "" then
                            recordLatestInvite(latestInvites, recruit, recruiter, entry.time, isNew)
                        end
                    elseif isNew then
                        table.insert(deferredEvents, entry)
                    end
                end
            end

            -- Aplica primeiro o convite mais recente de cada alvo, para que joins offline enxerguem o recrutador real
            applyCollectedInvites(latestInvites)

            for _, entry in ipairs(deferredEvents) do
                if entry.type == "join" or entry.type == "joined" then
                    local joinedName = entry.player1 or entry.name or entry.player2 or ""
                    if joinedName and joinedName ~= "" then
                        self:handleOfflineGuildJoin(joinedName, entry.time)
                    end
                elseif entry.type == "remove" or entry.type == 4 or entry.type == "kick" then
                    local kicker = entry.player1 or entry.sourceName or ""
                    local kicked = entry.player2 or entry.name or ""
                    if kicked and kicked ~= "" then
                        self:handleGuildKick(kicked, kicker, entry.time)
                    end
                elseif entry.type == "quit" or entry.type == 5 or entry.type == "leave" then
                    local quitter = entry.player1 or entry.name or ""
                    if quitter and quitter ~= "" then
                        self:handleGuildLeave(quitter, entry.time)
                    end
                elseif entry.type == "promote" or entry.type == 3 or entry.type == "promoted" then
                    local promoter = entry.player1 or entry.sourceName or ""
                    local promoted = entry.player2 or entry.name or ""
                    local newRank = entry.rank or entry.rankName or ""
                    if promoted and promoted ~= "" then
                        self:handleGuildPromote(promoted, promoter, newRank, entry.time)
                    end
                elseif entry.type == "demote" or entry.type == "demoted" then
                    local demoter = entry.player1 or entry.sourceName or ""
                    local demoted = entry.player2 or entry.name or ""
                    local newRank = entry.rank or entry.rankName or ""
                    if demoted and demoted ~= "" then
                        self:handleGuildDemote(demoted, demoter, newRank, entry.time)
                    end
                end
            end
            pruneProcessedGuildEvents(store, oldestSeenTs)
            return
        end
    end

    local getNum = GetNumGuildEvents or GetNumGuildEventLogEntries
    local getInfo = GetGuildEventInfo or GetGuildEventLogEntry
    if getNum and getInfo then
        local success, count = pcall(getNum)
        if success and type(count) == "number" and count > 0 then
            local limit = math.min(count, 100)
            local oldestSeenTs = nil
            local latestInvites = {}
            local deferredEvents = {}
            for i = 1, limit do
                local s, eventType, p1, p2, rank, years, months, days, hours = pcall(getInfo, i)
                if s and eventType then
                    local eventTimestamp = nil
                    local approxEventTime = 0
                    local secAgo = 0
                    if days or hours or months or years then
                        secAgo = ((years or 0) * 365 + (months or 0) * 30 + (days or 0)) * 86400 + (hours or 0) * 3600
                        if now > secAgo then
                            eventTimestamp = now - secAgo
                            approxEventTime = math.floor(eventTimestamp / 3600) * 3600
                            if not oldestSeenTs or approxEventTime < oldestSeenTs then
                                oldestSeenTs = approxEventTime
                            end
                        end
                    end

                    local evtLower = tostring(eventType):lower()
                    local prefix = string.format("%s:%s:%s:%s",
                        evtLower,
                        tostring(p1 or ""):lower(),
                        tostring(p2 or ""):lower(),
                        tostring(rank or ""):lower())

                    local isInvite = (evtLower == "invite" or evtLower:find("invite") or evtLower:find("convida"))
                    local isNew = not isGuildEventAlreadyProcessed(store, prefix, approxEventTime, secAgo)
                    if isNew then
                        markGuildEventProcessed(store, prefix, approxEventTime)
                    end

                    if isInvite then
                        local recruiter = p1
                        local recruit = p2
                        if recruit and recruiter and recruit ~= "" and recruiter ~= "" then
                            recordLatestInvite(latestInvites, recruit, recruiter, eventTimestamp, isNew)
                        end
                    elseif isNew then
                        table.insert(deferredEvents, {
                            evtLower = evtLower,
                            p1 = p1,
                            p2 = p2,
                            rank = rank,
                            eventTimestamp = eventTimestamp,
                        })
                    end
                end
            end

            applyCollectedInvites(latestInvites)

            for _, ev in ipairs(deferredEvents) do
                local evtLower = ev.evtLower
                if evtLower == "join" or evtLower == "joined" or evtLower:find("join") or evtLower:find("entra") then
                    local joinedName = ev.p1 or ev.p2 or ""
                    if joinedName and joinedName ~= "" then
                        self:handleOfflineGuildJoin(joinedName, ev.eventTimestamp)
                    end
                elseif evtLower == "remove" or evtLower == "kick" or evtLower:find("remove") or evtLower:find("kick") then
                    local kicker = ev.p1
                    local kicked = ev.p2
                    if kicked and kicked ~= "" then
                        self:handleGuildKick(kicked, kicker, ev.eventTimestamp)
                    end
                elseif evtLower == "quit" or evtLower == "leave" or evtLower:find("quit") or evtLower:find("leave") or evtLower:find("saiu") then
                    local quitter = ev.p1
                    if quitter and quitter ~= "" then
                        self:handleGuildLeave(quitter, ev.eventTimestamp)
                    end
                elseif evtLower == "promote" or evtLower == "promoted" or evtLower:find("promote") or evtLower:find("promov") then
                    local promoter = ev.p1
                    local promoted = ev.p2
                    local newRank = ev.rank or ""
                    if promoted and promoted ~= "" then
                        self:handleGuildPromote(promoted, promoter, newRank, ev.eventTimestamp)
                    end
                elseif evtLower == "demote" or evtLower == "demoted" or evtLower:find("demote") or evtLower:find("rebaix") then
                    local demoter = ev.p1
                    local demoted = ev.p2
                    local newRank = ev.rank or ""
                    if demoted and demoted ~= "" then
                        self:handleGuildDemote(demoted, demoter, newRank, ev.eventTimestamp)
                    end
                end
            end
            pruneProcessedGuildEvents(store, oldestSeenTs)
        end
    end
end

--- Atribui o recrutador ao membro caso o membro já exista na guilda, ou registra como recrutador pendente.
--- Convites (invites) NÃO são registros de entrada e NUNCA devem criar logs de JOINED nem ser registrados no log.
---@param recruitName string
---@param recruiterName string
---@param eventTimestamp number|nil
---@param isNewInviteEvent boolean|nil
function MemberController:applyRecruiterIfEmpty(recruitName, recruiterName, eventTimestamp, isNewInviteEvent)
    local cleanRecruit = self:sanitizeCharacterName(recruitName)
    local cleanRecruiter = self:sanitizeCharacterName(recruiterName)
    if cleanRecruit == "" or cleanRecruiter == "" then
        return
    end

    if self._memberService and self._memberService.resolveRecruiterFullName then
        cleanRecruiter = self._memberService:resolveRecruiterFullName(cleanRecruiter)
    end

    local nowServer = getCurrentTimestamp()
    local nowMonotonic = getNow()
    local lowerRecruit = cleanRecruit:lower()
    local firstLower = extractFirstNameLower(cleanRecruit)

    -- 1. Só guarda em _pendingInvites / _pendingRecruiters se o convite for recente (últimos 15 min)
    -- Evita que convites históricos (dias/semanas atrás) do log da Blizzard contaminem caches de convite em tempo real!
    local isFreshInvite = (not eventTimestamp or eventTimestamp <= 0)
        or (nowServer > 0 and (nowServer - eventTimestamp) <= 900 and (eventTimestamp - nowServer) <= 60)

    if isFreshInvite then
        if self._memberService and self._memberService.setPendingRecruiter then
            self._memberService:setPendingRecruiter(cleanRecruit, cleanRecruiter)
        end
        if self._pendingInvites then
            local entry = {
                target = cleanRecruit,
                recruiter = cleanRecruiter,
                time = nowMonotonic,
            }
            self._pendingInvites[lowerRecruit] = entry
            if firstLower and firstLower ~= lowerRecruit then
                self._pendingInvites[firstLower] = entry
            end
        end
    end

    -- Verifica se este membro está aguardando confirmação do recrutador após entrada/retorno recente
    local awaitingTs = nil
    if self._awaitingRecruiterFromEventLog then
        awaitingTs = self._awaitingRecruiterFromEventLog[lowerRecruit]
            or (firstLower and self._awaitingRecruiterFromEventLog[firstLower])
        if awaitingTs and nowServer > 0 and (nowServer - awaitingTs) > 300 then
            self._awaitingRecruiterFromEventLog[lowerRecruit] = nil
            if firstLower then self._awaitingRecruiterFromEventLog[firstLower] = nil end
            awaitingTs = nil
        end
    end

    -- Um convite só satisfaz a espera de retorno/entrada se for recente (no máximo 1h antes da entrada)
    local isAwaitingMatch = (awaitingTs ~= nil)
        and (not eventTimestamp or eventTimestamp <= 0 or (awaitingTs - eventTimestamp) <= 3600)

    -- 2. Se o membro JÁ está na guilda, atualiza o recrutador na entidade
    local member = self._memberService:getMember(cleanRecruit)
    if member and member:isInGuild() then
        local curRec = member:getRecruiter() or ""
        local isEmptyRec = (curRec == "" or curRec == "Desconhecido" or curRec == "Unknown")
        local isRecentNewInvite = (isNewInviteEvent == true)
            and eventTimestamp and eventTimestamp > 0 and nowServer > 0
            and (nowServer - eventTimestamp) <= 86400

        -- Se o membro está aguardando confirmação de retorno/entrada recente (awaitingTs ativo),
        -- NUNCA aceita um convite antigo (>1h antes da entrada) mesmo que o campo recruiter esteja vazio!
        local shouldUpdate = false
        if awaitingTs ~= nil then
            shouldUpdate = isAwaitingMatch
        else
            shouldUpdate = isEmptyRec or isRecentNewInvite
        end
        if shouldUpdate and curRec:lower() ~= cleanRecruiter:lower() then
            member:setRecruiter(cleanRecruiter)
            if member.setCustomDataTimestamp and nowServer > 0 then
                member:setCustomDataTimestamp(nowServer)
            end
            local shouldSync = (IsGuildLeader and IsGuildLeader() == true) or false
            self._memberService:saveMember(member, shouldSync)

            if self._memberView and self._memberView._currentMember then
                local viewingName = self._memberView._currentMember:getName() or ""
                if viewingName:lower() == member:getName():lower() then
                    self._memberView._currentMember:setRecruiter(cleanRecruiter)
                    if self._memberView.updateRecruiterButtonVisual then
                        self._memberView:updateRecruiterButtonVisual()
                    end
                end
            end

            local curL = (_G.GM and _G.GM.L) or _G.L or setmetatable({}, { __index = function(_, k) return k end })
            print(string.format(curL["MEMBER_REC_UPDATED_FMT"] or "|cff00ff00[GuildManager]|r Recruiter for |cffffff00%s|r updated from log: |cff00bfff%s|r", cleanRecruit, cleanRecruiter))
        end

        if isAwaitingMatch and self._awaitingRecruiterFromEventLog then
            self._awaitingRecruiterFromEventLog[lowerRecruit] = nil
            if firstLower then self._awaitingRecruiterFromEventLog[firstLower] = nil end
        end

        -- Se o membro possui log recente de REJOINED, atualiza o recrutador no log existente (inclusive sobrescrevendo recrutador antigo em retorno)
        if self._logService and self._logService._repository and self._logService._repository.findRecentRejoinLog then
            local rejoinLog = self._logService._repository:findRecentRejoinLog(cleanRecruit, 3600)
            if rejoinLog then
                local curRecruiter = rejoinLog:getRecruiter() or ""
                local isLogEmpty = (curRecruiter == "" or curRecruiter == "Desconhecido" or curRecruiter == "Unknown")
                if (isLogEmpty or isAwaitingMatch or isRecentNewInvite) and curRecruiter:lower() ~= cleanRecruiter:lower() then
                    rejoinLog:setRecruiter(cleanRecruiter)
                    local recClass = ""
                    local r = self._memberService:getMember(cleanRecruiter)
                    if r then recClass = r:getClass() or "" end
                    if recClass ~= "" then
                        rejoinLog:setRecruiterClass(recClass)
                    end
                    rejoinLog:setMessage(self._logService:formatRejoinedMessage(cleanRecruit, cleanRecruiter, rejoinLog:getDateLeft(), rejoinLog:getLastRank(), rejoinLog:getTimesLeft(), rejoinLog:getClass(), rejoinLog:getRecruiterClass()))
                    self._logService._repository:save(rejoinLog)
                end
            end
        end

        -- Se o membro já possui um log de JOINED sem recrutador, preenche com o recrutador encontrado
        if self._logService and self._logService._repository and self._logService._repository.findJoinedLog then
            local existingLog = self._logService._repository:findJoinedLog(cleanRecruit, member:getGuid())
            if existingLog then
                local curRecruiter = existingLog:getRecruiter() or ""
                if curRecruiter == "" or curRecruiter == "Desconhecido" or curRecruiter == "Unknown" then
                    existingLog:setRecruiter(cleanRecruiter)
                    existingLog:setMessage(self._logService:formatJoinedMessage(cleanRecruit, cleanRecruiter))
                    local recClass = ""
                    local r = self._memberService:getMember(cleanRecruiter)
                    if r then recClass = r:getClass() or "" end
                    if recClass ~= "" then
                        existingLog:setRecruiterClass(recClass)
                    end
                    self._logService._repository:save(existingLog)
                end
            end
        end
    end

    -- Convites NÃO são registrados como JOINED e NÃO são salvos no log!
end

--- Trata a confirmação de que um membro de fato ENTROU na guilda (evento JOIN da Blizzard).
---@param joinedName string
---@param eventTimestamp number|nil
function MemberController:handleOfflineGuildJoin(joinedName, eventTimestamp)
    local cleanName = self:sanitizeCharacterName(joinedName)
    if not cleanName or cleanName == "" then
        return
    end

    -- Se o membro acabou de sair ou ser expulso (carência de 60s), rejeita!
    if self._memberService and self._memberService.isRecentlyLeft and self._memberService:isRecentlyLeft(cleanName) then
        return
    end

    local member = self._memberService:getMember(cleanName)
    if member and member:getName() and member:getName() ~= "" then
        cleanName = member:getName()
    end

    -- Se o membro não está na guilda (está marcado como fora / removido),
    -- ele NÃO está ingressando agora: esta entrada no log da Blizzard é histórica (anterior à saída)!
    if member and not member:isInGuild() then
        return
    end

    -- Se o membro JÁ está na guilda e o evento veio do histórico da Blizzard (eventTimestamp presente):
    -- Se ele já possui qualquer log de JOINED ou REJOINED, NUNCA duplica!
    if eventTimestamp and eventTimestamp > 0 and member and member:isInGuild() then
        if self._logService and self._logService._repository then
            local repo = self._logService._repository
            if repo.hasAnyJoinOrRejoinLog and repo:hasAnyJoinOrRejoinLog(cleanName, member:getGuid()) then
                return
            end
        end
    end

    -- Verifica se já possui log de JOINED para evitar duplicatas
    if self._logService and self._logService._repository and self._logService._repository.findJoinedLog then
        local guid = member and member:getGuid() or ""
        local existingLog = self._logService._repository:findJoinedLog(cleanName, guid)
        if existingLog then
            return
        end
    end

    -- Se já possui log de REJOINED recente para este evento, evita duplicatas
    if self._logService and self._logService.hasRejoinLog and self._logService:hasRejoinLog(cleanName, eventTimestamp) then
        return
    end
    if self._logService and self._logService._repository and self._logService._repository.hasRejoinLogForExitDate then
        local pDateLeft = member and member:getDateLeft() or ""
        if pDateLeft ~= "" and self._logService._repository:hasRejoinLogForExitDate(cleanName, pDateLeft) then
            return
        end
    end

    if self._memberService and self._memberService.recordRecentJoin then
        self._memberService:recordRecentJoin(cleanName)
    end

    local isReturning = false
    local previousDateLeft = ""
    local previousLastRank = ""
    local timesLeft = 0

    if member then
        previousDateLeft = member:getDateLeft() or ""
        previousLastRank = member:getLastRank() or ""
        if previousLastRank == "" then
            previousLastRank = member:getRankName() or ""
        end
        timesLeft = member:getTimesLeft() or 0
        if timesLeft > 0 then
            isReturning = true
        end
    end

    -- Busca o recrutador real correspondente ao ingresso atual (priorizando o convite mais recente)
    local recruiter = ""
    local lowerName = cleanName:lower()
    local firstLower = extractFirstNameLower(cleanName)
    local nowMonotonic = getNow()

    if self._pendingInvites then
        local pending = self._pendingInvites[lowerName] or (firstLower and self._pendingInvites[firstLower])
        if pending and pending.recruiter and pending.recruiter ~= "" then
            local age = nowMonotonic - (pending.time or 0)
            if age >= -5 and age <= 300 then
                recruiter = pending.recruiter
            end
        end
    end

    if recruiter == "" and self._latestEventLogInvite then
        local latest = self._latestEventLogInvite[lowerName] or (firstLower and self._latestEventLogInvite[firstLower])
        if latest and latest.recruiter and latest.recruiter ~= "" then
            if not eventTimestamp or eventTimestamp <= 0 or not latest.time or latest.time <= 0
                or (latest.time <= eventTimestamp + 3600 and (eventTimestamp - latest.time) <= 86400 * 7) then
                recruiter = latest.recruiter
            end
        end
    end

    if recruiter == "" and self._memberService and self._memberService.getPendingRecruiter then
        recruiter = self._memberService:getPendingRecruiter(cleanName) or ""
    end

    -- Só usa o recrutador já salvo na ficha como fallback quando NÃO for um retorno (para nunca reaproveitar recrutador antigo)
    if recruiter == "" and not isReturning and member and member:getRecruiter() ~= "" then
        recruiter = member:getRecruiter()
    end

    if recruiter ~= "" and self._memberService and self._memberService.resolveRecruiterFullName then
        recruiter = self._memberService:resolveRecruiterFullName(recruiter)
    end

    if member and isReturning then
        -- Se for um retorno registrado no log de eventos da guilda com data mais recente ou recrutador novo, atualiza a entidade
        local dirty = false
        local eventDay = ""
        if eventTimestamp and eventTimestamp > 0 then
            if date then
                eventDay = date("%Y-%m-%d", eventTimestamp)
            elseif os and os.date then
                eventDay = os.date("%Y-%m-%d", eventTimestamp)
            end
        else
            eventDay = (date and date("%Y-%m-%d")) or (os and os.date and os.date("%Y-%m-%d")) or ""
        end
        local curJoin = member:getDateJoin() or ""
        if eventDay ~= "" and (curJoin == "" or eventDay > curJoin) then
            member:setDateJoin(eventDay)
            dirty = true
        end
        if recruiter ~= "" and recruiter:lower() ~= (member:getRecruiter() or ""):lower() then
            member:setRecruiter(recruiter)
            dirty = true
        end
        if dirty then
            if member.setCustomDataTimestamp then
                local nowTs = getCurrentTimestamp()
                if nowTs > 0 then
                    member:setCustomDataTimestamp(nowTs)
                end
            end
            self._memberService:saveMember(member, (IsGuildLeader and IsGuildLeader() == true) or false)
        end
    end

    -- Registra o log correspondente (REJOINED ou JOINED)
    if self._logService then
        local guid = member and member:getGuid() or ""
        local dateStr = nil
        if eventTimestamp and eventTimestamp > 0 then
            if date then
                dateStr = date("%Y-%m-%d %H:%M:%S", eventTimestamp)
            elseif os and os.date then
                dateStr = os.date("%Y-%m-%d %H:%M:%S", eventTimestamp)
            end
        end

        if isReturning then
            if previousDateLeft == "" and self._logService.getRecentLeaveOrKickDate then
                previousDateLeft = self._logService:getRecentLeaveOrKickDate(cleanName)
            end
            if previousLastRank == "" and self._logService.getRecentRankBeforeLeave then
                previousLastRank = self._logService:getRecentRankBeforeLeave(cleanName)
            end
            self._logService:logMemberRejoin(cleanName, recruiter, previousDateLeft, previousLastRank, timesLeft, guid, eventTimestamp, dateStr)
        else
            self._logService:logRecruitment(cleanName, recruiter, guid, eventTimestamp, dateStr)
        end
    end
end

--- Executa a varredura periódica do Roster da guilda para detecção de alterações (como LEVELED).
function MemberController:onPeriodicRosterScan()
    if IsInGuild and IsInGuild() then
        self._guildRosterService:requestRosterUpdate()
        if GetNumGuildMembers and GetNumGuildMembers() > 0 then
            self._guildRosterService:scanRoster()
        end
    end
end

-- Exportação/Alias para compatibilidade de nomenclatura em Core.lua
memberController = MemberController
