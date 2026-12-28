local addonName, addonTable = ...
local L = (_G.GM and _G.GM.L) or _G.L or setmetatable({}, { __index = function(_, k) return k end })

---@class IntroController
---@field private _introView IntroView
---@field private _memberService MemberService|nil
---@field private _guildRosterService GuildRosterService|nil
---@field private _settingsService SettingsService|nil
---@field private _syncService SyncService|nil
---@field private _eventFrame table|nil
IntroController = {}
IntroController.__index = IntroController

--- Obtém o timestamp sincronizado do servidor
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

--- Construtor do controlador de introdução e checagem de guilda.
---@param introView IntroView
---@param memberService MemberService|nil
---@param guildRosterService GuildRosterService|nil
---@param settingsService SettingsService|nil
---@param syncService SyncService|nil
---@return IntroController
function IntroController:new(introView, memberService, guildRosterService, settingsService, syncService)
    local instance = setmetatable({}, self)

    instance._introView = introView
    instance._memberService = memberService
    instance._guildRosterService = guildRosterService
    instance._settingsService = settingsService
    instance._syncService = syncService
    instance._hasCheckedOnLogin = false
    instance._rolePromptHandledThisSession = false
    instance._pendingRolePromptAfterTutorial = false
    instance._pendingRolePromptAfterCombat = false
    instance._waitingRosterForRolePrompt = false
    instance._birthdayAppliedThisSession = false

    instance:setupCallbacks()

    return instance
end

--- Configura as ações e eventos emitidos pela View.
function IntroController:setupCallbacks()
    local view = self._introView
    if not view then return end

    view:setOnCompleteCallback(function()
        self:onTutorialFinished()
    end)

    view:setOnSkipCallback(function()
        self:onTutorialSkipped()
    end)

    view:setOnBirthdaySubmittedCallback(function(bdayStr, isValid)
        self:onBirthdaySubmitted(bdayStr, isValid)
    end)

    view:setOnRoleSelectedCallback(function(role)
        self:onRoleSelected(role)
    end)

    view:setOnRoleDismissedCallback(function()
        self._rolePromptHandledThisSession = true
        self._waitingRosterForRolePrompt = false
        self._pendingRolePromptAfterCombat = false
        self._pendingRolePromptAfterTutorial = false
        self:maybeUnregisterRosterEvent()
    end)

    view:setOnOpenAuditCallback(function()
        if _G.GM and _G.GM.auditController then
            _G.GM.auditController:show()
        end
    end)

    view:setOnOpenLogsCallback(function()
        if _G.GM and _G.GM.logController then
            _G.GM.logController:show()
        end
    end)

    view:setOnOpenAgendaCallback(function()
        if _G.GM and _G.GM.agendaController then
            _G.GM.agendaController:show()
        end
    end)

    view:setOnOpenGroupsCallback(function()
        if _G.GM and _G.GM.groupController then
            _G.GM.groupController:show()
        end
    end)

    view:setOnOpenWorldMapCallback(function()
        if InCombatLockdown and InCombatLockdown() then return end
        if ToggleWorldMap then
            pcall(ToggleWorldMap)
        end
    end)

    view:setOnOpenSettingsCallback(function()
        if _G.GM and _G.GM.settingsController then
            _G.GM.settingsController:show()
        end
    end)
end

--- Resolve a entidade Member do jogador local prioritariamente por GUID (evita colisão de homônimos).
---@return Member|nil
function IntroController:getLocalPlayerMember()
    if not self._memberService then return nil end

    local myGUID = UnitGUID and UnitGUID("player")
    if myGUID and myGUID ~= "" and self._memberService.getMemberByGuid then
        local byGuid = self._memberService:getMemberByGuid(myGUID)
        if byGuid then
            return byGuid
        end
    end

    local resolvedName = nil
    if self._memberService.resolvePlayerFullName then
        resolvedName = self._memberService:resolvePlayerFullName()
    end
    if (not resolvedName or resolvedName == "") and UnitName then
        resolvedName = UnitName("player")
    end

    if resolvedName and resolvedName ~= "" then
        local byName = self._memberService:getMember(resolvedName)
        if byName then
            local mGuid = byName.getGuid and byName:getGuid()
            if not myGUID or myGUID == "" or not mGuid or mGuid == "" or mGuid == myGUID then
                return byName
            end
        end
    end

    return nil
