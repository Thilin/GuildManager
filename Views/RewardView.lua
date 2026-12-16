local addonName = ...
local L = (_G.GM and _G.GM.L) or _G.L or setmetatable({}, { __index = function(_, k) return k end })

---@class RewardView
RewardView = {}
RewardView.__index = RewardView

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
    SUB_BOX_BG = { 0.022, 0.014, 0.006, 0.82 },
    SUB_BOX_BORDER = { 0.62, 0.41, 0.13, 0.90 },
    FOCUS_BG = { 0.065, 0.045, 0.020, 0.96 },
    FOCUS_BORDER = { 0.95, 0.70, 0.25, 1.0 },
    ROW_EVEN = { 0.075, 0.050, 0.022, 0.58 },
    ROW_ODD = { 0.045, 0.030, 0.014, 0.52 },
    GAIN = { 0.18, 0.80, 0.44 },
    EXPENSE = { 0.91, 0.30, 0.24 },
}

-- Constantes da aba Configuração (2 colunas: Ganhos e Despesas)
local CONFIG_VISIBLE_ROWS = 11
local CONFIG_ROW_HEIGHT = 36

-- Constantes da aba Dashboard (paginação de 50 membros por página + até 10 colunas de ganhos simultâneas)
local DASH_PAGE_SIZE = 50
local DASH_VISIBLE_ROWS = 11
local DASH_ROW_HEIGHT = 28
local DASH_MAX_GAIN_COLS = 10
local DASH_COL_MEMBER_W = 210
local DASH_COL_ARROW_W = 18
local DASH_COL_GAIN_W = 60
local DASH_COL_EXP_W = 76
local DASH_COL_GAINS_W = 88
local DASH_COL_TOTAL_W = 90

-- Constantes da aba Histórico de alterações de pontos
local HIST_VISIBLE_ROWS = 14
local HIST_ROW_HEIGHT = 30

local function getCurL()
    return (_G.GM and _G.GM.L) or _G.L or L
end

local function formatNumber(n)
    if RewardService and RewardService.formatNumber then
        return RewardService.formatNumber(n)
    end
    local val = tonumber(n) or 0
    if math.abs(val - math.floor(val)) < 0.001 then
        return tostring(math.floor(val))
    end
    return string.format("%.2f", val)
end

local function colorizeMemberName(name, classToken)
    if not name or name == "" then return "" end
    local cls = type(classToken) == "string" and classToken:upper() or ""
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

--- Construtor da View de Rewards (Dashboard + Configuração).
---@return RewardView
function RewardView:new()
    local instance = setmetatable({}, self)
    instance._frame = nil
    instance._modal = nil
    instance._confirmModal = nil
    instance._sideTabs = nil
    instance._activeSubTab = "DASHBOARD" -- "DASHBOARD" | "CONFIG"

    -- Estado da aba Configuração
    instance._items = {}
    instance._filteredGains = {}
    instance._filteredExpenses = {}
    instance._gainCol = nil
    instance._expenseCol = nil
    instance._searchText = ""
    instance._canManage = false
    instance._editingItemId = nil
    instance._pendingDeleteItem = nil

    -- Estado da aba Dashboard
    instance._dashData = nil
    instance._dashFilteredRows = {}
    instance._dashPage = 1
    instance._dashTotalPages = 1
    instance._dashScrollOffset = 0
    instance._dashGainColOffset = 0
    instance._dashSearchText = ""
    instance._dashSortField = "balance" -- "name" | "balance" | "gainsTotal" | "expensesTotal" | "gain:<id>"
    instance._dashSortAsc = false
    instance._dashRows = {}
    instance._dashGainHeaders = {}
    instance._dashTotalCells = {}

    -- Estado da aba Histórico
    instance._historyContainer = nil
    instance._historyList = {}
    instance._historyFiltered = {}
    instance._historyRows = {}
    instance._historyOffset = 0
    instance._historySearchText = ""

    -- Estado da aba Quests em Grupo da Guilda
    instance._groupQuestsContainer = nil
    instance._gqData = nil
    instance._gqFilteredRows = {}
    instance._gqRows = {}
    instance._gqOffset = 0
    instance._gqSearchText = ""
    instance._gqPeriodDays = 0 -- 0 = todos, 30 = 30 dias, 7 = 7 dias
    instance._gqSortField = "totalQuests"
    instance._gqSortAsc = false

    instance._onRefreshCallback = nil
    instance._onCreateItemCallback = nil
    instance._onUpdateItemCallback = nil
    instance._onDeleteItemCallback = nil
    instance._onMemberClickCallback = nil

    instance:createUI()
    return instance
end

function RewardView:setOnRefreshCallback(cb) self._onRefreshCallback = cb end
function RewardView:setOnCreateItemCallback(cb) self._onCreateItemCallback = cb end
function RewardView:setOnUpdateItemCallback(cb) self._onUpdateItemCallback = cb end
function RewardView:setOnDeleteItemCallback(cb) self._onDeleteItemCallback = cb end
function RewardView:setOnMemberClickCallback(cb) self._onMemberClickCallback = cb end

function RewardView:getFrame() return self._frame end
function RewardView:isShown() return self._frame and self._frame:IsShown() or false end
function RewardView:getActiveSubTab() return self._activeSubTab or "DASHBOARD" end
function RewardView:getSelectedGroupQuestsPeriodDays() return self._gqPeriodDays or 0 end

--- Estiliza EditBox no padrão visual do addon.
local function styleEditBox(eb)
    eb:SetFontObject("GameFontHighlightSmall")
    eb:SetAutoFocus(false)
    eb:SetTextInsets(6, 6, 2, 2)
    if eb.SetBackdrop then
        eb:SetBackdrop(SUB_CONTAINER_BACKDROP)
        eb:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], PALETTE.SUB_BOX_BG[4])
        eb:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], PALETTE.SUB_BOX_BORDER[4])
    end
    eb:SetScript("OnEditFocusGained", function(b)
        if b.SetBackdropBorderColor then
            b:SetBackdropBorderColor(PALETTE.FOCUS_BORDER[1], PALETTE.FOCUS_BORDER[2], PALETTE.FOCUS_BORDER[3], PALETTE.FOCUS_BORDER[4])
            b:SetBackdropColor(PALETTE.FOCUS_BG[1], PALETTE.FOCUS_BG[2], PALETTE.FOCUS_BG[3], PALETTE.FOCUS_BG[4])
        end
    end)
    eb:SetScript("OnEditFocusLost", function(b)
        if b.SetBackdropBorderColor then
            b:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], PALETTE.SUB_BOX_BORDER[4])
            b:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], PALETTE.SUB_BOX_BG[4])
        end
    end)
    eb:SetScript("OnEscapePressed", function(b) b:ClearFocus() end)
end

-- =========================================================================
-- CONSTRUÇÃO DA SUB-ABA: CONFIGURAÇÃO (2 COLUNAS: GANHOS | DESPESAS)
-- =========================================================================

--- Cria uma coluna completa (Ganhos ou Despesas) com cabeçalho, botão rápido, ScrollBar independente e pool fixo de linhas.
---@param parent table
---@param colType string @"GAIN"|"EXPENSE"
---@param scrollBarName string
---@return table
function RewardView:createColumnPanel(parent, colType, scrollBarName)
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local isExpense = (colType == RewardItem.TYPE_EXPENSE)
    local accent = isExpense and PALETTE.EXPENSE or PALETTE.GAIN

    local panel = CreateFrame("Frame", nil, parent, template)
    if panel.SetBackdrop then
        panel:SetBackdrop(CONTAINER_BACKDROP)
        panel:SetBackdropColor(PALETTE.INSET_BG[1], PALETTE.INSET_BG[2], PALETTE.INSET_BG[3], PALETTE.INSET_BG[4])
        panel:SetBackdropBorderColor(accent[1] * 0.75, accent[2] * 0.75, accent[3] * 0.75, 0.90)
    end

    local colObj = {
        panel = panel,
        colType = colType,
        isExpense = isExpense,
        offset = 0,
        rows = {},
        list = {},
    }

    -- Cabeçalho da coluna (título + botão rápido de adicionar)
    local headerBar = CreateFrame("Frame", nil, panel)
    headerBar:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -8)
    headerBar:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, -8)
    headerBar:SetHeight(26)

    local headerBg = headerBar:CreateTexture(nil, "BACKGROUND")
    headerBg:SetAllPoints(headerBar)
    if isExpense then
        headerBg:SetColorTexture(0.20, 0.05, 0.05, 0.65)
    else
        headerBg:SetColorTexture(0.05, 0.16, 0.08, 0.65)
    end

    local colTitle = headerBar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    colTitle:SetPoint("LEFT", headerBar, "LEFT", 10, 0)
    colObj.titleText = colTitle

    local quickAddBtn = CreateFrame("Button", nil, headerBar, "UIPanelButtonTemplate")
    quickAddBtn:SetSize(128, 22)
    quickAddBtn:SetPoint("RIGHT", headerBar, "RIGHT", -4, 0)
    quickAddBtn:SetScript("OnClick", function()
        if not self._canManage then return end
        self:openItemModal(nil, colType)
    end)
    colObj.quickAddBtn = quickAddBtn

    -- Cabeçalho das subcolunas (NOME | VALOR | DESCRIÇÃO | AÇÕES)
    local colHeader = CreateFrame("Frame", nil, panel)
    colHeader:SetPoint("TOPLEFT", headerBar, "BOTTOMLEFT", 0, -6)
    colHeader:SetPoint("TOPRIGHT", headerBar, "BOTTOMRIGHT", -22, -6)
    colHeader:SetHeight(22)

    local colHeaderBg = colHeader:CreateTexture(nil, "BACKGROUND")
    colHeaderBg:SetAllPoints(colHeader)
    colHeaderBg:SetColorTexture(0.14, 0.09, 0.03, 0.90)

    local hName = colHeader:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hName:SetPoint("LEFT", colHeader, "LEFT", 8, 0)
    hName:SetWidth(148)
    hName:SetJustifyH("LEFT")
    colObj.hName = hName

    local hValue = colHeader:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hValue:SetPoint("LEFT", hName, "RIGHT", 6, 0)
    hValue:SetWidth(60)
    hValue:SetJustifyH("RIGHT")
    colObj.hValue = hValue

    local hDesc = colHeader:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hDesc:SetPoint("LEFT", hValue, "RIGHT", 10, 0)
    hDesc:SetWidth(174)
    hDesc:SetJustifyH("LEFT")
    colObj.hDesc = hDesc

    local hActions = colHeader:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hActions:SetPoint("RIGHT", colHeader, "RIGHT", -6, 0)
    hActions:SetWidth(112)
    hActions:SetJustifyH("CENTER")
    colObj.hActions = hActions

    -- ScrollBar independente da coluna
    panel.SetVerticalScroll = panel.SetVerticalScroll or function() end
    local scrollBar = CreateFrame("Slider", scrollBarName, panel, "UIPanelScrollBarTemplate")
    scrollBar:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -6, -78)
    scrollBar:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -6, 22)
    scrollBar:SetScript("OnValueChanged", function(_, val)
        local newOffset = math.floor(val + 0.5)
        if newOffset ~= colObj.offset then
            colObj.offset = newOffset
            self:renderColumnRows(colObj)
        end
    end)
    scrollBar:SetMinMaxValues(0, 0)
    scrollBar:SetValueStep(1)
    if scrollBar.SetObeyStepOnDrag then scrollBar:SetObeyStepOnDrag(true) end
    scrollBar:SetValue(0)

    local upBtn = _G[scrollBarName .. "ScrollUpButton"]
    if upBtn then
        upBtn:SetScript("OnClick", function()
            scrollBar:SetValue(math.max(0, colObj.offset - 1))
        end)
    end
    local downBtn = _G[scrollBarName .. "ScrollDownButton"]
    if downBtn then
        downBtn:SetScript("OnClick", function()
            local _, maxVal = scrollBar:GetMinMaxValues()
            scrollBar:SetValue(math.min(maxVal or 0, colObj.offset + 1))
        end)
    end
    colObj.scrollBar = scrollBar

    panel:EnableMouseWheel(true)
    panel:SetScript("OnMouseWheel", function(_, delta)
        local _, maxVal = scrollBar:GetMinMaxValues()
        local target = math.max(0, math.min(maxVal or 0, colObj.offset - delta))
        scrollBar:SetValue(target)
    end)

    -- Pool fixo de linhas visíveis da coluna (zero frame leak)
    for i = 1, CONFIG_VISIBLE_ROWS do
        local row = CreateFrame("Frame", nil, panel)
        row:SetHeight(CONFIG_ROW_HEIGHT - 2)
        row:SetPoint("TOPLEFT", colHeader, "BOTTOMLEFT", 0, -4 - ((i - 1) * CONFIG_ROW_HEIGHT))
        row:SetPoint("TOPRIGHT", colHeader, "BOTTOMRIGHT", 0, -4 - ((i - 1) * CONFIG_ROW_HEIGHT))
        row:EnableMouse(true)

        local bg = row:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(row)
        local baseColor = (i % 2 == 0) and PALETTE.ROW_EVEN or PALETTE.ROW_ODD
        bg:SetColorTexture(baseColor[1], baseColor[2], baseColor[3], baseColor[4])
        row.bg = bg
        row.baseColor = baseColor

        local nameTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        nameTxt:SetPoint("LEFT", row, "LEFT", 8, 0)
        nameTxt:SetWidth(148)
        nameTxt:SetJustifyH("LEFT")
        if nameTxt.SetWordWrap then nameTxt:SetWordWrap(false) end
        row.nameTxt = nameTxt

        local valTxt = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        valTxt:SetPoint("LEFT", nameTxt, "RIGHT", 6, 0)
        valTxt:SetWidth(60)
        valTxt:SetJustifyH("RIGHT")
        row.valTxt = valTxt

        local descTxt = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        descTxt:SetPoint("LEFT", valTxt, "RIGHT", 10, 0)
        descTxt:SetWidth(174)
        descTxt:SetJustifyH("LEFT")
        if descTxt.SetWordWrap then descTxt:SetWordWrap(false) end
        row.descTxt = descTxt

        local delBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        delBtn:SetSize(54, 22)
        delBtn:SetPoint("RIGHT", row, "RIGHT", -4, 0)
        delBtn:SetScript("OnClick", function()
            if self._canManage and row.item then
                self:openDeleteConfirmModal(row.item)
            end
        end)
        row.delBtn = delBtn

        local editBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        editBtn:SetSize(54, 22)
        editBtn:SetPoint("RIGHT", delBtn, "LEFT", -4, 0)
        editBtn:SetScript("OnClick", function()
            if self._canManage and row.item then
                self:openItemModal(row.item)
            end
        end)
        row.editBtn = editBtn

        row:SetScript("OnEnter", function(r)
            r.bg:SetColorTexture(0.18, 0.12, 0.04, 0.80)
            if r.item and GameTooltip then
                local curL = getCurL()
                GameTooltip:SetOwner(r, "ANCHOR_TOP")
                local isExp = r.item:isExpense()
                local colorHex = isExp and "|cffe74c3c" or "|cff2ecc71"
                local typeLabel = isExp and (curL["REWARDS_TYPE_EXPENSE"] or "Despesa") or (curL["REWARDS_TYPE_GAIN"] or "Ganho")
                GameTooltip:AddLine(string.format("%s%s|r  |cffaaaaaa(%s)|r", colorHex, r.item:getName(), typeLabel))
                local sign = isExp and "-" or "+"
                GameTooltip:AddLine(string.format("%s %s%s%s|r", curL["REWARDS_COL_VALUE"] or "Valor:", colorHex, sign, formatNumber(r.item:getValue())), 1, 1, 1)
                local d = r.item:getDescription()
                if d and d ~= "" then
                    GameTooltip:AddLine(" ")
                    GameTooltip:AddLine(d, 0.9, 0.9, 0.9, true)
                end
                GameTooltip:Show()
            end
        end)
        row:SetScript("OnLeave", function(r)
            r.bg:SetColorTexture(r.baseColor[1], r.baseColor[2], r.baseColor[3], r.baseColor[4])
            if GameTooltip then GameTooltip:Hide() end
        end)

        row:Hide()
        table.insert(colObj.rows, row)
    end

    -- Mensagem quando a coluna estiver vazia
    local emptyText = panel:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    emptyText:SetPoint("CENTER", panel, "CENTER", 0, -18)
    emptyText:SetWidth(420)
    emptyText:SetJustifyH("CENTER")
    emptyText:Hide()
    colObj.emptyText = emptyText

    return colObj
end

