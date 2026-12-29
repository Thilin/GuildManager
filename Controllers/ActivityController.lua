---@class ActivityController
---@field private _activityService ActivityService
---@field private _activityView ActivityView
---@field private _guildRosterService GuildRosterService|nil
ActivityController = {}
ActivityController.__index = ActivityController

--- Construtor do controlador da Dashboard de Atividades da Guilda.
---@param activityService ActivityService
---@param activityView ActivityView
---@param guildRosterService GuildRosterService|nil
---@return ActivityController
function ActivityController:new(activityService, activityView, guildRosterService)
    local instance = setmetatable({}, self)
    instance._activityService = activityService
    instance._activityView = activityView
    instance._guildRosterService = guildRosterService
    instance._hooksInitialized = false
    instance._initialVerifyScheduled = false
    return instance
end

function ActivityController:initHooks()
    if self._hooksInitialized then return end
    self._hooksInitialized = true

    if self._activityView then
        self._activityView:setOnRefreshCallback(function(periodDays)
            self:refresh(periodDays)
        end)

        self._activityView:setOnVerifyAddonCallback(function()
            if not self:canAccessActivity() or not self._activityService then return end
            local count = self._activityService:verifyOnlineRegisteredMembers() or 0
            local curL = (_G.GM and _G.GM.L) or _G.L or {}
            if count > 0 then
                local fmt = curL["ACTIVITY_ADDON_VERIFY_SENT_FMT"] or "Verificando %d membro(s) online registrado(s)... O resultado aparecerá em até 15s."
                if print then print("|cff00ccff[GuildManager]|r " .. string.format(fmt, count)) end
            else
                local msg = curL["ACTIVITY_ADDON_VERIFY_ALL_OK"] or "Todos os membros registrados online já responderam com o addon ativo."
                if print then print("|cff2ecc71[GuildManager]|r " .. msg) end
            end
            self:refresh()
        end)

        self._activityView:setOnMemberClickCallback(function(memberOrName)
            local member = memberOrName
            if type(memberOrName) == "string" and _G.GM and _G.GM.memberService and _G.GM.memberService.getMember then
                member = _G.GM.memberService:getMember(memberOrName)
            end
            if member and type(member) == "table" and _G.GM and _G.GM.memberView and _G.GM.memberView.showMember then
                _G.GM.memberView:showMember(member, true)
                if _G.GM.memberView.switchTab then
                    _G.GM.memberView:switchTab("PROFILE")
                end
            end
        end)
    end

    if self._activityService and self._activityService.addListener then
        self._activityService:addListener(function()
            if self._activityView and self._activityView:isShown() then
                if C_Timer and C_Timer.After then
                    if not self._pendingListenerRefresh then
                        self._pendingListenerRefresh = true
                        C_Timer.After(0.20, function()
                            self._pendingListenerRefresh = false
                            if self._activityView and self._activityView:isShown() then
                                self:refresh()
                            end
                        end)
                    end
                else
                    self:refresh()
                end
            end
        end)
    end

    if _G.GM and _G.GM.guildQuestService and _G.GM.guildQuestService.addListener then
        _G.GM.guildQuestService:addListener(function()
            if self._activityView and self._activityView:isShown()
                and self._activityView.getActiveSubTab
                and self._activityView:getActiveSubTab() == "GROUP_QUESTS" then
                if C_Timer and C_Timer.After then
                    if not self._pendingGqRefresh then
                        self._pendingGqRefresh = true
                        C_Timer.After(0.20, function()
                            self._pendingGqRefresh = false
                            if self._activityView and self._activityView:isShown()
                                and self._activityView:getActiveSubTab() == "GROUP_QUESTS" then
                                self:refresh()
                            end
                        end)
                    end
                else
                    self:refresh()
                end
            end
        end)
    end

    if not self._eventFrame then
        local eventFrame = CreateFrame("Frame")
        eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
        eventFrame:RegisterEvent("PLAYER_GUILD_UPDATE")
        eventFrame:RegisterEvent("GUILD_ROSTER_UPDATE")
        eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
        eventFrame:SetScript("OnEvent", function(_, event, ...)
            if event == "PLAYER_ENTERING_WORLD" then
                local inInstance = (IsInInstance and IsInInstance()) or false
                if inInstance then
                    self._wasInInstance = true
                    self._pendingInitialVerifyAfterCombat = true
                    return
                end
                local exitedInstance = (self._wasInInstance == true)
                self._wasInInstance = false
                if not exitedInstance and self._activityService and self._activityService.recordLocalPlayerActive then
                    self._activityService:recordLocalPlayerActive()
                end
                if not self._initialVerifyScheduled and C_Timer and C_Timer.After then
                    self._initialVerifyScheduled = true
                    C_Timer.After(35.0, function()
                        if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                            self._pendingInitialVerifyAfterCombat = true
                            return
                        end
                        if IsInGuild and IsInGuild() and self._activityService then
                            self._activityService:onGuildRosterUpdate()
                            self._activityService:verifyOnlineRegisteredMembers()
                        end
                    end)
                elseif self._pendingInitialVerifyAfterCombat or (self._activityService and self._activityService._pendingVerifyAfterCombat) then
                    self._pendingInitialVerifyAfterCombat = false
                    if self._activityService then
                        self._activityService._pendingVerifyAfterCombat = false
                    end
                    self._postInstanceActToken = (self._postInstanceActToken or 0) + 1
                    local tok = self._postInstanceActToken
                    if C_Timer and C_Timer.After then
                        -- Folga ampla pós-instância: t = 35s (longe do loading e dos outros serviços)
                        C_Timer.After(35.0, function()
                            if self._postInstanceActToken ~= tok then return end
                            if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                                self._pendingInitialVerifyAfterCombat = true
                                return
                            end
                            if IsInGuild and IsInGuild() and self._activityService then
                                self._activityService:onGuildRosterUpdate()
                                self._activityService:verifyOnlineRegisteredMembers()
                            end
                        end)
                    end
                end
            elseif event == "PLAYER_REGEN_ENABLED" then
                if IsInInstance and IsInInstance() then
                    return
                end
                local needVerify = self._pendingInitialVerifyAfterCombat
                    or (self._activityService and self._activityService._pendingVerifyAfterCombat)
                if needVerify then
                    self._pendingInitialVerifyAfterCombat = false
                    if self._activityService then
                        self._activityService._pendingVerifyAfterCombat = false
                    end
                    local runPostCombatVerify = function()
                        if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                            self._pendingInitialVerifyAfterCombat = true
                            return
                        end
                        if IsInGuild and IsInGuild() and self._activityService then
                            self._activityService:onGuildRosterUpdate()
                            self._activityService:verifyOnlineRegisteredMembers()
                        end
                    end
                    if C_Timer and C_Timer.After then
                        C_Timer.After(6.0, runPostCombatVerify)
                    else
                        runPostCombatVerify()
                    end
                end
            elseif event == "GUILD_ROSTER_UPDATE" then
                if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                    return
                end
                if self._activityService and self._activityService.onGuildRosterUpdate then
                    if C_Timer and C_Timer.After then
                        if not self._rosterUpdateDebounced then
                            self._rosterUpdateDebounced = true
                            C_Timer.After(1.0, function()
                                self._rosterUpdateDebounced = false
                                if not ((InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance())) then
                                    self._activityService:onGuildRosterUpdate()
                                end
                            end)
                        end
                    else
                        self._activityService:onGuildRosterUpdate()
                    end
                end
            elseif event == "PLAYER_GUILD_UPDATE" then
                local unitArg = ...
                if unitArg and unitArg ~= "player" then return end
                if self._activityView and self._activityView:isShown() then
                    if not self:canAccessActivity() then
                        self:hide()
                        return
                    end
                    if C_Timer and C_Timer.After then
                        if not self._pendingRefresh then
                            self._pendingRefresh = true
                            C_Timer.After(0.5, function()
                                self._pendingRefresh = false
                                if self._activityView and self._activityView:isShown() then
                                    self:refresh()
                                end
                            end)
                        end
                    else
                        self:refresh()
                    end
                end
            end
        end)
        self._eventFrame = eventFrame
    end

    SLASH_GUILDMANAGER_ACTIVITY1 = "/gmatividade"
    SLASH_GUILDMANAGER_ACTIVITY2 = "/gmactivity"
    SLASH_GUILDMANAGER_ACTIVITY3 = "/gmrecrutamento"
    SLASH_GUILDMANAGER_ACTIVITY4 = "/gmaddonuso"
    SLASH_GUILDMANAGER_ACTIVITY5 = "/gmmasmorras"
    SLASH_GUILDMANAGER_ACTIVITY6 = "/gmdungeons"
    SLASH_GUILDMANAGER_ACTIVITY7 = "/gmquests"
    SLASH_GUILDMANAGER_ACTIVITY8 = "/gmgrupoquests"
    SlashCmdList["GUILDMANAGER_ACTIVITY"] = function(msg)
        local arg = (msg or ""):lower():match("^%s*(.-)%s*$")
        if arg == "addon" or arg == "uso" or arg == "usage" then
            self:show("ADDON_USAGE")
        elseif arg == "masmorras" or arg == "masmorra" or arg == "dungeons" or arg == "dungeon" or arg == "dg" then
            self:show("DUNGEONS")
        elseif arg == "quests" or arg == "quest" or arg == "gq" then
            self:show("GROUP_QUESTS")
        elseif arg == "rec" or arg == "recrutamento" or arg == "recruitment" then
            self:show("RECRUITMENT")
        else
            self:toggle()
        end
    end
