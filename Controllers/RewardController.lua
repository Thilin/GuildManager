---@class RewardController
---@field private _rewardService RewardService
---@field private _rewardView RewardView
RewardController = {}
RewardController.__index = RewardController

--- Construtor do controlador de Rewards (Dashboard + Configuração).
---@param rewardService RewardService
---@param rewardView RewardView
---@return RewardController
function RewardController:new(rewardService, rewardView)
    local instance = setmetatable({}, self)
    instance._rewardService = rewardService
    instance._rewardView = rewardView
    return instance
end

function RewardController:initHooks()
    if self._hooksInitialized then return end
    self._hooksInitialized = true

    if self._rewardView then
        self._rewardView:setOnRefreshCallback(function()
            self:refresh()
        end)

        self._rewardView:setOnCreateItemCallback(function(name, itemType, value, desc)
            local item, err = self._rewardService:createItem(name, itemType, value, desc)
            if item then
                return true, nil
            end
            return false, err
        end)

        self._rewardView:setOnUpdateItemCallback(function(id, name, itemType, value, desc)
            local item, err = self._rewardService:updateItem(id, name, itemType, value, desc)
            if item then
                return true, nil
            end
            return false, err
        end)

        self._rewardView:setOnDeleteItemCallback(function(id)
            self._rewardService:deleteItem(id)
        end)

        self._rewardView:setOnMemberClickCallback(function(memberOrName)
            local member = memberOrName
            if type(memberOrName) == "string" and _G.GM and _G.GM.memberService and _G.GM.memberService.getMember then
                member = _G.GM.memberService:getMember(memberOrName)
            end
            if member and type(member) == "table" and _G.GM and _G.GM.memberView and _G.GM.memberView.showMember then
                _G.GM.memberView:showMember(member, true)
                if _G.GM.memberView.switchTab then
                    _G.GM.memberView:switchTab("REWARDS")
                end
            end
        end)
    end

    -- Atualiza Views abertas sempre que o catálogo ou os multiplicadores mudarem (coalescido para evitar lag em rajadas P2P)
    if self._rewardService and self._rewardService.addListener then
        self._rewardService:addListener(function()
            if self._rewardView and self._rewardView:isShown() then
                if C_Timer and C_Timer.After then
                    if not self._pendingViewRefresh then
                        self._pendingViewRefresh = true
                        C_Timer.After(0.12, function()
                            self._pendingViewRefresh = false
                            if self._rewardView and self._rewardView:isShown() then
                                self:refresh()
                            end
                        end)
                    end
                else
                    self:refresh()
                end
            end
            if _G.GM and _G.GM.memberView and _G.GM.memberView.isShown and _G.GM.memberView:isShown()
                and _G.GM.memberView.refreshRewardsTab then
                _G.GM.memberView:refreshRewardsTab()
            end
        end)
    end

    if _G.GM and _G.GM.guildQuestService and _G.GM.guildQuestService.addListener then
        _G.GM.guildQuestService:addListener(function()
            if self._rewardView and self._rewardView:isShown() then
                if C_Timer and C_Timer.After then
                    if not self._pendingGqRefresh then
                        self._pendingGqRefresh = true
                        C_Timer.After(0.20, function()
                            self._pendingGqRefresh = false
                            if self._rewardView and self._rewardView:isShown() then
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

    SLASH_GUILDMANAGER_REWARDS1 = "/gmrewards"
    SLASH_GUILDMANAGER_REWARDS2 = "/gmrecompensas"
    SlashCmdList["GUILDMANAGER_REWARDS"] = function(msg)
        local arg = (msg or ""):lower():match("^%s*(.-)%s*$")
        if arg == "config" or arg == "cfg" then
            self:show("CONFIG")
        elseif arg == "dash" or arg == "dashboard" then
            self:show("DASHBOARD")
        elseif arg == "hist" or arg == "history" or arg == "historico" then
            self:show("HISTORY")
        elseif arg == "quests" or arg == "quest" or arg == "gq" then
            self:show("GROUP_QUESTS")
        else
            self:toggle()
        end
    end

    SLASH_GUILDMANAGER_REWARDSDASH1 = "/gmrewardsdash"
    SlashCmdList["GUILDMANAGER_REWARDSDASH"] = function()
        self:show("DASHBOARD")
    end

    SLASH_GUILDMANAGER_REWARDSHIST1 = "/gmrewardshist"
    SlashCmdList["GUILDMANAGER_REWARDSHIST"] = function()
        self:show("HISTORY")
    end
end

--- Verifica se o jogador local é Líder ou Oficial da Guilda (únicos com acesso à janela de Rewards).
---@return boolean
function RewardController:canAccessRewards()
    if self._rewardService and self._rewardService.canManageRewards then
        return self._rewardService:canManageRewards() == true
    end
    if _G.GM and _G.GM.canAccessLogs then
        return _G.GM.canAccessLogs() == true
    end
    return false
end

--- Notifica o usuário quando o acesso à janela de Rewards é negado.
function RewardController:notifyAccessDenied()
    local curL = (_G.GM and _G.GM.L) or _G.L or {}
    local msg = curL["REWARDS_OFFICER_ONLY_ACCESS"] or curL["REWARDS_ERR_OFFICER_ONLY"] or "Apenas Oficiais ou o Líder da Guilda têm acesso à janela de Rewards."
    if print then
        print("|cffff4444[GuildManager]|r " .. msg)
    end
end

function RewardController:refresh()
    if not self._rewardService or not self._rewardView then return end
    if not self:canAccessRewards() then
        self:hide()
        return
    end
    local items = self._rewardService:getAllItems()
    local canManage = true
    local activeTab = self._rewardView.getActiveSubTab and self._rewardView:getActiveSubTab() or "DASHBOARD"
    local dashData = nil
    local historyList = nil
    local groupQuestsData = nil
    if activeTab == "DASHBOARD" and self._rewardService.getDashboardData then
        dashData = self._rewardService:getDashboardData()
    elseif activeTab == "HISTORY" and self._rewardService.getHistory then
        historyList = self._rewardService:getHistory()
    elseif activeTab == "GROUP_QUESTS" and _G.GM and _G.GM.guildQuestService and _G.GM.guildQuestService.getDashboardData then
        local days = self._rewardView.getSelectedGroupQuestsPeriodDays and self._rewardView:getSelectedGroupQuestsPeriodDays() or 0
        groupQuestsData = _G.GM.guildQuestService:getDashboardData(days)
    end
    self._rewardView:setData(items, canManage, dashData, historyList, groupQuestsData)
end

---@param subTab string|nil @"DASHBOARD"|"CONFIG"|"HISTORY"
function RewardController:show(subTab)
    if not self._rewardView then return end
    if not self:canAccessRewards() then
        self._rewardView:hide()
        self:notifyAccessDenied()
        return
    end
    if subTab and self._rewardView.switchSubTab then
        self._rewardView:switchSubTab(subTab, true)
    end
    self._rewardView:show()
end

function RewardController:hide()
    if self._rewardView then
        self._rewardView:hide()
    end
end

function RewardController:toggle()
    if self._rewardView and self._rewardView:isShown() then
        self:hide()
    else
        self:show()
    end
end

_G.RewardController = RewardController