-- =========================================================================
-- CONSTRUÇÃO DA SUB-ABA: DASHBOARD DE MEMBROS (50 POR PÁGINA + LEGENDA + TOTAIS)
-- =========================================================================

function RewardView:createDashboardUI(parent)
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local dash = CreateFrame("Frame", nil, parent)
    dash:SetPoint("TOPLEFT", parent, "TOPLEFT", 16, -90)
    dash:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -16, 12)
    self._dashboardContainer = dash

    -- 1. Container principal da Tabela da Dashboard (378px de altura)
    local tableBox = CreateFrame("Frame", nil, dash, template)
    tableBox:SetPoint("TOPLEFT", dash, "TOPLEFT", 0, 0)
    tableBox:SetPoint("TOPRIGHT", dash, "TOPRIGHT", 0, 0)
    tableBox:SetHeight(378)
    if tableBox.SetBackdrop then
        tableBox:SetBackdrop(CONTAINER_BACKDROP)
        tableBox:SetBackdropColor(PALETTE.INSET_BG[1], PALETTE.INSET_BG[2], PALETTE.INSET_BG[3], PALETTE.INSET_BG[4])
        tableBox:SetBackdropBorderColor(PALETTE.INSET_BORDER[1], PALETTE.INSET_BORDER[2], PALETTE.INSET_BORDER[3], PALETTE.INSET_BORDER[4])
    end

    -- Cabeçalho das colunas da Dashboard
    local colHeader = CreateFrame("Frame", nil, tableBox)
    colHeader:SetPoint("TOPLEFT", tableBox, "TOPLEFT", 8, -8)
    colHeader:SetPoint("TOPRIGHT", tableBox, "TOPRIGHT", -28, -8)
    colHeader:SetHeight(24)

    local colHeaderBg = colHeader:CreateTexture(nil, "BACKGROUND")
    colHeaderBg:SetAllPoints(colHeader)
    colHeaderBg:SetColorTexture(0.14, 0.09, 0.03, 0.92)

    local function createSortableHeader(parentBar, x, width, align, sortField)
        local btn = CreateFrame("Button", nil, parentBar)
        btn:SetPoint("TOPLEFT", parentBar, "TOPLEFT", x, 0)
        btn:SetSize(width, 24)
        local txt = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        txt:SetPoint("LEFT", btn, "LEFT", 4, 0)
        txt:SetPoint("RIGHT", btn, "RIGHT", -4, 0)
        txt:SetJustifyH(align or "CENTER")
        btn.text = txt
        btn.sortField = sortField
        btn:SetScript("OnClick", function(b)
            local field = b.dynamicSortField or b.sortField
            if not field then return end
            if self._dashSortField == field then
                self._dashSortAsc = not self._dashSortAsc
            else
                self._dashSortField = field
                self._dashSortAsc = (field == "name")
            end
            self._dashPage = 1
            self._dashScrollOffset = 0
            self:applyDashboardFilters()
        end)
        return btn
    end

    local curX = 4
    self._dashHdrMember = createSortableHeader(colHeader, curX, DASH_COL_MEMBER_W, "LEFT", "name")
    curX = curX + DASH_COL_MEMBER_W

    -- Seta esquerda para deslizar colunas de ganhos quando > 10
    local prevColBtn = CreateFrame("Button", nil, colHeader, "UIPanelButtonTemplate")
    prevColBtn:SetPoint("LEFT", colHeader, "LEFT", curX, 0)
    prevColBtn:SetSize(DASH_COL_ARROW_W, 20)
    prevColBtn:SetText("<")
    prevColBtn:SetScript("OnClick", function()
        if self._dashGainColOffset > 0 then
            self._dashGainColOffset = self._dashGainColOffset - 1
            self:renderDashboardAll()
        end
    end)
    prevColBtn:Hide()
    self._dashPrevColBtn = prevColBtn
    curX = curX + DASH_COL_ARROW_W

    -- 10 cabeçalhos resumidos de Ganhos (G1..G10)
    self._dashGainHeaders = {}
    self._dashGainColX = {}
    for c = 1, DASH_MAX_GAIN_COLS do
        local gx = curX + ((c - 1) * DASH_COL_GAIN_W)
        self._dashGainColX[c] = gx
        local gBtn = createSortableHeader(colHeader, gx, DASH_COL_GAIN_W, "CENTER", nil)
        gBtn:SetScript("OnEnter", function(b)
            if b.gainInfo and GameTooltip then
                local curL = getCurL()
                local g = b.gainInfo
                GameTooltip:SetOwner(b, "ANCHOR_TOP")
                GameTooltip:AddLine(string.format("|cff2ecc71%s|r - |cffffffff%s|r", g.code, g.name))
                GameTooltip:AddLine(string.format("%s |cff2ecc71+%s|r", curL["REWARDS_UNIT_VALUE"] or "Valor unitário:", formatNumber(g.value)), 0.9, 0.9, 0.9)
                if g.description and g.description ~= "" then
                    GameTooltip:AddLine(" ")
                    GameTooltip:AddLine(g.description, 0.9, 0.9, 0.9, true)
                end
                GameTooltip:Show()
            end
        end)
        gBtn:SetScript("OnLeave", function()
            if GameTooltip then GameTooltip:Hide() end
        end)
        table.insert(self._dashGainHeaders, gBtn)
    end
    curX = curX + (DASH_MAX_GAIN_COLS * DASH_COL_GAIN_W)

    -- Seta direita para deslizar colunas de ganhos quando > 10
    local nextColBtn = CreateFrame("Button", nil, colHeader, "UIPanelButtonTemplate")
    nextColBtn:SetPoint("LEFT", colHeader, "LEFT", curX, 0)
    nextColBtn:SetSize(DASH_COL_ARROW_W, 20)
    nextColBtn:SetText(">")
    nextColBtn:SetScript("OnClick", function()
        local totalGains = self._dashData and #self._dashData.gainItems or 0
        local maxColOff = math.max(0, totalGains - DASH_MAX_GAIN_COLS)
        if self._dashGainColOffset < maxColOff then
            self._dashGainColOffset = self._dashGainColOffset + 1
            self:renderDashboardAll()
        end
    end)
    nextColBtn:Hide()
    self._dashNextColBtn = nextColBtn
    curX = curX + DASH_COL_ARROW_W

    self._dashColExpX = curX
    self._dashHdrExp = createSortableHeader(colHeader, curX, DASH_COL_EXP_W, "RIGHT", "expensesTotal")
    curX = curX + DASH_COL_EXP_W

    self._dashColGainsX = curX
    self._dashHdrGains = createSortableHeader(colHeader, curX, DASH_COL_GAINS_W, "RIGHT", "gainsTotal")
    curX = curX + DASH_COL_GAINS_W

    self._dashColTotalX = curX
    self._dashHdrTotal = createSortableHeader(colHeader, curX, DASH_COL_TOTAL_W, "RIGHT", "balance")

    -- ScrollBar vertical (navega dentro dos 50 membros da página atual)
    tableBox.SetVerticalScroll = tableBox.SetVerticalScroll or function() end
    local scrollBar = CreateFrame("Slider", "GM_RewardDashScrollBar", tableBox, "UIPanelScrollBarTemplate")
    scrollBar:SetPoint("TOPRIGHT", tableBox, "TOPRIGHT", -6, -48)
    scrollBar:SetPoint("BOTTOMRIGHT", tableBox, "BOTTOMRIGHT", -6, 48)
    scrollBar:SetScript("OnValueChanged", function(_, val)
        local newOff = math.floor(val + 0.5)
        if newOff ~= self._dashScrollOffset then
            self._dashScrollOffset = newOff
            self:renderDashboardRows()
        end
    end)
    scrollBar:SetMinMaxValues(0, 0)
    scrollBar:SetValueStep(1)
    if scrollBar.SetObeyStepOnDrag then scrollBar:SetObeyStepOnDrag(true) end
    scrollBar:SetValue(0)

    local upBtn = _G["GM_RewardDashScrollBarScrollUpButton"]
    if upBtn then
        upBtn:SetScript("OnClick", function()
            scrollBar:SetValue(math.max(0, self._dashScrollOffset - 1))
        end)
    end
    local downBtn = _G["GM_RewardDashScrollBarScrollDownButton"]
    if downBtn then
        downBtn:SetScript("OnClick", function()
            local _, maxVal = scrollBar:GetMinMaxValues()
            scrollBar:SetValue(math.min(maxVal or 0, self._dashScrollOffset + 1))
        end)
    end
    self._dashScrollBar = scrollBar

    tableBox:EnableMouseWheel(true)
    tableBox:SetScript("OnMouseWheel", function(_, delta)
        local _, maxVal = scrollBar:GetMinMaxValues()
        local target = math.max(0, math.min(maxVal or 0, self._dashScrollOffset - delta))
        scrollBar:SetValue(target)
    end)

    -- Pool fixo de 11 linhas visíveis de membros (zero frame leak)
    self._dashRows = {}
    for i = 1, DASH_VISIBLE_ROWS do
        local row = CreateFrame("Button", nil, tableBox)
        row:SetHeight(DASH_ROW_HEIGHT - 2)
        row:SetPoint("TOPLEFT", colHeader, "BOTTOMLEFT", 0, -4 - ((i - 1) * DASH_ROW_HEIGHT))
        row:SetPoint("TOPRIGHT", colHeader, "BOTTOMRIGHT", 0, -4 - ((i - 1) * DASH_ROW_HEIGHT))

        local bg = row:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(row)
        local baseColor = (i % 2 == 0) and PALETTE.ROW_EVEN or PALETTE.ROW_ODD
        bg:SetColorTexture(baseColor[1], baseColor[2], baseColor[3], baseColor[4])
        row.bg = bg
        row.baseColor = baseColor

        local nameTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        nameTxt:SetPoint("LEFT", row, "LEFT", 8, 0)
        nameTxt:SetWidth(DASH_COL_MEMBER_W - 6)
        nameTxt:SetJustifyH("LEFT")
        if nameTxt.SetWordWrap then nameTxt:SetWordWrap(false) end
        row.nameTxt = nameTxt

        row.gainCells = {}
        for c = 1, DASH_MAX_GAIN_COLS do
            local cell = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            cell:SetPoint("LEFT", row, "LEFT", self._dashGainColX[c], 0)
            cell:SetWidth(DASH_COL_GAIN_W)
            cell:SetJustifyH("CENTER")
            row.gainCells[c] = cell
        end

        local expTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        expTxt:SetPoint("LEFT", row, "LEFT", self._dashColExpX, 0)
        expTxt:SetWidth(DASH_COL_EXP_W - 4)
        expTxt:SetJustifyH("RIGHT")
        row.expTxt = expTxt

        local gainsTxt = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        gainsTxt:SetPoint("LEFT", row, "LEFT", self._dashColGainsX, 0)
        gainsTxt:SetWidth(DASH_COL_GAINS_W - 4)
        gainsTxt:SetJustifyH("RIGHT")
        row.gainsTxt = gainsTxt

        local totalTxt = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        totalTxt:SetPoint("LEFT", row, "LEFT", self._dashColTotalX, 0)
        totalTxt:SetWidth(DASH_COL_TOTAL_W - 4)
        totalTxt:SetJustifyH("RIGHT")
        row.totalTxt = totalTxt

        row:SetScript("OnEnter", function(r)
            r.bg:SetColorTexture(0.18, 0.12, 0.04, 0.85)
            if r.rowData and GameTooltip then
                local curL = getCurL()
                local d = r.rowData
                GameTooltip:SetOwner(r, "ANCHOR_TOP")
                GameTooltip:AddLine(colorizeMemberName(d.name, d.class))
                local gainItems = self._dashData and self._dashData.gainItems or {}
                if #gainItems > 0 then
                    GameTooltip:AddLine(" ")
                    for _, g in ipairs(gainItems) do
                        local mult = (d.gainMultsById and d.gainMultsById[g.id]) or 0
                        local val = (d.gainTotalsById and d.gainTotalsById[g.id]) or 0
                        if mult > 0 then
                            GameTooltip:AddLine(string.format("|cff2ecc71%s|r %s: |cffffffffx%s|r = |cff2ecc71+%s|r",
                                g.code, g.name, formatNumber(mult), formatNumber(val)), 0.9, 0.9, 0.9)
                        end
                    end
                end
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(string.format("%s |cff2ecc71+%s|r   |   %s |cffe74c3c-%s|r   |   %s |cffffd200%s|r",
                    curL["REWARDS_SUM_GAINS"] or "Total Ganhos:", formatNumber(d.gainsTotal),
                    curL["REWARDS_SUM_EXPENSES"] or "Total Despesas:", formatNumber(d.expensesTotal),
                    curL["REWARDS_SUM_BALANCE"] or "Saldo:", formatNumber(d.balance)
                ))
                GameTooltip:AddLine("|cff888888" .. (curL["REWARDS_DASH_CLICK_HINT"] or "Clique para abrir a aba de Recompensas deste membro") .. "|r")
                GameTooltip:Show()
            end
        end)
        row:SetScript("OnLeave", function(r)
            r.bg:SetColorTexture(r.baseColor[1], r.baseColor[2], r.baseColor[3], r.baseColor[4])
            if GameTooltip then GameTooltip:Hide() end
        end)
        row:SetScript("OnClick", function(r)
            if r.rowData and r.rowData.member and self._onMemberClickCallback then
                self._onMemberClickCallback(r.rowData.member)
            end
        end)

        row:Hide()
        table.insert(self._dashRows, row)
    end

    -- Mensagem quando não há membros no filtro
    local emptyDashTxt = tableBox:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    emptyDashTxt:SetPoint("CENTER", tableBox, "CENTER", 0, -4)
    emptyDashTxt:SetWidth(520)
    emptyDashTxt:SetJustifyH("CENTER")
    emptyDashTxt:Hide()
    self._dashEmptyText = emptyDashTxt

    -- Linha Fixa de Total Geral no fim da tabela (somando cada benefício)
    local totalSep = tableBox:CreateTexture(nil, "ARTWORK")
    totalSep:SetPoint("BOTTOMLEFT", tableBox, "BOTTOMLEFT", 8, 33)
    totalSep:SetPoint("BOTTOMRIGHT", tableBox, "BOTTOMRIGHT", -28, 33)
    totalSep:SetHeight(1)
    totalSep:SetColorTexture(PALETTE.FRAME_BORDER[1], PALETTE.FRAME_BORDER[2], PALETTE.FRAME_BORDER[3], 0.85)

    local totalRow = CreateFrame("Frame", nil, tableBox)
    totalRow:SetPoint("BOTTOMLEFT", tableBox, "BOTTOMLEFT", 8, 7)
    totalRow:SetPoint("BOTTOMRIGHT", tableBox, "BOTTOMRIGHT", -28, 7)
    totalRow:SetHeight(25)
    totalRow:EnableMouse(true)

    local totalBg = totalRow:CreateTexture(nil, "BACKGROUND")
    totalBg:SetAllPoints(totalRow)
    totalBg:SetColorTexture(0.16, 0.11, 0.04, 0.94)

    local totalLabel = totalRow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    totalLabel:SetPoint("LEFT", totalRow, "LEFT", 8, 0)
    totalLabel:SetWidth(DASH_COL_MEMBER_W - 6)
    totalLabel:SetJustifyH("LEFT")
    self._dashTotalLabel = totalLabel

    self._dashTotalCells = {}
    for c = 1, DASH_MAX_GAIN_COLS do
        local cell = totalRow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        cell:SetPoint("LEFT", totalRow, "LEFT", self._dashGainColX[c], 0)
        cell:SetWidth(DASH_COL_GAIN_W)
        cell:SetJustifyH("CENTER")
        self._dashTotalCells[c] = cell
    end

    local totalExpTxt = totalRow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    totalExpTxt:SetPoint("LEFT", totalRow, "LEFT", self._dashColExpX, 0)
    totalExpTxt:SetWidth(DASH_COL_EXP_W - 4)
    totalExpTxt:SetJustifyH("RIGHT")
    self._dashTotalExpTxt = totalExpTxt

    local totalGainsTxt = totalRow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    totalGainsTxt:SetPoint("LEFT", totalRow, "LEFT", self._dashColGainsX, 0)
    totalGainsTxt:SetWidth(DASH_COL_GAINS_W - 4)
    totalGainsTxt:SetJustifyH("RIGHT")
    self._dashTotalGainsTxt = totalGainsTxt

    local totalBalanceTxt = totalRow:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    totalBalanceTxt:SetPoint("LEFT", totalRow, "LEFT", self._dashColTotalX, 0)
    totalBalanceTxt:SetWidth(DASH_COL_TOTAL_W - 4)
    totalBalanceTxt:SetJustifyH("RIGHT")
    self._dashTotalBalanceTxt = totalBalanceTxt

    totalRow:SetScript("OnEnter", function(tr)
        if GameTooltip then
            local curL = getCurL()
            GameTooltip:SetOwner(tr, "ANCHOR_TOP")
            GameTooltip:AddLine("|cffffd200" .. (curL["REWARDS_DASH_GUILD_TOTAL"] or "TOTAL DA GUILDA") .. "|r")
            GameTooltip:AddLine(curL["REWARDS_DASH_GUILD_TOTAL_TT"] or "Soma de cada benefício na guilda. Famílias Main+Alts são contabilizadas uma única vez.", 0.9, 0.9, 0.9, true)
            GameTooltip:Show()
        end
    end)
    totalRow:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)

    -- 2. Caixa de Legenda dos Ganhos (embaixo da dashboard)
    local legendBox = CreateFrame("Frame", nil, dash, template)
    legendBox:SetPoint("TOPLEFT", tableBox, "BOTTOMLEFT", 0, -6)
    legendBox:SetPoint("TOPRIGHT", tableBox, "BOTTOMRIGHT", 0, -6)
    legendBox:SetHeight(86)
    legendBox:EnableMouse(true)
    if legendBox.SetBackdrop then
        legendBox:SetBackdrop(SUB_CONTAINER_BACKDROP)
        legendBox:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], 0.90)
        legendBox:SetBackdropBorderColor(PALETTE.INSET_BORDER[1], PALETTE.INSET_BORDER[2], PALETTE.INSET_BORDER[3], 0.90)
    end

    local legendTitle = legendBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    legendTitle:SetPoint("TOPLEFT", legendBox, "TOPLEFT", 10, -7)
    self._dashLegendTitle = legendTitle

    local legendBody = legendBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    legendBody:SetPoint("TOPLEFT", legendTitle, "BOTTOMLEFT", 0, -4)
    legendBody:SetPoint("BOTTOMRIGHT", legendBox, "BOTTOMRIGHT", -10, 6)
    legendBody:SetJustifyH("LEFT")
    legendBody:SetJustifyV("TOP")
    legendBody:SetSpacing(3)
    self._dashLegendBody = legendBody

    legendBox:SetScript("OnEnter", function(lb)
        local gainItems = self._dashData and self._dashData.gainItems or {}
        if #gainItems > 0 and GameTooltip then
            local curL = getCurL()
            GameTooltip:SetOwner(lb, "ANCHOR_TOP")
            GameTooltip:AddLine("|cffffd200" .. (curL["REWARDS_DASH_LEGEND_TITLE"] or "LEGENDA DOS GANHOS:") .. "|r")
            for _, g in ipairs(gainItems) do
                local descPart = (g.description and g.description ~= "") and (" — |cffaaaaaa" .. g.description .. "|r") or ""
                GameTooltip:AddLine(string.format("|cff2ecc71%s|r = |cffffffff%s|r (|cff2ecc71+%s|r)%s",
                    g.code, g.name, formatNumber(g.value), descPart), 1, 1, 1, true)
            end
            GameTooltip:Show()
        end
    end)
    legendBox:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)

    -- 3. Barra de Paginação (50 membros por página)
    local pagBar = CreateFrame("Frame", nil, dash)
    pagBar:SetPoint("TOPLEFT", legendBox, "BOTTOMLEFT", 0, -6)
    pagBar:SetPoint("BOTTOMRIGHT", dash, "BOTTOMRIGHT", 0, 0)

    local pagInfo = pagBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    pagInfo:SetPoint("LEFT", pagBar, "LEFT", 2, 0)
    self._dashPagInfo = pagInfo

    local lastBtn = CreateFrame("Button", nil, pagBar, "UIPanelButtonTemplate")
    lastBtn:SetSize(32, 24)
    lastBtn:SetPoint("RIGHT", pagBar, "RIGHT", 0, 0)
    lastBtn:SetText(">|")
    lastBtn:SetScript("OnClick", function()
        self:setDashboardPage(self._dashTotalPages)
    end)
    self._dashLastBtn = lastBtn

    local nextBtn = CreateFrame("Button", nil, pagBar, "UIPanelButtonTemplate")
    nextBtn:SetSize(82, 24)
    nextBtn:SetPoint("RIGHT", lastBtn, "LEFT", -4, 0)
    nextBtn:SetScript("OnClick", function()
        self:setDashboardPage(self._dashPage + 1)
    end)
    self._dashNextBtn = nextBtn

    local pageText = pagBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    pageText:SetPoint("RIGHT", nextBtn, "LEFT", -10, 0)
    pageText:SetWidth(96)
    pageText:SetJustifyH("CENTER")
    self._dashPageText = pageText

    local prevBtn = CreateFrame("Button", nil, pagBar, "UIPanelButtonTemplate")
    prevBtn:SetSize(82, 24)
    prevBtn:SetPoint("RIGHT", pageText, "LEFT", -10, 0)
    prevBtn:SetScript("OnClick", function()
        self:setDashboardPage(self._dashPage - 1)
    end)
    self._dashPrevBtn = prevBtn

    local firstBtn = CreateFrame("Button", nil, pagBar, "UIPanelButtonTemplate")
    firstBtn:SetSize(32, 24)
    firstBtn:SetPoint("RIGHT", prevBtn, "LEFT", -4, 0)
    firstBtn:SetText("|<")
    firstBtn:SetScript("OnClick", function()
        self:setDashboardPage(1)
    end)
    self._dashFirstBtn = firstBtn
