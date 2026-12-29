local addonName = ...
local L = (_G.GM and _G.GM.L) or _G.L or setmetatable({}, { __index = function(_, k) return k end })

---@class GuildBankView
GuildBankView = {}
GuildBankView.__index = GuildBankView

local DIALOG_BACKDROP = {
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true,
    tileSize = 32,
    edgeSize = 32,
    insets = { left = 11, right = 12, top = 12, bottom = 11 },
}

local CONTAINER_BACKDROP = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true,
    tileSize = 16,
    edgeSize = 14,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

local SUB_CONTAINER_BACKDROP = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true,
    tileSize = 16,
    edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

local PALETTE = {
    FRAME_BG = { 0.055, 0.035, 0.015, 0.96 },
    FRAME_BORDER = { 1.0, 0.68, 0.22, 1.0 },
    INSET_BG = { 0.035, 0.022, 0.010, 0.88 },
    INSET_BORDER = { 0.71, 0.49, 0.16, 0.95 },
    SEPARATOR = { 0.58, 0.37, 0.11, 0.90 },
    SUB_BOX_BG = { 0.022, 0.014, 0.006, 0.85 },
    SUB_BOX_BORDER = { 0.62, 0.41, 0.13, 0.90 },
    FOCUS_BG = { 0.065, 0.045, 0.020, 0.96 },
    FOCUS_BORDER = { 0.95, 0.70, 0.25, 1.0 },
    ROW_EVEN = { 0.075, 0.050, 0.022, 0.58 },
    ROW_ODD = { 0.045, 0.030, 0.014, 0.52 },
}

local QUALITY_COLORS = {
    [0] = { 0.62, 0.62, 0.62 }, -- Poor
    [1] = { 0.95, 0.95, 0.95 }, -- Common
    [2] = { 0.12, 1.00, 0.00 }, -- Uncommon
    [3] = { 0.00, 0.44, 0.87 }, -- Rare
    [4] = { 0.64, 0.21, 0.93 }, -- Epic
    [5] = { 1.00, 0.50, 0.00 }, -- Legendary
}

local MAX_TABS = 8
local SLOTS_PER_TAB = 98
local SUMMARY_VISIBLE_ROWS = 10
local SUMMARY_ROW_HEIGHT = 27
local ITEMLOG_VISIBLE_ROWS = 12
local ITEMLOG_ROW_HEIGHT = 28
local MONEYLOG_VISIBLE_ROWS = 10
local MONEYLOG_ROW_HEIGHT = 29

local function getCurL()
    return (_G.GM and _G.GM.L) or _G.L or L
end

local function styleEditBox(eb)
    if not eb then return end
    if eb.SetBackdrop then
        eb:SetBackdrop(SUB_CONTAINER_BACKDROP)
        eb:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], PALETTE.SUB_BOX_BG[4])
        eb:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], PALETTE.SUB_BOX_BORDER[4])
    end
    eb:SetFontObject("GameFontHighlightSmall")
    eb:SetTextInsets(8, 8, 2, 2)
    eb:SetAutoFocus(false)
    eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnEditFocusGained", function(self)
        if self.SetBackdropColor then
            self:SetBackdropColor(PALETTE.FOCUS_BG[1], PALETTE.FOCUS_BG[2], PALETTE.FOCUS_BG[3], PALETTE.FOCUS_BG[4])
            self:SetBackdropBorderColor(PALETTE.FOCUS_BORDER[1], PALETTE.FOCUS_BORDER[2], PALETTE.FOCUS_BORDER[3], PALETTE.FOCUS_BORDER[4])
        end
    end)
    eb:SetScript("OnEditFocusLost", function(self)
        if self.SetBackdropColor then
            self:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], PALETTE.SUB_BOX_BG[4])
            self:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], PALETTE.SUB_BOX_BORDER[4])
        end
    end)
end

local function stylePillButton(btn, label, isActive)
    if not btn then return end
    if btn.text then
        btn.text:SetText(label or "")
        if isActive then
            btn.text:SetTextColor(1.0, 0.86, 0.25)
        else
            btn.text:SetTextColor(0.75, 0.72, 0.66)
        end
    end
    if btn.SetBackdropColor then
        if isActive then
            btn:SetBackdropColor(0.22, 0.14, 0.04, 0.96)
            btn:SetBackdropBorderColor(1.0, 0.78, 0.22, 1.0)
        else
            btn:SetBackdropColor(0.05, 0.035, 0.018, 0.86)
            btn:SetBackdropBorderColor(0.45, 0.30, 0.12, 0.80)
        end
    end
end

local function createKpiCard(parent, xOffset, width, accentR, accentG, accentB)
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local card = CreateFrame("Frame", nil, parent, template)
    card:SetSize(width, 64)
    card:SetPoint("TOPLEFT", parent, "TOPLEFT", xOffset, 0)
    if card.SetBackdrop then
        card:SetBackdrop(SUB_CONTAINER_BACKDROP)
        card:SetBackdropColor(0.04, 0.025, 0.012, 0.92)
        card:SetBackdropBorderColor(accentR * 0.85, accentG * 0.85, accentB * 0.85, 0.90)
    end

    local bar = card:CreateTexture(nil, "ARTWORK")
    bar:SetPoint("TOPLEFT", card, "TOPLEFT", 3, -3)
    bar:SetPoint("TOPRIGHT", card, "TOPRIGHT", -3, -3)
    bar:SetHeight(3)
    bar:SetColorTexture(accentR, accentG, accentB, 0.90)

    local lbl = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    lbl:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -10)
    lbl:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -10)
    lbl:SetJustifyH("LEFT")
    card.label = lbl

    local val = card:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    val:SetPoint("LEFT", card, "LEFT", 10, -2)
    val:SetPoint("RIGHT", card, "RIGHT", -10, -2)
    val:SetJustifyH("LEFT")
    card.value = val

    local sub = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sub:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 10, 6)
    sub:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -10, 6)
    sub:SetJustifyH("LEFT")
    sub:SetWordWrap(false)
    card.sub = sub

    return card
end

