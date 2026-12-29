---@class GuildBankController
---@field private _guildBankService GuildBankService
---@field private _guildBankView GuildBankView
---@field private _memberService MemberService|nil
GuildBankController = {}
GuildBankController.__index = GuildBankController

--- Construtor do controlador do Banco da Guilda (Foto + Históricos).
---@param guildBankService GuildBankService
---@param guildBankView GuildBankView
---@param memberService MemberService|nil
---@return GuildBankController
function GuildBankController:new(guildBankService, guildBankView, memberService)
    local instance = setmetatable({}, self)
    instance._guildBankService = guildBankService
    instance._guildBankView = guildBankView
    instance._memberService = memberService
    instance._hooksInitialized = false
    instance._lastSyncReqMono = 0
    return instance
end

function GuildBankController:initHooks()
    if self._hooksInitialized then return end
    self._hooksInitialized = true

    if self._guildBankView then
        self._guildBankView:setOnRefreshCallback(function()
            self:refresh()
        end)

        self._guildBankView:setOnRequestSyncCallback(function()
            local nowMono = (GetTime and GetTime()) or 0
            if (nowMono - (self._lastSyncReqMono or 0)) < 15.0 then
                return
            end
            self._lastSyncReqMono = nowMono
            if _G.GM and _G.GM.syncService and _G.GM.syncService.requestGuildBankSync then
                _G.GM.syncService:requestGuildBankSync(false)
                local curL = (_G.GM and _G.GM.L) or _G.L or {}
                local msg = curL["GUILDBANK_SYNC_REQUESTED"] or "Solicitação de foto mais recente do Banco da Guilda enviada aos membros online."
                if print then print("|cff00ccff[GuildManager]|r " .. msg) end
            end
        end)
    end

    local function scheduleCoalescedRefresh()
        if not (self._guildBankView and self._guildBankView:isShown()) then return end
        if C_Timer and C_Timer.After then
            if self._pendingRefresh then return end
            self._pendingRefresh = true
            C_Timer.After(0.25, function()
                self._pendingRefresh = false
                if self._guildBankView and self._guildBankView:isShown() then
                    self:refresh()
                end
            end)
        else
            self:refresh()
        end
    end

    if self._guildBankService and self._guildBankService.addListener then
        self._guildBankService:addListener(function()
            scheduleCoalescedRefresh()
        end)
    end

    -- Atualiza automaticamente ícones/nomes quando o cliente WoW termina de baixar dados de itens sincronizados
    -- (registrado APENAS enquanto a janela do Banco da Guilda está aberta, evitando overhead global em combate)
    if not self._itemCacheFrame then
        local f = CreateFrame("Frame")
        f:SetScript("OnEvent", function()
            if self._guildBankView and self._guildBankView:isShown() then
                scheduleCoalescedRefresh()
            end
        end)
        self._itemCacheFrame = f
        self._bankFrameHooked = false
        self:_ensureBankFrameHook()
    end

    SLASH_GUILDMANAGER_BANK1 = "/gmbanco"
    SLASH_GUILDMANAGER_BANK2 = "/gmbank"
    SLASH_GUILDMANAGER_BANK3 = "/gmguildbank"
    SlashCmdList["GUILDMANAGER_BANK"] = function(msg)
        local arg = (msg or ""):lower():match("^%s*(.-)%s*$")
        if arg == "itens" or arg == "items" then
            self:show("ITEMS")
        elseif arg == "log" or arg == "historico" or arg == "itemlog" then
            self:show("ITEM_LOG")
        elseif arg == "dinheiro" or arg == "gold" or arg == "money" then
            self:show("MONEY_LOG")
        else
            self:toggle()
        end
    end
end

function GuildBankController:refresh()
    if not self._guildBankService or not self._guildBankView then return end
    local snap = self._guildBankService:getSnapshot()
    self._guildBankView:setSnapshot(snap)
end

function GuildBankController:_ensureBankFrameHook()
    if self._bankFrameHooked or not self._itemCacheFrame then return end
    local bankFrame = self._guildBankView and self._guildBankView.getFrame and self._guildBankView:getFrame()
    if bankFrame and bankFrame.HookScript then
        self._bankFrameHooked = true
        local f = self._itemCacheFrame
        bankFrame:HookScript("OnShow", function()
            pcall(f.RegisterEvent, f, "GET_ITEM_INFO_RECEIVED")
        end)
        bankFrame:HookScript("OnHide", function()
            pcall(f.UnregisterEvent, f, "GET_ITEM_INFO_RECEIVED")
        end)
        if bankFrame:IsShown() then
            pcall(f.RegisterEvent, f, "GET_ITEM_INFO_RECEIVED")
        end
    end
end

---@param subTab string|nil @"ITEMS"|"ITEM_LOG"|"MONEY_LOG"
function GuildBankController:show(subTab)
    if not self._guildBankView then return end
    if subTab and self._guildBankView.switchSubTab then
        self._guildBankView:switchSubTab(subTab, true)
    end
    self._guildBankView:show()
    self:_ensureBankFrameHook()
end

function GuildBankController:hide()
    if self._guildBankView then
        self._guildBankView:hide()
    end
end

function GuildBankController:toggle()
    if self._guildBankView and self._guildBankView:isShown() then
        self:hide()
    else
        self:show()
    end
end

_G.GuildBankController = GuildBankController