end

--- Verifica se ainda é necessário manter GUILD_ROSTER_UPDATE registrado e desregistra assim que concluído.
function IntroController:maybeUnregisterRosterEvent()
    if not self._eventFrame then return end
    local needsRole = (self._waitingRosterForRolePrompt == true) and (not self._rolePromptHandledThisSession)
    local hasPersistedBday = (_G.GM_DB and _G.GM_DB.playerBirthday and _G.GM_DB.playerBirthday ~= "") and true or false
    local needsBday = hasPersistedBday and (not self._birthdayAppliedThisSession)

    if needsRole or needsBday then
        self._eventFrame:RegisterEvent("GUILD_ROSTER_UPDATE")
    else
        self._eventFrame:UnregisterEvent("GUILD_ROSTER_UPDATE")
    end
end

--- Aplica o aniversário do jogador local usando resolução prioritária por GUID, timestamp monotônico (+1) e shouldSync = true.
---@param bdayStr string
---@param forceOverwrite boolean|nil
---@return boolean @true se o membro local foi encontrado e o aniversário já está aplicado
function IntroController:applyPlayerBirthday(bdayStr, forceOverwrite)
    if not bdayStr or bdayStr == "" or not self._memberService then
        self._birthdayAppliedThisSession = true
        return true
    end

    local member = self:getLocalPlayerMember()
    if not member then
        self._birthdayAppliedThisSession = false
        return false
    end

    local currentBday = member:getBirthday() or ""
    if forceOverwrite or currentBday == "" then
        if currentBday ~= bdayStr then
            member:setBirthday(bdayStr)
            local nextTs = math.max(getCurrentTimestamp(), (member:getCustomDataTimestamp() or 0) + 1)
            member:setCustomDataTimestamp(nextTs)
            self._memberService:saveMember(member, true)
        end
    end

    self._birthdayAppliedThisSession = true
    return true
end

--- Salva e sincroniza a Role escolhida pelo jogador no popup de login.
---@param role string @"TANK", "HEALER" ou "DPS"
function IntroController:onRoleSelected(role)
    if type(role) ~= "string" then return end
    local cleanRole = role:upper():match("^%s*(.-)%s*$") or ""
    if cleanRole ~= "TANK" and cleanRole ~= "HEALER" and cleanRole ~= "DPS" then
        return
    end

    self._rolePromptHandledThisSession = true
    self._waitingRosterForRolePrompt = false
    self._pendingRolePromptAfterCombat = false
    self._pendingRolePromptAfterTutorial = false

    local member = self:getLocalPlayerMember()
    if not member and self._guildRosterService and self._guildRosterService.scanRoster then
        self._guildRosterService:scanRoster(true)
        member = self:getLocalPlayerMember()
    end

    if member and self._memberService then
        member:setRole(cleanRole)
        if member.setRolePendingLeaderConfirm then
            local isLeader = (IsGuildLeader and IsGuildLeader() == true) or false
            member:setRolePendingLeaderConfirm(not isLeader)
        end
        local nextTs = math.max(getCurrentTimestamp(), (member:getCustomDataTimestamp() or 0) + 1)
        member:setCustomDataTimestamp(nextTs)
        self._memberService:saveMember(member, true)

        if _G.GM and _G.GM.auditController and _G.GM.auditView and _G.GM.auditView.isShown and _G.GM.auditView:isShown() then
            _G.GM.auditController:refreshAudit(true)
        end
        if _G.GM and _G.GM.memberView and _G.GM.memberView.isShown and _G.GM.memberView:isShown()
            and _G.GM.memberView._currentMember == member and _G.GM.memberView.updateRoleButtonVisual then
            _G.GM.memberView:updateRoleButtonVisual(cleanRole)
        end
    end

    local curL = (_G.GM and _G.GM.L) or _G.L or L
    local roleDisplay = cleanRole
    if cleanRole == "TANK" then
        roleDisplay = "|cff4a90e2" .. (curL["ROLE_TANK"] or "Tank") .. "|r"
    elseif cleanRole == "HEALER" then
        roleDisplay = "|cff2ecc71" .. (curL["ROLE_HEALER"] or "Healer") .. "|r"
    elseif cleanRole == "DPS" then
        roleDisplay = "|cffe74c3c" .. (curL["ROLE_DPS"] or "DPS") .. "|r"
    end
    local fmt = curL["ROLE_PROMPT_SAVED_MSG"] or "Your role has been set to %s and synced with the guild!"
    print("|cff00ff00[GuildManager]|r " .. string.format(fmt, roleDisplay))
    self:maybeUnregisterRosterEvent()