local function formatMoneyRich(copper)
    local c = math.max(0, math.floor(tonumber(copper) or 0))
    local g = math.floor(c / 10000)
    local s = math.floor((c % 10000) / 100)
    local cp = c % 100
    local parts = {}
    if g > 0 then
        -- Formata milhares com ponto se >= 1000
        local gStr = tostring(g)
        while true do
            local replaced, k = gStr:gsub("^(-?%d+)(%d%d%d)", "%1.%2")
            gStr = replaced
            if k == 0 then break end
        end
        parts[#parts + 1] = "|cffffd700" .. gStr .. "g|r"
    end
    if s > 0 or g > 0 then
        parts[#parts + 1] = "|cffd0d0d8" .. tostring(s) .. "s|r"
    end
    parts[#parts + 1] = "|cffeda55f" .. tostring(cp) .. "c|r"
    return table.concat(parts, " ")
end

local function formatDateTime(ts)
    if not ts or ts <= 0 or not date then return "-" end
    local ok, s = pcall(date, "%d/%m/%Y %H:%M", ts)
    return ok and s or "-"
end

local function formatRelativeLogTime(year, month, day, hour)
    local curL = getCurL()
    local y = tonumber(year) or 0
    local mo = tonumber(month) or 0
    local d = tonumber(day) or 0
    local h = tonumber(hour) or 0
    if y > 0 then
        return string.format(curL["GUILDBANK_TIME_YEARS_FMT"] or "há %d ano(s)", y)
    elseif mo > 0 then
        return string.format(curL["GUILDBANK_TIME_MONTHS_FMT"] or "há %d mês(es)", mo)
    elseif d > 0 then
        return string.format(curL["GUILDBANK_TIME_DAYS_FMT"] or "há %d dia(s)", d)
    elseif h > 0 then
        return string.format(curL["GUILDBANK_TIME_HOURS_FMT"] or "há %d hora(s)", h)
    else
        return curL["GUILDBANK_TIME_LESS_HOUR"] or "< 1 hora"
    end
end

local function colorizeMemberByLookup(name, fallbackClass)
    if not name or name == "" then return "|cff888888-|r" end
    local cls = fallbackClass or ""
    if cls == "" and _G.GM and _G.GM.memberService and _G.GM.memberService.getMember then
        local m = _G.GM.memberService:getMember(name)
        if m and m.getClass then
            cls = m:getClass() or ""
        end
    end
    cls = type(cls) == "string" and cls:upper() or ""
    if cls ~= "" and RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls] then
        local c = RAID_CLASS_COLORS[cls]
        return string.format("|cff%02x%02x%02x%s|r",
            math.floor((c.r or 1) * 255),
            math.floor((c.g or 1) * 255),
            math.floor((c.b or 1) * 255),
            name)
    end
    return "|cffffffff" .. name .. "|r"
end

--- Resolve metadados do item (nome, link, qualidade, ícone) via GetItemInfo + GetItemIcon, disparando cache assíncrono se necessário.
local function resolveItemVisual(itemId, rawLink)
    local id = tonumber(itemId) or 0
    local query = (type(rawLink) == "string" and rawLink ~= "") and rawLink or (id > 0 and ("item:" .. tostring(id)) or nil)
    local name, link, quality, texture = nil, nil, 1, nil

    if query then
        if C_Item and C_Item.GetItemInfo then
            local ok, n, l, q, _, _, _, _, _, _, tex = pcall(C_Item.GetItemInfo, query)
            if ok and n then
                name, link, quality, texture = n, l, q or 1, tex
            end
        elseif GetItemInfo then
            local ok, n, l, q, _, _, _, _, _, _, tex = pcall(GetItemInfo, query)
            if ok and n then
                name, link, quality, texture = n, l, q or 1, tex
            end
        end
    end

    if not texture and id > 0 then
        if C_Item and C_Item.GetItemIconByID then
            local ok, tex = pcall(C_Item.GetItemIconByID, id)
            if ok and tex then texture = tex end
        elseif GetItemIcon then
            local ok, tex = pcall(GetItemIcon, id)
            if ok and tex then texture = tex end
        end
    end

    -- Se o nome ainda não está em cache no cliente, solicita carregamento assíncrono
    if not name and id > 0 and C_Item and C_Item.RequestLoadItemDataByID then
        pcall(C_Item.RequestLoadItemDataByID, id)
    end

    return name or (id > 0 and ("Item #" .. tostring(id)) or "?"),
        link or query or "",
        quality or 1,
        texture or "Interface\\Icons\\INV_Misc_QuestionMark"
end

--- Construtor da View do Banco da Guilda (Foto + Históricos).
---@return GuildBankView
function GuildBankView:new()
    local instance = setmetatable({}, self)
    instance._frame = nil
    instance._sideTabs = nil
    instance._activeSubTab = "ITEMS" -- "ITEMS" | "ITEM_LOG" | "MONEY_LOG"
    instance._snapshot = nil

    -- Estado Itens
    instance._selectedTab = 1
    instance._itemsSearchText = ""
    instance._slotButtons = {}
    instance._tabButtons = {}
    instance._summaryData = {}
    instance._summaryRows = {}
    instance._summaryOffset = 0
    instance._highlightedItemId = nil

    -- Estado Histórico de Itens
    instance._selectedLogTab = 1
    instance._itemLogTabButtons = {}
    instance._itemLogFilter = "ALL" -- "ALL" | "DEPOSIT" | "WITHDRAW" | "MOVE"
    instance._itemLogSearchText = ""
    instance._itemLogFiltered = {}
    instance._itemLogRows = {}
    instance._itemLogOffset = 0

    -- Estado Histórico de Dinheiro
    instance._moneyLogFilter = "ALL" -- "ALL" | "DEPOSIT" | "WITHDRAW"
    instance._moneyLogSearchText = ""
    instance._moneyLogFiltered = {}
    instance._moneyLogRows = {}
    instance._moneyLogOffset = 0

    instance._onRequestSyncCallback = nil
    instance._onRefreshCallback = nil

    -- Lazy UI: createUI() só é executado na primeira abertura (economiza 98+ frames de slots no login)
    return instance
end

function GuildBankView:setOnRequestSyncCallback(cb) self._onRequestSyncCallback = cb end
function GuildBankView:setOnRefreshCallback(cb) self._onRefreshCallback = cb end
function GuildBankView:getFrame() return self._frame end
function GuildBankView:isShown() return self._frame and self._frame:IsShown() or false end
function GuildBankView:getActiveSubTab() return self._activeSubTab or "ITEMS" end

-- =========================================================================
-- CONSTRUÇÃO DA JANELA PRINCIPAL
-- =========================================================================

function GuildBankView:createUI()
    if self._frame then return end
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local frame = CreateFrame("Frame", "GM_GuildBankFrame", UIParent, template)
    frame:SetSize(1180, 610)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("HIGH")
    frame:EnableMouse(true)
    frame:SetClampedToScreen(true)
    frame:Hide()
    self._frame = frame

    if _G.GM and _G.GM.hookWindowDrag then
        _G.GM.hookWindowDrag(frame)
    else
        frame:SetMovable(true)
        frame:RegisterForDrag("LeftButton")
        frame:SetScript("OnDragStart", frame.StartMoving)
        frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    end

    if UISpecialFrames then
        local exists = false
        for _, fn in ipairs(UISpecialFrames) do
            if fn == "GM_GuildBankFrame" then exists = true break end
        end
        if not exists then table.insert(UISpecialFrames, "GM_GuildBankFrame") end
    end

    local solidBg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    solidBg:SetPoint("TOPLEFT", frame, "TOPLEFT", 11, -12)
    solidBg:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -12, 11)
    solidBg:SetColorTexture(PALETTE.FRAME_BG[1], PALETTE.FRAME_BG[2], PALETTE.FRAME_BG[3], 0.96)

    if frame.SetBackdrop then
        frame:SetBackdrop(DIALOG_BACKDROP)
        frame:SetBackdropColor(PALETTE.FRAME_BG[1], PALETTE.FRAME_BG[2], PALETTE.FRAME_BG[3], 0.20)
        frame:SetBackdropBorderColor(PALETTE.FRAME_BORDER[1], PALETTE.FRAME_BORDER[2], PALETTE.FRAME_BORDER[3], PALETTE.FRAME_BORDER[4])
    end

    local closeBtn = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -4)
    closeBtn:SetSize(28, 28)
    closeBtn:SetScript("OnClick", function() self:hide() end)

    local headerIcon = frame:CreateTexture(nil, "ARTWORK")
    headerIcon:SetSize(28, 28)
    headerIcon:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -14)
    headerIcon:SetTexture("Interface\\Icons\\INV_Box_02")
    headerIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    local titleText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    titleText:SetPoint("LEFT", headerIcon, "RIGHT", 10, 0)
    self._titleText = titleText

    local subtitleText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subtitleText:SetPoint("LEFT", titleText, "RIGHT", 12, 0)
    self._subtitleText = subtitleText

    local moneyBadge = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    moneyBadge:SetPoint("RIGHT", closeBtn, "LEFT", -14, 0)
    moneyBadge:SetJustifyH("RIGHT")
    self._moneyBadge = moneyBadge

    local topSep = frame:CreateTexture(nil, "ARTWORK")
    topSep:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -48)
    topSep:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -16, -48)
    topSep:SetHeight(1)
    topSep:SetColorTexture(PALETTE.SEPARATOR[1], PALETTE.SEPARATOR[2], PALETTE.SEPARATOR[3], PALETTE.SEPARATOR[4])

    -- Barra de sub-abas (Itens do Banco | Histórico de Itens | Histórico de Dinheiro)
    local topBar = CreateFrame("Frame", nil, frame)
    topBar:SetPoint("TOPLEFT", topSep, "BOTTOMLEFT", 0, -8)
    topBar:SetPoint("TOPRIGHT", topSep, "BOTTOMRIGHT", 0, -8)
    topBar:SetHeight(26)

    local function createSubTabBtn(anchor, relPoint, xOff, width, tabId)
        local btn = CreateFrame("Button", nil, topBar, template)
        btn:SetSize(width, 25)
        btn:SetPoint("LEFT", anchor, relPoint, xOff, 0)
        if btn.SetBackdrop then btn:SetBackdrop(SUB_CONTAINER_BACKDROP) end
        btn.text = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        btn.text:SetPoint("CENTER", btn, "CENTER", 0, 0)
        btn:SetScript("OnClick", function()
            self:switchSubTab(tabId)
        end)
        return btn
    end

    self._subTabItemsBtn = createSubTabBtn(topBar, "LEFT", 0, 165, "ITEMS")
    self._subTabItemLogBtn = createSubTabBtn(self._subTabItemsBtn, "RIGHT", 8, 175, "ITEM_LOG")
    self._subTabMoneyLogBtn = createSubTabBtn(self._subTabItemLogBtn, "RIGHT", 8, 185, "MONEY_LOG")

    local syncBtn = CreateFrame("Button", nil, topBar, "UIPanelButtonTemplate")
    syncBtn:SetSize(150, 24)
    syncBtn:SetPoint("RIGHT", topBar, "RIGHT", 0, 0)
    syncBtn:SetScript("OnClick", function()
        if self._onRequestSyncCallback then
            self._onRequestSyncCallback()
        end
    end)
    self._syncBtn = syncBtn

    self:createItemsTabUI(frame)
    self:createItemLogTabUI(frame)
    self:createMoneyLogTabUI(frame)

    if _G.GM and _G.GM.createNavigationSideTabs then
        self._sideTabs = _G.GM.createNavigationSideTabs(frame, "guildbank", self)
    end

    self:switchSubTab(self._activeSubTab, true)
    self:updateLocale(true)
end

-- =========================================================================
-- SUB-ABA 1: ITENS DO BANCO (FOTO EXATA 14x7 = 98 SLOTS + RESUMO LATERAL)
-- =========================================================================