end

--- Verifica se o jogador local é Oficial ou Líder da Guilda (únicos com acesso à Dashboard de Atividades).
---@return boolean
function ActivityController:canAccessActivity()
    if self._activityService and self._activityService.canAccessActivity then
        return self._activityService:canAccessActivity() == true
    end
    if _G.GM and _G.GM.canAccessLogs then
        return _G.GM.canAccessLogs() == true
    end
    return false
end

--- Notifica no chat quando um membro sem permissão tenta abrir a tela de Atividades.
function ActivityController:notifyAccessDenied()
    local curL = (_G.GM and _G.GM.L) or _G.L or {}
    local msg = curL["ACTIVITY_OFFICER_ONLY_ACCESS"] or "Apenas Oficiais ou o Líder da Guilda têm acesso à Dashboard de Atividades."
    if print then
        print("|cffff4444[GuildManager]|r " .. msg)
    end
end

---@param periodDays number|nil
function ActivityController:refresh(periodDays)
    if not self._activityService or not self._activityView then return end
    if not self:canAccessActivity() then
        self:hide()
        return
    end
    local activeTab = self._activityView.getActiveSubTab and self._activityView:getActiveSubTab() or "RECRUITMENT"
    if activeTab == "ADDON_USAGE" then
        local addonData = self._activityService:getAddonUsageDashboardData()
        self._activityView:setAddonUsageData(addonData)
    elseif activeTab == "DUNGEONS" then
        local days = periodDays
        if days == nil and self._activityView.getSelectedDungeonPeriodDays then
            days = self._activityView:getSelectedDungeonPeriodDays()
        end
        local dgData = self._activityService:getDungeonDashboardData(days)
        self._activityView:setDungeonData(dgData)
    elseif activeTab == "GROUP_QUESTS" then
        local days = periodDays
        if days == nil and self._activityView.getSelectedGroupQuestsPeriodDays then
            days = self._activityView:getSelectedGroupQuestsPeriodDays()
        end
        local gqData = nil
        if _G.GM and _G.GM.guildQuestService and _G.GM.guildQuestService.getDashboardData then
            gqData = _G.GM.guildQuestService:getDashboardData(days)
        end
        self._activityView:setGroupQuestsData(gqData)
    else
        local days = periodDays
        if days == nil and self._activityView.getSelectedPeriodDays then
            days = self._activityView:getSelectedPeriodDays()
        end
        local recData = self._activityService:getRecruitmentDashboardData(days)
        self._activityView:setRecruitmentData(recData)
    end
end

---@param subTab string|nil @"RECRUITMENT"|"ADDON_USAGE"|"DUNGEONS"|"GROUP_QUESTS"|"GRUDGEKEEPER"
function ActivityController:show(subTab)
    if not self._activityView then return end
    if not self:canAccessActivity() then
        self._activityView:hide()
        self:notifyAccessDenied()
        return
    end
    if subTab and self._activityView.switchSubTab then
        self._activityView:switchSubTab(subTab, true)
    end
    self._activityView:show()
end

function ActivityController:hide()
    if self._activityView then
        self._activityView:hide()
    end
end

function ActivityController:toggle()
    if self._activityView and self._activityView:isShown() then
        self:hide()
    else
        self:show()
    end
end

_G.ActivityController = ActivityController