end

--- Verifica se o jogador atual na guilda está sem Role definida e exibe o popup de escolha.
---@param forceShow boolean|nil @Se verdadeiro (ex: /gmrole), abre mesmo que já tenha sido dispensado ou já tenha Role
function IntroController:checkAndPromptPlayerRole(forceShow)
    if not self._introView then return end

    local inGuild = IsInGuild and (IsInGuild() == true) or false
    if not inGuild then
        self._introView:hideRolePrompt()
        if forceShow then
            local curL = (_G.GM and _G.GM.L) or _G.L or L
            print("|cffff9900[GuildManager]|r " .. (curL["ROLE_PROMPT_NO_GUILD"] or "You need to be in a guild to set your role."))
        end
        return
    end

    if not forceShow and self._rolePromptHandledThisSession then
        return
    end

    if InCombatLockdown and InCombatLockdown() then
        self._pendingRolePromptAfterCombat = true
        return
    end

    if not forceShow and self._introView:isShown() then
        self._pendingRolePromptAfterTutorial = true
        return
    end

    local member = self:getLocalPlayerMember()
    if not member and self._guildRosterService and self._guildRosterService.scanRoster then
        self._guildRosterService:scanRoster()
        member = self:getLocalPlayerMember()
    end

    if not member then
        if not forceShow then
            -- Roster ainda não carregou do servidor; aguarda próximo GUILD_ROSTER_UPDATE
            self._waitingRosterForRolePrompt = true
            self:maybeUnregisterRosterEvent()
            return
        end
    end

    local currentRole = member and member.getRole and (member:getRole() or "") or ""
    if not forceShow and currentRole ~= "" then
        self._rolePromptHandledThisSession = true
        self._waitingRosterForRolePrompt = false
        self._introView:hideRolePrompt()
        self:maybeUnregisterRosterEvent()
        return
    end

    self._waitingRosterForRolePrompt = false
    self:maybeUnregisterRosterEvent()
    local displayName = (member and member:getName() and member:getName() ~= "") and member:getName()
        or (self._memberService and self._memberService.resolvePlayerFullName and self._memberService:resolvePlayerFullName())
        or (UnitName and UnitName("player")) or ""
    local classToken = (member and member.getClass and member:getClass()) or nil
    if (not classToken or classToken == "") and UnitClass then
        local _, token = UnitClass("player")
        classToken = token
    end

    self._introView:showRolePrompt(displayName, classToken)
end

--- Disparado ao salvar ou submeter uma data de aniversário no tutorial.
---@param bdayStr string
---@param isValid boolean
function IntroController:onBirthdaySubmitted(bdayStr, isValid)
    if not isValid or not bdayStr or bdayStr == "" then return end

    -- 1. Salva no banco raiz SavedVariables
    if _G.GM_DB then
        _G.GM_DB.playerBirthday = bdayStr
        if _G.GM_DB.settings then
            _G.GM_DB.settings.playerBirthday = bdayStr
        end
    end

    -- 2. Salva na entidade Member do jogador local (por GUID, timestamp monotônico e shouldSync = true)
    self:applyPlayerBirthday(bdayStr, true)
    self:maybeUnregisterRosterEvent()

    local curL = (_G.GM and _G.GM.L) or _G.L or L
    local msg = string.format(curL["INTRO_STEP8_BDAY_SAVED"] or curL["INTRO_STEP5_BDAY_SAVED"] or "Birthday saved: %s", bdayStr)
    print("|cff00ff00[GuildManager]|r " .. msg)
end

--- Disparado ao concluir todos os passos do tutorial.
function IntroController:onTutorialFinished()
    if _G.GM_DB then
        _G.GM_DB.introCompleted = true
        _G.GM_DB.tutorialCompleted = true
    end

    local curL = (_G.GM and _G.GM.L) or _G.L or L
    local msg = curL["INTRO_TUTORIAL_COMPLETED_MSG"] or "Tutorial completed successfully! Type /gm to begin."
    print("|cff00ff00[GuildManager]|r " .. msg)

    if self._pendingRolePromptAfterTutorial then
        self._pendingRolePromptAfterTutorial = false
        self:checkAndPromptPlayerRole(false)
    end