function GuildBankView:createItemsTabUI(parent)
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local container = CreateFrame("Frame", nil, parent)
    container:SetPoint("TOPLEFT", parent, "TOPLEFT", 16, -90)
    container:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -16, 12)
    self._itemsContainer = container

    -- Barra de seleção das abas do banco (1..8) + busca
    local tabBar = CreateFrame("Frame", nil, container)
    tabBar:SetPoint("TOPLEFT", container, "TOPLEFT", 0, 0)
    tabBar:SetPoint("TOPRIGHT", container, "TOPRIGHT", 0, 0)
    tabBar:SetHeight(32)

    self._tabButtons = {}
    for i = 1, MAX_TABS do
        local btn = CreateFrame("Button", nil, tabBar, template)
        btn:SetSize(108, 30)
        btn:SetPoint("LEFT", tabBar, "LEFT", (i - 1) * 112, 0)
        if btn.SetBackdrop then btn:SetBackdrop(SUB_CONTAINER_BACKDROP) end

        local ico = btn:CreateTexture(nil, "ARTWORK")
        ico:SetSize(20, 20)
        ico:SetPoint("LEFT", btn, "LEFT", 5, 0)
        ico:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        btn.icon = ico

        local txt = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        txt:SetPoint("LEFT", ico, "RIGHT", 4, 0)
        txt:SetPoint("RIGHT", btn, "RIGHT", -5, 0)
        txt:SetJustifyH("LEFT")
        txt:SetWordWrap(false)
        btn.text = txt

        btn.tabIndex = i
        btn:SetScript("OnClick", function(b)
            self._selectedTab = b.tabIndex
            self._summaryOffset = 0
            self._highlightedItemId = nil
            self:renderItemsTab()
        end)
        btn:Hide()
        self._tabButtons[i] = btn
    end

    local searchEB = CreateFrame("EditBox", nil, tabBar, template)
    searchEB:SetSize(228, 26)
    searchEB:SetPoint("RIGHT", tabBar, "RIGHT", 0, 0)
    styleEditBox(searchEB)
    local searchPh = searchEB:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    searchPh:SetPoint("LEFT", searchEB, "LEFT", 8, 0)
    self._itemsSearchPlaceholder = searchPh

    searchEB:SetScript("OnTextChanged", function(eb)
        local txt = eb:GetText() or ""
        if txt == "" then searchPh:Show() else searchPh:Hide() end
        self._itemsSearchText = txt:lower():match("^%s*(.-)%s*$") or ""
        self._summaryOffset = 0
        self._itemsSearchToken = (self._itemsSearchToken or 0) + 1
        local tok = self._itemsSearchToken
        if C_Timer and C_Timer.After then
            C_Timer.After(0.15, function()
                if self._itemsSearchToken == tok and self:isShown() and self._activeSubTab == "ITEMS" then
                    self:renderItemsTab()
                end
            end)
        else
            self:renderItemsTab()
        end
    end)
    self._itemsSearchEB = searchEB

    -- Painel esquerdo: Grade Exata 14x7 (98 slots)
    local gridBox = CreateFrame("Frame", nil, container, template)
    gridBox:SetPoint("TOPLEFT", tabBar, "BOTTOMLEFT", 0, -8)
    gridBox:SetPoint("BOTTOMLEFT", container, "BOTTOMLEFT", 0, 22)
    gridBox:SetWidth(734)
    if gridBox.SetBackdrop then
        gridBox:SetBackdrop(CONTAINER_BACKDROP)
        gridBox:SetBackdropColor(0.025, 0.018, 0.010, 0.94)
        gridBox:SetBackdropBorderColor(PALETTE.INSET_BORDER[1], PALETTE.INSET_BORDER[2], PALETTE.INSET_BORDER[3], PALETTE.INSET_BORDER[4])
    end
    self._gridBox = gridBox

    local gridTitle = gridBox:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    gridTitle:SetPoint("TOPLEFT", gridBox, "TOPLEFT", 14, -10)
    gridTitle:SetJustifyH("LEFT")
    self._gridTitle = gridTitle

    local gridMeta = gridBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    gridMeta:SetPoint("TOPRIGHT", gridBox, "TOPRIGHT", -14, -12)
    gridMeta:SetJustifyH("RIGHT")
    self._gridMeta = gridMeta

    -- Pool fixo de 98 botões de slot (ordem exata do Banco da Guilda da Blizzard: 7 colunas x 7 linhas x 2 blocos)
    -- No WoW, o índice do slot no Guild Bank percorre por COLUNA (slot 1..7 = col 1, slot 8..14 = col 2, ..., slot 92..98 = col 14)!
    self._slotButtons = {}
    local slotSize = 44
    local gap = 4
    local startX = 24
    local startY = -42

    for slot = 1, SLOTS_PER_TAB do
        local col = math.floor((slot - 1) / 7) -- 0..13
        local row = (slot - 1) % 7             -- 0..6
        local blockGap = (col >= 7) and 16 or 0
        local x = startX + col * (slotSize + gap) + blockGap
        local y = startY - row * (slotSize + gap)

        local btn = CreateFrame("Button", nil, gridBox, template)
        btn:SetSize(slotSize, slotSize)
        btn:SetPoint("TOPLEFT", gridBox, "TOPLEFT", x, y)
        if btn.SetBackdrop then
            btn:SetBackdrop({
                bgFile = "Interface\\Buttons\\WHITE8X8",
                edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                tile = true, tileSize = 8, edgeSize = 10,
                insets = { left = 2, right = 2, top = 2, bottom = 2 },
            })
            btn:SetBackdropColor(0.05, 0.04, 0.025, 0.90)
            btn:SetBackdropBorderColor(0.32, 0.24, 0.14, 0.75)
        end

        local ico = btn:CreateTexture(nil, "ARTWORK")
        ico:SetPoint("TOPLEFT", btn, "TOPLEFT", 3, -3)
        ico:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -3, 3)
        ico:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        ico:Hide()
        btn.icon = ico

        local countTxt = btn:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
        countTxt:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -3, 3)
        countTxt:SetJustifyH("RIGHT")
        btn.countTxt = countTxt

        local hl = btn:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(btn)
        hl:SetColorTexture(1.0, 0.85, 0.30, 0.25)

        local matchGlow = btn:CreateTexture(nil, "OVERLAY")
        matchGlow:SetPoint("TOPLEFT", btn, "TOPLEFT", -2, 2)
        matchGlow:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 2, -2)
        matchGlow:SetTexture("Interface\\Buttons\\CheckButtonHilight")
        matchGlow:SetBlendMode("ADD")
        matchGlow:SetVertexColor(1.0, 0.85, 0.15, 0.85)
        matchGlow:Hide()
        btn.matchGlow = matchGlow

        btn.slotIndex = slot
        btn:SetScript("OnEnter", function(b)
            local d = b.slotData
            if not d or not GameTooltip then return end
            GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
            if d.resolvedLink and d.resolvedLink ~= "" then
                local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, d.resolvedLink)
                if not ok and d.itemId and d.itemId > 0 and GameTooltip.SetItemByID then
                    pcall(GameTooltip.SetItemByID, GameTooltip, d.itemId)
                end
            elseif d.itemId and d.itemId > 0 and GameTooltip.SetItemByID then
                pcall(GameTooltip.SetItemByID, GameTooltip, d.itemId)
            end
            GameTooltip:Show()
        end)
        btn:SetScript("OnLeave", function()
            if GameTooltip then GameTooltip:Hide() end
        end)
        btn:SetScript("OnClick", function(b)
            local d = b.slotData
            if not d then return end
            if IsShiftKeyDown and IsShiftKeyDown() and ChatEdit_InsertLink and d.resolvedLink and d.resolvedLink ~= "" then
                pcall(ChatEdit_InsertLink, d.resolvedLink)
            end
        end)

        self._slotButtons[slot] = btn
    end

    local gridEmpty = gridBox:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    gridEmpty:SetPoint("CENTER", gridBox, "CENTER", 0, -10)
    gridEmpty:SetWidth(580)
    gridEmpty:SetJustifyH("CENTER")
    gridEmpty:Hide()
    self._gridEmptyText = gridEmpty

    -- Painel direito: Lista Resumida dos Itens na Aba (com total empilhado)
    local sumBox = CreateFrame("Frame", nil, container, template)
    sumBox:SetPoint("TOPLEFT", gridBox, "TOPRIGHT", 10, 0)
    sumBox:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", 0, 22)
    if sumBox.SetBackdrop then
        sumBox:SetBackdrop(CONTAINER_BACKDROP)
        sumBox:SetBackdropColor(PALETTE.INSET_BG[1], PALETTE.INSET_BG[2], PALETTE.INSET_BG[3], PALETTE.INSET_BG[4])
        sumBox:SetBackdropBorderColor(PALETTE.INSET_BORDER[1], PALETTE.INSET_BORDER[2], PALETTE.INSET_BORDER[3], PALETTE.INSET_BORDER[4])
    end

    local sumTitle = sumBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    sumTitle:SetPoint("TOPLEFT", sumBox, "TOPLEFT", 10, -10)
    sumTitle:SetPoint("TOPRIGHT", sumBox, "TOPRIGHT", -10, -10)
    sumTitle:SetJustifyH("LEFT")
    self._sumTitle = sumTitle

    local sumHdr = CreateFrame("Frame", nil, sumBox)
    sumHdr:SetPoint("TOPLEFT", sumBox, "TOPLEFT", 8, -28)
    sumHdr:SetPoint("TOPRIGHT", sumBox, "TOPRIGHT", -28, -28)
    sumHdr:SetHeight(20)
    local sumHdrBg = sumHdr:CreateTexture(nil, "BACKGROUND")
    sumHdrBg:SetAllPoints(sumHdr)
    sumHdrBg:SetColorTexture(0.14, 0.09, 0.03, 0.92)

    local sumColItem = sumHdr:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    sumColItem:SetPoint("LEFT", sumHdr, "LEFT", 6, 0)
    self._sumColItem = sumColItem

    local sumColQty = sumHdr:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    sumColQty:SetPoint("RIGHT", sumHdr, "RIGHT", -6, 0)
    self._sumColQty = sumColQty

    -- ScrollBar do resumo lateral (OnValueChanged ANTES de SetMinMaxValues/SetValue!)
    sumBox.SetVerticalScroll = sumBox.SetVerticalScroll or function() end
    local sumScroll = CreateFrame("Slider", "GM_GuildBankSummaryScrollBar", sumBox, "UIPanelScrollBarTemplate")
    sumScroll:SetPoint("TOPRIGHT", sumBox, "TOPRIGHT", -6, -64)
    sumScroll:SetPoint("BOTTOMRIGHT", sumBox, "BOTTOMRIGHT", -6, 22)
    sumScroll:SetScript("OnValueChanged", function(_, val)
        local newOff = math.floor((val or 0) + 0.5)
        if newOff ~= self._summaryOffset then
            self._summaryOffset = newOff
            self:renderSummaryRows()
        end
    end)
    sumScroll:SetMinMaxValues(0, 0)
    sumScroll:SetValueStep(1)
    if sumScroll.SetObeyStepOnDrag then sumScroll:SetObeyStepOnDrag(true) end
    sumScroll:SetValue(0)
    local sUp = _G["GM_GuildBankSummaryScrollBarScrollUpButton"]
    if sUp then sUp:SetScript("OnClick", function() sumScroll:SetValue(math.max(0, self._summaryOffset - 1)) end) end
    local sDown = _G["GM_GuildBankSummaryScrollBarScrollDownButton"]
    if sDown then
        sDown:SetScript("OnClick", function()
            local _, maxV = sumScroll:GetMinMaxValues()
            sumScroll:SetValue(math.min(maxV or 0, self._summaryOffset + 1))
        end)
    end
    self._summaryScrollBar = sumScroll

    sumBox:EnableMouseWheel(true)
    sumBox:SetScript("OnMouseWheel", function(_, delta)
        local _, maxV = sumScroll:GetMinMaxValues()
        sumScroll:SetValue(math.max(0, math.min(maxV or 0, self._summaryOffset - (delta * 3))))
    end)

    self._summaryRows = {}
    for i = 1, SUMMARY_VISIBLE_ROWS do
        local row = CreateFrame("Button", nil, sumBox)
        row:SetPoint("TOPLEFT", sumHdr, "BOTTOMLEFT", 0, -4 - ((i - 1) * SUMMARY_ROW_HEIGHT))
        row:SetPoint("TOPRIGHT", sumHdr, "BOTTOMRIGHT", 0, -4 - ((i - 1) * SUMMARY_ROW_HEIGHT))
        row:SetHeight(SUMMARY_ROW_HEIGHT)

        local bg = row:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(row)
        local bc = (i % 2 == 0) and PALETTE.ROW_EVEN or PALETTE.ROW_ODD
        bg:SetColorTexture(bc[1], bc[2], bc[3], bc[4])

        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(row)
        hl:SetColorTexture(1.0, 0.78, 0.25, 0.16)

        local ico = row:CreateTexture(nil, "ARTWORK")
        ico:SetSize(20, 20)
        ico:SetPoint("LEFT", row, "LEFT", 4, 0)
        ico:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        row.icon = ico

        local qtyTxt = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        qtyTxt:SetPoint("RIGHT", row, "RIGHT", -6, 0)
        qtyTxt:SetWidth(54)
        qtyTxt:SetJustifyH("RIGHT")
        row.qtyTxt = qtyTxt

        local nameTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        nameTxt:SetPoint("LEFT", ico, "RIGHT", 6, 0)
        nameTxt:SetPoint("RIGHT", qtyTxt, "LEFT", -6, 0)
        nameTxt:SetJustifyH("LEFT")
        nameTxt:SetWordWrap(false)
        row.nameTxt = nameTxt

        row:SetScript("OnEnter", function(r)
            local d = r.rowData
            if not d then return end
            self._highlightedItemId = d.itemId
            self:updateGridSearchHighlights()
            if GameTooltip then
                GameTooltip:SetOwner(r, "ANCHOR_LEFT")
                if d.resolvedLink and d.resolvedLink ~= "" then
                    local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, d.resolvedLink)
                    if not ok and d.itemId and d.itemId > 0 and GameTooltip.SetItemByID then
                        pcall(GameTooltip.SetItemByID, GameTooltip, d.itemId)
                    end
                elseif d.itemId and d.itemId > 0 and GameTooltip.SetItemByID then
                    pcall(GameTooltip.SetItemByID, GameTooltip, d.itemId)
                end
                GameTooltip:Show()
            end
        end)
        row:SetScript("OnLeave", function()
            self._highlightedItemId = nil
            self:updateGridSearchHighlights()
            if GameTooltip then GameTooltip:Hide() end
        end)
        row:SetScript("OnClick", function(r)
            local d = r.rowData
            if d and IsShiftKeyDown and IsShiftKeyDown() and ChatEdit_InsertLink and d.resolvedLink and d.resolvedLink ~= "" then
                pcall(ChatEdit_InsertLink, d.resolvedLink)
            end
        end)
        row:Hide()
        self._summaryRows[i] = row
    end

    local footerLeft = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    footerLeft:SetPoint("BOTTOMLEFT", container, "BOTTOMLEFT", 4, 2)
    self._itemsFooterLeft = footerLeft

    local footerRight = container:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    footerRight:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", -4, 2)
    self._itemsFooterRight = footerRight