end

-- =========================================================================
-- CONSTRUÇÃO DA SUB-ABA: HISTÓRICO DE ALTERAÇÕES DE PONTOS
-- =========================================================================

function RewardView:createHistoryUI(parent)
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local hist = CreateFrame("Frame", nil, parent)
    hist:SetPoint("TOPLEFT", parent, "TOPLEFT", 16, -90)
    hist:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -16, 12)
    hist:Hide()
    self._historyContainer = hist

    local tableBox = CreateFrame("Frame", nil, hist, template)
    tableBox:SetPoint("TOPLEFT", hist, "TOPLEFT", 0, 0)
    tableBox:SetPoint("BOTTOMRIGHT", hist, "BOTTOMRIGHT", 0, 28)
    if tableBox.SetBackdrop then
        tableBox:SetBackdrop(CONTAINER_BACKDROP)
        tableBox:SetBackdropColor(PALETTE.INSET_BG[1], PALETTE.INSET_BG[2], PALETTE.INSET_BG[3], PALETTE.INSET_BG[4])
        tableBox:SetBackdropBorderColor(PALETTE.INSET_BORDER[1], PALETTE.INSET_BORDER[2], PALETTE.INSET_BORDER[3], PALETTE.INSET_BORDER[4])
    end

    -- Cabeçalho das colunas: DATA/HORA | QUEM ALTEROU | MEMBRO ALTERADO | O QUE ALTEROU
    local colHeader = CreateFrame("Frame", nil, tableBox)
    colHeader:SetPoint("TOPLEFT", tableBox, "TOPLEFT", 8, -8)
    colHeader:SetPoint("TOPRIGHT", tableBox, "TOPRIGHT", -28, -8)
    colHeader:SetHeight(24)

    local colHeaderBg = colHeader:CreateTexture(nil, "BACKGROUND")
    colHeaderBg:SetAllPoints(colHeader)
    colHeaderBg:SetColorTexture(0.14, 0.09, 0.03, 0.92)

    local hDate = colHeader:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hDate:SetPoint("LEFT", colHeader, "LEFT", 8, 0)
    hDate:SetWidth(142)
    hDate:SetJustifyH("LEFT")
    self._histHdrDate = hDate

    local hActor = colHeader:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hActor:SetPoint("LEFT", hDate, "RIGHT", 10, 0)
    hActor:SetWidth(190)
    hActor:SetJustifyH("LEFT")
    self._histHdrActor = hActor

    local hTarget = colHeader:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hTarget:SetPoint("LEFT", hActor, "RIGHT", 10, 0)
    hTarget:SetWidth(195)
    hTarget:SetJustifyH("LEFT")
    self._histHdrTarget = hTarget

    local hChange = colHeader:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hChange:SetPoint("LEFT", hTarget, "RIGHT", 10, 0)
    hChange:SetPoint("RIGHT", colHeader, "RIGHT", -8, 0)
    hChange:SetJustifyH("LEFT")
    self._histHdrChange = hChange

    -- ScrollBar vertical
    tableBox.SetVerticalScroll = tableBox.SetVerticalScroll or function() end
    local scrollBar = CreateFrame("Slider", "GM_RewardHistoryScrollBar", tableBox, "UIPanelScrollBarTemplate")
    scrollBar:SetPoint("TOPRIGHT", tableBox, "TOPRIGHT", -6, -48)
    scrollBar:SetPoint("BOTTOMRIGHT", tableBox, "BOTTOMRIGHT", -6, 22)
    scrollBar:SetScript("OnValueChanged", function(_, val)
        local newOff = math.floor(val + 0.5)
        if newOff ~= self._historyOffset then
            self._historyOffset = newOff
            self:renderHistoryRows()
        end
    end)
    scrollBar:SetMinMaxValues(0, 0)
    scrollBar:SetValueStep(1)
    if scrollBar.SetObeyStepOnDrag then scrollBar:SetObeyStepOnDrag(true) end
    scrollBar:SetValue(0)

    local upBtn = _G["GM_RewardHistoryScrollBarScrollUpButton"]
    if upBtn then
        upBtn:SetScript("OnClick", function()
            scrollBar:SetValue(math.max(0, self._historyOffset - 1))
        end)
    end
    local downBtn = _G["GM_RewardHistoryScrollBarScrollDownButton"]
    if downBtn then
        downBtn:SetScript("OnClick", function()
            local _, maxVal = scrollBar:GetMinMaxValues()
            scrollBar:SetValue(math.min(maxVal or 0, self._historyOffset + 1))
        end)
    end
    self._histScrollBar = scrollBar

    tableBox:EnableMouseWheel(true)
    tableBox:SetScript("OnMouseWheel", function(_, delta)
        local _, maxVal = scrollBar:GetMinMaxValues()
        local target = math.max(0, math.min(maxVal or 0, self._historyOffset - delta))
        scrollBar:SetValue(target)
    end)

    -- Pool fixo de 14 linhas visíveis (zero frame leak)
    self._historyRows = {}
    for i = 1, HIST_VISIBLE_ROWS do
        local row = CreateFrame("Button", nil, tableBox)
        row:SetHeight(HIST_ROW_HEIGHT - 2)
        row:SetPoint("TOPLEFT", colHeader, "BOTTOMLEFT", 0, -4 - ((i - 1) * HIST_ROW_HEIGHT))
        row:SetPoint("TOPRIGHT", colHeader, "BOTTOMRIGHT", 0, -4 - ((i - 1) * HIST_ROW_HEIGHT))

        local bg = row:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(row)
        local baseColor = (i % 2 == 0) and PALETTE.ROW_EVEN or PALETTE.ROW_ODD
        bg:SetColorTexture(baseColor[1], baseColor[2], baseColor[3], baseColor[4])
        row.bg = bg
        row.baseColor = baseColor

        local dateTxt = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        dateTxt:SetPoint("LEFT", row, "LEFT", 8, 0)
        dateTxt:SetWidth(142)
        dateTxt:SetJustifyH("LEFT")
        row.dateTxt = dateTxt

        local actorTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        actorTxt:SetPoint("LEFT", dateTxt, "RIGHT", 10, 0)
        actorTxt:SetWidth(190)
        actorTxt:SetJustifyH("LEFT")
        if actorTxt.SetWordWrap then actorTxt:SetWordWrap(false) end
        row.actorTxt = actorTxt

        local targetTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        targetTxt:SetPoint("LEFT", actorTxt, "RIGHT", 10, 0)
        targetTxt:SetWidth(195)
        targetTxt:SetJustifyH("LEFT")
        if targetTxt.SetWordWrap then targetTxt:SetWordWrap(false) end
        row.targetTxt = targetTxt

        local changeTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        changeTxt:SetPoint("LEFT", targetTxt, "RIGHT", 10, 0)
        changeTxt:SetPoint("RIGHT", row, "RIGHT", -8, 0)
        changeTxt:SetJustifyH("LEFT")
        if changeTxt.SetWordWrap then changeTxt:SetWordWrap(false) end
        row.changeTxt = changeTxt

        row:SetScript("OnEnter", function(r)
            r.bg:SetColorTexture(0.18, 0.12, 0.04, 0.85)
            if r.entry and GameTooltip then
                local curL = getCurL()
                local e = r.entry
                local isExp = (e.rewardType == RewardItem.TYPE_EXPENSE)
                local hex = isExp and "|cffe74c3c" or "|cff2ecc71"
                local sign = isExp and "-" or "+"
                GameTooltip:SetOwner(r, "ANCHOR_TOP")
                GameTooltip:AddLine(string.format("%s%s|r  |cff888888(%s)|r", hex, e.rewardName or "", e.date or ""))
                GameTooltip:AddLine(string.format("%s: %s", curL["REWARDS_HIST_COL_ACTOR"] or "Quem alterou", colorizeMemberName(e.actor, e.actorClass)), 0.9, 0.9, 0.9)
                GameTooltip:AddLine(string.format("%s: %s", curL["REWARDS_HIST_COL_TARGET"] or "Membro alterado", colorizeMemberName(e.target, e.targetClass)), 0.9, 0.9, 0.9)
                GameTooltip:AddLine(string.format("%s |cffffffffx%s -> x%s|r  (%s%s -> %s|r)",
                    curL["REWARDS_COL_MULT"] or "Mult.:",
                    formatNumber(e.oldMult), formatNumber(e.newMult),
                    hex,
                    ((tonumber(e.oldTotal) or 0) > 0 and (sign .. formatNumber(e.oldTotal)) or "0"),
                    ((tonumber(e.newTotal) or 0) > 0 and (sign .. formatNumber(e.newTotal)) or "0")
                ))
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine("|cff888888" .. (curL["REWARDS_HIST_TT_CLICK"] or "Clique para abrir a aba de Recompensas deste membro") .. "|r")
                GameTooltip:Show()
            end
        end)
        row:SetScript("OnLeave", function(r)
            r.bg:SetColorTexture(r.baseColor[1], r.baseColor[2], r.baseColor[3], r.baseColor[4])
            if GameTooltip then GameTooltip:Hide() end
        end)
        row:SetScript("OnClick", function(r)
            if r.entry and r.entry.target and r.entry.target ~= "" and self._onMemberClickCallback then
                self._onMemberClickCallback(r.entry.target)
            end
        end)

        row:Hide()
        table.insert(self._historyRows, row)
    end

    local emptyHistTxt = tableBox:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    emptyHistTxt:SetPoint("CENTER", tableBox, "CENTER", 0, -4)
    emptyHistTxt:SetWidth(520)
    emptyHistTxt:SetJustifyH("CENTER")
    emptyHistTxt:Hide()
    self._histEmptyText = emptyHistTxt

    local histFooter = hist:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    histFooter:SetPoint("BOTTOMLEFT", hist, "BOTTOMLEFT", 2, 4)
    self._histFooter = histFooter
end

-- =========================================================================
-- CONSTRUÇÃO DA JANELA PRINCIPAL (1180 x 614 — PADRÃO AUDITVIEW)
-- =========================================================================