end

--- Disparado ao pular o tutorial.
function IntroController:onTutorialSkipped()
    if _G.GM_DB then
        _G.GM_DB.introCompleted = true
        _G.GM_DB.tutorialCompleted = true
    end

    local curL = (_G.GM and _G.GM.L) or _G.L or L
    local hint = curL["INTRO_REOPEN_HINT"] or "You can revisit this tutorial anytime by typing |cffffff00/gmtutorial|r or in Addon Settings."
    print("|cff00ff00[GuildManager]|r " .. hint)

    if self._pendingRolePromptAfterTutorial then
        self._pendingRolePromptAfterTutorial = false
        self:checkAndPromptPlayerRole(false)
    end
end

--- Verifica se o jogador está em guilda e se deve exibir a introdução ou o aviso de sem guilda.
---@param allowNoGuildDialog boolean|nil @Controla se o popup "Sem Guilda" pode ser aberto nesta verificação
function IntroController:checkGuildAndIntroStatus(allowNoGuildDialog)
    local inGuild = false
    if IsInGuild then
        inGuild = (IsInGuild() == true)
    end

    self._lastKnownInGuild = inGuild

    if not inGuild then
        -- O jogador não está em guilda: fecha o tutorial/role prompt e exibe o aviso apenas se permitido (login/reload inicial ou saída de guilda)
        if self._introView then
            self._introView:hide()
            self._introView:hideRolePrompt()
            if allowNoGuildDialog ~= false and not self._noGuildDialogShownThisSession then
                self._noGuildDialogShownThisSession = true
                self._introView:showNoGuildDialog()
            end
        end
        return
    end

    -- O jogador está em guilda: libera flag de aviso para eventual saída futura e fecha o diálogo caso estivesse aberto
    self._noGuildDialogShownThisSession = false
    if self._introView then
        self._introView:hideNoGuildDialog()
    end

    -- Aplica aniversário persistido ao Member local (por GUID, timestamp monotônico e shouldSync = true)
    if _G.GM_DB and _G.GM_DB.playerBirthday and _G.GM_DB.playerBirthday ~= "" then
        self:applyPlayerBirthday(_G.GM_DB.playerBirthday, false)
    else
        self._birthdayAppliedThisSession = true
    end

    -- Verifica se o jogador já viu/completou o tutorial alguma vez
    local alreadySeen = false
    if _G.GM_DB then
        if _G.GM_DB.introCompleted == true or _G.GM_DB.tutorialCompleted == true or _G.GM_DB.hasSeenIntro == true then
            alreadySeen = true
        end
    end

    -- Se nunca viu o tutorial, exibe a apresentação guiada!
    if not alreadySeen and self._introView then
        self._pendingRolePromptAfterTutorial = true
        self._introView:show()
    else
        self:checkAndPromptPlayerRole(false)
    end
    self:maybeUnregisterRosterEvent()
end

--- Exibe a apresentação/tutorial guiado a qualquer momento, mesmo que já concluído.
---@param isReset boolean|nil @Se verdadeiro, reinicia também o status de conclusão no banco
function IntroController:showTutorial(isReset)
    if isReset and _G.GM_DB then
        _G.GM_DB.introCompleted = false
        _G.GM_DB.tutorialCompleted = false
        _G.GM_DB.hasSeenIntro = false
    end

    if self._introView then
        self._introView:show()
        if self._introView.goToStep then
            self._introView:goToStep(1)
        end
    end

    local curL = (_G.GM and _G.GM.L) or _G.L or L
    local msg = curL["INTRO_REOPENED_MSG"] or "Guild Presentation reopened! You can view it anytime with /gmtutorial."
    print("|cff00ff00[GuildManager]|r " .. msg)
end