end

-- =========================================================================
-- SUB-ABA 2: HISTÓRICO DE DEPÓSITO / SAQUE DE ITENS POR ABA
-- =========================================================================

function GuildBankView:createItemLogTabUI(parent)
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local container = CreateFrame("Frame", nil, parent)
    container:SetPoint("TOPLEFT", parent, "TOPLEFT", 16, -90)
    container:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -16, 12)
    container:Hide()
    self._itemLogContainer = container

    -- Seleção de aba do banco para o histórico de itens
    local tabBar = CreateFrame("Frame", nil, container)
    tabBar:SetPoint("TOPLEFT", container, "TOPLEFT", 0, 0)
    tabBar:SetPoint("TOPRIGHT", container, "TOPRIGHT", 0, 0)
    tabBar:SetHeight(30)

    self._itemLogTabButtons = {}
    for i = 1, MAX_TABS do
        local btn = CreateFrame("Button", nil, tabBar, template)
        btn:SetSize(134, 28)
        btn:SetPoint("LEFT", tabBar, "LEFT", (i - 1) * 138, 0)
        if btn.SetBackdrop then btn:SetBackdrop(SUB_CONTAINER_BACKDROP) end

        local ico = btn:CreateTexture(nil, "ARTWORK")
        ico:SetSize(18, 18)
        ico:SetPoint("LEFT", btn, "LEFT", 5, 0)
        ico:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        btn.icon = ico

        local txt = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        txt:SetPoint("LEFT", ico, "RIGHT", 4, 0)
        txt:SetPoint("RIGHT", btn, "RIGHT", -5, 0)
        txt:SetJustifyH("LEFT")
        txt:SetWordWrap(false)
        btn.text = txt

        btn.tabIndex = i
        btn:SetScript("OnClick", function(b)
            self._selectedLogTab = b.tabIndex
            self._itemLogOffset = 0
            self:renderItemLogTab()
        end)
        btn:Hide()
        self._itemLogTabButtons[i] = btn
    end

    -- Filtros por tipo de ação + busca
    local filterBar = CreateFrame("Frame", nil, container)
    filterBar:SetPoint("TOPLEFT", tabBar, "BOTTOMLEFT", 0, -6)
    filterBar:SetPoint("TOPRIGHT", tabBar, "BOTTOMRIGHT", 0, -6)
    filterBar:SetHeight(26)

    local function createPill(anchor, relPoint, xOff, w, mode)
        local btn = CreateFrame("Button", nil, filterBar, template)
        btn:SetSize(w, 24)
        btn:SetPoint("LEFT", anchor, relPoint, xOff, 0)
        if btn.SetBackdrop then btn:SetBackdrop(SUB_CONTAINER_BACKDROP) end
        btn.text = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        btn.text:SetPoint("CENTER", btn, "CENTER", 0, 0)
        btn:SetScript("OnClick", function()
            self._itemLogFilter = mode
            self._itemLogOffset = 0
            self:renderItemLogTab()
        end)
        return btn
    end

    self._itemLogBtnAll = createPill(filterBar, "LEFT", 0, 96, "ALL")
    self._itemLogBtnDep = createPill(self._itemLogBtnAll, "RIGHT", 6, 114, "DEPOSIT")
    self._itemLogBtnWit = createPill(self._itemLogBtnDep, "RIGHT", 6, 106, "WITHDRAW")
    self._itemLogBtnMov = createPill(self._itemLogBtnWit, "RIGHT", 6, 126, "MOVE")

    local searchEB = CreateFrame("EditBox", nil, filterBar, template)
    searchEB:SetSize(260, 24)
    searchEB:SetPoint("RIGHT", filterBar, "RIGHT", 0, 0)
    styleEditBox(searchEB)
    local searchPh = searchEB:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    searchPh:SetPoint("LEFT", searchEB, "LEFT", 8, 0)
    self._itemLogSearchPlaceholder = searchPh

    searchEB:SetScript("OnTextChanged", function(eb)
        local txt = eb:GetText() or ""
        if txt == "" then searchPh:Show() else searchPh:Hide() end
        self._itemLogSearchText = txt:lower():match("^%s*(.-)%s*$") or ""
        self._itemLogOffset = 0
        self:renderItemLogTab()
    end)
    self._itemLogSearchEB = searchEB

    -- Tabela de histórico de itens
    local tableBox = CreateFrame("Frame", nil, container, template)
    tableBox:SetPoint("TOPLEFT", filterBar, "BOTTOMLEFT", 0, -6)
    tableBox:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", 0, 22)
    if tableBox.SetBackdrop then
        tableBox:SetBackdrop(CONTAINER_BACKDROP)
        tableBox:SetBackdropColor(PALETTE.INSET_BG[1], PALETTE.INSET_BG[2], PALETTE.INSET_BG[3], PALETTE.INSET_BG[4])
        tableBox:SetBackdropBorderColor(PALETTE.INSET_BORDER[1], PALETTE.INSET_BORDER[2], PALETTE.INSET_BORDER[3], PALETTE.INSET_BORDER[4])
    end

    local colHdr = CreateFrame("Frame", nil, tableBox)
    colHdr:SetPoint("TOPLEFT", tableBox, "TOPLEFT", 8, -8)
    colHdr:SetPoint("TOPRIGHT", tableBox, "TOPRIGHT", -28, -8)
    colHdr:SetHeight(24)
    local colHdrBg = colHdr:CreateTexture(nil, "BACKGROUND")
    colHdrBg:SetAllPoints(colHdr)
    colHdrBg:SetColorTexture(0.14, 0.09, 0.03, 0.92)

    local function createColLabel(x, w, align)
        local fs = colHdr:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("LEFT", colHdr, "LEFT", x, 0)
        fs:SetWidth(w)
        fs:SetJustifyH(align or "LEFT")
        return fs
    end

    self._ilHdrAction = createColLabel(8, 130, "LEFT")
    self._ilHdrMember = createColLabel(145, 225, "LEFT")
    self._ilHdrItem = createColLabel(380, 440, "LEFT")
    self._ilHdrQty = createColLabel(830, 80, "CENTER")
    self._ilHdrTime = createColLabel(920, 175, "RIGHT")

    -- ScrollBar (OnValueChanged ANTES de SetMinMaxValues/SetValue!)
    tableBox.SetVerticalScroll = tableBox.SetVerticalScroll or function() end
    local scrollBar = CreateFrame("Slider", "GM_GuildBankItemLogScrollBar", tableBox, "UIPanelScrollBarTemplate")
    scrollBar:SetPoint("TOPRIGHT", tableBox, "TOPRIGHT", -6, -48)
    scrollBar:SetPoint("BOTTOMRIGHT", tableBox, "BOTTOMRIGHT", -6, 22)
    scrollBar:SetScript("OnValueChanged", function(_, val)
        local newOff = math.floor((val or 0) + 0.5)
        if newOff ~= self._itemLogOffset then
            self._itemLogOffset = newOff
            self:renderItemLogRows()
        end
    end)
    scrollBar:SetMinMaxValues(0, 0)
    scrollBar:SetValueStep(1)
    if scrollBar.SetObeyStepOnDrag then scrollBar:SetObeyStepOnDrag(true) end
    scrollBar:SetValue(0)

    local upBtn = _G["GM_GuildBankItemLogScrollBarScrollUpButton"]
    if upBtn then upBtn:SetScript("OnClick", function() scrollBar:SetValue(math.max(0, self._itemLogOffset - 1)) end) end
    local downBtn = _G["GM_GuildBankItemLogScrollBarScrollDownButton"]
    if downBtn then
        downBtn:SetScript("OnClick", function()
            local _, maxV = scrollBar:GetMinMaxValues()
            scrollBar:SetValue(math.min(maxV or 0, self._itemLogOffset + 1))
        end)
    end
    self._itemLogScrollBar = scrollBar

    tableBox:EnableMouseWheel(true)
    tableBox:SetScript("OnMouseWheel", function(_, delta)
        local _, maxV = scrollBar:GetMinMaxValues()
        scrollBar:SetValue(math.max(0, math.min(maxV or 0, self._itemLogOffset - (delta * 3))))
    end)

    self._itemLogRows = {}
    for i = 1, ITEMLOG_VISIBLE_ROWS do
        local row = CreateFrame("Button", nil, tableBox)
        row:SetPoint("TOPLEFT", colHdr, "BOTTOMLEFT", 0, -4 - ((i - 1) * ITEMLOG_ROW_HEIGHT))
        row:SetPoint("TOPRIGHT", colHdr, "BOTTOMRIGHT", 0, -4 - ((i - 1) * ITEMLOG_ROW_HEIGHT))
        row:SetHeight(ITEMLOG_ROW_HEIGHT)

        local bg = row:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(row)
        local bc = (i % 2 == 0) and PALETTE.ROW_EVEN or PALETTE.ROW_ODD
        bg:SetColorTexture(bc[1], bc[2], bc[3], bc[4])

        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(row)
        hl:SetColorTexture(1.0, 0.78, 0.25, 0.14)

        local actTxt = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        actTxt:SetPoint("LEFT", row, "LEFT", 8, 0)
        actTxt:SetWidth(130)
        actTxt:SetJustifyH("LEFT")
        row.actTxt = actTxt

        local memTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        memTxt:SetPoint("LEFT", row, "LEFT", 145, 0)
        memTxt:SetWidth(225)
        memTxt:SetJustifyH("LEFT")
        memTxt:SetWordWrap(false)
        row.memTxt = memTxt

        local ico = row:CreateTexture(nil, "ARTWORK")
        ico:SetSize(20, 20)
        ico:SetPoint("LEFT", row, "LEFT", 380, 0)
        ico:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        row.itemIcon = ico

        local itemTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        itemTxt:SetPoint("LEFT", ico, "RIGHT", 6, 0)
        itemTxt:SetWidth(414)
        itemTxt:SetJustifyH("LEFT")
        itemTxt:SetWordWrap(false)
        row.itemTxt = itemTxt

        local qtyTxt = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        qtyTxt:SetPoint("LEFT", row, "LEFT", 830, 0)
        qtyTxt:SetWidth(80)
        qtyTxt:SetJustifyH("CENTER")
        row.qtyTxt = qtyTxt

        local timeTxt = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        timeTxt:SetPoint("LEFT", row, "LEFT", 920, 0)
        timeTxt:SetWidth(175)
        timeTxt:SetJustifyH("RIGHT")
        row.timeTxt = timeTxt

        row:SetScript("OnEnter", function(r)
            local d = r.rowData
            if not d or not GameTooltip then return end
            if (d.itemId or 0) > 0 or (d.resolvedLink and d.resolvedLink ~= "") then
                GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
                if d.resolvedLink and d.resolvedLink ~= "" then
                    local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, d.resolvedLink)
                    if not ok and d.itemId and d.itemId > 0 and GameTooltip.SetItemByID then
                        pcall(GameTooltip.SetItemByID, GameTooltip, d.itemId)
                    end
                elseif d.itemId and d.itemId > 0 and GameTooltip.SetItemByID then
                    pcall(GameTooltip.SetItemByID, GameTooltip, d.itemId)
                end
                GameTooltip:Show()
            end
        end)
        row:SetScript("OnLeave", function()
            if GameTooltip then GameTooltip:Hide() end
        end)
        row:SetScript("OnClick", function(r)
            local d = r.rowData
            if d and IsShiftKeyDown and IsShiftKeyDown() and ChatEdit_InsertLink and d.resolvedLink and d.resolvedLink ~= "" then
                pcall(ChatEdit_InsertLink, d.resolvedLink)
            end
        end)

        row:Hide()
        self._itemLogRows[i] = row
    end

    local emptyTxt = tableBox:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    emptyTxt:SetPoint("CENTER", tableBox, "CENTER", 0, -10)
    emptyTxt:Hide()
    self._itemLogEmptyText = emptyTxt

    local footerLeft = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    footerLeft:SetPoint("BOTTOMLEFT", container, "BOTTOMLEFT", 4, 2)
    self._itemLogFooterLeft = footerLeft

    local footerRight = container:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    footerRight:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", -4, 2)
    self._itemLogFooterRight = footerRight