--- Cria a janela principal de Rewards no tamanho padrão do addon (1180 x 614).
function RewardView:createUI()
    if self._frame then return end

    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local frame = CreateFrame("Frame", "GM_RewardViewFrame", UIParent, template)
    self._frame = frame

    frame:SetSize(1180, 614)
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    frame:SetFrameStrata("DIALOG")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:Hide()

    if _G.GM and _G.GM.hookWindowDrag then
        _G.GM.hookWindowDrag(frame)
    else
        frame:SetMovable(true)
        frame:RegisterForDrag("LeftButton")
        frame:SetScript("OnDragStart", function(f) f:StartMoving() end)
        frame:SetScript("OnDragStop", function(f) f:StopMovingOrSizing() end)
    end

    if UISpecialFrames then
        local exists = false
        for _, n in ipairs(UISpecialFrames) do
            if n == "GM_RewardViewFrame" then exists = true break end
        end
        if not exists then
            table.insert(UISpecialFrames, "GM_RewardViewFrame")
        end
    end

    frame:SetScript("OnHide", function()
        if self._modal then self._modal:Hide() end
        if self._confirmModal then self._confirmModal:Hide() end
    end)

    -- Fundo sólido + textura de pergaminho
    local solidBg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    solidBg:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -8)
    solidBg:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -8, 8)
    solidBg:SetColorTexture(0.04, 0.03, 0.02, 1.0)

    local bgTex = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
    bgTex:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -8)
    bgTex:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -8, 8)
    bgTex:SetTexture("Interface\\AddOns\\" .. (addonName or "GuildManagerForever") .. "\\Textures\\background.tga")
    bgTex:SetAlpha(0.45)

    if frame.SetBackdrop then
        frame:SetBackdrop(DIALOG_BACKDROP)
        frame:SetBackdropColor(PALETTE.FRAME_BG[1], PALETTE.FRAME_BG[2], PALETTE.FRAME_BG[3], 0.20)
        frame:SetBackdropBorderColor(PALETTE.FRAME_BORDER[1], PALETTE.FRAME_BORDER[2], PALETTE.FRAME_BORDER[3], PALETTE.FRAME_BORDER[4])
    end

    -- Botão Fechar [X]
    local closeBtn = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -4)
    closeBtn:SetSize(28, 28)
    closeBtn:SetScript("OnClick", function() self:hide() end)

    -- Ícone e Cabeçalho (alinhado ao padrão AuditView)
    local headerIcon = frame:CreateTexture(nil, "ARTWORK")
    headerIcon:SetSize(28, 28)
    headerIcon:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -14)
    headerIcon:SetTexture("Interface\\Icons\\INV_Misc_Coin_02")
    headerIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    local titleText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    titleText:SetPoint("LEFT", headerIcon, "RIGHT", 10, 0)
    self._titleText = titleText

    local subtitleText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subtitleText:SetPoint("LEFT", titleText, "RIGHT", 12, 0)
    self._subtitleText = subtitleText

    -- Badge de permissão (canto superior direito)
    local permBadge = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    permBadge:SetPoint("RIGHT", closeBtn, "LEFT", -12, 0)
    permBadge:SetJustifyH("RIGHT")
    self._permBadge = permBadge

    -- Divisória do cabeçalho
    local topSep = frame:CreateTexture(nil, "ARTWORK")
    topSep:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -48)
    topSep:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -16, -48)
    topSep:SetHeight(1)
    topSep:SetColorTexture(PALETTE.SEPARATOR[1], PALETTE.SEPARATOR[2], PALETTE.SEPARATOR[3], PALETTE.SEPARATOR[4])

    -- Barra de Sub-abas (Dashboard de Membros | Configuração de Rewards) + controles contextuais à direita
    local topBar = CreateFrame("Frame", nil, frame)
    topBar:SetPoint("TOPLEFT", topSep, "BOTTOMLEFT", 0, -8)
    topBar:SetPoint("TOPRIGHT", topSep, "BOTTOMRIGHT", 0, -8)
    topBar:SetHeight(26)

    local subTabDashBtn = CreateFrame("Button", nil, topBar, template)
    subTabDashBtn:SetSize(166, 25)
    subTabDashBtn:SetPoint("LEFT", topBar, "LEFT", 0, 0)
    if subTabDashBtn.SetBackdrop then subTabDashBtn:SetBackdrop(SUB_CONTAINER_BACKDROP) end
    subTabDashBtn.text = subTabDashBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    subTabDashBtn.text:SetPoint("CENTER", subTabDashBtn, "CENTER", 0, 0)
    subTabDashBtn:SetScript("OnClick", function()
        self:switchSubTab("DASHBOARD")
    end)
    self._subTabDashBtn = subTabDashBtn

    local subTabConfigBtn = CreateFrame("Button", nil, topBar, template)
    subTabConfigBtn:SetSize(174, 25)
    subTabConfigBtn:SetPoint("LEFT", subTabDashBtn, "RIGHT", 6, 0)
    if subTabConfigBtn.SetBackdrop then subTabConfigBtn:SetBackdrop(SUB_CONTAINER_BACKDROP) end
    subTabConfigBtn.text = subTabConfigBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    subTabConfigBtn.text:SetPoint("CENTER", subTabConfigBtn, "CENTER", 0, 0)
    subTabConfigBtn:SetScript("OnClick", function()
        self:switchSubTab("CONFIG")
    end)
    self._subTabConfigBtn = subTabConfigBtn

    local subTabHistBtn = CreateFrame("Button", nil, topBar, template)
    subTabHistBtn:SetSize(108, 25)
    subTabHistBtn:SetPoint("LEFT", subTabConfigBtn, "RIGHT", 6, 0)
    if subTabHistBtn.SetBackdrop then subTabHistBtn:SetBackdrop(SUB_CONTAINER_BACKDROP) end
    subTabHistBtn.text = subTabHistBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    subTabHistBtn.text:SetPoint("CENTER", subTabHistBtn, "CENTER", 0, 0)
    subTabHistBtn:SetScript("OnClick", function()
        self:switchSubTab("HISTORY")
    end)
    self._subTabHistBtn = subTabHistBtn

    local subTabQuestsBtn = CreateFrame("Button", nil, topBar, template)
    subTabQuestsBtn:SetSize(148, 25)
    subTabQuestsBtn:SetPoint("LEFT", subTabHistBtn, "RIGHT", 6, 0)
    if subTabQuestsBtn.SetBackdrop then subTabQuestsBtn:SetBackdrop(SUB_CONTAINER_BACKDROP) end
    subTabQuestsBtn.text = subTabQuestsBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    subTabQuestsBtn.text:SetPoint("CENTER", subTabQuestsBtn, "CENTER", 0, 0)
    subTabQuestsBtn:SetScript("OnClick", function()
        self:switchSubTab("GROUP_QUESTS")
    end)
    self._subTabQuestsBtn = subTabQuestsBtn

    -- Controles da sub-aba CONFIG (busca de itens + botão "+ Novo Ganho / Despesa")
    local addBtn = CreateFrame("Button", nil, topBar, "UIPanelButtonTemplate")
    addBtn:SetSize(185, 24)
    addBtn:SetPoint("RIGHT", topBar, "RIGHT", 0, 0)
    addBtn:SetScript("OnClick", function()
        if not self._canManage then return end
        self:openItemModal(nil, RewardItem.TYPE_GAIN)
    end)
    self._addBtn = addBtn

    local searchEB = CreateFrame("EditBox", nil, topBar, template)
    searchEB:SetSize(260, 24)
    searchEB:SetPoint("RIGHT", addBtn, "LEFT", -10, 0)
    styleEditBox(searchEB)
    local searchPh = searchEB:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    searchPh:SetPoint("LEFT", searchEB, "LEFT", 8, 0)
    self._searchPlaceholder = searchPh

    searchEB:SetScript("OnTextChanged", function(eb)
        local txt = eb:GetText() or ""
        if txt == "" then searchPh:Show() else searchPh:Hide() end
        self._searchText = txt:lower():match("^%s*(.-)%s*$") or ""
        if self._gainCol then self._gainCol.offset = 0 end
        if self._expenseCol then self._expenseCol.offset = 0 end
        self._cfgSearchToken = (self._cfgSearchToken or 0) + 1
        local tok = self._cfgSearchToken
        if C_Timer and C_Timer.After then
            C_Timer.After(0.15, function()
                if self._cfgSearchToken == tok and self:isShown() and self._activeSubTab == "CONFIG" then
                    self:applyFilters()
                end
            end)
        else
            self:applyFilters()
        end
    end)
    self._searchEB = searchEB

    -- Controles da sub-aba DASHBOARD (busca de membro + dica de clique)
    local dashSearchEB = CreateFrame("EditBox", nil, topBar, template)
    dashSearchEB:SetSize(250, 24)
    dashSearchEB:SetPoint("RIGHT", topBar, "RIGHT", 0, 0)
    styleEditBox(dashSearchEB)
    local dashSearchPh = dashSearchEB:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    dashSearchPh:SetPoint("LEFT", dashSearchEB, "LEFT", 8, 0)
    self._dashSearchPlaceholder = dashSearchPh

    dashSearchEB:SetScript("OnTextChanged", function(eb)
        local txt = eb:GetText() or ""
        if txt == "" then dashSearchPh:Show() else dashSearchPh:Hide() end
        self._dashSearchText = txt:lower():match("^%s*(.-)%s*$") or ""
        self._dashPage = 1
        self._dashScrollOffset = 0
        self._dashSearchToken = (self._dashSearchToken or 0) + 1
        local tok = self._dashSearchToken
        if C_Timer and C_Timer.After then
            C_Timer.After(0.15, function()
                if self._dashSearchToken == tok and self:isShown() and self._activeSubTab == "DASHBOARD" then
                    self:applyDashboardFilters()
                end
            end)
        else
            self:applyDashboardFilters()
        end
    end)
    self._dashSearchEB = dashSearchEB

    local dashHintTxt = topBar:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    dashHintTxt:SetPoint("RIGHT", dashSearchEB, "LEFT", -12, 0)
    self._dashTopHint = dashHintTxt

    -- Controle de busca da sub-aba HISTÓRICO (com debounce)
    local histSearchEB = CreateFrame("EditBox", nil, topBar, template)
    histSearchEB:SetSize(300, 24)
    histSearchEB:SetPoint("RIGHT", topBar, "RIGHT", 0, 0)
    styleEditBox(histSearchEB)
    local histSearchPh = histSearchEB:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    histSearchPh:SetPoint("LEFT", histSearchEB, "LEFT", 8, 0)
    self._histSearchPlaceholder = histSearchPh

    histSearchEB:SetScript("OnTextChanged", function(eb)
        local txt = eb:GetText() or ""
        if txt == "" then histSearchPh:Show() else histSearchPh:Hide() end
        self._historySearchText = txt:lower():match("^%s*(.-)%s*$") or ""
        self._historyOffset = 0
        self._histSearchToken = (self._histSearchToken or 0) + 1
        local tok = self._histSearchToken
        if C_Timer and C_Timer.After then
            C_Timer.After(0.15, function()
                if self._histSearchToken == tok and self:isShown() and self._activeSubTab == "HISTORY" then
                    self:applyHistoryFilters()
                end
            end)
        else
            self:applyHistoryFilters()
        end
    end)
    histSearchEB:Hide()
    self._histSearchEB = histSearchEB

    -- Container da sub-aba CONFIGURAÇÃO (2 colunas: Ganhos + Despesas + rodapé)
    local configContainer = CreateFrame("Frame", nil, frame)
    configContainer:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -90)
    configContainer:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -16, 12)
    self._configContainer = configContainer

    local gainCol = self:createColumnPanel(configContainer, RewardItem.TYPE_GAIN, "GM_RewardGainsScrollBar")
    gainCol.panel:SetPoint("TOPLEFT", configContainer, "TOPLEFT", 0, 0)
    gainCol.panel:SetPoint("BOTTOMLEFT", configContainer, "BOTTOMLEFT", 0, 28)
    gainCol.panel:SetWidth(568)
    self._gainCol = gainCol

    local expenseCol = self:createColumnPanel(configContainer, RewardItem.TYPE_EXPENSE, "GM_RewardExpensesScrollBar")
    expenseCol.panel:SetPoint("TOPLEFT", gainCol.panel, "TOPRIGHT", 12, 0)
    expenseCol.panel:SetPoint("BOTTOMRIGHT", configContainer, "BOTTOMRIGHT", 0, 28)
    self._expenseCol = expenseCol

    local footerSummary = configContainer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    footerSummary:SetPoint("BOTTOMLEFT", configContainer, "BOTTOMLEFT", 2, 4)
    self._footerSummary = footerSummary

    local footerNote = configContainer:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    footerNote:SetPoint("BOTTOMRIGHT", configContainer, "BOTTOMRIGHT", -2, 4)
    self._footerNote = footerNote

    -- Container da sub-aba DASHBOARD
    self:createDashboardUI(frame)

    -- Container da sub-aba HISTÓRICO
    self:createHistoryUI(frame)

    -- Container da sub-aba QUESTS EM GRUPO
    self:createGroupQuestsUI(frame)

    -- Abas laterais de navegação unificadas
    if _G.GM and _G.GM.createNavigationSideTabs then
        self._sideTabs = _G.GM.createNavigationSideTabs(frame, "rewards", self)
    end

    self:createItemModal()
    self:createDeleteConfirmModal()
    self:switchSubTab(self._activeSubTab, true)
    self:updateLocale(true)
end

-- =========================================================================
-- ALTERNÂNCIA DE SUB-ABAS (DASHBOARD | CONFIGURAÇÃO)
-- =========================================================================

---@param subTab string @"DASHBOARD"|"CONFIG"|"HISTORY"|"GROUP_QUESTS"
---@param skipRefresh boolean|nil
function RewardView:switchSubTab(subTab, skipRefresh)
    local target = "DASHBOARD"
    if subTab == "CONFIG" then
        target = "CONFIG"
    elseif subTab == "HISTORY" then
        target = "HISTORY"
    elseif subTab == "GROUP_QUESTS" then
        target = "GROUP_QUESTS"
    end
    self._activeSubTab = target

    local isDash = (target == "DASHBOARD")
    local isConfig = (target == "CONFIG")
    local isHist = (target == "HISTORY")
    local isGq = (target == "GROUP_QUESTS")

    if self._dashboardContainer then
        if isDash then self._dashboardContainer:Show() else self._dashboardContainer:Hide() end
    end
    if self._configContainer then
        if isConfig then self._configContainer:Show() else self._configContainer:Hide() end
    end
    if self._historyContainer then
        if isHist then self._historyContainer:Show() else self._historyContainer:Hide() end
    end
    if self._groupQuestsContainer then
        if isGq then self._groupQuestsContainer:Show() else self._groupQuestsContainer:Hide() end
    end

    if self._dashSearchEB then
        if isDash then self._dashSearchEB:Show() else self._dashSearchEB:Hide() end
    end
    if self._dashTopHint then
        if isDash then self._dashTopHint:Show() else self._dashTopHint:Hide() end
    end
    if self._searchEB then
        if isConfig then self._searchEB:Show() else self._searchEB:Hide() end
    end
    if self._addBtn then
        if isConfig then self._addBtn:Show() else self._addBtn:Hide() end
    end
    if self._histSearchEB then
        if isHist then self._histSearchEB:Show() else self._histSearchEB:Hide() end
    end

    self:updateSubTabButtonsVisual()
    if not skipRefresh then
        if (isDash or isHist or isGq) and self._onRefreshCallback and self:isShown() then
            self._onRefreshCallback()
        elseif isDash then
            self:applyDashboardFilters()
        elseif isHist then
            self:applyHistoryFilters()
        elseif isGq then
            self:applyGroupQuestsFilters()
        else
            self:applyFilters()
        end
    end
end

function RewardView:updateSubTabButtonsVisual()
    local curL = getCurL()
    local isDash = (self._activeSubTab == "DASHBOARD")
    local isConfig = (self._activeSubTab == "CONFIG")
    local isHist = (self._activeSubTab == "HISTORY")
    local isGq = (self._activeSubTab == "GROUP_QUESTS")

    local function styleTab(btn, label, active)
        if not btn then return end
        btn.text:SetText((active and "|cffffd200" or "|cffaaaaaa") .. label .. "|r")
        if btn.SetBackdropBorderColor then
            if active then
                btn:SetBackdropBorderColor(PALETTE.FOCUS_BORDER[1], PALETTE.FOCUS_BORDER[2], PALETTE.FOCUS_BORDER[3], 1.0)
                btn:SetBackdropColor(0.16, 0.11, 0.04, 0.95)
            else
                btn:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], 0.75)
                btn:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], 0.80)
            end
        end
    end

    styleTab(self._subTabDashBtn, curL["REWARDS_SUBTAB_DASHBOARD"] or "Dashboard de Membros", isDash)
    styleTab(self._subTabConfigBtn, curL["REWARDS_SUBTAB_CONFIG"] or "Configuração de Rewards", isConfig)
    styleTab(self._subTabHistBtn, curL["REWARDS_SUBTAB_HISTORY"] or "Histórico", isHist)
    styleTab(self._subTabQuestsBtn, curL["REWARDS_SUBTAB_GROUP_QUESTS"] or "Quests em Grupo", isGq)
end

-- =========================================================================
-- LÓGICA E RENDERIZAÇÃO DA SUB-ABA HISTÓRICO
-- =========================================================================