--- Registra comandos de barra (slash commands) e ouvintes de login e eventos de guilda.
function IntroController:initHooks()
    SLASH_GUILDMANAGER_INTRO1 = "/gmtutorial"
    SLASH_GUILDMANAGER_INTRO2 = "/gmintro"
    SlashCmdList["GUILDMANAGER_INTRO"] = function(msg)
        local arg = (msg or ""):lower():match("^%s*(.-)%s*$")
        local isReset = (arg == "reset" or arg == "reiniciar" or arg == "limpar")
        self:showTutorial(isReset)
    end

    SLASH_GUILDMANAGER_INTRO_RESET1 = "/gmtutorialreset"
    SlashCmdList["GUILDMANAGER_INTRO_RESET"] = function()
        self:showTutorial(true)
    end

    SLASH_GUILDMANAGER_ROLE1 = "/gmrole"
    SlashCmdList["GUILDMANAGER_ROLE"] = function()
        self:checkAndPromptPlayerRole(true)
    end

    if not self._eventFrame then
        local eventFrame = CreateFrame("Frame")
        eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
        eventFrame:RegisterEvent("PLAYER_GUILD_UPDATE")
        eventFrame:RegisterEvent("GUILD_ROSTER_UPDATE")
        eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")

        eventFrame:SetScript("OnEvent", function(_, event, arg1, arg2)
            if event == "PLAYER_ENTERING_WORLD" then
                local isInitialLogin = (arg1 == true)
                local isReloadingUi = (arg2 == true)
                -- Executa verificação de login/popup "Sem Guilda" apenas no login/reload inicial (não em portais/loading screens)
                if self._hasCheckedOnLogin then
                    return
                end
                if arg1 ~= nil and arg2 ~= nil and not (isInitialLogin or isReloadingUi) then
                    return
                end
                self._hasCheckedOnLogin = true

                -- Aguarda brevemente para que o cliente do WoW receba a confirmação de guilda do servidor
                if C_Timer and C_Timer.After then
                    C_Timer.After(2.5, function()
                        self:checkGuildAndIntroStatus(true)
                    end)
                else
                    self:checkGuildAndIntroStatus(true)
                end
            elseif event == "PLAYER_GUILD_UPDATE" then
                -- Ignora eventos de outros jogadores
                if arg1 and arg1 ~= "player" then
                    return
                end
                -- Disparado quando o jogador entra ou sai de uma guilda
                local wasInGuild = self._lastKnownInGuild
                local nowInGuild = (IsInGuild and IsInGuild() == true) or false
                if wasInGuild == false and not nowInGuild then
                    -- Continua sem guilda: não reabre o popup dispensado
                    return
                end
                self._birthdayAppliedThisSession = false
                local justLeftGuild = (wasInGuild == true and not nowInGuild)
                if C_Timer and C_Timer.After then
                    C_Timer.After(1.0, function()
                        self:checkGuildAndIntroStatus(justLeftGuild)
                    end)
                else
                    self:checkGuildAndIntroStatus(justLeftGuild)
                end
            elseif event == "PLAYER_REGEN_ENABLED" then
                if self._pendingRolePromptAfterCombat then
                    self._pendingRolePromptAfterCombat = false
                    self:checkAndPromptPlayerRole(false)
                end
                if not self._birthdayAppliedThisSession and _G.GM_DB and _G.GM_DB.playerBirthday and _G.GM_DB.playerBirthday ~= "" then
                    self:applyPlayerBirthday(_G.GM_DB.playerBirthday, false)
                    self:maybeUnregisterRosterEvent()
                end
            elseif event == "GUILD_ROSTER_UPDATE" then
                if InCombatLockdown and InCombatLockdown() then
                    return
                end
                -- Se estava aguardando o roster inicial carregar para verificar a Role do jogador
                if self._waitingRosterForRolePrompt and not self._rolePromptHandledThisSession then
                    self:checkAndPromptPlayerRole(false)
                end
                -- Sincroniza aniversário do jogador local (por GUID) se persistido antes do primeiro scan do roster
                if not self._birthdayAppliedThisSession and _G.GM_DB and _G.GM_DB.playerBirthday and _G.GM_DB.playerBirthday ~= "" then
                    self:applyPlayerBirthday(_G.GM_DB.playerBirthday, false)
                end
                self:maybeUnregisterRosterEvent()
            end
        end)

        self._eventFrame = eventFrame
    end
end

--- Exibe a introdução manualmente.
function IntroController:show()
    self:showTutorial(false)
end

--- Oculta a introdução.
function IntroController:hide()
    if self._introView then
        self._introView:hide()
    end
end

_G.IntroController = IntroController