end

-- =========================================================================
-- SUB-ABA 3: HISTÓRICO DE DEPÓSITO / SAQUE DE DINHEIRO
-- =========================================================================

function GuildBankView:createMoneyLogTabUI(parent)
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local container = CreateFrame("Frame", nil, parent)
    container:SetPoint("TOPLEFT", parent, "TOPLEFT", 16, -90)
    container:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -16, 12)
    container:Hide()
    self._moneyLogContainer = container

    -- 3 Cards KPI
    local kpiBar = CreateFrame("Frame", nil, container)
    kpiBar:SetPoint("TOPLEFT", container, "TOPLEFT", 0, 0)
    kpiBar:SetPoint("TOPRIGHT", container, "TOPRIGHT", 0, 0)
    kpiBar:SetHeight(64)

    self._mlKpiBalanceCard = createKpiCard(kpiBar, 0, 374, 0.95, 0.72, 0.22)
    self._mlKpiDepositCard = createKpiCard(kpiBar, 387, 374, 0.18, 0.80, 0.44)
    self._mlKpiWithdrawCard = createKpiCard(kpiBar, 774, 374, 0.90, 0.30, 0.25)

    -- Barra de filtros
    local filterBar = CreateFrame("Frame", nil, container)
    filterBar:SetPoint("TOPLEFT", kpiBar, "BOTTOMLEFT", 0, -6)
    filterBar:SetPoint("TOPRIGHT", kpiBar, "BOTTOMRIGHT", 0, -6)
    filterBar:SetHeight(26)

    local function createPill(anchor, relPoint, xOff, w, mode)
        local btn = CreateFrame("Button", nil, filterBar, template)
        btn:SetSize(w, 24)
        btn:SetPoint("LEFT", anchor, relPoint, xOff, 0)
        if btn.SetBackdrop then btn:SetBackdrop(SUB_CONTAINER_BACKDROP) end
        btn.text = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        btn.text:SetPoint("CENTER", btn, "CENTER", 0, 0)
        btn:SetScript("OnClick", function()
            self._moneyLogFilter = mode
            self._moneyLogOffset = 0
            self:renderMoneyLogTab()
        end)
        return btn
    end

    self._moneyLogBtnAll = createPill(filterBar, "LEFT", 0, 100, "ALL")
    self._moneyLogBtnDep = createPill(self._moneyLogBtnAll, "RIGHT", 6, 120, "DEPOSIT")
    self._moneyLogBtnWit = createPill(self._moneyLogBtnDep, "RIGHT", 6, 155, "WITHDRAW")

    local searchEB = CreateFrame("EditBox", nil, filterBar, template)
    searchEB:SetSize(260, 24)
    searchEB:SetPoint("RIGHT", filterBar, "RIGHT", 0, 0)
    styleEditBox(searchEB)
    local searchPh = searchEB:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    searchPh:SetPoint("LEFT", searchEB, "LEFT", 8, 0)
    self._moneyLogSearchPlaceholder = searchPh

    searchEB:SetScript("OnTextChanged", function(eb)
        local txt = eb:GetText() or ""
        if txt == "" then searchPh:Show() else searchPh:Hide() end
        self._moneyLogSearchText = txt:lower():match("^%s*(.-)%s*$") or ""
        self._moneyLogOffset = 0
        self:renderMoneyLogTab()
    end)
    self._moneyLogSearchEB = searchEB

    -- Tabela de histórico de dinheiro
    local tableBox = CreateFrame("Frame", nil, container, template)
    tableBox:SetPoint("TOPLEFT", filterBar, "BOTTOMLEFT", 0, -6)
    tableBox:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", 0, 22)
    if tableBox.SetBackdrop then
        tableBox:SetBackdrop(CONTAINER_BACKDROP)
        tableBox:SetBackdropColor(PALETTE.INSET_BG[1], PALETTE.INSET_BG[2], PALETTE.INSET_BG[3], PALETTE.INSET_BG[4])
        tableBox:SetBackdropBorderColor(PALETTE.INSET_BORDER[1], PALETTE.INSET_BORDER[2], PALETTE.INSET_BORDER[3], PALETTE.INSET_BORDER[4])
    end

    local colHdr = CreateFrame("Frame", nil, tableBox)
    colHdr:SetPoint("TOPLEFT", tableBox, "TOPLEFT", 8, -8)
    colHdr:SetPoint("TOPRIGHT", tableBox, "TOPRIGHT", -28, -8)
    colHdr:SetHeight(24)
    local colHdrBg = colHdr:CreateTexture(nil, "BACKGROUND")
    colHdrBg:SetAllPoints(colHdr)
    colHdrBg:SetColorTexture(0.14, 0.09, 0.03, 0.92)

    local function createColLabel(x, w, align)
        local fs = colHdr:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("LEFT", colHdr, "LEFT", x, 0)
        fs:SetWidth(w)
        fs:SetJustifyH(align or "LEFT")
        return fs
    end

    self._mlHdrAction = createColLabel(10, 190, "LEFT")
    self._mlHdrMember = createColLabel(215, 340, "LEFT")
    self._mlHdrAmount = createColLabel(570, 280, "RIGHT")
    self._mlHdrTime = createColLabel(870, 225, "RIGHT")

    -- ScrollBar (OnValueChanged ANTES de SetMinMaxValues/SetValue!)
    tableBox.SetVerticalScroll = tableBox.SetVerticalScroll or function() end
    local scrollBar = CreateFrame("Slider", "GM_GuildBankMoneyLogScrollBar", tableBox, "UIPanelScrollBarTemplate")
    scrollBar:SetPoint("TOPRIGHT", tableBox, "TOPRIGHT", -6, -48)
    scrollBar:SetPoint("BOTTOMRIGHT", tableBox, "BOTTOMRIGHT", -6, 22)
    scrollBar:SetScript("OnValueChanged", function(_, val)
        local newOff = math.floor((val or 0) + 0.5)
        if newOff ~= self._moneyLogOffset then
            self._moneyLogOffset = newOff
            self:renderMoneyLogRows()
        end
    end)
    scrollBar:SetMinMaxValues(0, 0)
    scrollBar:SetValueStep(1)
    if scrollBar.SetObeyStepOnDrag then scrollBar:SetObeyStepOnDrag(true) end
    scrollBar:SetValue(0)

    local upBtn = _G["GM_GuildBankMoneyLogScrollBarScrollUpButton"]
    if upBtn then upBtn:SetScript("OnClick", function() scrollBar:SetValue(math.max(0, self._moneyLogOffset - 1)) end) end
    local downBtn = _G["GM_GuildBankMoneyLogScrollBarScrollDownButton"]
    if downBtn then
        downBtn:SetScript("OnClick", function()
            local _, maxV = scrollBar:GetMinMaxValues()
            scrollBar:SetValue(math.min(maxV or 0, self._moneyLogOffset + 1))
        end)
    end
    self._moneyLogScrollBar = scrollBar

    tableBox:EnableMouseWheel(true)
    tableBox:SetScript("OnMouseWheel", function(_, delta)
        local _, maxV = scrollBar:GetMinMaxValues()
        scrollBar:SetValue(math.max(0, math.min(maxV or 0, self._moneyLogOffset - (delta * 3))))
    end)

    self._moneyLogRows = {}
    for i = 1, MONEYLOG_VISIBLE_ROWS do
        local row = CreateFrame("Frame", nil, tableBox)
        row:SetPoint("TOPLEFT", colHdr, "BOTTOMLEFT", 0, -4 - ((i - 1) * MONEYLOG_ROW_HEIGHT))
        row:SetPoint("TOPRIGHT", colHdr, "BOTTOMRIGHT", 0, -4 - ((i - 1) * MONEYLOG_ROW_HEIGHT))
        row:SetHeight(MONEYLOG_ROW_HEIGHT)

        local bg = row:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(row)
        local bc = (i % 2 == 0) and PALETTE.ROW_EVEN or PALETTE.ROW_ODD
        bg:SetColorTexture(bc[1], bc[2], bc[3], bc[4])

        local actTxt = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        actTxt:SetPoint("LEFT", row, "LEFT", 10, 0)
        actTxt:SetWidth(190)
        actTxt:SetJustifyH("LEFT")
        row.actTxt = actTxt

        local memTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        memTxt:SetPoint("LEFT", row, "LEFT", 215, 0)
        memTxt:SetWidth(340)
        memTxt:SetJustifyH("LEFT")
        memTxt:SetWordWrap(false)
        row.memTxt = memTxt

        local amtTxt = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        amtTxt:SetPoint("LEFT", row, "LEFT", 570, 0)
        amtTxt:SetWidth(280)
        amtTxt:SetJustifyH("RIGHT")
        row.amtTxt = amtTxt

        local timeTxt = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        timeTxt:SetPoint("LEFT", row, "LEFT", 870, 0)
        timeTxt:SetWidth(225)
        timeTxt:SetJustifyH("RIGHT")
        row.timeTxt = timeTxt

        row:Hide()
        self._moneyLogRows[i] = row
    end

    local emptyTxt = tableBox:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    emptyTxt:SetPoint("CENTER", tableBox, "CENTER", 0, -10)
    emptyTxt:Hide()
    self._moneyLogEmptyText = emptyTxt

    local footerLeft = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    footerLeft:SetPoint("BOTTOMLEFT", container, "BOTTOMLEFT", 4, 2)
    self._moneyLogFooterLeft = footerLeft

    local footerRight = container:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    footerRight:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", -4, 2)
    self._moneyLogFooterRight = footerRight