function RewardView:applyHistoryFilters()
    local list = self._historyList or {}
    local filtered = {}
    local q = self._historySearchText or ""

    for i = 1, #list do
        local e = list[i]
        if e then
            local match = true
            if q ~= "" then
                local a = (e.actor or ""):lower()
                local t = (e.target or ""):lower()
                local r = (e.rewardName or ""):lower()
                if not a:find(q, 1, true) and not t:find(q, 1, true) and not r:find(q, 1, true) then
                    match = false
                end
            end
            if match then
                filtered[#filtered + 1] = e
            end
        end
    end

    self._historyFiltered = filtered
    local maxOffset = math.max(0, #filtered - HIST_VISIBLE_ROWS)
    if self._historyOffset > maxOffset then
        self._historyOffset = maxOffset
    end
    if self._histScrollBar then
        self._histScrollBar:SetMinMaxValues(0, maxOffset)
        self._histScrollBar:SetValue(self._historyOffset)
    end

    local curL = getCurL()
    if self._histFooter then
        local fmt = curL["REWARDS_HIST_FOOTER_FMT"] or "Exibindo %d de %d registro(s) de alteração"
        self._histFooter:SetText("|cffcccccc" .. string.format(fmt, #filtered, #list) .. "|r")
    end

    self:renderHistoryRows()
end

function RewardView:renderHistoryRows()
    local curL = getCurL()
    local filtered = self._historyFiltered or {}

    if #filtered == 0 then
        if self._histEmptyText then
            self._histEmptyText:SetText(curL["REWARDS_HIST_EMPTY"] or "Nenhuma alteração de pontos registrada ainda.")
            self._histEmptyText:Show()
        end
    else
        if self._histEmptyText then self._histEmptyText:Hide() end
    end

    local gainTag = "|cff2ecc71[" .. (curL["REWARDS_TYPE_GAIN"] or "GANHO"):upper() .. "]|r"
    local expTag = "|cffe74c3c[" .. (curL["REWARDS_TYPE_EXPENSE"] or "DESPESA"):upper() .. "]|r"

    for i = 1, HIST_VISIBLE_ROWS do
        local row = self._historyRows[i]
        local e = filtered[self._historyOffset + i]
        if e then
            row.entry = e
            row.dateTxt:SetText(e.date or "-")
            row.actorTxt:SetText(colorizeMemberName(e.actor or "?", e.actorClass))
            row.targetTxt:SetText(colorizeMemberName(e.target or "?", e.targetClass))

            local isExp = (e.rewardType == RewardItem.TYPE_EXPENSE)
            local hex = isExp and "|cffe74c3c" or "|cff2ecc71"
            local sign = isExp and "-" or "+"
            local oldTotStr = (tonumber(e.oldTotal) or 0) > 0 and (sign .. formatNumber(e.oldTotal)) or "0"
            local newTotStr = (tonumber(e.newTotal) or 0) > 0 and (sign .. formatNumber(e.newTotal)) or "0"

            row.changeTxt:SetText(string.format("%s |cffffffff%s|r: |cffaaaaaa x%s|r -> |cffffd200x%s|r  (%s%s -> %s|r)",
                isExp and expTag or gainTag,
                e.rewardName or "",
                formatNumber(e.oldMult),
                formatNumber(e.newMult),
                hex,
                oldTotStr,
                newTotStr
            ))
            row:Show()
        else
            row.entry = nil
            row:Hide()
        end
    end
end

-- =========================================================================
-- LÓGICA E RENDERIZAÇÃO DA DASHBOARD (50 MEMBROS/PÁGINA)
-- =========================================================================

function RewardView:setDashboardPage(pageNum)
    local target = math.max(1, math.min(self._dashTotalPages or 1, math.floor(tonumber(pageNum) or 1)))
    if target ~= self._dashPage then
        self._dashPage = target
        self._dashScrollOffset = 0
        self:renderDashboardAll()
    end
end

function RewardView:applyDashboardFilters()
    local rows = (self._dashData and self._dashData.rows) or {}
    local filtered = {}

    for _, r in ipairs(rows) do
        local match = true
        if self._dashSearchText ~= "" then
            local n = r.nameLower or (r.name or ""):lower()
            match = (n:find(self._dashSearchText, 1, true) ~= nil)
        end
        if match then
            table.insert(filtered, r)
        end
    end

    local field = self._dashSortField or "balance"
    local asc = (self._dashSortAsc == true)
    local gainSortId = field:match("^gain:(.+)$")

    table.sort(filtered, function(a, b)
        local va, vb
        if field == "name" then
            va, vb = a.nameLower or "", b.nameLower or ""
        elseif gainSortId then
            va = (a.gainTotalsById and a.gainTotalsById[gainSortId]) or 0
            vb = (b.gainTotalsById and b.gainTotalsById[gainSortId]) or 0
        elseif field == "gainsTotal" then
            va, vb = a.gainsTotal or 0, b.gainsTotal or 0
        elseif field == "expensesTotal" then
            va, vb = a.expensesTotal or 0, b.expensesTotal or 0
        else
            va, vb = a.balance or 0, b.balance or 0
        end

        if va ~= vb then
            if asc then return va < vb else return va > vb end
        end
        return (a.nameLower or "") < (b.nameLower or "")
    end)

    self._dashFilteredRows = filtered
    self._dashTotalPages = math.max(1, math.ceil(#filtered / DASH_PAGE_SIZE))
    if self._dashPage > self._dashTotalPages then
        self._dashPage = self._dashTotalPages
    end
    if self._dashPage < 1 then
        self._dashPage = 1
    end

    self:renderDashboardAll()
end

function RewardView:renderDashboardAll()
    if not self._dashboardContainer then return end
    local curL = getCurL()
    local gainItems = (self._dashData and self._dashData.gainItems) or {}
    local totalGainsCount = #gainItems

    local maxColOff = math.max(0, totalGainsCount - DASH_MAX_GAIN_COLS)
    if self._dashGainColOffset > maxColOff then
        self._dashGainColOffset = maxColOff
    end

    -- Setas horizontais só aparecem se houver mais de 10 ganhos cadastrados
    if self._dashPrevColBtn and self._dashNextColBtn then
        if totalGainsCount > DASH_MAX_GAIN_COLS then
            self._dashPrevColBtn:Show()
            self._dashNextColBtn:Show()
            if self._dashGainColOffset > 0 then self._dashPrevColBtn:Enable() else self._dashPrevColBtn:Disable() end
            if self._dashGainColOffset < maxColOff then self._dashNextColBtn:Enable() else self._dashNextColBtn:Disable() end
        else
            self._dashPrevColBtn:Hide()
            self._dashNextColBtn:Hide()
        end
    end

    -- Atualiza cabeçalhos das colunas fixas com seta de ordenação
    local function sortSuffix(f)
        if self._dashSortField ~= f then return "" end
        return self._dashSortAsc and " ^" or " v"
    end

    if self._dashHdrMember then
        self._dashHdrMember.text:SetText((curL["REWARDS_DASH_COL_MEMBER"] or "MEMBRO") .. sortSuffix("name"))
    end
    if self._dashHdrExp then
        self._dashHdrExp.text:SetText("|cffe74c3c" .. (curL["REWARDS_DASH_COL_EXPENSES"] or "DESP.") .. sortSuffix("expensesTotal") .. "|r")
    end
    if self._dashHdrGains then
        self._dashHdrGains.text:SetText("|cff2ecc71" .. (curL["REWARDS_DASH_COL_GAINS"] or "GANHOS") .. sortSuffix("gainsTotal") .. "|r")
    end
    if self._dashHdrTotal then
        self._dashHdrTotal.text:SetText("|cffffd200" .. (curL["REWARDS_DASH_COL_TOTAL"] or "TOTAL") .. sortSuffix("balance") .. "|r")
    end

    -- Atualiza cabeçalhos resumidos de ganhos (G1..G10) + linha de totais gerais por coluna
    local colTotals = (self._dashData and self._dashData.columnTotalsById) or {}
    for c = 1, DASH_MAX_GAIN_COLS do
        local g = gainItems[self._dashGainColOffset + c]
        local hdr = self._dashGainHeaders[c]
        local tCell = self._dashTotalCells[c]
        if g then
            hdr.gainInfo = g
            hdr.dynamicSortField = "gain:" .. g.id
            hdr.text:SetText("|cff2ecc71" .. g.code .. sortSuffix("gain:" .. g.id) .. "|r")
            hdr:Show()

            local sumVal = tonumber(colTotals[g.id]) or 0
            if sumVal > 0 then
                tCell:SetText("|cff2ecc71+" .. formatNumber(sumVal) .. "|r")
            else
                tCell:SetText("|cff6666660|r")
            end
            tCell:Show()
        else
            hdr.gainInfo = nil
            hdr.dynamicSortField = nil
            hdr:Hide()
            tCell:SetText("")
            tCell:Hide()
        end
    end

    -- Atualiza totais gerais na linha fixa inferior
    if self._dashTotalLabel then
        self._dashTotalLabel:SetText("|cffffd200" .. (curL["REWARDS_DASH_GUILD_TOTAL"] or "TOTAL DA GUILDA") .. "|r")
    end
    local gExp = (self._dashData and self._dashData.grandExpensesTotal) or 0
    local gGain = (self._dashData and self._dashData.grandGainsTotal) or 0
    local gBal = (self._dashData and self._dashData.grandBalance) or 0

    if self._dashTotalExpTxt then
        self._dashTotalExpTxt:SetText(gExp > 0 and ("|cffe74c3c-" .. formatNumber(gExp) .. "|r") or "|cff6666660|r")
    end
    if self._dashTotalGainsTxt then
        self._dashTotalGainsTxt:SetText(gGain > 0 and ("|cff2ecc71+" .. formatNumber(gGain) .. "|r") or "|cff6666660|r")
    end
    if self._dashTotalBalanceTxt then
        local bCol = (gBal > 0) and "|cff2ecc71+" or ((gBal < 0) and "|cffe74c3c" or "|cffffd200")
        self._dashTotalBalanceTxt:SetText(bCol .. formatNumber(gBal) .. "|r")
    end

    -- Atualiza Legenda dos Ganhos embaixo da dashboard
    if self._dashLegendTitle then
        self._dashLegendTitle:SetText("|cffffd200" .. (curL["REWARDS_DASH_LEGEND_TITLE"] or "LEGENDA DOS GANHOS:") .. "|r")
    end
    if self._dashLegendBody then
        if totalGainsCount == 0 then
            self._dashLegendBody:SetText("|cff888888" .. (curL["REWARDS_DASH_LEGEND_EMPTY"] or "Nenhum Ganho cadastrado ainda. Acesse 'Configuração de Rewards' para criar.") .. "|r")
        else
            local parts = {}
            for _, g in ipairs(gainItems) do
                table.insert(parts, string.format("|cff2ecc71%s|r = |cffffffff%s|r |cffaaaaaa(+%s)|r", g.code, g.name, formatNumber(g.value)))
            end
            self._dashLegendBody:SetText(table.concat(parts, "   |cff666666•|r   "))
        end
    end

    -- Calcula janela da página atual (50 membros por página)
    local totalFiltered = #self._dashFilteredRows
    local pageStart = ((self._dashPage - 1) * DASH_PAGE_SIZE) + 1
    local pageEnd = math.min(totalFiltered, self._dashPage * DASH_PAGE_SIZE)
    local pageCount = (totalFiltered > 0 and pageEnd >= pageStart) and (pageEnd - pageStart + 1) or 0

    local maxScroll = math.max(0, pageCount - DASH_VISIBLE_ROWS)
    if self._dashScrollOffset > maxScroll then
        self._dashScrollOffset = maxScroll
    end
    if self._dashScrollBar then
        self._dashScrollBar:SetMinMaxValues(0, maxScroll)
        self._dashScrollBar:SetValue(self._dashScrollOffset)
    end

    -- Atualiza controles de paginação
    if self._dashPageText then
        local fmt = curL["REWARDS_DASH_PAGE_FMT"] or "Página %d / %d"
        self._dashPageText:SetText(string.format(fmt, self._dashPage, self._dashTotalPages))
    end
    if self._dashPagInfo then
        if totalFiltered == 0 then
            self._dashPagInfo:SetText("|cff8888880|r")
        else
            local fmt = curL["REWARDS_DASH_SHOWING_FMT"] or "Exibindo %d-%d de %d membros (50 por página)"
            self._dashPagInfo:SetText("|cffcccccc" .. string.format(fmt, pageStart, pageEnd, totalFiltered) .. "|r")
        end
    end

    local canPrev = (self._dashPage > 1)
    local canNext = (self._dashPage < self._dashTotalPages)
    if self._dashFirstBtn then if canPrev then self._dashFirstBtn:Enable() else self._dashFirstBtn:Disable() end end
    if self._dashPrevBtn then if canPrev then self._dashPrevBtn:Enable() else self._dashPrevBtn:Disable() end end
    if self._dashNextBtn then if canNext then self._dashNextBtn:Enable() else self._dashNextBtn:Disable() end end
    if self._dashLastBtn then if canNext then self._dashLastBtn:Enable() else self._dashLastBtn:Disable() end end

    self:renderDashboardRows()
end

function RewardView:renderDashboardRows()
    local curL = getCurL()
    local filtered = self._dashFilteredRows or {}
    local totalFiltered = #filtered
    local gainItems = (self._dashData and self._dashData.gainItems) or {}

    if totalFiltered == 0 then
        if self._dashEmptyText then
            self._dashEmptyText:SetText(curL["REWARDS_DASH_EMPTY_MEMBERS"] or "Nenhum membro da guilda encontrado para este filtro.")
            self._dashEmptyText:Show()
        end
    else
        if self._dashEmptyText then self._dashEmptyText:Hide() end
    end

    local pageStart = ((self._dashPage - 1) * DASH_PAGE_SIZE) + 1
    local pageEnd = math.min(totalFiltered, self._dashPage * DASH_PAGE_SIZE)

    for i = 1, DASH_VISIBLE_ROWS do
        local row = self._dashRows[i]
        local dataIdx = pageStart + self._dashScrollOffset + (i - 1)
        local d = (dataIdx <= pageEnd) and filtered[dataIdx] or nil

        if d then
            row.rowData = d
            row.nameTxt:SetText(colorizeMemberName(d.name, d.class))

            for c = 1, DASH_MAX_GAIN_COLS do
                local g = gainItems[self._dashGainColOffset + c]
                local cell = row.gainCells[c]
                if g then
                    local val = (d.gainTotalsById and d.gainTotalsById[g.id]) or 0
                    if val > 0 then
                        cell:SetText("|cff2ecc71+" .. formatNumber(val) .. "|r")
                    else
                        cell:SetText("|cff555555-|r")
                    end
                    cell:Show()
                else
                    cell:SetText("")
                    cell:Hide()
                end
            end

            if (d.expensesTotal or 0) > 0 then
                row.expTxt:SetText("|cffe74c3c-" .. formatNumber(d.expensesTotal) .. "|r")
            else
                row.expTxt:SetText("|cff555555-|r")
            end

            if (d.gainsTotal or 0) > 0 then
                row.gainsTxt:SetText("|cff2ecc71+" .. formatNumber(d.gainsTotal) .. "|r")
            else
                row.gainsTxt:SetText("|cff6666660|r")
            end

            local bal = d.balance or 0
            local balColor = (bal > 0) and "|cff2ecc71+" or ((bal < 0) and "|cffe74c3c" or "|cff888888")
            row.totalTxt:SetText(balColor .. formatNumber(bal) .. "|r")

            row:Show()
        else
            row.rowData = nil
            row:Hide()
        end
    end
end

-- =========================================================================
-- MODAIS DA CONFIGURAÇÃO (CRIAR / EDITAR / EXCLUIR)
-- =========================================================================

--- Cria o modal reutilizável para criar/editar um Ganho ou Despesa.
function RewardView:createItemModal()
    if self._modal then return end
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local modal = CreateFrame("Frame", "GM_RewardItemModal", UIParent, template)
    self._modal = modal

    modal:SetSize(430, 325)
    modal:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    modal:SetFrameStrata("DIALOG")
    modal:SetFrameLevel(200)
    modal:SetToplevel(true)
    modal:SetClampedToScreen(true)
    modal:EnableMouse(true)
    modal:SetMovable(true)
    modal:RegisterForDrag("LeftButton")
    modal:SetScript("OnDragStart", function(f) f:StartMoving() end)
    modal:SetScript("OnDragStop", function(f) f:StopMovingOrSizing() end)
    modal:Hide()

    if modal.SetBackdrop then
        modal:SetBackdrop(DIALOG_BACKDROP)
        modal:SetBackdropColor(0.05, 0.03, 0.015, 0.98)
        modal:SetBackdropBorderColor(PALETTE.FRAME_BORDER[1], PALETTE.FRAME_BORDER[2], PALETTE.FRAME_BORDER[3], 1.0)
    end

    local closeBtn = CreateFrame("Button", nil, modal, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", modal, "TOPRIGHT", -4, -4)
    closeBtn:SetScript("OnClick", function() modal:Hide() end)

    local mTitle = modal:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    mTitle:SetPoint("TOPLEFT", modal, "TOPLEFT", 18, -16)
    modal.titleText = mTitle

    -- Seletor de Tipo (Ganho / Despesa)
    local typeLabel = modal:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    typeLabel:SetPoint("TOPLEFT", mTitle, "BOTTOMLEFT", 0, -14)
    modal.typeLabel = typeLabel

    modal.selectedType = RewardItem.TYPE_GAIN

    local gainBtn = CreateFrame("Button", nil, modal, template)
    gainBtn:SetSize(188, 26)
    gainBtn:SetPoint("TOPLEFT", typeLabel, "BOTTOMLEFT", 0, -4)
    if gainBtn.SetBackdrop then gainBtn:SetBackdrop(SUB_CONTAINER_BACKDROP) end
    gainBtn.text = gainBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    gainBtn.text:SetPoint("CENTER", gainBtn, "CENTER", 0, 0)
    modal.gainBtn = gainBtn

    local expenseBtn = CreateFrame("Button", nil, modal, template)
    expenseBtn:SetSize(188, 26)
    expenseBtn:SetPoint("LEFT", gainBtn, "RIGHT", 14, 0)
    if expenseBtn.SetBackdrop then expenseBtn:SetBackdrop(SUB_CONTAINER_BACKDROP) end
    expenseBtn.text = expenseBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    expenseBtn.text:SetPoint("CENTER", expenseBtn, "CENTER", 0, 0)
    modal.expenseBtn = expenseBtn

    local function updateTypeButtons()
        local isGain = (modal.selectedType == RewardItem.TYPE_GAIN)
        if gainBtn.SetBackdropBorderColor then
            if isGain then
                gainBtn:SetBackdropBorderColor(PALETTE.GAIN[1], PALETTE.GAIN[2], PALETTE.GAIN[3], 1.0)
                gainBtn:SetBackdropColor(PALETTE.GAIN[1] * 0.22, PALETTE.GAIN[2] * 0.22, PALETTE.GAIN[3] * 0.22, 0.95)
            else
                gainBtn:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], 0.75)
                gainBtn:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], 0.85)
            end
        end
        if expenseBtn.SetBackdropBorderColor then
            if not isGain then
                expenseBtn:SetBackdropBorderColor(PALETTE.EXPENSE[1], PALETTE.EXPENSE[2], PALETTE.EXPENSE[3], 1.0)
                expenseBtn:SetBackdropColor(PALETTE.EXPENSE[1] * 0.22, PALETTE.EXPENSE[2] * 0.22, PALETTE.EXPENSE[3] * 0.22, 0.95)
            else
                expenseBtn:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], 0.75)
                expenseBtn:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], 0.85)
            end
        end
    end
    modal.updateTypeButtons = updateTypeButtons

    gainBtn:SetScript("OnClick", function()
        modal.selectedType = RewardItem.TYPE_GAIN
        updateTypeButtons()
    end)
    expenseBtn:SetScript("OnClick", function()
        modal.selectedType = RewardItem.TYPE_EXPENSE
        updateTypeButtons()
    end)

    -- Nome + Valor na mesma linha
    local nameLabel = modal:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    nameLabel:SetPoint("TOPLEFT", gainBtn, "BOTTOMLEFT", 0, -12)
    modal.nameLabel = nameLabel

    local nameEB = CreateFrame("EditBox", nil, modal, template)
    nameEB:SetSize(270, 24)
    nameEB:SetPoint("TOPLEFT", nameLabel, "BOTTOMLEFT", 0, -4)
    nameEB:SetMaxLetters(48)
    styleEditBox(nameEB)
    modal.nameEB = nameEB

    local valLabel = modal:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    valLabel:SetPoint("LEFT", nameLabel, "LEFT", 282, 0)
    modal.valLabel = valLabel

    local valEB = CreateFrame("EditBox", nil, modal, template)
    valEB:SetSize(108, 24)
    valEB:SetPoint("LEFT", nameEB, "RIGHT", 12, 0)
    valEB:SetMaxLetters(12)
    styleEditBox(valEB)
    modal.valEB = valEB

    -- Descrição
    local descLabel = modal:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    descLabel:SetPoint("TOPLEFT", nameEB, "BOTTOMLEFT", 0, -12)
    modal.descLabel = descLabel

    local descBox = CreateFrame("Frame", nil, modal, template)
    descBox:SetPoint("TOPLEFT", descLabel, "BOTTOMLEFT", 0, -4)
    descBox:SetSize(390, 74)
    if descBox.SetBackdrop then
        descBox:SetBackdrop(SUB_CONTAINER_BACKDROP)
        descBox:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], 0.90)
        descBox:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], 0.90)
    end
    local descEB = CreateFrame("EditBox", nil, descBox)
    descEB:SetPoint("TOPLEFT", descBox, "TOPLEFT", 6, -5)
    descEB:SetPoint("BOTTOMRIGHT", descBox, "BOTTOMRIGHT", -6, 5)
    descEB:SetMultiLine(true)
    descEB:SetAutoFocus(false)
    descEB:SetFontObject("GameFontHighlightSmall")
    descEB:SetMaxLetters(160)
    descEB:SetScript("OnEscapePressed", function(b) b:ClearFocus() end)
    descBox:EnableMouse(true)
    descBox:SetScript("OnMouseDown", function() descEB:SetFocus() end)
    modal.descEB = descEB

    -- Mensagem de erro inline
    local errTxt = modal:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    errTxt:SetPoint("TOPLEFT", descBox, "BOTTOMLEFT", 0, -6)
    errTxt:SetPoint("RIGHT", modal, "RIGHT", -18, 0)
    errTxt:SetJustifyH("LEFT")
    errTxt:SetTextColor(1.0, 0.30, 0.30)
    modal.errTxt = errTxt

    -- Botões Salvar / Cancelar
    local saveBtn = CreateFrame("Button", nil, modal, "UIPanelButtonTemplate")
    saveBtn:SetSize(116, 26)
    saveBtn:SetPoint("BOTTOMRIGHT", modal, "BOTTOMRIGHT", -18, 16)
    saveBtn:SetScript("OnClick", function()
        local nameVal = modal.nameEB:GetText() or ""
        local numVal = modal.valEB:GetText() or ""
        local descVal = modal.descEB:GetText() or ""
        local ok, err = nil, nil
        if self._editingItemId then
            if self._onUpdateItemCallback then
                ok, err = self._onUpdateItemCallback(self._editingItemId, nameVal, modal.selectedType, numVal, descVal)
            end
        else
            if self._onCreateItemCallback then
                ok, err = self._onCreateItemCallback(nameVal, modal.selectedType, numVal, descVal)
            end
        end
        if ok then
            modal:Hide()
        else
            modal.errTxt:SetText(err or "Erro ao salvar.")
        end
    end)
    modal.saveBtn = saveBtn

    local cancelBtn = CreateFrame("Button", nil, modal, "UIPanelButtonTemplate")
    cancelBtn:SetSize(100, 26)
    cancelBtn:SetPoint("RIGHT", saveBtn, "LEFT", -8, 0)
    cancelBtn:SetScript("OnClick", function() modal:Hide() end)
    modal.cancelBtn = cancelBtn