end

-- =========================================================================
-- TROCA DE SUB-ABAS E RENDERIZAÇÃO
-- =========================================================================

function GuildBankView:switchSubTab(subTab, skipRender)
    local target = "ITEMS"
    if subTab == "ITEM_LOG" then
        target = "ITEM_LOG"
    elseif subTab == "MONEY_LOG" then
        target = "MONEY_LOG"
    end
    self._activeSubTab = target

    if self._itemsContainer then
        if target == "ITEMS" then self._itemsContainer:Show() else self._itemsContainer:Hide() end
    end
    if self._itemLogContainer then
        if target == "ITEM_LOG" then self._itemLogContainer:Show() else self._itemLogContainer:Hide() end
    end
    if self._moneyLogContainer then
        if target == "MONEY_LOG" then self._moneyLogContainer:Show() else self._moneyLogContainer:Hide() end
    end

    if not self._frame then return end

    self:updateSubTabButtonsVisual()
    if not skipRender then
        self:renderCurrentTab()
    end
end

function GuildBankView:updateSubTabButtonsVisual()
    local curL = getCurL()
    stylePillButton(self._subTabItemsBtn, curL["GUILDBANK_SUBTAB_ITEMS"] or "Itens do Banco", self._activeSubTab == "ITEMS")
    stylePillButton(self._subTabItemLogBtn, curL["GUILDBANK_SUBTAB_ITEM_LOG"] or "Histórico de Itens", self._activeSubTab == "ITEM_LOG")
    stylePillButton(self._subTabMoneyLogBtn, curL["GUILDBANK_SUBTAB_MONEY_LOG"] or "Histórico de Dinheiro", self._activeSubTab == "MONEY_LOG")
end

---@param snapshot table
function GuildBankView:setSnapshot(snapshot)
    self._snapshot = snapshot or { updatedAt = 0, money = 0, numTabs = 0, tabs = {}, moneyLog = {} }
    if not self._frame then return end
    self:renderHeader()
    self:renderCurrentTab()
end

function GuildBankView:renderHeader()
    local curL = getCurL()
    local snap = self._snapshot or {}
    local ts = tonumber(snap.updatedAt) or 0

    if self._subtitleText then
        if ts > 0 then
            local by = colorizeMemberByLookup(snap.takenBy or "?", snap.takenByClass)
            local fmt = curL["GUILDBANK_LAST_PHOTO_FMT"] or "Última foto por %s em %s"
            self._subtitleText:SetText("|cffcccccc" .. string.format(fmt, by, formatDateTime(ts)) .. "|r")
        else
            self._subtitleText:SetText("|cffaaaaaa" .. (curL["GUILDBANK_NO_PHOTO_SUB"] or "Abra e feche o Banco da Guilda para gerar e compartilhar uma foto") .. "|r")
        end
    end

    if self._moneyBadge then
        local lbl = curL["GUILDBANK_BALANCE_PREFIX"] or "Saldo: "
        self._moneyBadge:SetText("|cffaaaaaa" .. lbl .. "|r" .. formatMoneyRich(snap.money or 0))
    end
end

function GuildBankView:renderCurrentTab()
    if not self._frame then return end
    if self._activeSubTab == "ITEM_LOG" then
        self:renderItemLogTab()
    elseif self._activeSubTab == "MONEY_LOG" then
        self:renderMoneyLogTab()
    else
        self:renderItemsTab()
    end
end

function GuildBankView:updateGridSearchHighlights()
    local q = self._itemsSearchText or ""
    local hlId = self._highlightedItemId
    for slot = 1, SLOTS_PER_TAB do
        local btn = self._slotButtons[slot]
        if btn then
            local d = btn.slotData
            if d then
                local matches = true
                if hlId then
                    matches = (d.itemId == hlId)
                elseif q ~= "" then
                    matches = (d.nameLower and d.nameLower:find(q, 1, true) ~= nil)
                end
                if matches then
                    btn.icon:SetAlpha(1.0)
                    if hlId or q ~= "" then
                        btn.matchGlow:Show()
                    else
                        btn.matchGlow:Hide()
                    end
                else
                    btn.icon:SetAlpha(0.22)
                    btn.matchGlow:Hide()
                end
            else
                btn.matchGlow:Hide()
            end
        end
    end
end