end

--- Cria o modal reutilizável de confirmação de exclusão.
function RewardView:createDeleteConfirmModal()
    if self._confirmModal then return end
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local modal = CreateFrame("Frame", "GM_RewardDeleteConfirmModal", UIParent, template)
    self._confirmModal = modal

    modal:SetSize(380, 155)
    modal:SetPoint("CENTER", UIParent, "CENTER", 0, 50)
    modal:SetFrameStrata("DIALOG")
    modal:SetFrameLevel(210)
    modal:SetToplevel(true)
    modal:SetClampedToScreen(true)
    modal:EnableMouse(true)
    modal:Hide()

    if modal.SetBackdrop then
        modal:SetBackdrop(DIALOG_BACKDROP)
        modal:SetBackdropColor(0.06, 0.03, 0.015, 0.98)
        modal:SetBackdropBorderColor(PALETTE.EXPENSE[1], PALETTE.EXPENSE[2], PALETTE.EXPENSE[3], 1.0)
    end

    local title = modal:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", modal, "TOP", 0, -16)
    modal.titleText = title

    local body = modal:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    body:SetPoint("TOPLEFT", modal, "TOPLEFT", 20, -46)
    body:SetPoint("TOPRIGHT", modal, "TOPRIGHT", -20, -46)
    body:SetJustifyH("CENTER")
    modal.bodyText = body

    local confirmBtn = CreateFrame("Button", nil, modal, "UIPanelButtonTemplate")
    confirmBtn:SetSize(110, 26)
    confirmBtn:SetPoint("BOTTOMRIGHT", modal, "BOTTOM", -6, 16)
    confirmBtn:SetScript("OnClick", function()
        local item = self._pendingDeleteItem
        self._pendingDeleteItem = nil
        modal:Hide()
        if item and self._onDeleteItemCallback then
            self._onDeleteItemCallback(item:getId())
        end
    end)
    modal.confirmBtn = confirmBtn

    local cancelBtn = CreateFrame("Button", nil, modal, "UIPanelButtonTemplate")
    cancelBtn:SetSize(110, 26)
    cancelBtn:SetPoint("BOTTOMLEFT", modal, "BOTTOM", 6, 16)
    cancelBtn:SetScript("OnClick", function()
        self._pendingDeleteItem = nil
        modal:Hide()
    end)
    modal.cancelBtn = cancelBtn
end

function RewardView:openItemModal(item, defaultType)
    if not self._modal then self:createItemModal() end
    local modal = self._modal
    local curL = getCurL()

    modal.errTxt:SetText("")
    if item then
        self._editingItemId = item:getId()
        modal.titleText:SetText(curL["REWARDS_MODAL_EDIT_TITLE"] or "Editar Ganho / Despesa")
        modal.selectedType = item:getType()
        modal.nameEB:SetText(item:getName() or "")
        modal.valEB:SetText(formatNumber(item:getValue()))
        modal.descEB:SetText(item:getDescription() or "")
    else
        self._editingItemId = nil
        modal.titleText:SetText(curL["REWARDS_MODAL_CREATE_TITLE"] or "Novo Ganho / Despesa")
        modal.selectedType = RewardItem.normalizeType(defaultType)
        modal.nameEB:SetText("")
        modal.valEB:SetText("")
        modal.descEB:SetText("")
    end

    modal.updateTypeButtons()
    modal:Show()
    modal.nameEB:SetFocus()
end

function RewardView:openDeleteConfirmModal(item)
    if not self._confirmModal then self:createDeleteConfirmModal() end
    local modal = self._confirmModal
    local curL = getCurL()
    self._pendingDeleteItem = item
    modal.titleText:SetText(curL["REWARDS_DELETE_TITLE"] or "Excluir Item")
    local fmt = curL["REWARDS_DELETE_CONFIRM"] or "Deseja realmente excluir |cffffd200%s|r? Esta ação será sincronizada com toda a guilda."
    modal.bodyText:SetText(string.format(fmt, item:getName() or ""))
    modal.confirmBtn:SetText(curL["BTN_DELETE"] or "Excluir")
    modal.cancelBtn:SetText(curL["BTN_CANCEL"] or "Cancelar")
    modal:Show()
end

-- =========================================================================
-- ATUALIZAÇÃO DE DADOS, FILTROS DA CONFIGURAÇÃO E LOCALE
-- =========================================================================

function RewardView:setData(items, canManage, dashData, historyList, groupQuestsData)
    self._items = items or {}
    self._canManage = (canManage == true)
    if dashData then
        self._dashData = dashData
    end
    if historyList then
        self._historyList = historyList
    end
    if groupQuestsData then
        self._gqData = groupQuestsData
    end
    self:updatePermissionVisual()
    if self._activeSubTab == "DASHBOARD" then
        self:applyDashboardFilters()
    elseif self._activeSubTab == "HISTORY" then
        self:applyHistoryFilters()
    elseif self._activeSubTab == "GROUP_QUESTS" then
        self:renderGroupQuestsKpis()
        self:applyGroupQuestsFilters()
    else
        self:applyFilters()
    end
end

function RewardView:updatePermissionVisual()
    local curL = getCurL()
    local function setBtnState(btn)
        if not btn then return end
        if self._canManage then
            btn:Enable()
            btn:SetAlpha(1.0)
        else
            btn:Disable()
            btn:SetAlpha(0.45)
        end
    end

    setBtnState(self._addBtn)
    if self._gainCol then setBtnState(self._gainCol.quickAddBtn) end
    if self._expenseCol then setBtnState(self._expenseCol.quickAddBtn) end

    if self._permBadge then
        if self._canManage then
            self._permBadge:SetText("|cff2ecc71" .. (curL["REWARDS_PERM_MANAGE"] or "Líder / Oficial (Edição liberada)") .. "|r")
        else
            self._permBadge:SetText("|cffff9900" .. (curL["REWARDS_PERM_READONLY"] or "Somente Leitura (Líder/Oficiais editam)") .. "|r")
        end
    end
end