function GuildBankView:renderItemsTab()
    if not self._frame then return end
    local curL = getCurL()
    local snap = self._snapshot or {}
    local numTabs = math.min(MAX_TABS, math.max(0, tonumber(snap.numTabs) or 0))
    local tabs = type(snap.tabs) == "table" and snap.tabs or {}

    if numTabs > 0 and (self._selectedTab < 1 or self._selectedTab > numTabs) then
        self._selectedTab = 1
    end

    local q = self._itemsSearchText or ""

    -- Renderiza os botões das abas do banco
    for i = 1, MAX_TABS do
        local btn = self._tabButtons[i]
        if i <= numTabs then
            local t = tabs[i] or {}
            local tName = (t.name and t.name ~= "") and t.name or ("Tab " .. tostring(i))
            btn.icon:SetTexture(t.icon or 134400)

            -- Se houver busca, indica se esta aba contém itens correspondentes
            local label = tName
            if q ~= "" and type(t.slots) == "table" then
                local matchCnt = 0
                for _, sData in pairs(t.slots) do
                    if type(sData) == "table" and (sData.itemId or 0) > 0 then
                        local iName = resolveItemVisual(sData.itemId, sData.link)
                        if iName:lower():find(q, 1, true) then
                            matchCnt = matchCnt + (tonumber(sData.count) or 1)
                        end
                    end
                end
                if matchCnt > 0 then
                    label = "|cff2ecc71(" .. tostring(matchCnt) .. ")|r " .. tName
                end
            end
            stylePillButton(btn, label, i == self._selectedTab)
            btn:Show()
        else
            btn:Hide()
        end
    end

    local activeTab = (numTabs > 0) and tabs[self._selectedTab] or nil
    local slots = (activeTab and type(activeTab.slots) == "table") and activeTab.slots or {}
    local hasTabPhoto = (activeTab ~= nil) and ((tonumber(activeTab.updatedAt) or 0) > 0)

    if numTabs == 0 or not hasTabPhoto then
        if self._gridTitle then
            local tName = activeTab and activeTab.name or (curL["GUILDBANK_NO_TAB"] or "Banco da Guilda")
            self._gridTitle:SetText("|cffffd200" .. tName .. "|r")
        end
        if self._gridMeta then self._gridMeta:SetText("") end
        if self._gridEmptyText then
            self._gridEmptyText:SetText(numTabs == 0
                and (curL["GUILDBANK_EMPTY_NO_PHOTO"] or "Nenhuma foto do Banco da Guilda registrada ainda.\nAbra e feche o Banco da Guilda no jogo para gerar a primeira foto automaticamente.")
                or (curL["GUILDBANK_TAB_NOT_SCANNED"] or "Esta aba ainda não foi fotografada (ou requer permissão de visualização)."))
            self._gridEmptyText:Show()
        end
        for slot = 1, SLOTS_PER_TAB do
            local btn = self._slotButtons[slot]
            btn.slotData = nil
            btn.icon:Hide()
            btn.countTxt:SetText("")
            btn.matchGlow:Hide()
            if btn.SetBackdropBorderColor then btn:SetBackdropBorderColor(0.28, 0.20, 0.12, 0.55) end
        end
        self._summaryData = {}
        self:renderSummaryRows()
        if self._itemsFooterLeft then self._itemsFooterLeft:SetText("") end
        return
    end

    if self._gridEmptyText then self._gridEmptyText:Hide() end

    local occupiedSlots = 0
    local totalUnits = 0
    local aggByItem = {}

    for slot = 1, SLOTS_PER_TAB do
        local btn = self._slotButtons[slot]
        local raw = slots[slot]
        if type(raw) == "table" and (tonumber(raw.itemId) or 0) > 0 and (tonumber(raw.count) or 0) > 0 then
            local iName, iLink, iQual, iTex = resolveItemVisual(raw.itemId, raw.link)
            local cnt = tonumber(raw.count) or 1
            occupiedSlots = occupiedSlots + 1
            totalUnits = totalUnits + cnt

            btn.slotData = {
                itemId = raw.itemId,
                count = cnt,
                name = iName,
                nameLower = iName:lower(),
                resolvedLink = iLink,
                quality = iQual,
            }
            btn.icon:SetTexture(iTex)
            btn.icon:Show()
            btn.countTxt:SetText(cnt > 1 and tostring(cnt) or "")

            local qc = QUALITY_COLORS[iQual] or QUALITY_COLORS[1]
            if btn.SetBackdropBorderColor then
                btn:SetBackdropBorderColor(qc[1], qc[2], qc[3], (iQual >= 2) and 0.95 or 0.65)
            end

            -- Agrega para a lista lateral
            local aggKey = tostring(raw.itemId)
            local agg = aggByItem[aggKey]
            if not agg then
                agg = {
                    itemId = raw.itemId,
                    name = iName,
                    nameLower = iName:lower(),
                    resolvedLink = iLink,
                    quality = iQual,
                    texture = iTex,
                    totalCount = 0,
                }
                aggByItem[aggKey] = agg
            end
            agg.totalCount = agg.totalCount + cnt
        else
            btn.slotData = nil
            btn.icon:Hide()
            btn.countTxt:SetText("")
            btn.matchGlow:Hide()
            if btn.SetBackdropBorderColor then
                btn:SetBackdropBorderColor(0.28, 0.20, 0.12, 0.65)
            end
        end
    end

    self:updateGridSearchHighlights()

    -- Monta lista agregada lateral (filtrada pela busca se houver)
    local sumList = {}
    for _, agg in pairs(aggByItem) do
        if q == "" or agg.nameLower:find(q, 1, true) then
            sumList[#sumList + 1] = agg
        end
    end
    table.sort(sumList, function(a, b)
        if a.quality ~= b.quality then return a.quality > b.quality end
        if a.totalCount ~= b.totalCount then return a.totalCount > b.totalCount end
        return a.nameLower < b.nameLower
    end)
    self._summaryData = sumList

    local maxOff = math.max(0, #sumList - SUMMARY_VISIBLE_ROWS)
    if self._summaryOffset > maxOff then self._summaryOffset = maxOff end
    if self._summaryScrollBar then
        self._summaryScrollBar:SetMinMaxValues(0, maxOff)
        self._summaryScrollBar:SetValue(self._summaryOffset)
    end
    self:renderSummaryRows()

    if self._gridTitle then
        local tName = activeTab.name or ("Tab " .. tostring(self._selectedTab))
        self._gridTitle:SetText(string.format("|cffffd200%s|r  |cff999999(%d/%d)|r", tName, occupiedSlots, SLOTS_PER_TAB))
    end
    if self._gridMeta then
        local metaFmt = curL["GUILDBANK_TAB_PHOTO_META_FMT"] or "Foto por %s • %s"
        self._gridMeta:SetText(string.format(metaFmt, activeTab.takenBy or "?", formatDateTime(activeTab.updatedAt)))
    end
    if self._itemsFooterLeft then
        local fFmt = curL["GUILDBANK_ITEMS_FOOTER_FMT"] or "Aba %d: %d/%d slots ocupados • %d unidade(s) • %d tipo(s) de item"
        self._itemsFooterLeft:SetText("|cffcccccc" .. string.format(fFmt, self._selectedTab, occupiedSlots, SLOTS_PER_TAB, totalUnits, #sumList) .. "|r")
    end
end

function GuildBankView:renderSummaryRows()
    if not self._frame then return end
    local list = self._summaryData or {}
    for i = 1, SUMMARY_VISIBLE_ROWS do
        local row = self._summaryRows[i]
        local d = list[self._summaryOffset + i]
        if d then
            row.rowData = d
            row.icon:SetTexture(d.texture)
            local qc = QUALITY_COLORS[d.quality] or QUALITY_COLORS[1]
            row.nameTxt:SetText(d.name)
            row.nameTxt:SetTextColor(qc[1], qc[2], qc[3])
            row.qtyTxt:SetText("|cffffd200x" .. tostring(d.totalCount) .. "|r")
            row:Show()
        else
            row.rowData = nil
            row:Hide()
        end
    end
end

-- =========================================================================
-- RENDERIZAÇÃO SUB-ABA 2: HISTÓRICO DE ITENS POR ABA
-- =========================================================================

function GuildBankView:renderItemLogTab()
    if not self._frame then return end
    local curL = getCurL()
    local snap = self._snapshot or {}
    local numTabs = math.min(MAX_TABS, math.max(0, tonumber(snap.numTabs) or 0))
    local tabs = type(snap.tabs) == "table" and snap.tabs or {}

    if numTabs > 0 and (self._selectedLogTab < 1 or self._selectedLogTab > numTabs) then
        self._selectedLogTab = 1
    end

    for i = 1, MAX_TABS do
        local btn = self._itemLogTabButtons[i]
        if i <= numTabs then
            local t = tabs[i] or {}
            local tName = (t.name and t.name ~= "") and t.name or ("Tab " .. tostring(i))
            btn.icon:SetTexture(t.icon or 134400)
            stylePillButton(btn, tName, i == self._selectedLogTab)
            btn:Show()
        else
            btn:Hide()
        end
    end

    stylePillButton(self._itemLogBtnAll, curL["GUILDBANK_FILTER_ALL"] or "Todos", self._itemLogFilter == "ALL")
    stylePillButton(self._itemLogBtnDep, curL["GUILDBANK_FILTER_DEPOSITS"] or "Depósitos", self._itemLogFilter == "DEPOSIT")
    stylePillButton(self._itemLogBtnWit, curL["GUILDBANK_FILTER_WITHDRAWS"] or "Saques", self._itemLogFilter == "WITHDRAW")
    stylePillButton(self._itemLogBtnMov, curL["GUILDBANK_FILTER_MOVES"] or "Movimentações", self._itemLogFilter == "MOVE")

    local activeTab = (numTabs > 0) and tabs[self._selectedLogTab] or nil
    local rawLogs = (activeTab and type(activeTab.itemLog) == "table") and activeTab.itemLog or {}
    local q = self._itemLogSearchText or ""
    local filtered = {}

    for i = 1, #rawLogs do
        local lg = rawLogs[i]
        if type(lg) == "table" then
            local tLower = tostring(lg.type or ""):lower()
            local okType = true
            if self._itemLogFilter == "DEPOSIT" then
                okType = (tLower == "deposit")
            elseif self._itemLogFilter == "WITHDRAW" then
                okType = (tLower == "withdraw")
            elseif self._itemLogFilter == "MOVE" then
                okType = (tLower == "move")
            end

            if okType then
                local iName, iLink, iQual, iTex = resolveItemVisual(lg.itemId, lg.link)
                local okSearch = true
                if q ~= "" then
                    local memMatch = tostring(lg.name or ""):lower():find(q, 1, true)
                    local itemMatch = iName:lower():find(q, 1, true)
                    okSearch = (memMatch ~= nil) or (itemMatch ~= nil)
                end
                if okSearch then
                    filtered[#filtered + 1] = {
                        type = tLower,
                        name = lg.name or "",
                        itemId = lg.itemId or 0,
                        itemName = iName,
                        resolvedLink = iLink,
                        quality = iQual,
                        texture = iTex,
                        count = tonumber(lg.count) or 1,
                        tab1 = tonumber(lg.tab1) or 0,
                        tab2 = tonumber(lg.tab2) or 0,
                        year = lg.year, month = lg.month, day = lg.day, hour = lg.hour,
                    }
                end
            end
        end
    end

    self._itemLogFiltered = filtered
    local maxOff = math.max(0, #filtered - ITEMLOG_VISIBLE_ROWS)
    if self._itemLogOffset > maxOff then self._itemLogOffset = maxOff end
    if self._itemLogScrollBar then
        self._itemLogScrollBar:SetMinMaxValues(0, maxOff)
        self._itemLogScrollBar:SetValue(self._itemLogOffset)
    end

    if self._itemLogFooterLeft then
        local fFmt = curL["GUILDBANK_ITEMLOG_FOOTER_FMT"] or "Exibindo %d de %d registro(s) nesta aba"
        self._itemLogFooterLeft:SetText("|cffcccccc" .. string.format(fFmt, #filtered, #rawLogs) .. "|r")
    end

    self:renderItemLogRows()
end

function GuildBankView:renderItemLogRows()
    if not self._frame then return end
    local curL = getCurL()
    local filtered = self._itemLogFiltered or {}

    if #filtered == 0 then
        if self._itemLogEmptyText then
            self._itemLogEmptyText:SetText(curL["GUILDBANK_ITEMLOG_EMPTY"] or "Nenhum registro de depósito/saque de item encontrado para esta aba.")
            self._itemLogEmptyText:Show()
        end
    else
        if self._itemLogEmptyText then self._itemLogEmptyText:Hide() end
    end

    for i = 1, ITEMLOG_VISIBLE_ROWS do
        local row = self._itemLogRows[i]
        local d = filtered[self._itemLogOffset + i]
        if d then
            row.rowData = d
            if d.type == "deposit" then
                row.actTxt:SetText("|cff2ecc71+ " .. (curL["GUILDBANK_ACT_DEPOSIT"] or "DEPÓSITO") .. "|r")
            elseif d.type == "withdraw" then
                row.actTxt:SetText("|cffe74c3c- " .. (curL["GUILDBANK_ACT_WITHDRAW"] or "SAQUE") .. "|r")
            elseif d.type == "move" then
                row.actTxt:SetText("|cff33ccff<-> " .. (curL["GUILDBANK_ACT_MOVE"] or "MOVER") .. "|r")
            else
                row.actTxt:SetText("|cffcccccc" .. tostring(d.type):upper() .. "|r")
            end

            row.memTxt:SetText(colorizeMemberByLookup(d.name))
            row.itemIcon:SetTexture(d.texture)
            local qc = QUALITY_COLORS[d.quality] or QUALITY_COLORS[1]
            row.itemTxt:SetText(d.itemName)
            row.itemTxt:SetTextColor(qc[1], qc[2], qc[3])
            row.qtyTxt:SetText("|cffffd200x" .. tostring(d.count or 1) .. "|r")
            row.timeTxt:SetText(formatRelativeLogTime(d.year, d.month, d.day, d.hour))
            row:Show()
        else
            row.rowData = nil
            row:Hide()
        end
    end
end

-- =========================================================================
-- RENDERIZAÇÃO SUB-ABA 3: HISTÓRICO DE DINHEIRO
-- =========================================================================

function GuildBankView:renderMoneyLogTab()
    if not self._frame then return end
    local curL = getCurL()
    local snap = self._snapshot or {}
    local rawLogs = type(snap.moneyLog) == "table" and snap.moneyLog or {}

    stylePillButton(self._moneyLogBtnAll, curL["GUILDBANK_FILTER_ALL"] or "Todos", self._moneyLogFilter == "ALL")
    stylePillButton(self._moneyLogBtnDep, curL["GUILDBANK_FILTER_DEPOSITS"] or "Depósitos", self._moneyLogFilter == "DEPOSIT")
    stylePillButton(self._moneyLogBtnWit, curL["GUILDBANK_FILTER_WITHDRAWS_REPAIRS"] or "Saques / Reparos", self._moneyLogFilter == "WITHDRAW")

    -- Deduplica pares buyTab + withdrawForTab já salvos anteriormente para a mesma compra de aba
    local buyTabKeys = {}
    for i = 1, #rawLogs do
        local lg = rawLogs[i]
        if type(lg) == "table" and tostring(lg.type or ""):lower() == "buytab" then
            local k = string.format("%s|%d|%d|%d|%d|%d",
                tostring(lg.name or ""):lower(),
                tonumber(lg.amount) or 0,
                tonumber(lg.year) or 0,
                tonumber(lg.month) or 0,
                tonumber(lg.day) or 0,
                tonumber(lg.hour) or 0)
            buyTabKeys[k] = (buyTabKeys[k] or 0) + 1
        end
    end

    local cleanLogs = {}
    for i = 1, #rawLogs do
        local lg = rawLogs[i]
        if type(lg) == "table" then
            local tLower = tostring(lg.type or ""):lower()
            local skipDup = false
            if tLower == "withdrawfortab" then
                local k = string.format("%s|%d|%d|%d|%d|%d",
                    tostring(lg.name or ""):lower(),
                    tonumber(lg.amount) or 0,
                    tonumber(lg.year) or 0,
                    tonumber(lg.month) or 0,
                    tonumber(lg.day) or 0,
                    tonumber(lg.hour) or 0)
                if (buyTabKeys[k] or 0) > 0 then
                    buyTabKeys[k] = buyTabKeys[k] - 1
                    skipDup = true
                end
            end
            if not skipDup then
                cleanLogs[#cleanLogs + 1] = lg
            end
        end
    end

    local totalDeposits = 0
    local depositCount = 0
    local totalWithdraws = 0
    local withdrawCount = 0
    local q = self._moneyLogSearchText or ""
    local filtered = {}

    for i = 1, #cleanLogs do
        local lg = cleanLogs[i]
        if type(lg) == "table" then
            local tLower = tostring(lg.type or ""):lower()
            local amt = tonumber(lg.amount) or 0
            local isDep = (tLower == "deposit")
            if isDep then
                totalDeposits = totalDeposits + amt
                depositCount = depositCount + 1
            else
                totalWithdraws = totalWithdraws + amt
                withdrawCount = withdrawCount + 1
            end

            local okType = true
            if self._moneyLogFilter == "DEPOSIT" then
                okType = isDep
            elseif self._moneyLogFilter == "WITHDRAW" then
                okType = not isDep
            end

            local okSearch = (q == "") or (tostring(lg.name or ""):lower():find(q, 1, true) ~= nil)
            if okType and okSearch then
                filtered[#filtered + 1] = {
                    type = tLower,
                    name = lg.name or "",
                    amount = amt,
                    year = lg.year, month = lg.month, day = lg.day, hour = lg.hour,
                }
            end
        end
    end

    if self._mlKpiBalanceCard then
        self._mlKpiBalanceCard.label:SetText(curL["GUILDBANK_KPI_BALANCE"] or "SALDO ATUAL DO BANCO")
        self._mlKpiBalanceCard.value:SetText(formatMoneyRich(snap.money or 0))
        self._mlKpiBalanceCard.sub:SetText("|cff999999" .. (curL["GUILDBANK_KPI_BALANCE_SUB"] or "na última foto registrada") .. "|r")
    end
    if self._mlKpiDepositCard then
        self._mlKpiDepositCard.label:SetText(curL["GUILDBANK_KPI_DEPOSITS"] or "DEPÓSITOS NO HISTÓRICO")
        self._mlKpiDepositCard.value:SetText(formatMoneyRich(totalDeposits))
        local fmt = curL["GUILDBANK_KPI_TX_COUNT_FMT"] or "%d operação(ões) registrada(s)"
        self._mlKpiDepositCard.sub:SetText("|cff999999" .. string.format(fmt, depositCount) .. "|r")
    end
    if self._mlKpiWithdrawCard then
        self._mlKpiWithdrawCard.label:SetText(curL["GUILDBANK_KPI_WITHDRAWS"] or "SAQUES E REPAROS NO HISTÓRICO")
        self._mlKpiWithdrawCard.value:SetText(formatMoneyRich(totalWithdraws))
        local fmt = curL["GUILDBANK_KPI_TX_COUNT_FMT"] or "%d operação(ões) registrada(s)"
        self._mlKpiWithdrawCard.sub:SetText("|cff999999" .. string.format(fmt, withdrawCount) .. "|r")
    end

    self._moneyLogFiltered = filtered
    local maxOff = math.max(0, #filtered - MONEYLOG_VISIBLE_ROWS)
    if self._moneyLogOffset > maxOff then self._moneyLogOffset = maxOff end
    if self._moneyLogScrollBar then
        self._moneyLogScrollBar:SetMinMaxValues(0, maxOff)
        self._moneyLogScrollBar:SetValue(self._moneyLogOffset)
    end

    if self._moneyLogFooterLeft then
        local fFmt = curL["GUILDBANK_MONEYLOG_FOOTER_FMT"] or "Exibindo %d de %d transação(ões) de dinheiro"
        self._moneyLogFooterLeft:SetText("|cffcccccc" .. string.format(fFmt, #filtered, #cleanLogs) .. "|r")
    end

    self:renderMoneyLogRows()
end

function GuildBankView:renderMoneyLogRows()
    if not self._frame then return end
    local curL = getCurL()
    local filtered = self._moneyLogFiltered or {}

    if #filtered == 0 then
        if self._moneyLogEmptyText then
            self._moneyLogEmptyText:SetText(curL["GUILDBANK_MONEYLOG_EMPTY"] or "Nenhuma transação de dinheiro registrada ainda.")
            self._moneyLogEmptyText:Show()
        end
    else
        if self._moneyLogEmptyText then self._moneyLogEmptyText:Hide() end
    end

    for i = 1, MONEYLOG_VISIBLE_ROWS do
        local row = self._moneyLogRows[i]
        local d = filtered[self._moneyLogOffset + i]
        if d then
            if d.type == "deposit" then
                row.actTxt:SetText("|cff2ecc71+ " .. (curL["GUILDBANK_ACT_DEPOSIT"] or "DEPÓSITO") .. "|r")
            elseif d.type == "withdraw" then
                row.actTxt:SetText("|cffe74c3c- " .. (curL["GUILDBANK_ACT_WITHDRAW"] or "SAQUE") .. "|r")
            elseif d.type == "repair" then
                row.actTxt:SetText("|cffff9900- " .. (curL["GUILDBANK_ACT_REPAIR"] or "REPARO") .. "|r")
            elseif d.type == "withdrawfortab" or d.type == "buytab" then
                row.actTxt:SetText("|cffffd200* " .. (curL["GUILDBANK_ACT_BUY_TAB"] or "COMPRA DE ABA") .. "|r")
            else
                row.actTxt:SetText("|cffcccccc" .. tostring(d.type):upper() .. "|r")
            end

            row.memTxt:SetText(colorizeMemberByLookup(d.name))
            row.amtTxt:SetText(formatMoneyRich(d.amount or 0))
            row.timeTxt:SetText(formatRelativeLogTime(d.year, d.month, d.day, d.hour))
            row:Show()
        else
            row:Hide()
        end
    end
end

-- =========================================================================
-- LOCALIZAÇÃO E EXIBIÇÃO
-- =========================================================================

function GuildBankView:updateLocale(skipRender)
    if not self._frame then return end
    local curL = getCurL()
    if self._titleText then self._titleText:SetText(curL["GUILDBANK_TITLE"] or "|cffffd200BANCO DA GUILDA|r") end
    if self._syncBtn then self._syncBtn:SetText(curL["GUILDBANK_BTN_SYNC"] or "Solicitar Foto") end
    if self._itemsSearchPlaceholder then self._itemsSearchPlaceholder:SetText(curL["GUILDBANK_ITEMS_SEARCH_PH"] or "Buscar item por nome...") end
    if self._sumTitle then self._sumTitle:SetText("|cffffd200" .. (curL["GUILDBANK_SUMMARY_TITLE"] or "ITENS NESTA ABA (AGRUPADOS)") .. "|r") end
    if self._sumColItem then self._sumColItem:SetText(curL["GUILDBANK_COL_ITEM"] or "ITEM") end
    if self._sumColQty then self._sumColQty:SetText(curL["GUILDBANK_COL_QTY"] or "QTD") end
    if self._itemsFooterRight then self._itemsFooterRight:SetText(curL["GUILDBANK_ITEMS_FOOTER_NOTE"] or "Foto atualizada automaticamente ao fechar o Banco da Guilda • Shift+Clique para linkar.") end

    if self._itemLogSearchPlaceholder then self._itemLogSearchPlaceholder:SetText(curL["GUILDBANK_ITEMLOG_SEARCH_PH"] or "Buscar por membro ou item...") end
    if self._ilHdrAction then self._ilHdrAction:SetText(curL["GUILDBANK_COL_ACTION"] or "AÇÃO") end
    if self._ilHdrMember then self._ilHdrMember:SetText(curL["GUILDBANK_COL_MEMBER"] or "MEMBRO") end
    if self._ilHdrItem then self._ilHdrItem:SetText(curL["GUILDBANK_COL_ITEM"] or "ITEM") end
    if self._ilHdrQty then self._ilHdrQty:SetText(curL["GUILDBANK_COL_QTY"] or "QTD") end
    if self._ilHdrTime then self._ilHdrTime:SetText(curL["GUILDBANK_COL_TIME"] or "QUANDO") end
    if self._itemLogFooterRight then self._itemLogFooterRight:SetText(curL["GUILDBANK_LOG_FOOTER_NOTE"] or "Histórico capturado automaticamente ao fechar o Banco da Guilda.") end

    if self._moneyLogSearchPlaceholder then self._moneyLogSearchPlaceholder:SetText(curL["GUILDBANK_MONEYLOG_SEARCH_PH"] or "Buscar por membro...") end
    if self._mlHdrAction then self._mlHdrAction:SetText(curL["GUILDBANK_COL_ACTION"] or "AÇÃO") end
    if self._mlHdrMember then self._mlHdrMember:SetText(curL["GUILDBANK_COL_MEMBER"] or "MEMBRO") end
    if self._mlHdrAmount then self._mlHdrAmount:SetText(curL["GUILDBANK_COL_AMOUNT"] or "VALOR") end
    if self._mlHdrTime then self._mlHdrTime:SetText(curL["GUILDBANK_COL_TIME"] or "QUANDO") end
    if self._moneyLogFooterRight then self._moneyLogFooterRight:SetText(curL["GUILDBANK_LOG_FOOTER_NOTE"] or "Histórico capturado automaticamente ao fechar o Banco da Guilda.") end

    self:updateSubTabButtonsVisual()
    if not skipRender then
        self:renderHeader()
        self:renderCurrentTab()
    end
end

function GuildBankView:show()
    if not self._frame then
        self:createUI()
        self:switchSubTab(self._activeSubTab, true)
    end
    if _G.GM and _G.GM.restoreWindowPosition then
        _G.GM.restoreWindowPosition(self._frame)
    end
    self:updateLocale(true)
    if self._onRefreshCallback then
        self._onRefreshCallback()
    else
        self:renderHeader()
        self:renderCurrentTab()
    end
    self._frame:Show()
end

function GuildBankView:hide()
    if self._frame then
        self._frame:Hide()
    end
end

_G.GuildBankView = GuildBankView