function RewardView:applyFilters()
    local gains = {}
    local expenses = {}
    local totalGains = 0
    local totalExpenses = 0

    for _, item in ipairs(self._items or {}) do
        if item:isExpense() then
            totalExpenses = totalExpenses + 1
        else
            totalGains = totalGains + 1
        end

        local matchSearch = true
        if self._searchText ~= "" then
            local n = (item:getName() or ""):lower()
            local d = (item:getDescription() or ""):lower()
            if not n:find(self._searchText, 1, true) and not d:find(self._searchText, 1, true) then
                matchSearch = false
            end
        end

        if matchSearch then
            if item:isExpense() then
                table.insert(expenses, item)
            else
                table.insert(gains, item)
            end
        end
    end

    self._filteredGains = gains
    self._filteredExpenses = expenses

    local curL = getCurL()

    local function syncColumn(colObj, list)
        if not colObj then return end
        colObj.list = list
        local maxOffset = math.max(0, #list - CONFIG_VISIBLE_ROWS)
        if colObj.offset > maxOffset then
            colObj.offset = maxOffset
        end
        if colObj.scrollBar then
            colObj.scrollBar:SetMinMaxValues(0, maxOffset)
            colObj.scrollBar:SetValue(colObj.offset)
        end
        if colObj.titleText then
            if colObj.isExpense then
                colObj.titleText:SetText(string.format("|cffe74c3c%s (%d)|r", (curL["REWARDS_SECTION_EXPENSES"] or "DESPESAS"):upper(), #list))
            else
                colObj.titleText:SetText(string.format("|cff2ecc71%s (%d)|r", (curL["REWARDS_SECTION_GAINS"] or "GANHOS"):upper(), #list))
            end
        end
        self:renderColumnRows(colObj)
    end

    syncColumn(self._gainCol, gains)
    syncColumn(self._expenseCol, expenses)

    if self._footerSummary then
        local fmt = curL["REWARDS_FOOTER_SUMMARY"] or "|cff2ecc71Ganhos: %d|r   |   |cffe74c3cDespesas: %d|r   |   |cffaaaaaaExibindo: %d|r"
        self._footerSummary:SetText(string.format(fmt, totalGains, totalExpenses, #gains + #expenses))
    end
end

function RewardView:renderColumnRows(colObj)
    if not colObj then return end
    local curL = getCurL()
    local list = colObj.list or {}

    if #list == 0 then
        if colObj.emptyText then
            if colObj.isExpense then
                colObj.emptyText:SetText(curL["REWARDS_EMPTY_EXPENSES"] or "Nenhuma Despesa cadastrada ainda.")
            else
                colObj.emptyText:SetText(curL["REWARDS_EMPTY_GAINS"] or "Nenhum Ganho cadastrado ainda.")
            end
            colObj.emptyText:Show()
        end
    else
        if colObj.emptyText then colObj.emptyText:Hide() end
    end

    local editLabel = curL["BTN_EDIT"] or "Editar"
    local delLabel = curL["BTN_DELETE"] or "Excluir"
    local colorHex = colObj.isExpense and "|cffe74c3c" or "|cff2ecc71"
    local sign = colObj.isExpense and "-" or "+"

    for i = 1, CONFIG_VISIBLE_ROWS do
        local row = colObj.rows[i]
        local item = list[colObj.offset + i]
        if item then
            row.item = item
            row.nameTxt:SetText(item:getName() or "")
            row.valTxt:SetText(string.format("%s%s%s|r", colorHex, sign, formatNumber(item:getValue())))
            local desc = item:getDescription() or ""
            row.descTxt:SetText(desc ~= "" and desc or "|cff666666-|r")

            row.editBtn:SetText(editLabel)
            row.delBtn:SetText(delLabel)
            if self._canManage then
                row.editBtn:Show()
                row.delBtn:Show()
            else
                row.editBtn:Hide()
                row.delBtn:Hide()
            end

            row:Show()
        else
            row.item = nil
            row:Hide()
        end
    end
end

function RewardView:updateLocale(skipRender)
    local curL = getCurL()
    if self._titleText then self._titleText:SetText(curL["REWARDS_TITLE"] or "|cffffd200CONFIGURAÇÃO DE REWARDS|r") end
    if self._subtitleText then self._subtitleText:SetText("|cffaaaaaa" .. (curL["REWARDS_SUBTITLE"] or "Cadastre Ganhos e Despesas aplicados aos membros da guilda") .. "|r") end
    if self._searchPlaceholder then self._searchPlaceholder:SetText(curL["REWARDS_SEARCH_PH"] or "Buscar por nome ou descrição...") end
    if self._dashSearchPlaceholder then self._dashSearchPlaceholder:SetText(curL["REWARDS_DASH_SEARCH_PH"] or "Filtrar membro por nome...") end
    if self._dashTopHint then self._dashTopHint:SetText(curL["REWARDS_DASH_CLICK_HINT"] or "Clique em um membro para abrir sua aba de Recompensas") end
    if self._histSearchPlaceholder then self._histSearchPlaceholder:SetText(curL["REWARDS_HIST_SEARCH_PH"] or "Filtrar por quem alterou, membro ou item...") end
    if self._histHdrDate then self._histHdrDate:SetText(curL["REWARDS_HIST_COL_DATE"] or "DATA / HORA") end
    if self._histHdrActor then self._histHdrActor:SetText(curL["REWARDS_HIST_COL_ACTOR"] or "QUEM ALTEROU") end
    if self._histHdrTarget then self._histHdrTarget:SetText(curL["REWARDS_HIST_COL_TARGET"] or "MEMBRO ALTERADO") end
    if self._histHdrChange then self._histHdrChange:SetText(curL["REWARDS_HIST_COL_CHANGE"] or "O QUE ALTEROU") end
    if self._addBtn then self._addBtn:SetText(curL["REWARDS_BTN_NEW"] or "+ Novo Ganho / Despesa") end
    if self._footerNote then self._footerNote:SetText(curL["REWARDS_FOOTER_NOTE"] or "Alts vinculados compartilham os mesmos Rewards do Main.") end
    if self._dashPrevBtn then self._dashPrevBtn:SetText(curL["REWARDS_DASH_PREV_BTN"] or "< Anterior") end
    if self._dashNextBtn then self._dashNextBtn:SetText(curL["REWARDS_DASH_NEXT_BTN"] or "Próxima >") end

    local function updateColHeaders(colObj)
        if not colObj then return end
        if colObj.hName then colObj.hName:SetText(curL["REWARDS_COL_NAME"] or "NOME") end
        if colObj.hValue then colObj.hValue:SetText(curL["REWARDS_COL_VALUE"] or "VALOR") end
        if colObj.hDesc then colObj.hDesc:SetText(curL["REWARDS_COL_DESC"] or "DESCRIÇÃO") end
        if colObj.hActions then colObj.hActions:SetText(curL["REWARDS_COL_ACTIONS"] or "AÇÕES") end
        if colObj.quickAddBtn then
            if colObj.isExpense then
                colObj.quickAddBtn:SetText(curL["REWARDS_BTN_NEW_EXPENSE"] or "+ Nova Despesa")
            else
                colObj.quickAddBtn:SetText(curL["REWARDS_BTN_NEW_GAIN"] or "+ Novo Ganho")
            end
        end
    end

    updateColHeaders(self._gainCol)
    updateColHeaders(self._expenseCol)

    if self._modal then
        local m = self._modal
        m.typeLabel:SetText("|cffffd200" .. (curL["REWARDS_MODAL_TYPE"] or "Tipo:") .. "|r")
        m.gainBtn.text:SetText("|cff2ecc71+ " .. (curL["REWARDS_TYPE_GAIN"] or "Ganho") .. "|r")
        m.expenseBtn.text:SetText("|cffe74c3c- " .. (curL["REWARDS_TYPE_EXPENSE"] or "Despesa") .. "|r")
        m.nameLabel:SetText("|cffffd200" .. (curL["REWARDS_MODAL_NAME"] or "Nome:") .. "|r")
        m.valLabel:SetText("|cffffd200" .. (curL["REWARDS_MODAL_VALUE"] or "Valor:") .. "|r")
        m.descLabel:SetText("|cffffd200" .. (curL["REWARDS_MODAL_DESC"] or "Descrição:") .. "|r")
        m.saveBtn:SetText(curL["BTN_SAVE"] or "Salvar")
        m.cancelBtn:SetText(curL["BTN_CANCEL"] or "Cancelar")
    end

    self:updateSubTabButtonsVisual()
    self:updatePermissionVisual()
    self:updateGroupQuestsFilterVisuals()
    if self._gqSearchPlaceholder then self._gqSearchPlaceholder:SetText(curL["REWARDS_GQ_SEARCH_PH"] or "Buscar por membro ou quest...") end
    if self._gqRefreshBtn then self._gqRefreshBtn:SetText(curL["BTN_REFRESH"] or "Atualizar") end
    if self._gqFooterRight then self._gqFooterRight:SetText(curL["REWARDS_GQ_FOOTER_NOTE"] or "Contabiliza quests finalizadas em grupo com membros da guilda (e colegas com o addon que ajudaram) • Sincronizado P2P.") end

    if not skipRender then
        if self._activeSubTab == "DASHBOARD" then
            self:applyDashboardFilters()
        elseif self._activeSubTab == "HISTORY" then
            self:applyHistoryFilters()
        elseif self._activeSubTab == "GROUP_QUESTS" then
            self:renderGroupQuestsKpis()
            self:applyGroupQuestsFilters()
        else
            self:applyFilters()
        end
    end
end

function RewardView:show()
    if _G.GM and _G.GM.rewardService and _G.GM.rewardService.canManageRewards and not _G.GM.rewardService:canManageRewards() then
        self:hide()
        return
    end
    if not self._frame then self:createUI() end
    if _G.GM and _G.GM.restoreWindowPosition then
        _G.GM.restoreWindowPosition(self._frame)
    end
    self:updateLocale(true)
    if self._onRefreshCallback then
        self._onRefreshCallback()
    elseif self._activeSubTab == "DASHBOARD" then
        self:applyDashboardFilters()
    elseif self._activeSubTab == "HISTORY" then
        self:applyHistoryFilters()
    elseif self._activeSubTab == "GROUP_QUESTS" then
        self:renderGroupQuestsKpis()
        self:applyGroupQuestsFilters()
    else
        self:applyFilters()
    end
    self._frame:Show()
end

function RewardView:hide()
    if self._frame then
        self._frame:Hide()
    end
end

-- =========================================================================
-- SUB-ABA: QUESTS EM GRUPO DA GUILDA
-- =========================================================================

local GQ_VISIBLE_ROWS = 12
local GQ_ROW_HEIGHT = 28

local function createGqKpiCard(parent, xOffset, width, r, g, b)
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local card = CreateFrame("Frame", nil, parent, template)
    card:SetSize(width, 62)
    card:SetPoint("TOPLEFT", parent, "TOPLEFT", xOffset, 0)
    if card.SetBackdrop then
        card:SetBackdrop(SUB_CONTAINER_BACKDROP)
        card:SetBackdropColor(0.04, 0.025, 0.012, 0.92)
        card:SetBackdropBorderColor(r * 0.85, g * 0.85, b * 0.85, 0.90)
    end
    local bar = card:CreateTexture(nil, "ARTWORK")
    bar:SetPoint("TOPLEFT", card, "TOPLEFT", 3, -3)
    bar:SetPoint("TOPRIGHT", card, "TOPRIGHT", -3, -3)
    bar:SetHeight(3)
    bar:SetColorTexture(r, g, b, 0.90)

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

local function styleGqPill(btn, label, active)
    if not btn then return end
    if btn.text then
        btn.text:SetText((active and "|cffffd200" or "|cffaaaaaa") .. (label or "") .. "|r")
    end
    if btn.SetBackdropBorderColor then
        if active then
            btn:SetBackdropBorderColor(PALETTE.FOCUS_BORDER[1], PALETTE.FOCUS_BORDER[2], PALETTE.FOCUS_BORDER[3], 1.0)
            btn:SetBackdropColor(0.20, 0.13, 0.04, 0.95)
        else
            btn:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], 0.75)
            btn:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], 0.80)
        end
    end
end

function RewardView:createGroupQuestsUI(parent)
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local container = CreateFrame("Frame", nil, parent)
    container:SetPoint("TOPLEFT", parent, "TOPLEFT", 16, -90)
    container:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -16, 12)
    container:Hide()
    self._groupQuestsContainer = container

    -- 1. 4 KPI Cards
    local kpiBar = CreateFrame("Frame", nil, container)
    kpiBar:SetPoint("TOPLEFT", container, "TOPLEFT", 0, 0)
    kpiBar:SetPoint("TOPRIGHT", container, "TOPRIGHT", 0, 0)
    kpiBar:SetHeight(62)

    self._gqKpiQuestsCard = createGqKpiCard(kpiBar, 0, 278, 0.95, 0.72, 0.22)
    self._gqKpiCreditsCard = createGqKpiCard(kpiBar, 290, 278, 0.18, 0.80, 0.44)
    self._gqKpiPlayersCard = createGqKpiCard(kpiBar, 580, 278, 0.25, 0.72, 0.95)
    self._gqKpiTopCard = createGqKpiCard(kpiBar, 870, 278, 0.85, 0.55, 0.95)

    -- 2. Barra de filtros (período + busca + atualizar)
    local filterBar = CreateFrame("Frame", nil, container)
    filterBar:SetPoint("TOPLEFT", kpiBar, "BOTTOMLEFT", 0, -6)
    filterBar:SetPoint("TOPRIGHT", kpiBar, "BOTTOMRIGHT", 0, -6)
    filterBar:SetHeight(26)

    local function createPill(anchor, relPoint, xOff, w, days)
        local btn = CreateFrame("Button", nil, filterBar, template)
        btn:SetSize(w, 24)
        btn:SetPoint("LEFT", anchor, relPoint, xOff, 0)
        if btn.SetBackdrop then btn:SetBackdrop(SUB_CONTAINER_BACKDROP) end
        btn.text = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        btn.text:SetPoint("CENTER", btn, "CENTER", 0, 0)
        btn:SetScript("OnClick", function()
            if self._gqPeriodDays == days then return end
            self._gqPeriodDays = days
            self._gqOffset = 0
            self:updateGroupQuestsFilterVisuals()
            if self._onRefreshCallback then
                self._onRefreshCallback()
            end
        end)
        return btn
    end

    self._gqPeriodBtnAll = createPill(filterBar, "LEFT", 0, 114, 0)
    self._gqPeriodBtn30 = createPill(self._gqPeriodBtnAll, "RIGHT", 6, 120, 30)
    self._gqPeriodBtn7 = createPill(self._gqPeriodBtn30, "RIGHT", 6, 114, 7)

    local refreshBtn = CreateFrame("Button", nil, filterBar, "UIPanelButtonTemplate")
    refreshBtn:SetSize(96, 24)
    refreshBtn:SetPoint("RIGHT", filterBar, "RIGHT", 0, 0)
    refreshBtn:SetScript("OnClick", function()
        if self._onRefreshCallback then
            self._onRefreshCallback()
        end
    end)
    self._gqRefreshBtn = refreshBtn

    local searchEB = CreateFrame("EditBox", nil, filterBar, template)
    searchEB:SetSize(250, 24)
    searchEB:SetPoint("RIGHT", refreshBtn, "LEFT", -8, 0)
    styleEditBox(searchEB)
    local searchPh = searchEB:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    searchPh:SetPoint("LEFT", searchEB, "LEFT", 8, 0)
    self._gqSearchPlaceholder = searchPh

    searchEB:SetScript("OnTextChanged", function(eb)
        local txt = eb:GetText() or ""
        if txt == "" then searchPh:Show() else searchPh:Hide() end
        self._gqSearchText = txt:lower():match("^%s*(.-)%s*$") or ""
        self._gqOffset = 0
        self._gqSearchToken = (self._gqSearchToken or 0) + 1
        local tok = self._gqSearchToken
        if C_Timer and C_Timer.After then
            C_Timer.After(0.15, function()
                if self._gqSearchToken == tok and self:isShown() and self._activeSubTab == "GROUP_QUESTS" then
                    self:applyGroupQuestsFilters()
                end
            end)
        else
            self:applyGroupQuestsFilters()
        end
    end)
    self._gqSearchEB = searchEB

    -- 3. Tabela principal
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

    local function createSortableHdr(x, width, align, sortField)
        local btn = CreateFrame("Button", nil, colHdr)
        btn:SetPoint("TOPLEFT", colHdr, "TOPLEFT", x, 0)
        btn:SetSize(width, 24)
        local txt = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        txt:SetPoint("LEFT", btn, "LEFT", 4, 0)
        txt:SetPoint("RIGHT", btn, "RIGHT", -4, 0)
        txt:SetJustifyH(align or "LEFT")
        btn.text = txt
        btn.sortField = sortField
        btn:SetScript("OnClick", function(b)
            if not b.sortField then return end
            if self._gqSortField == b.sortField then
                self._gqSortAsc = not self._gqSortAsc
            else
                self._gqSortField = b.sortField
                self._gqSortAsc = (b.sortField == "name")
            end
            self._gqOffset = 0
            self:applyGroupQuestsFilters()
        end)
        return btn
    end

    self._gqHdrPos = createSortableHdr(4, 40, "CENTER", nil)
    self._gqHdrMember = createSortableHdr(48, 220, "LEFT", "name")
    self._gqHdrTurnedIn = createSortableHdr(274, 90, "CENTER", "turnedInCount")
    self._gqHdrHelped = createSortableHdr(368, 90, "CENTER", "helpedCount")
    self._gqHdrTotal = createSortableHdr(464, 240, "LEFT", "totalQuests")
    self._gqHdrLastQuest = createSortableHdr(712, 265, "LEFT", nil)
    self._gqHdrLastDate = createSortableHdr(982, 120, "CENTER", "lastQuestAt")

    -- ScrollBar vertical (OnValueChanged ANTES de SetMinMaxValues/SetValue!)
    tableBox.SetVerticalScroll = tableBox.SetVerticalScroll or function() end
    local scrollBar = CreateFrame("Slider", "GM_RewardGroupQuestsScrollBar", tableBox, "UIPanelScrollBarTemplate")
    scrollBar:SetPoint("TOPRIGHT", tableBox, "TOPRIGHT", -6, -48)
    scrollBar:SetPoint("BOTTOMRIGHT", tableBox, "BOTTOMRIGHT", -6, 22)
    scrollBar:SetScript("OnValueChanged", function(_, val)
        local newOff = math.floor((val or 0) + 0.5)
        if newOff ~= self._gqOffset then
            self._gqOffset = newOff
            self:renderGroupQuestsRows()
        end
    end)
    scrollBar:SetMinMaxValues(0, 0)
    scrollBar:SetValueStep(1)
    if scrollBar.SetObeyStepOnDrag then scrollBar:SetObeyStepOnDrag(true) end
    scrollBar:SetValue(0)

    local upBtn = _G["GM_RewardGroupQuestsScrollBarScrollUpButton"]
    if upBtn then upBtn:SetScript("OnClick", function() scrollBar:SetValue(math.max(0, self._gqOffset - 1)) end) end
    local downBtn = _G["GM_RewardGroupQuestsScrollBarScrollDownButton"]
    if downBtn then
        downBtn:SetScript("OnClick", function()
            local _, maxV = scrollBar:GetMinMaxValues()
            scrollBar:SetValue(math.min(maxV or 0, self._gqOffset + 1))
        end)
    end
    self._gqScrollBar = scrollBar

    tableBox:EnableMouseWheel(true)
    tableBox:SetScript("OnMouseWheel", function(_, delta)
        local _, maxV = scrollBar:GetMinMaxValues()
        scrollBar:SetValue(math.max(0, math.min(maxV or 0, self._gqOffset - (delta * 3))))
    end)

    -- Pool fixo de 12 linhas (zero frame leak)
    self._gqRows = {}
    for i = 1, GQ_VISIBLE_ROWS do
        local row = CreateFrame("Button", nil, tableBox)
        row:SetPoint("TOPLEFT", colHdr, "BOTTOMLEFT", 0, -4 - ((i - 1) * GQ_ROW_HEIGHT))
        row:SetPoint("TOPRIGHT", colHdr, "BOTTOMRIGHT", 0, -4 - ((i - 1) * GQ_ROW_HEIGHT))
        row:SetHeight(GQ_ROW_HEIGHT)

        local bg = row:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(row)
        local bc = (i % 2 == 0) and PALETTE.ROW_EVEN or PALETTE.ROW_ODD
        bg:SetColorTexture(bc[1], bc[2], bc[3], bc[4])

        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(row)
        hl:SetColorTexture(1.0, 0.78, 0.25, 0.14)

        local posTxt = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        posTxt:SetPoint("LEFT", row, "LEFT", 4, 0)
        posTxt:SetWidth(40)
        posTxt:SetJustifyH("CENTER")
        row.posTxt = posTxt

        local nameTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        nameTxt:SetPoint("LEFT", row, "LEFT", 48, 0)
        nameTxt:SetWidth(220)
        nameTxt:SetJustifyH("LEFT")
        nameTxt:SetWordWrap(false)
        row.nameTxt = nameTxt

        local turnTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        turnTxt:SetPoint("LEFT", row, "LEFT", 274, 0)
        turnTxt:SetWidth(90)
        turnTxt:SetJustifyH("CENTER")
        row.turnTxt = turnTxt

        local helpTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        helpTxt:SetPoint("LEFT", row, "LEFT", 368, 0)
        helpTxt:SetWidth(90)
        helpTxt:SetJustifyH("CENTER")
        row.helpTxt = helpTxt

        local barBg = row:CreateTexture(nil, "ARTWORK")
        barBg:SetPoint("LEFT", row, "LEFT", 468, 0)
        barBg:SetSize(165, 13)
        barBg:SetColorTexture(0.08, 0.06, 0.03, 0.88)
        row.barBg = barBg

        local barFill = row:CreateTexture(nil, "OVERLAY")
        barFill:SetPoint("LEFT", barBg, "LEFT", 0, 0)
        barFill:SetSize(1, 13)
        barFill:SetColorTexture(0.20, 0.78, 0.50, 0.85)
        row.barFill = barFill

        local totalTxt = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        totalTxt:SetPoint("LEFT", barBg, "RIGHT", 8, 0)
        totalTxt:SetWidth(60)
        totalTxt:SetJustifyH("LEFT")
        row.totalTxt = totalTxt

        local lastQTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        lastQTxt:SetPoint("LEFT", row, "LEFT", 712, 0)
        lastQTxt:SetWidth(265)
        lastQTxt:SetJustifyH("LEFT")
        lastQTxt:SetWordWrap(false)
        row.lastQTxt = lastQTxt

        local lastDateTxt = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        lastDateTxt:SetPoint("LEFT", row, "LEFT", 982, 0)
        lastDateTxt:SetWidth(120)
        lastDateTxt:SetJustifyH("CENTER")
        row.lastDateTxt = lastDateTxt

        row:SetScript("OnEnter", function(r)
            local d = r.rowData
            if not d or not GameTooltip then return end
            local curL = getCurL()
            GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
            GameTooltip:ClearLines()
            GameTooltip:AddLine(colorizeMemberName(d.name, d.class), 1, 1, 1)
            if d.rankName and d.rankName ~= "" then
                GameTooltip:AddLine(d.rankName, 0.72, 0.72, 0.72)
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine(curL["REWARDS_GQ_TT_TOTAL"] or "Total de quests em grupo:", tostring(d.totalQuests or 0), 0.85, 0.85, 0.85, 1.0, 0.82, 0.15)
            GameTooltip:AddDoubleLine(curL["REWARDS_GQ_TT_TURNEDIN"] or "Entregues por este jogador:", tostring(d.turnedInCount or 0), 0.85, 0.85, 0.85, 0.25, 0.85, 0.55)
            GameTooltip:AddDoubleLine(curL["REWARDS_GQ_TT_HELPED"] or "Ajudou colegas da guilda:", tostring(d.helpedCount or 0), 0.85, 0.85, 0.85, 0.30, 0.80, 1.0)

            if d.recentQuests and #d.recentQuests > 0 then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(curL["REWARDS_GQ_TT_RECENT"] or "Últimas quests em grupo:", 1.0, 0.82, 0.0)
                local maxR = math.min(#d.recentQuests, 6)
                for idx = 1, maxR do
                    local rq = d.recentQuests[idx]
                    local left = string.format("%s — %s", (rq.date ~= "" and rq.date or "?"), rq.title or "?")
                    local right = rq.isHelper
                        and string.format(curL["REWARDS_GQ_TT_HELPED_WHO_FMT"] or "Ajudou %s", rq.completedBy or "?")
                        or (curL["REWARDS_GQ_TT_TURNED_LABEL"] or "Entregou")
                    GameTooltip:AddDoubleLine(left, right, 0.85, 0.90, 0.85, rq.isHelper and 0.35 or 0.75, rq.isHelper and 0.82 or 0.90, rq.isHelper and 1.0 or 0.75)
                end
            end

            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(curL["REWARDS_DASH_CLICK_HINT"] or "Clique para abrir a aba de Recompensas deste membro.", 0.55, 0.78, 1.0)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function()
            if GameTooltip then GameTooltip:Hide() end
        end)
        row:SetScript("OnClick", function(r)
            local d = r.rowData
            if d and self._onMemberClickCallback then
                self._onMemberClickCallback(d.member or d.name)
            end
        end)

        row:Hide()
        self._gqRows[i] = row
    end

    local emptyTxt = tableBox:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    emptyTxt:SetPoint("CENTER", tableBox, "CENTER", 0, -10)
    emptyTxt:Hide()
    self._gqEmptyText = emptyTxt

    local footerLeft = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    footerLeft:SetPoint("BOTTOMLEFT", container, "BOTTOMLEFT", 4, 2)
    self._gqFooterLeft = footerLeft

    local footerRight = container:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    footerRight:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", -4, 2)
    self._gqFooterRight = footerRight
end

function RewardView:updateGroupQuestsFilterVisuals()
    local curL = getCurL()
    styleGqPill(self._gqPeriodBtnAll, curL["ACTIVITY_PERIOD_ALL"] or "Todo o período", self._gqPeriodDays == 0)
    styleGqPill(self._gqPeriodBtn30, curL["ACTIVITY_PERIOD_30D"] or "Últimos 30 dias", self._gqPeriodDays == 30)
    styleGqPill(self._gqPeriodBtn7, curL["ACTIVITY_PERIOD_7D"] or "Últimos 7 dias", self._gqPeriodDays == 7)
end

function RewardView:renderGroupQuestsKpis()
    local d = self._gqData or {}
    local curL = getCurL()

    if self._gqKpiQuestsCard then
        self._gqKpiQuestsCard.label:SetText(curL["REWARDS_GQ_KPI_QUESTS"] or "QUESTS EM GRUPO")
        self._gqKpiQuestsCard.value:SetText("|cffffd200" .. tostring(d.totalGroupQuests or 0) .. "|r")
        self._gqKpiQuestsCard.sub:SetText("|cff999999" .. (curL["REWARDS_GQ_KPI_QUESTS_SUB"] or "entregas em grupo com a guilda") .. "|r")
    end

    if self._gqKpiCreditsCard then
        self._gqKpiCreditsCard.label:SetText(curL["REWARDS_GQ_KPI_CREDITS"] or "TOTAL CONTABILIZADO")
        self._gqKpiCreditsCard.value:SetText("|cff2ecc71" .. tostring(d.totalCredits or 0) .. "|r")
        self._gqKpiCreditsCard.sub:SetText("|cff999999" .. (curL["REWARDS_GQ_KPI_CREDITS_SUB"] or "entregas + ajudas de membros com addon") .. "|r")
    end

    if self._gqKpiPlayersCard then
        self._gqKpiPlayersCard.label:SetText(curL["REWARDS_GQ_KPI_PLAYERS"] or "MEMBROS PARTICIPANTES")
        self._gqKpiPlayersCard.value:SetText("|cff33ccff" .. tostring(d.activePlayersCount or 0) .. "|r")
        self._gqKpiPlayersCard.sub:SetText("|cff999999" .. (curL["REWARDS_GQ_KPI_PLAYERS_SUB"] or "jogadores com 1+ quest em grupo") .. "|r")
    end

    if self._gqKpiTopCard then
        self._gqKpiTopCard.label:SetText(curL["REWARDS_GQ_KPI_TOP"] or "LÍDER EM QUESTS")
        if d.topPlayer then
            self._gqKpiTopCard.value:SetText(colorizeMemberName(d.topPlayer.name, d.topPlayer.class))
            local fmt = curL["REWARDS_GQ_KPI_TOP_SUB_FMT"] or "%d quest(s) (%d ajudas)"
            self._gqKpiTopCard.sub:SetText("|cffcccccc" .. string.format(fmt, d.topPlayer.totalQuests or 0, d.topPlayer.helpedCount or 0) .. "|r")
        else
            self._gqKpiTopCard.value:SetText("|cff666666-|r")
            self._gqKpiTopCard.sub:SetText("|cff888888" .. (curL["REWARDS_GQ_KPI_NONE"] or "Nenhuma quest registrada ainda") .. "|r")
        end
    end
end

function RewardView:applyGroupQuestsFilters()
    local rows = (self._gqData and self._gqData.rows) or {}
    local filtered = {}
    local q = self._gqSearchText or ""

    for i = 1, #rows do
        local r = rows[i]
        local ok = true
        if q ~= "" then
            local nm = r.nameLower and r.nameLower:find(q, 1, true)
            local lq = r.lastQuestTitle and r.lastQuestTitle:lower():find(q, 1, true)
            ok = (nm ~= nil) or (lq ~= nil)
        end
        if ok then
            filtered[#filtered + 1] = r
        end
    end

    local field = self._gqSortField or "totalQuests"
    local asc = self._gqSortAsc == true
    table.sort(filtered, function(a, b)
        if field == "name" then
            if a.nameLower ~= b.nameLower then return asc and (a.nameLower < b.nameLower) or (a.nameLower > b.nameLower) end
        elseif field == "turnedInCount" then
            if (a.turnedInCount or 0) ~= (b.turnedInCount or 0) then
                return asc and ((a.turnedInCount or 0) < (b.turnedInCount or 0)) or ((a.turnedInCount or 0) > (b.turnedInCount or 0))
            end
        elseif field == "helpedCount" then
            if (a.helpedCount or 0) ~= (b.helpedCount or 0) then
                return asc and ((a.helpedCount or 0) < (b.helpedCount or 0)) or ((a.helpedCount or 0) > (b.helpedCount or 0))
            end
        elseif field == "lastQuestAt" then
            if (a.lastQuestAt or 0) ~= (b.lastQuestAt or 0) then
                return asc and ((a.lastQuestAt or 0) < (b.lastQuestAt or 0)) or ((a.lastQuestAt or 0) > (b.lastQuestAt or 0))
            end
        else
            if (a.totalQuests or 0) ~= (b.totalQuests or 0) then
                return asc and ((a.totalQuests or 0) < (b.totalQuests or 0)) or ((a.totalQuests or 0) > (b.totalQuests or 0))
            end
        end
        if (a.totalQuests or 0) ~= (b.totalQuests or 0) then return (a.totalQuests or 0) > (b.totalQuests or 0) end
        return a.nameLower < b.nameLower
    end)

    self._gqFilteredRows = filtered
    local maxOff = math.max(0, #filtered - GQ_VISIBLE_ROWS)
    if self._gqOffset > maxOff then self._gqOffset = maxOff end
    if self._gqScrollBar then
        self._gqScrollBar:SetMinMaxValues(0, maxOff)
        self._gqScrollBar:SetValue(self._gqOffset)
    end

    local curL = getCurL()
    local function suf(f)
        if self._gqSortField ~= f then return "" end
        return self._gqSortAsc and " ▲" or " ▼"
    end
    if self._gqHdrPos then self._gqHdrPos.text:SetText("#") end
    if self._gqHdrMember then self._gqHdrMember.text:SetText((curL["REWARDS_DASH_COL_MEMBER"] or "MEMBRO") .. suf("name")) end
    if self._gqHdrTurnedIn then self._gqHdrTurnedIn.text:SetText((curL["REWARDS_GQ_COL_TURNEDIN"] or "ENTREGUES") .. suf("turnedInCount")) end
    if self._gqHdrHelped then self._gqHdrHelped.text:SetText((curL["REWARDS_GQ_COL_HELPED"] or "AJUDAS") .. suf("helpedCount")) end
    if self._gqHdrTotal then self._gqHdrTotal.text:SetText("|cffffd200" .. (curL["REWARDS_GQ_COL_TOTAL"] or "TOTAL QUESTS") .. suf("totalQuests") .. "|r") end
    if self._gqHdrLastQuest then self._gqHdrLastQuest.text:SetText(curL["REWARDS_GQ_COL_LAST_QUEST"] or "ÚLTIMA QUEST") end
    if self._gqHdrLastDate then self._gqHdrLastDate.text:SetText((curL["REWARDS_GQ_COL_DATE"] or "DATA") .. suf("lastQuestAt")) end

    if self._gqFooterLeft then
        local fmt = curL["REWARDS_GQ_FOOTER_FMT"] or "Exibindo %d de %d membro(s) com quests em grupo"
        self._gqFooterLeft:SetText("|cffcccccc" .. string.format(fmt, #filtered, #rows) .. "|r")
    end

    self:renderGroupQuestsRows()
end

function RewardView:renderGroupQuestsRows()
    local curL = getCurL()
    local filtered = self._gqFilteredRows or {}
    local maxQ = (self._gqData and self._gqData.maxQuests) or 0
    if maxQ < 1 then maxQ = 1 end

    if #filtered == 0 then
        if self._gqEmptyText then
            self._gqEmptyText:SetText(curL["REWARDS_GQ_EMPTY"] or "Nenhuma quest em grupo da guilda contabilizada neste período.")
            self._gqEmptyText:Show()
        end
    else
        if self._gqEmptyText then self._gqEmptyText:Hide() end
    end

    for i = 1, GQ_VISIBLE_ROWS do
        local row = self._gqRows[i]
        local d = filtered[self._gqOffset + i]
        if d then
            row.rowData = d
            local rankPos = d.rankPosition or (self._gqOffset + i)
            if rankPos == 1 then
                row.posTxt:SetText("|cffffd7001º|r")
            elseif rankPos == 2 then
                row.posTxt:SetText("|cffd9d9d92º|r")
            elseif rankPos == 3 then
                row.posTxt:SetText("|cffcd7f323º|r")
            else
                row.posTxt:SetText("|cff999999" .. tostring(rankPos) .. "º|r")
            end

            local dot = d.isOnline and "|cff2ecc71●|r " or "|cff555555●|r "
            row.nameTxt:SetText(dot .. colorizeMemberName(d.name, d.class))
            row.turnTxt:SetText("|cff2ecc71" .. tostring(d.turnedInCount or 0) .. "|r")
            row.helpTxt:SetText("|cff33ccff" .. tostring(d.helpedCount or 0) .. "|r")

            local ratio = math.min(1, math.max(0.04, (d.totalQuests or 0) / maxQ))
            row.barFill:SetWidth(math.max(4, math.floor(165 * ratio)))
            if rankPos == 1 then
                row.barFill:SetColorTexture(0.95, 0.72, 0.18, 0.90)
            elseif rankPos == 2 then
                row.barFill:SetColorTexture(0.30, 0.75, 0.95, 0.85)
            elseif rankPos == 3 then
                row.barFill:SetColorTexture(0.85, 0.50, 0.22, 0.85)
            else
                row.barFill:SetColorTexture(0.20, 0.78, 0.50, 0.80)
            end

            row.totalTxt:SetText("|cffffd200" .. tostring(d.totalQuests or 0) .. "|r")
            row.lastQTxt:SetText((d.lastQuestTitle and d.lastQuestTitle ~= "") and ("|cffcccccc" .. d.lastQuestTitle .. "|r") or "|cff555555-|r")
            row.lastDateTxt:SetText((d.lastQuestDate and d.lastQuestDate ~= "") and ("|cffaaaaaa" .. d.lastQuestDate .. "|r") or "|cff555555-|r")
            row:Show()
        else
            row.rowData = nil
            row:Hide()
        end
    end
end

_G.RewardView = RewardView
