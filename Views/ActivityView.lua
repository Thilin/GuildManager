local addonName = ...
local L = (_G.GM and _G.GM.L) or _G.L or setmetatable({}, { __index = function(_, k) return k end })

---@class ActivityView
ActivityView = {}
ActivityView.__index = ActivityView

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

local REC_VISIBLE_ROWS = 12
local REC_ROW_HEIGHT = 29

local ADDON_VISIBLE_ROWS = 12
local ADDON_ROW_HEIGHT = 29

local DUNGEON_VISIBLE_ROWS = 12
local DUNGEON_ROW_HEIGHT = 29

local GQ_VISIBLE_ROWS = 12
local GQ_ROW_HEIGHT = 29

local GK_VISIBLE_ROWS = 12
local GK_ROW_HEIGHT = 29

local function getCurL()
    return (_G.GM and _G.GM.L) or _G.L or L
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

local function createKpiCardHelper(parentBar, xOffset, width, borderR, borderG, borderB)
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local card = CreateFrame("Frame", nil, parentBar, template)
    card:SetPoint("TOPLEFT", parentBar, "TOPLEFT", xOffset, 0)
    card:SetSize(width, 62)
    if card.SetBackdrop then
        card:SetBackdrop(SUB_CONTAINER_BACKDROP)
        card:SetBackdropColor(0.032, 0.022, 0.011, 0.92)
        card:SetBackdropBorderColor(borderR, borderG, borderB, 0.90)
    end
    local lbl = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    lbl:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -9)
    lbl:SetPoint("RIGHT", card, "RIGHT", -10, 0)
    lbl:SetJustifyH("LEFT")
    card.label = lbl

    local val = card:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    val:SetPoint("TOPLEFT", lbl, "BOTTOMLEFT", 0, -4)
    val:SetPoint("RIGHT", card, "RIGHT", -10, 0)
    val:SetJustifyH("LEFT")
    if val.SetWordWrap then val:SetWordWrap(false) end
    card.value = val

    local sub = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    sub:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 12, 7)
    sub:SetPoint("RIGHT", card, "RIGHT", -10, 0)
    sub:SetJustifyH("LEFT")
    if sub.SetWordWrap then sub:SetWordWrap(false) end
    card.sub = sub

    return card
end

local function stylePillButton(btn, label, active)
    if not btn then return end
    btn.text:SetText((active and "|cffffd200" or "|cffaaaaaa") .. label .. "|r")
    if btn.SetBackdropBorderColor then
        if active then
            btn:SetBackdropBorderColor(PALETTE.FOCUS_BORDER[1], PALETTE.FOCUS_BORDER[2], PALETTE.FOCUS_BORDER[3], 1.0)
            btn:SetBackdropColor(0.16, 0.11, 0.04, 0.95)
        else
            btn:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], 0.70)
            btn:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], 0.80)
        end
    end
end

--- Construtor da View da Dashboard de Atividades da Guilda.
---@return ActivityView
function ActivityView:new()
    local instance = setmetatable({}, self)
    instance._frame = nil
    instance._sideTabs = nil
    instance._activeSubTab = "RECRUITMENT" -- "RECRUITMENT" | "ADDON_USAGE" | "DUNGEONS" | "GROUP_QUESTS" | "GRUDGEKEEPER"

    -- Estado da aba Recrutamento
    instance._recData = nil
    instance._recFilteredRows = {}
    instance._recRows = {}
    instance._recOffset = 0
    instance._recSearchText = ""
    instance._recPeriodDays = 0 -- 0 = todos, 30 = 30 dias, 7 = 7 dias
    instance._recSortField = "totalRecruits"
    instance._recSortAsc = false

    -- Estado da aba Uso do Addon
    instance._addonData = nil
    instance._addonFilteredRows = {}
    instance._addonRows = {}
    instance._addonOffset = 0
    instance._addonSearchText = ""
    instance._addonStatusFilter = "ALL" -- "ALL" | "DISABLED" | "ACTIVE"
    instance._addonSortField = "status"
    instance._addonSortAsc = false

    -- Estado da aba Masmorras em Grupo
    instance._dgData = nil
    instance._dgFilteredRows = {}
    instance._dgRows = {}
    instance._dgOffset = 0
    instance._dgSearchText = ""
    instance._dgPeriodDays = 0 -- 0 = todos, 30 = 30 dias, 7 = 7 dias
    instance._dgSortField = "totalKills"
    instance._dgSortAsc = false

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

    -- Estado da aba opcional PvP (Grudgekeeper)
    instance._gkData = nil
    instance._gkFilteredRows = {}
    instance._gkRows = {}
    instance._gkOffset = 0
    instance._gkSearchText = ""
    instance._gkMode = "ALL" -- "ALL" | "WEEK"
    instance._gkSortField = "points"
    instance._gkSortAsc = false

    instance._onRefreshCallback = nil
    instance._onVerifyAddonCallback = nil
    instance._onMemberClickCallback = nil

    -- Lazy UI: createUI() só é executado na primeira abertura
    return instance
end

function ActivityView:setOnRefreshCallback(cb) self._onRefreshCallback = cb end
function ActivityView:setOnVerifyAddonCallback(cb) self._onVerifyAddonCallback = cb end
function ActivityView:setOnMemberClickCallback(cb) self._onMemberClickCallback = cb end
function ActivityView:getFrame() return self._frame end
function ActivityView:isShown() return self._frame and self._frame:IsShown() or false end
function ActivityView:getActiveSubTab() return self._activeSubTab or "RECRUITMENT" end
function ActivityView:getSelectedPeriodDays() return self._recPeriodDays or 0 end
function ActivityView:getSelectedDungeonPeriodDays() return self._dgPeriodDays or 0 end
function ActivityView:getSelectedGroupQuestsPeriodDays() return self._gqPeriodDays or 0 end
function ActivityView:getSelectedGrudgekeeperMode() return self._gkMode or "ALL" end

-- =========================================================================
-- CONSTRUÇÃO DA SUB-ABA: RECRUTAMENTO (APENAS MEMBROS COM >= 1 RECRUTAMENTO)
-- =========================================================================

function ActivityView:createRecruitmentUI(parent)
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local container = CreateFrame("Frame", nil, parent)
    container:SetPoint("TOPLEFT", parent, "TOPLEFT", 16, -90)
    container:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -16, 12)
    self._recruitmentContainer = container

    -- 1. Faixa de 4 Cards KPI no topo (altura 64px)
    local kpiBar = CreateFrame("Frame", nil, container)
    kpiBar:SetPoint("TOPLEFT", container, "TOPLEFT", 0, 0)
    kpiBar:SetPoint("TOPRIGHT", container, "TOPRIGHT", 0, 0)
    kpiBar:SetHeight(64)

    self._kpiTotalCard = createKpiCardHelper(kpiBar, 0, 278, 0.95, 0.72, 0.22)
    self._kpiRecruitersCard = createKpiCardHelper(kpiBar, 290, 278, 0.25, 0.72, 0.95)
    self._kpiRetentionCard = createKpiCardHelper(kpiBar, 580, 278, 0.18, 0.80, 0.44)
    self._kpiTopCard = createKpiCardHelper(kpiBar, 870, 278, 0.85, 0.55, 0.95)

    -- 2. Barra de Filtros da aba Recrutamento (período + busca + atualizar)
    local filterBar = CreateFrame("Frame", nil, container)
    filterBar:SetPoint("TOPLEFT", kpiBar, "BOTTOMLEFT", 0, -6)
    filterBar:SetPoint("TOPRIGHT", kpiBar, "BOTTOMRIGHT", 0, -6)
    filterBar:SetHeight(26)

    local function createFilterPill(anchor, relPoint, xOff, width, onClick)
        local btn = CreateFrame("Button", nil, filterBar, template)
        btn:SetSize(width, 24)
        btn:SetPoint("LEFT", anchor, relPoint, xOff, 0)
        if btn.SetBackdrop then btn:SetBackdrop(SUB_CONTAINER_BACKDROP) end
        btn.text = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        btn.text:SetPoint("CENTER", btn, "CENTER", 0, 0)
        btn:SetScript("OnClick", onClick)
        return btn
    end

    self._periodBtnAll = createFilterPill(filterBar, "LEFT", 0, 114, function()
        self:setRecruitmentPeriod(0)
    end)
    self._periodBtn30 = createFilterPill(self._periodBtnAll, "RIGHT", 6, 120, function()
        self:setRecruitmentPeriod(30)
    end)
    self._periodBtn7 = createFilterPill(self._periodBtn30, "RIGHT", 6, 114, function()
        self:setRecruitmentPeriod(7)
    end)

    local refreshBtn = CreateFrame("Button", nil, filterBar, "UIPanelButtonTemplate")
    refreshBtn:SetSize(96, 24)
    refreshBtn:SetPoint("RIGHT", filterBar, "RIGHT", 0, 0)
    refreshBtn:SetScript("OnClick", function()
        if self._onRefreshCallback then
            self._onRefreshCallback(self._recPeriodDays)
        end
    end)
    self._recRefreshBtn = refreshBtn

    local searchEB = CreateFrame("EditBox", nil, filterBar, template)
    searchEB:SetSize(250, 24)
    searchEB:SetPoint("RIGHT", refreshBtn, "LEFT", -8, 0)
    styleEditBox(searchEB)
    local searchPh = searchEB:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    searchPh:SetPoint("LEFT", searchEB, "LEFT", 8, 0)
    self._recSearchPlaceholder = searchPh

    searchEB:SetScript("OnTextChanged", function(eb)
        local txt = eb:GetText() or ""
        if txt == "" then searchPh:Show() else searchPh:Hide() end
        self._recSearchText = txt:lower():match("^%s*(.-)%s*$") or ""
        self._recOffset = 0
        self._recSearchToken = (self._recSearchToken or 0) + 1
        local tok = self._recSearchToken
        if C_Timer and C_Timer.After then
            C_Timer.After(0.15, function()
                if self._recSearchToken == tok and self:isShown() and self._activeSubTab == "RECRUITMENT" then
                    self:applyRecruitmentFilters()
                end
            end)
        else
            self:applyRecruitmentFilters()
        end
    end)
    self._recSearchEB = searchEB

    -- 3. Tabela principal de Ranking de Recrutamento
    local tableBox = CreateFrame("Frame", nil, container, template)
    tableBox:SetPoint("TOPLEFT", filterBar, "BOTTOMLEFT", 0, -6)
    tableBox:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", 0, 24)
    if tableBox.SetBackdrop then
        tableBox:SetBackdrop(CONTAINER_BACKDROP)
        tableBox:SetBackdropColor(PALETTE.INSET_BG[1], PALETTE.INSET_BG[2], PALETTE.INSET_BG[3], PALETTE.INSET_BG[4])
        tableBox:SetBackdropBorderColor(PALETTE.INSET_BORDER[1], PALETTE.INSET_BORDER[2], PALETTE.INSET_BORDER[3], PALETTE.INSET_BORDER[4])
    end

    local colHeader = CreateFrame("Frame", nil, tableBox)
    colHeader:SetPoint("TOPLEFT", tableBox, "TOPLEFT", 8, -8)
    colHeader:SetPoint("TOPRIGHT", tableBox, "TOPRIGHT", -28, -8)
    colHeader:SetHeight(24)

    local colHeaderBg = colHeader:CreateTexture(nil, "BACKGROUND")
    colHeaderBg:SetAllPoints(colHeader)
    colHeaderBg:SetColorTexture(0.14, 0.09, 0.03, 0.92)

    local function createSortableHeader(x, width, align, sortField)
        local btn = CreateFrame("Button", nil, colHeader)
        btn:SetPoint("TOPLEFT", colHeader, "TOPLEFT", x, 0)
        btn:SetSize(width, 24)
        local txt = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        txt:SetPoint("LEFT", btn, "LEFT", 4, 0)
        txt:SetPoint("RIGHT", btn, "RIGHT", -4, 0)
        txt:SetJustifyH(align or "LEFT")
        btn.text = txt
        btn.sortField = sortField
        btn:SetScript("OnClick", function(b)
            if not b.sortField then return end
            if self._recSortField == b.sortField then
                self._recSortAsc = not self._recSortAsc
            else
                self._recSortField = b.sortField
                self._recSortAsc = (b.sortField == "name" or b.sortField == "rankIndex")
            end
            self._recOffset = 0
            self:applyRecruitmentFilters()
        end)
        return btn
    end

    local COL_POS_X, COL_POS_W = 4, 48
    local COL_MEM_X, COL_MEM_W = 54, 240
    local COL_RANK_X, COL_RANK_W = 298, 175
    local COL_TOT_X, COL_TOT_W = 478, 225
    local COL_ACT_X, COL_ACT_W = 708, 130
    local COL_RET_X, COL_RET_W = 842, 110
    local COL_LAST_X, COL_LAST_W = 956, 152

    self._hdrPos = createSortableHeader(COL_POS_X, COL_POS_W, "CENTER", "totalRecruits")
    self._hdrMember = createSortableHeader(COL_MEM_X, COL_MEM_W, "LEFT", "name")
    self._hdrRank = createSortableHeader(COL_RANK_X, COL_RANK_W, "LEFT", "rankIndex")
    self._hdrTotal = createSortableHeader(COL_TOT_X, COL_TOT_W, "LEFT", "totalRecruits")
    self._hdrActive = createSortableHeader(COL_ACT_X, COL_ACT_W, "CENTER", "activeRecruits")
    self._hdrRetention = createSortableHeader(COL_RET_X, COL_RET_W, "CENTER", "retentionPct")
    self._hdrLast = createSortableHeader(COL_LAST_X, COL_LAST_W, "RIGHT", "lastRecruitTs")

    -- ScrollBar vertical (OnValueChanged SEMPRE antes de SetMinMaxValues/SetValue!)
    tableBox.SetVerticalScroll = tableBox.SetVerticalScroll or function() end
    local scrollBar = CreateFrame("Slider", "GM_ActivityRecruitScrollBar", tableBox, "UIPanelScrollBarTemplate")
    scrollBar:SetPoint("TOPRIGHT", tableBox, "TOPRIGHT", -6, -48)
    scrollBar:SetPoint("BOTTOMRIGHT", tableBox, "BOTTOMRIGHT", -6, 22)
    scrollBar:SetScript("OnValueChanged", function(_, val)
        local newOff = math.floor(val + 0.5)
        if newOff ~= self._recOffset then
            self._recOffset = newOff
            self:renderRecruitmentRows()
        end
    end)
    scrollBar:SetMinMaxValues(0, 0)
    scrollBar:SetValueStep(1)
    if scrollBar.SetObeyStepOnDrag then scrollBar:SetObeyStepOnDrag(true) end
    scrollBar:SetValue(0)

    local upBtn = _G["GM_ActivityRecruitScrollBarScrollUpButton"]
    if upBtn then
        upBtn:SetScript("OnClick", function()
            scrollBar:SetValue(math.max(0, self._recOffset - 1))
        end)
    end
    local downBtn = _G["GM_ActivityRecruitScrollBarScrollDownButton"]
    if downBtn then
        downBtn:SetScript("OnClick", function()
            local _, maxVal = scrollBar:GetMinMaxValues()
            scrollBar:SetValue(math.min(maxVal or 0, self._recOffset + 1))
        end)
    end
    self._recScrollBar = scrollBar

    tableBox:EnableMouseWheel(true)
    tableBox:SetScript("OnMouseWheel", function(_, delta)
        local _, maxVal = scrollBar:GetMinMaxValues()
        local target = math.max(0, math.min(maxVal or 0, self._recOffset - delta))
        scrollBar:SetValue(target)
    end)

    -- Pool fixo de 12 linhas (ZERO frame leak)
    self._recRows = {}
    for i = 1, REC_VISIBLE_ROWS do
        local row = CreateFrame("Button", nil, tableBox)
        row:SetHeight(REC_ROW_HEIGHT - 2)
        row:SetPoint("TOPLEFT", colHeader, "BOTTOMLEFT", 0, -4 - ((i - 1) * REC_ROW_HEIGHT))
        row:SetPoint("TOPRIGHT", colHeader, "BOTTOMRIGHT", 0, -4 - ((i - 1) * REC_ROW_HEIGHT))

        local bg = row:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(row)
        local baseColor = (i % 2 == 0) and PALETTE.ROW_EVEN or PALETTE.ROW_ODD
        bg:SetColorTexture(baseColor[1], baseColor[2], baseColor[3], baseColor[4])
        row.bg = bg
        row.baseColor = baseColor

        local posTxt = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        posTxt:SetPoint("LEFT", row, "LEFT", COL_POS_X, 0)
        posTxt:SetWidth(COL_POS_W)
        posTxt:SetJustifyH("CENTER")
        row.posTxt = posTxt

        local nameTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        nameTxt:SetPoint("LEFT", row, "LEFT", COL_MEM_X + 4, 0)
        nameTxt:SetWidth(COL_MEM_W - 8)
        nameTxt:SetJustifyH("LEFT")
        if nameTxt.SetWordWrap then nameTxt:SetWordWrap(false) end
        row.nameTxt = nameTxt

        local rankTxt = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        rankTxt:SetPoint("LEFT", row, "LEFT", COL_RANK_X + 4, 0)
        rankTxt:SetWidth(COL_RANK_W - 8)
        rankTxt:SetJustifyH("LEFT")
        if rankTxt.SetWordWrap then rankTxt:SetWordWrap(false) end
        row.rankTxt = rankTxt

        local totalTxt = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        totalTxt:SetPoint("LEFT", row, "LEFT", COL_TOT_X + 4, 0)
        totalTxt:SetWidth(44)
        totalTxt:SetJustifyH("RIGHT")
        row.totalTxt = totalTxt

        local barBg = row:CreateTexture(nil, "ARTWORK", nil, 0)
        barBg:SetPoint("LEFT", totalTxt, "RIGHT", 10, 0)
        barBg:SetSize(156, 10)
        barBg:SetColorTexture(0.10, 0.07, 0.04, 0.85)
        row.barBg = barBg

        local barFill = row:CreateTexture(nil, "ARTWORK", nil, 1)
        barFill:SetPoint("TOPLEFT", barBg, "TOPLEFT", 1, -1)
        barFill:SetPoint("BOTTOMLEFT", barBg, "BOTTOMLEFT", 1, 1)
        barFill:SetWidth(1)
        barFill:SetColorTexture(0.95, 0.72, 0.18, 0.90)
        row.barFill = barFill

        local activeTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        activeTxt:SetPoint("LEFT", row, "LEFT", COL_ACT_X, 0)
        activeTxt:SetWidth(COL_ACT_W)
        activeTxt:SetJustifyH("CENTER")
        row.activeTxt = activeTxt

        local retTxt = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        retTxt:SetPoint("LEFT", row, "LEFT", COL_RET_X, 0)
        retTxt:SetWidth(COL_RET_W)
        retTxt:SetJustifyH("CENTER")
        row.retTxt = retTxt

        local lastTxt = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        lastTxt:SetPoint("LEFT", row, "LEFT", COL_LAST_X, 0)
        lastTxt:SetWidth(COL_LAST_W - 4)
        lastTxt:SetJustifyH("RIGHT")
        row.lastTxt = lastTxt

        row:SetScript("OnEnter", function(r)
            r.bg:SetColorTexture(0.18, 0.12, 0.04, 0.85)
            if r.rowData and GameTooltip then
                local curL = getCurL()
                local d = r.rowData
                GameTooltip:SetOwner(r, "ANCHOR_TOP")
                GameTooltip:AddLine(string.format("#%d  %s  |cffaaaaaa(%s)|r", d.rankPosition or 0, colorizeMemberName(d.name, d.class), d.rankName ~= "" and d.rankName or "-"))
                GameTooltip:AddLine(string.format("%s |cffffd200%d|r   |   %s |cff2ecc71%d|r   |   %s |cffe74c3c%d|r   (%d%%)",
                    curL["ACTIVITY_TT_TOTAL"] or "Total:", d.totalRecruits or 0,
                    curL["ACTIVITY_TT_ACTIVE"] or "Ativos:", d.activeRecruits or 0,
                    curL["ACTIVITY_TT_LEFT"] or "Saíram:", d.leftRecruits or 0,
                    d.retentionPct or 0
                ), 0.9, 0.9, 0.9)

                if d.recruits and #d.recruits > 0 then
                    GameTooltip:AddLine(" ")
                    GameTooltip:AddLine("|cffffd200" .. (curL["ACTIVITY_TT_RECENT_RECRUITS"] or "Recrutados recentes:") .. "|r")
                    local maxShow = math.min(#d.recruits, 12)
                    local activeTag = "|cff2ecc71(" .. (curL["ACTIVITY_STATUS_IN_GUILD"] or "Na guilda") .. ")|r"
                    local leftTag = "|cff888888(" .. (curL["ACTIVITY_STATUS_LEFT"] or "Saiu") .. ")|r"
                    for idx = 1, maxShow do
                        local rec = d.recruits[idx]
                        local datePart = (rec.date and rec.date ~= "") and (" |cff888888[" .. rec.date .. "]|r") or ""
                        GameTooltip:AddLine(string.format("  • %s %s%s",
                            colorizeMemberName(rec.name, rec.class),
                            rec.isInGuild and activeTag or leftTag,
                            datePart
                        ))
                    end
                    if #d.recruits > maxShow then
                        GameTooltip:AddLine(string.format("  |cffaaaaaa... +%d|r", #d.recruits - maxShow))
                    end
                end
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine("|cff888888" .. (curL["ACTIVITY_TT_CLICK_PROFILE"] or "Clique para abrir o perfil deste membro") .. "|r")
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
        self._recRows[#self._recRows + 1] = row
    end

    local emptyTxt = tableBox:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    emptyTxt:SetPoint("CENTER", tableBox, "CENTER", 0, -4)
    emptyTxt:SetWidth(520)
    emptyTxt:SetJustifyH("CENTER")
    emptyTxt:Hide()
    self._recEmptyText = emptyTxt

    local footerLeft = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    footerLeft:SetPoint("BOTTOMLEFT", container, "BOTTOMLEFT", 2, 4)
    self._recFooterLeft = footerLeft

    local footerRight = container:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    footerRight:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", -2, 4)
    self._recFooterRight = footerRight
end

-- =========================================================================
-- CONSTRUÇÃO DA SUB-ABA: USO DO ADDON (REGISTRO + STATUS ATIVO / DESATIVADO)
-- =========================================================================

function ActivityView:createAddonUsageUI(parent)
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local container = CreateFrame("Frame", nil, parent)
    container:SetPoint("TOPLEFT", parent, "TOPLEFT", 16, -90)
    container:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -16, 12)
    container:Hide()
    self._addonUsageContainer = container

    -- 1. Faixa de 4 Cards KPI
    local kpiBar = CreateFrame("Frame", nil, container)
    kpiBar:SetPoint("TOPLEFT", container, "TOPLEFT", 0, 0)
    kpiBar:SetPoint("TOPRIGHT", container, "TOPRIGHT", 0, 0)
    kpiBar:SetHeight(64)

    self._addonKpiRegCard = createKpiCardHelper(kpiBar, 0, 278, 0.95, 0.72, 0.22)
    self._addonKpiActiveCard = createKpiCardHelper(kpiBar, 290, 278, 0.18, 0.80, 0.44)
    self._addonKpiDisabledCard = createKpiCardHelper(kpiBar, 580, 278, 0.92, 0.28, 0.24)
    self._addonKpiOnlineCard = createKpiCardHelper(kpiBar, 870, 278, 0.25, 0.75, 0.98)

    -- 2. Barra de Filtros (Todos | Desativados | Ativos + busca + Verificar Online + Atualizar)
    local filterBar = CreateFrame("Frame", nil, container)
    filterBar:SetPoint("TOPLEFT", kpiBar, "BOTTOMLEFT", 0, -6)
    filterBar:SetPoint("TOPRIGHT", kpiBar, "BOTTOMRIGHT", 0, -6)
    filterBar:SetHeight(26)

    local function createAddonPill(anchor, relPoint, xOff, width, onClick)
        local btn = CreateFrame("Button", nil, filterBar, template)
        btn:SetSize(width, 24)
        btn:SetPoint("LEFT", anchor, relPoint, xOff, 0)
        if btn.SetBackdrop then btn:SetBackdrop(SUB_CONTAINER_BACKDROP) end
        btn.text = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        btn.text:SetPoint("CENTER", btn, "CENTER", 0, 0)
        btn:SetScript("OnClick", onClick)
        return btn
    end

    self._addonFilterAllBtn = createAddonPill(filterBar, "LEFT", 0, 96, function()
        self:setAddonStatusFilter("ALL")
    end)
    self._addonFilterDisabledBtn = createAddonPill(self._addonFilterAllBtn, "RIGHT", 6, 120, function()
        self:setAddonStatusFilter("DISABLED")
    end)
    self._addonFilterActiveBtn = createAddonPill(self._addonFilterDisabledBtn, "RIGHT", 6, 100, function()
        self:setAddonStatusFilter("ACTIVE")
    end)

    local refreshBtn = CreateFrame("Button", nil, filterBar, "UIPanelButtonTemplate")
    refreshBtn:SetSize(96, 24)
    refreshBtn:SetPoint("RIGHT", filterBar, "RIGHT", 0, 0)
    refreshBtn:SetScript("OnClick", function()
        if self._onRefreshCallback then
            self._onRefreshCallback()
        end
    end)
    self._addonRefreshBtn = refreshBtn

    local verifyBtn = CreateFrame("Button", nil, filterBar, "UIPanelButtonTemplate")
    verifyBtn:SetSize(134, 24)
    verifyBtn:SetPoint("RIGHT", refreshBtn, "LEFT", -6, 0)
    verifyBtn:SetScript("OnClick", function()
        if self._onVerifyAddonCallback then
            self._onVerifyAddonCallback()
        end
    end)
    self._addonVerifyBtn = verifyBtn

    local searchEB = CreateFrame("EditBox", nil, filterBar, template)
    searchEB:SetSize(230, 24)
    searchEB:SetPoint("RIGHT", verifyBtn, "LEFT", -8, 0)
    styleEditBox(searchEB)
    local searchPh = searchEB:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    searchPh:SetPoint("LEFT", searchEB, "LEFT", 8, 0)
    self._addonSearchPlaceholder = searchPh

    searchEB:SetScript("OnTextChanged", function(eb)
        local txt = eb:GetText() or ""
        if txt == "" then searchPh:Show() else searchPh:Hide() end
        self._addonSearchText = txt:lower():match("^%s*(.-)%s*$") or ""
        self._addonOffset = 0
        self._addonSearchToken = (self._addonSearchToken or 0) + 1
        local tok = self._addonSearchToken
        if C_Timer and C_Timer.After then
            C_Timer.After(0.15, function()
                if self._addonSearchToken == tok and self:isShown() and self._activeSubTab == "ADDON_USAGE" then
                    self:applyAddonUsageFilters()
                end
            end)
        else
            self:applyAddonUsageFilters()
        end
    end)
    self._addonSearchEB = searchEB

    -- 3. Tabela principal de Uso do Addon
    local tableBox = CreateFrame("Frame", nil, container, template)
    tableBox:SetPoint("TOPLEFT", filterBar, "BOTTOMLEFT", 0, -6)
    tableBox:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", 0, 24)
    if tableBox.SetBackdrop then
        tableBox:SetBackdrop(CONTAINER_BACKDROP)
        tableBox:SetBackdropColor(PALETTE.INSET_BG[1], PALETTE.INSET_BG[2], PALETTE.INSET_BG[3], PALETTE.INSET_BG[4])
        tableBox:SetBackdropBorderColor(PALETTE.INSET_BORDER[1], PALETTE.INSET_BORDER[2], PALETTE.INSET_BORDER[3], PALETTE.INSET_BORDER[4])
    end

    local colHeader = CreateFrame("Frame", nil, tableBox)
    colHeader:SetPoint("TOPLEFT", tableBox, "TOPLEFT", 8, -8)
    colHeader:SetPoint("TOPRIGHT", tableBox, "TOPRIGHT", -28, -8)
    colHeader:SetHeight(24)

    local colHeaderBg = colHeader:CreateTexture(nil, "BACKGROUND")
    colHeaderBg:SetAllPoints(colHeader)
    colHeaderBg:SetColorTexture(0.14, 0.09, 0.03, 0.92)

    local function createAddonSortableHeader(x, width, align, sortField)
        local btn = CreateFrame("Button", nil, colHeader)
        btn:SetPoint("TOPLEFT", colHeader, "TOPLEFT", x, 0)
        btn:SetSize(width, 24)
        local txt = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        txt:SetPoint("LEFT", btn, "LEFT", 4, 0)
        txt:SetPoint("RIGHT", btn, "RIGHT", -4, 0)
        txt:SetJustifyH(align or "LEFT")
        btn.text = txt
        btn.sortField = sortField
        btn:SetScript("OnClick", function(b)
            if not b.sortField then return end
            if self._addonSortField == b.sortField then
                self._addonSortAsc = not self._addonSortAsc
            else
                self._addonSortField = b.sortField
                self._addonSortAsc = (b.sortField == "name" or b.sortField == "rankIndex")
            end
            self._addonOffset = 0
            self:applyAddonUsageFilters()
        end)
        return btn
    end

    -- Largura útil: ~1112px
    local AC_MEM_X, AC_MEM_W = 8, 250
    local AC_RANK_X, AC_RANK_W = 264, 175
    local AC_STAT_X, AC_STAT_W = 445, 215
    local AC_LAST_ACT_X, AC_LAST_ACT_W = 666, 155
    local AC_LAST_LOG_X, AC_LAST_LOG_W = 826, 155
    local AC_VER_X, AC_VER_W = 986, 120

    self._addonHdrMember = createAddonSortableHeader(AC_MEM_X, AC_MEM_W, "LEFT", "name")
    self._addonHdrRank = createAddonSortableHeader(AC_RANK_X, AC_RANK_W, "LEFT", "rankIndex")
    self._addonHdrStatus = createAddonSortableHeader(AC_STAT_X, AC_STAT_W, "CENTER", "status")
    self._addonHdrLastActive = createAddonSortableHeader(AC_LAST_ACT_X, AC_LAST_ACT_W, "CENTER", "lastActiveAt")
    self._addonHdrLastLogin = createAddonSortableHeader(AC_LAST_LOG_X, AC_LAST_LOG_W, "CENTER", "lastLoginAt")
    self._addonHdrVersion = createAddonSortableHeader(AC_VER_X, AC_VER_W, "RIGHT", "version")

    -- ScrollBar vertical (OnValueChanged SEMPRE antes de SetMinMaxValues/SetValue!)
    tableBox.SetVerticalScroll = tableBox.SetVerticalScroll or function() end
    local scrollBar = CreateFrame("Slider", "GM_ActivityAddonScrollBar", tableBox, "UIPanelScrollBarTemplate")
    scrollBar:SetPoint("TOPRIGHT", tableBox, "TOPRIGHT", -6, -48)
    scrollBar:SetPoint("BOTTOMRIGHT", tableBox, "BOTTOMRIGHT", -6, 22)
    scrollBar:SetScript("OnValueChanged", function(_, val)
        local newOff = math.floor(val + 0.5)
        if newOff ~= self._addonOffset then
            self._addonOffset = newOff
            self:renderAddonUsageRows()
        end
    end)
    scrollBar:SetMinMaxValues(0, 0)
    scrollBar:SetValueStep(1)
    if scrollBar.SetObeyStepOnDrag then scrollBar:SetObeyStepOnDrag(true) end
    scrollBar:SetValue(0)

    local upBtn = _G["GM_ActivityAddonScrollBarScrollUpButton"]
    if upBtn then
        upBtn:SetScript("OnClick", function()
            scrollBar:SetValue(math.max(0, self._addonOffset - 1))
        end)
    end
    local downBtn = _G["GM_ActivityAddonScrollBarScrollDownButton"]
    if downBtn then
        downBtn:SetScript("OnClick", function()
            local _, maxVal = scrollBar:GetMinMaxValues()
            scrollBar:SetValue(math.min(maxVal or 0, self._addonOffset + 1))
        end)
    end
    self._addonScrollBar = scrollBar

    tableBox:EnableMouseWheel(true)
    tableBox:SetScript("OnMouseWheel", function(_, delta)
        local _, maxVal = scrollBar:GetMinMaxValues()
        local target = math.max(0, math.min(maxVal or 0, self._addonOffset - delta))
        scrollBar:SetValue(target)
    end)

    -- Pool fixo de 12 linhas (ZERO frame leak)
    self._addonRows = {}
    for i = 1, ADDON_VISIBLE_ROWS do
        local row = CreateFrame("Button", nil, tableBox)
        row:SetHeight(ADDON_ROW_HEIGHT - 2)
        row:SetPoint("TOPLEFT", colHeader, "BOTTOMLEFT", 0, -4 - ((i - 1) * ADDON_ROW_HEIGHT))
        row:SetPoint("TOPRIGHT", colHeader, "BOTTOMRIGHT", 0, -4 - ((i - 1) * ADDON_ROW_HEIGHT))

        local bg = row:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(row)
        local baseColor = (i % 2 == 0) and PALETTE.ROW_EVEN or PALETTE.ROW_ODD
        bg:SetColorTexture(baseColor[1], baseColor[2], baseColor[3], baseColor[4])
        row.bg = bg
        row.baseColor = baseColor

        local nameTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        nameTxt:SetPoint("LEFT", row, "LEFT", AC_MEM_X + 4, 0)
        nameTxt:SetWidth(AC_MEM_W - 8)
        nameTxt:SetJustifyH("LEFT")
        if nameTxt.SetWordWrap then nameTxt:SetWordWrap(false) end
        row.nameTxt = nameTxt

        local rankTxt = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        rankTxt:SetPoint("LEFT", row, "LEFT", AC_RANK_X + 4, 0)
        rankTxt:SetWidth(AC_RANK_W - 8)
        rankTxt:SetJustifyH("LEFT")
        if rankTxt.SetWordWrap then rankTxt:SetWordWrap(false) end
        row.rankTxt = rankTxt

        local statusTxt = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        statusTxt:SetPoint("LEFT", row, "LEFT", AC_STAT_X, 0)
        statusTxt:SetWidth(AC_STAT_W)
        statusTxt:SetJustifyH("CENTER")
        row.statusTxt = statusTxt

        local lastActTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        lastActTxt:SetPoint("LEFT", row, "LEFT", AC_LAST_ACT_X, 0)
        lastActTxt:SetWidth(AC_LAST_ACT_W)
        lastActTxt:SetJustifyH("CENTER")
        row.lastActTxt = lastActTxt

        local lastLogTxt = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        lastLogTxt:SetPoint("LEFT", row, "LEFT", AC_LAST_LOG_X, 0)
        lastLogTxt:SetWidth(AC_LAST_LOG_W)
        lastLogTxt:SetJustifyH("CENTER")
        row.lastLogTxt = lastLogTxt

        local verTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        verTxt:SetPoint("LEFT", row, "LEFT", AC_VER_X, 0)
        verTxt:SetWidth(AC_VER_W - 4)
        verTxt:SetJustifyH("RIGHT")
        row.verTxt = verTxt

        row:SetScript("OnEnter", function(r)
            r.bg:SetColorTexture(0.18, 0.12, 0.04, 0.85)
            if r.rowData and GameTooltip then
                local curL = getCurL()
                local d = r.rowData
                GameTooltip:SetOwner(r, "ANCHOR_TOP")
                local onlineStr = d.isOnline and "|cff2ecc71Online|r" or "|cff888888Offline|r"
                GameTooltip:AddLine(string.format("%s  |cffaaaaaa(%s)|r  •  %s", colorizeMemberName(d.name, d.class), d.rankName ~= "" and d.rankName or "-", onlineStr))
                if d.isDisabled then
                    GameTooltip:AddLine((curL["ACTIVITY_ADDON_TT_STATUS"] or "Status do Addon:") .. " |cffff4444" .. (curL["ACTIVITY_ADDON_STATUS_DISABLED"] or "DESATIVADO") .. "|r", 1, 1, 1)
                else
                    GameTooltip:AddLine((curL["ACTIVITY_ADDON_TT_STATUS"] or "Status do Addon:") .. " |cff2ecc71" .. (curL["ACTIVITY_ADDON_STATUS_ACTIVE"] or "ATIVO") .. "|r", 1, 1, 1)
                end
                GameTooltip:AddLine(string.format("%s |cffffd200%s|r", curL["ACTIVITY_ADDON_TT_LAST_ACTIVE"] or "Último dia com addon ativo:", (d.lastActiveDate ~= "" and d.lastActiveDate) or "-"), 0.9, 0.9, 0.9)
                GameTooltip:AddLine(string.format("%s |cffffffff%s|r", curL["ACTIVITY_ADDON_TT_LAST_LOGIN"] or "Último login observado:", (d.lastLoginDate ~= "" and d.lastLoginDate) or "-"), 0.9, 0.9, 0.9)
                if d.isDisabled and d.disabledDetectedDate and d.disabledDetectedDate ~= "" then
                    GameTooltip:AddLine(string.format("%s |cffff8800%s|r", curL["ACTIVITY_ADDON_TT_DISABLED_ON"] or "Desativação detectada em:", d.disabledDetectedDate), 0.9, 0.9, 0.9)
                end
                if d.firstSeenDate and d.firstSeenDate ~= "" then
                    GameTooltip:AddLine(string.format("%s |cffaaaaaa%s|r", curL["ACTIVITY_ADDON_TT_FIRST_SEEN"] or "Registrado desde:", d.firstSeenDate), 0.8, 0.8, 0.8)
                end
                if d.lastVersion and d.lastVersion ~= "" then
                    GameTooltip:AddLine(string.format("%s |cff33ccffv%s|r", curL["ACTIVITY_ADDON_TT_VERSION"] or "Última versão vista:", d.lastVersion), 0.9, 0.9, 0.9)
                end
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine("|cff888888" .. (curL["ACTIVITY_TT_CLICK_PROFILE"] or "Clique para abrir o perfil deste membro") .. "|r")
                GameTooltip:Show()
            end
        end)
        row:SetScript("OnLeave", function(r)
            if r.rowData and r.rowData.isDisabled then
                r.bg:SetColorTexture(0.20, 0.05, 0.05, 0.55)
            else
                r.bg:SetColorTexture(r.baseColor[1], r.baseColor[2], r.baseColor[3], r.baseColor[4])
            end
            if GameTooltip then GameTooltip:Hide() end
        end)
        row:SetScript("OnClick", function(r)
            if r.rowData and r.rowData.member and self._onMemberClickCallback then
                self._onMemberClickCallback(r.rowData.member)
            end
        end)

        row:Hide()
        self._addonRows[#self._addonRows + 1] = row
    end

    local emptyTxt = tableBox:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    emptyTxt:SetPoint("CENTER", tableBox, "CENTER", 0, -4)
    emptyTxt:SetWidth(540)
    emptyTxt:SetJustifyH("CENTER")
    emptyTxt:Hide()
    self._addonEmptyText = emptyTxt

    local footerLeft = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    footerLeft:SetPoint("BOTTOMLEFT", container, "BOTTOMLEFT", 2, 4)
    self._addonFooterLeft = footerLeft

    local footerRight = container:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    footerRight:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", -2, 4)
    self._addonFooterRight = footerRight
end

-- =========================================================================
-- CONSTRUÇÃO DA JANELA PRINCIPAL (1180 x 614 — PADRÃO AUDITVIEW / REWARDVIEW)
-- =========================================================================

function ActivityView:createUI()
    if self._frame then return end

    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local frame = CreateFrame("Frame", "GM_ActivityViewFrame", UIParent, template)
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
            if n == "GM_ActivityViewFrame" then exists = true break end
        end
        if not exists then
            table.insert(UISpecialFrames, "GM_ActivityViewFrame")
        end
    end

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

    local closeBtn = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -4)
    closeBtn:SetSize(28, 28)
    closeBtn:SetScript("OnClick", function() self:hide() end)

    local headerIcon = frame:CreateTexture(nil, "ARTWORK")
    headerIcon:SetSize(28, 28)
    headerIcon:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -14)
    headerIcon:SetTexture("Interface\\Icons\\INV_Banner_03")
    headerIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    local titleText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    titleText:SetPoint("LEFT", headerIcon, "RIGHT", 10, 0)
    self._titleText = titleText

    local subtitleText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subtitleText:SetPoint("LEFT", titleText, "RIGHT", 12, 0)
    self._subtitleText = subtitleText

    local permBadge = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    permBadge:SetPoint("RIGHT", closeBtn, "LEFT", -12, 0)
    permBadge:SetJustifyH("RIGHT")
    self._permBadge = permBadge

    local topSep = frame:CreateTexture(nil, "ARTWORK")
    topSep:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -48)
    topSep:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -16, -48)
    topSep:SetHeight(1)
    topSep:SetColorTexture(PALETTE.SEPARATOR[1], PALETTE.SEPARATOR[2], PALETTE.SEPARATOR[3], PALETTE.SEPARATOR[4])

    -- Barra de Sub-abas da Dashboard de Atividades (Recrutamento | Uso do Addon)
    local topBar = CreateFrame("Frame", nil, frame)
    topBar:SetPoint("TOPLEFT", topSep, "BOTTOMLEFT", 0, -8)
    topBar:SetPoint("TOPRIGHT", topSep, "BOTTOMRIGHT", 0, -8)
    topBar:SetHeight(26)

    local subTabRecBtn = CreateFrame("Button", nil, topBar, template)
    subTabRecBtn:SetSize(165, 25)
    subTabRecBtn:SetPoint("LEFT", topBar, "LEFT", 0, 0)
    if subTabRecBtn.SetBackdrop then subTabRecBtn:SetBackdrop(SUB_CONTAINER_BACKDROP) end
    subTabRecBtn.text = subTabRecBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    subTabRecBtn.text:SetPoint("CENTER", subTabRecBtn, "CENTER", 0, 0)
    subTabRecBtn:SetScript("OnClick", function()
        self:switchSubTab("RECRUITMENT")
    end)
    self._subTabRecBtn = subTabRecBtn

    local subTabAddonBtn = CreateFrame("Button", nil, topBar, template)
    subTabAddonBtn:SetSize(165, 25)
    subTabAddonBtn:SetPoint("LEFT", subTabRecBtn, "RIGHT", 8, 0)
    if subTabAddonBtn.SetBackdrop then subTabAddonBtn:SetBackdrop(SUB_CONTAINER_BACKDROP) end
    subTabAddonBtn.text = subTabAddonBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    subTabAddonBtn.text:SetPoint("CENTER", subTabAddonBtn, "CENTER", 0, 0)
    subTabAddonBtn:SetScript("OnClick", function()
        self:switchSubTab("ADDON_USAGE")
    end)
    self._subTabAddonBtn = subTabAddonBtn

    local subTabDungeonBtn = CreateFrame("Button", nil, topBar, template)
    subTabDungeonBtn:SetSize(165, 25)
    subTabDungeonBtn:SetPoint("LEFT", subTabAddonBtn, "RIGHT", 8, 0)
    if subTabDungeonBtn.SetBackdrop then subTabDungeonBtn:SetBackdrop(SUB_CONTAINER_BACKDROP) end
    subTabDungeonBtn.text = subTabDungeonBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    subTabDungeonBtn.text:SetPoint("CENTER", subTabDungeonBtn, "CENTER", 0, 0)
    subTabDungeonBtn:SetScript("OnClick", function()
        self:switchSubTab("DUNGEONS")
    end)
    self._subTabDungeonBtn = subTabDungeonBtn

    local subTabGroupQuestsBtn = CreateFrame("Button", nil, topBar, template)
    subTabGroupQuestsBtn:SetSize(165, 25)
    subTabGroupQuestsBtn:SetPoint("LEFT", subTabDungeonBtn, "RIGHT", 8, 0)
    if subTabGroupQuestsBtn.SetBackdrop then subTabGroupQuestsBtn:SetBackdrop(SUB_CONTAINER_BACKDROP) end
    subTabGroupQuestsBtn.text = subTabGroupQuestsBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    subTabGroupQuestsBtn.text:SetPoint("CENTER", subTabGroupQuestsBtn, "CENTER", 0, 0)
    subTabGroupQuestsBtn:SetScript("OnClick", function()
        self:switchSubTab("GROUP_QUESTS")
    end)
    self._subTabGroupQuestsBtn = subTabGroupQuestsBtn

    local subTabGkBtn = CreateFrame("Button", nil, topBar, template)
    subTabGkBtn:SetSize(185, 25)
    subTabGkBtn:SetPoint("LEFT", subTabGroupQuestsBtn, "RIGHT", 8, 0)
    if subTabGkBtn.SetBackdrop then subTabGkBtn:SetBackdrop(SUB_CONTAINER_BACKDROP) end
    subTabGkBtn.text = subTabGkBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    subTabGkBtn.text:SetPoint("CENTER", subTabGkBtn, "CENTER", 0, 0)
    subTabGkBtn:SetScript("OnClick", function()
        self:switchSubTab("GRUDGEKEEPER")
    end)
    subTabGkBtn:Hide()
    self._subTabGkBtn = subTabGkBtn

    self:createRecruitmentUI(frame)
    self:createAddonUsageUI(frame)
    self:createDungeonsUI(frame)
    self:createGroupQuestsUI(frame)
    -- Lazy Grudgekeeper UI: evita alocar ~100 frames/texturas ocultos quando Grudgekeeper não está disponível
    local gkInitAvailable = _G.GM and _G.GM.activityService and _G.GM.activityService.isGrudgekeeperAvailable
        and _G.GM.activityService:isGrudgekeeperAvailable() or false
    if gkInitAvailable then
        self:createGrudgekeeperUI(frame)
    end

    if _G.GM and _G.GM.createNavigationSideTabs then
        self._sideTabs = _G.GM.createNavigationSideTabs(frame, "activity", self)
    end

    self:switchSubTab(self._activeSubTab, true)
    self:updateLocale(true)
end

-- =========================================================================
-- SUB-ABAS, FILTROS E RENDERIZAÇÃO
-- =========================================================================

---@param subTab string @"RECRUITMENT"|"ADDON_USAGE"|"DUNGEONS"|"GROUP_QUESTS"|"GRUDGEKEEPER"
---@param skipRefresh boolean|nil
function ActivityView:switchSubTab(subTab, skipRefresh)
    local gkAvailable = _G.GM and _G.GM.activityService and _G.GM.activityService.isGrudgekeeperAvailable
        and _G.GM.activityService:isGrudgekeeperAvailable() or false

    local target = "RECRUITMENT"
    if subTab == "ADDON_USAGE" then
        target = "ADDON_USAGE"
    elseif subTab == "DUNGEONS" then
        target = "DUNGEONS"
    elseif subTab == "GROUP_QUESTS" then
        target = "GROUP_QUESTS"
    elseif subTab == "GRUDGEKEEPER" and gkAvailable then
        target = "GRUDGEKEEPER"
    end
    self._activeSubTab = target

    if self._recruitmentContainer then
        if target == "RECRUITMENT" then self._recruitmentContainer:Show() else self._recruitmentContainer:Hide() end
    end
    if self._addonUsageContainer then
        if target == "ADDON_USAGE" then self._addonUsageContainer:Show() else self._addonUsageContainer:Hide() end
    end
    if self._dungeonsContainer then
        if target == "DUNGEONS" then self._dungeonsContainer:Show() else self._dungeonsContainer:Hide() end
    end
    if self._groupQuestsContainer then
        if target == "GROUP_QUESTS" then self._groupQuestsContainer:Show() else self._groupQuestsContainer:Hide() end
    end
    if self._grudgekeeperContainer then
        if target == "GRUDGEKEEPER" then self._grudgekeeperContainer:Show() else self._grudgekeeperContainer:Hide() end
    end

    if not self._frame then return end

    self:updateSubTabButtonsVisual()
    if not skipRefresh then
        if self._onRefreshCallback and self:isShown() then
            local pDays = self._recPeriodDays
            if target == "DUNGEONS" then
                pDays = self._dgPeriodDays
            elseif target == "GROUP_QUESTS" then
                pDays = self._gqPeriodDays
            end
            self._onRefreshCallback(pDays)
        elseif target == "RECRUITMENT" then
            self:applyRecruitmentFilters()
        elseif target == "ADDON_USAGE" then
            self:applyAddonUsageFilters()
        elseif target == "GROUP_QUESTS" then
            self:applyGroupQuestsFilters()
        elseif target == "GRUDGEKEEPER" then
            self:applyGrudgekeeperFilters()
        else
            self:applyDungeonFilters()
        end
    end
end

function ActivityView:updateSubTabButtonsVisual()
    local curL = getCurL()
    stylePillButton(self._subTabRecBtn, curL["ACTIVITY_SUBTAB_RECRUITMENT"] or "Recrutamento", self._activeSubTab == "RECRUITMENT")
    stylePillButton(self._subTabAddonBtn, curL["ACTIVITY_SUBTAB_ADDON_USAGE"] or "Uso do Addon", self._activeSubTab == "ADDON_USAGE")
    stylePillButton(self._subTabDungeonBtn, curL["ACTIVITY_SUBTAB_DUNGEONS"] or "Masmorras", self._activeSubTab == "DUNGEONS")
    stylePillButton(self._subTabGroupQuestsBtn, curL["REWARDS_SUBTAB_GROUP_QUESTS"] or "Quests em Grupo", self._activeSubTab == "GROUP_QUESTS")

    local gkAvailable = _G.GM and _G.GM.activityService and _G.GM.activityService.isGrudgekeeperAvailable
        and _G.GM.activityService:isGrudgekeeperAvailable() or false
    if self._subTabGkBtn then
        if gkAvailable then
            stylePillButton(self._subTabGkBtn, curL["ACTIVITY_SUBTAB_GRUDGEKEEPER"] or "PvP (Grudgekeeper)", self._activeSubTab == "GRUDGEKEEPER")
            self._subTabGkBtn:Show()
        else
            self._subTabGkBtn:Hide()
        end
    end
end

-- --- Recrutamento ---

function ActivityView:setRecruitmentPeriod(days)
    local d = tonumber(days) or 0
    if d == self._recPeriodDays then return end
    self._recPeriodDays = d
    self._recOffset = 0
    self:updateRecruitmentFilterVisuals()
    if self._onRefreshCallback then
        self._onRefreshCallback(d)
    end
end

function ActivityView:updateRecruitmentFilterVisuals()
    local curL = getCurL()
    stylePillButton(self._periodBtnAll, curL["ACTIVITY_PERIOD_ALL"] or "Todo o período", self._recPeriodDays == 0)
    stylePillButton(self._periodBtn30, curL["ACTIVITY_PERIOD_30D"] or "Últimos 30 dias", self._recPeriodDays == 30)
    stylePillButton(self._periodBtn7, curL["ACTIVITY_PERIOD_7D"] or "Últimos 7 dias", self._recPeriodDays == 7)
end

function ActivityView:setRecruitmentData(data)
    self._recData = data or {
        rows = {},
        totalActiveMembers = 0,
        activeRecruitersCount = 0,
        totalRecruitments = 0,
        totalActiveRecruits = 0,
        overallRetentionPct = 0,
        maxRecruits = 0,
        topRecruiter = nil,
    }
    if not self._frame then return end
    self:renderKpiCards()
    self:applyRecruitmentFilters()
end

function ActivityView:renderKpiCards()
    local d = self._recData or {}
    local curL = getCurL()

    if self._kpiTotalCard then
        self._kpiTotalCard.label:SetText(curL["ACTIVITY_KPI_TOTAL_RECRUITS"] or "TOTAL DE RECRUTAMENTOS")
        self._kpiTotalCard.value:SetText("|cffffd200" .. tostring(d.totalRecruitments or 0) .. "|r")
        self._kpiTotalCard.sub:SetText("|cff999999" .. (curL["ACTIVITY_KPI_TOTAL_SUB"] or "por membros atualmente na guilda") .. "|r")
    end

    if self._kpiRecruitersCard then
        self._kpiRecruitersCard.label:SetText(curL["ACTIVITY_KPI_ACTIVE_RECRUITERS"] or "RECRUTADORES ATIVOS")
        self._kpiRecruitersCard.value:SetText(string.format("|cff33ccff%d|r |cff888888/ %d|r", d.activeRecruitersCount or 0, d.totalActiveMembers or 0))
        local pct = ((d.totalActiveMembers or 0) > 0) and math.floor((((d.activeRecruitersCount or 0) / d.totalActiveMembers) * 100) + 0.5) or 0
        self._kpiRecruitersCard.sub:SetText(string.format("|cff999999%d%% %s|r", pct, curL["ACTIVITY_KPI_RECRUITERS_SUB"] or "da guilda já recrutou"))
    end

    if self._kpiRetentionCard then
        self._kpiRetentionCard.label:SetText(curL["ACTIVITY_KPI_RETENTION"] or "RETENÇÃO DE RECRUTADOS")
        local retPct = d.overallRetentionPct or 0
        local rCol = (retPct >= 70) and "|cff2ecc71" or ((retPct >= 40) and "|cffffd200" or "|cffe74c3c")
        self._kpiRetentionCard.value:SetText(rCol .. tostring(retPct) .. "%|r")
        local subFmt = curL["ACTIVITY_KPI_RETENTION_SUB_FMT"] or "%d ainda ativos de %d recrutados"
        self._kpiRetentionCard.sub:SetText("|cff999999" .. string.format(subFmt, d.totalActiveRecruits or 0, d.totalRecruitments or 0) .. "|r")
    end

    if self._kpiTopCard then
        self._kpiTopCard.label:SetText(curL["ACTIVITY_KPI_TOP_RECRUITER"] or "LÍDER EM RECRUTAMENTO")
        if d.topRecruiter then
            self._kpiTopCard.value:SetText(colorizeMemberName(d.topRecruiter.name, d.topRecruiter.class))
            local subFmt = curL["ACTIVITY_KPI_TOP_SUB_FMT"] or "%d recrutamento(s) • %d%% retenção"
            self._kpiTopCard.sub:SetText("|cffcccccc" .. string.format(subFmt, d.topRecruiter.totalRecruits or 0, d.topRecruiter.retentionPct or 0) .. "|r")
        else
            self._kpiTopCard.value:SetText("|cff666666-|r")
            self._kpiTopCard.sub:SetText("|cff888888" .. (curL["ACTIVITY_KPI_NONE"] or "Nenhum recrutamento registrado") .. "|r")
        end
    end
end

function ActivityView:applyRecruitmentFilters()
    local rows = (self._recData and self._recData.rows) or {}
    local filtered = {}
    local q = self._recSearchText or ""

    for i = 1, #rows do
        local r = rows[i]
        if r and (r.totalRecruits or 0) > 0 then
            local ok = true
            if q ~= "" then
                local nLow = r.nameLower or (r.name or ""):lower()
                local rkLow = (r.rankName or ""):lower()
                if not nLow:find(q, 1, true) and not rkLow:find(q, 1, true) then
                    ok = false
                end
            end
            if ok then
                filtered[#filtered + 1] = r
            end
        end
    end

    local field = self._recSortField or "totalRecruits"
    local asc = (self._recSortAsc == true)

    table.sort(filtered, function(a, b)
        local va, vb
        if field == "name" then
            va, vb = a.nameLower or "", b.nameLower or ""
        elseif field == "rankIndex" then
            va, vb = a.rankIndex or 99, b.rankIndex or 99
        elseif field == "activeRecruits" then
            va, vb = a.activeRecruits or 0, b.activeRecruits or 0
        elseif field == "retentionPct" then
            va, vb = a.retentionPct or 0, b.retentionPct or 0
        elseif field == "lastRecruitTs" then
            va, vb = a.lastRecruitTs or 0, b.lastRecruitTs or 0
        else
            va, vb = a.totalRecruits or 0, b.totalRecruits or 0
        end

        if va ~= vb then
            if asc then return va < vb else return va > vb end
        end
        if (a.totalRecruits or 0) ~= (b.totalRecruits or 0) then
            return (a.totalRecruits or 0) > (b.totalRecruits or 0)
        end
        return (a.nameLower or "") < (b.nameLower or "")
    end)

    self._recFilteredRows = filtered
    local maxOffset = math.max(0, #filtered - REC_VISIBLE_ROWS)
    if self._recOffset > maxOffset then
        self._recOffset = maxOffset
    end
    if self._recScrollBar then
        self._recScrollBar:SetMinMaxValues(0, maxOffset)
        self._recScrollBar:SetValue(self._recOffset)
    end

    local curL = getCurL()
    local function sortSuffix(f)
        if self._recSortField ~= f then return "" end
        return self._recSortAsc and " ^" or " v"
    end
    if self._hdrPos then self._hdrPos.text:SetText("#") end
    if self._hdrMember then self._hdrMember.text:SetText((curL["ACTIVITY_COL_MEMBER"] or "MEMBRO") .. sortSuffix("name")) end
    if self._hdrRank then self._hdrRank.text:SetText((curL["ACTIVITY_COL_RANK"] or "CARGO") .. sortSuffix("rankIndex")) end
    if self._hdrTotal then self._hdrTotal.text:SetText("|cffffd200" .. (curL["ACTIVITY_COL_TOTAL"] or "RECRUTAMENTOS") .. sortSuffix("totalRecruits") .. "|r") end
    if self._hdrActive then self._hdrActive.text:SetText((curL["ACTIVITY_COL_ACTIVE"] or "ATIVOS") .. sortSuffix("activeRecruits")) end
    if self._hdrRetention then self._hdrRetention.text:SetText((curL["ACTIVITY_COL_RETENTION"] or "RETENÇÃO") .. sortSuffix("retentionPct")) end
    if self._hdrLast then self._hdrLast.text:SetText((curL["ACTIVITY_COL_LAST"] or "ÚLTIMO RECRUT.") .. sortSuffix("lastRecruitTs")) end

    if self._recFooterLeft then
        local fmt = curL["ACTIVITY_REC_FOOTER_FMT"] or "Exibindo %d de %d recrutador(es) ativo(s) na guilda"
        self._recFooterLeft:SetText("|cffcccccc" .. string.format(fmt, #filtered, #rows) .. "|r")
    end

    self:renderRecruitmentRows()
end

function ActivityView:renderRecruitmentRows()
    if not self._frame then return end
    local curL = getCurL()
    local filtered = self._recFilteredRows or {}
    local maxRecruits = (self._recData and self._recData.maxRecruits) or 0
    if maxRecruits < 1 then maxRecruits = 1 end

    if #filtered == 0 then
        if self._recEmptyText then
            self._recEmptyText:SetText(curL["ACTIVITY_REC_EMPTY"] or "Nenhum membro com recrutamento encontrado para este filtro.")
            self._recEmptyText:Show()
        end
    else
        if self._recEmptyText then self._recEmptyText:Hide() end
    end

    for i = 1, REC_VISIBLE_ROWS do
        local row = self._recRows[i]
        local d = filtered[self._recOffset + i]
        if d then
            row.rowData = d
            local pos = d.rankPosition or (self._recOffset + i)
            local posColor = "|cffffffff"
            if pos == 1 then posColor = "|cffffd700"
            elseif pos == 2 then posColor = "|cffe0e0e0"
            elseif pos == 3 then posColor = "|cffcd7f32" end
            row.posTxt:SetText(posColor .. "#" .. tostring(pos) .. "|r")

            local onlineDot = d.isOnline and "|cff2ecc71●|r " or "|cff555555●|r "
            row.nameTxt:SetText(onlineDot .. colorizeMemberName(d.name, d.class))
            row.rankTxt:SetText(d.rankName ~= "" and d.rankName or "-")

            local tot = d.totalRecruits or 0
            row.totalTxt:SetText("|cffffd200" .. tostring(tot) .. "|r")
            local ratio = math.min(1.0, tot / maxRecruits)
            row.barFill:SetWidth(math.max(3, math.floor(154 * ratio)))
            if pos == 1 then
                row.barFill:SetColorTexture(1.0, 0.80, 0.15, 0.95)
            elseif pos == 2 then
                row.barFill:SetColorTexture(0.75, 0.82, 0.92, 0.90)
            elseif pos == 3 then
                row.barFill:SetColorTexture(0.85, 0.52, 0.22, 0.90)
            else
                row.barFill:SetColorTexture(0.22, 0.72, 0.45, 0.85)
            end
            row.barFill:Show()

            row.activeTxt:SetText(string.format("|cff2ecc71%d|r |cff777777/ %d|r", d.activeRecruits or 0, tot))
            local rp = d.retentionPct or 0
            local rCol = (rp >= 70) and "|cff2ecc71" or ((rp >= 40) and "|cffffd200" or "|cffe74c3c")
            row.retTxt:SetText(rCol .. tostring(rp) .. "%|r")
            row.lastTxt:SetText((d.lastRecruitDate and d.lastRecruitDate ~= "") and ("|cffcccccc" .. d.lastRecruitDate .. "|r") or "|cff555555-|r")
            row:Show()
        else
            row.rowData = nil
            row:Hide()
        end
    end
end

-- --- Uso do Addon ---

function ActivityView:setAddonStatusFilter(status)
    self._addonStatusFilter = status or "ALL"
    self._addonOffset = 0
    self:updateAddonFilterVisuals()
    self:applyAddonUsageFilters()
end

function ActivityView:updateAddonFilterVisuals()
    local curL = getCurL()
    stylePillButton(self._addonFilterAllBtn, curL["ACTIVITY_ADDON_FILTER_ALL"] or "Todos", self._addonStatusFilter == "ALL")
    stylePillButton(self._addonFilterDisabledBtn, curL["ACTIVITY_ADDON_FILTER_DISABLED"] or "Desativados", self._addonStatusFilter == "DISABLED")
    stylePillButton(self._addonFilterActiveBtn, curL["ACTIVITY_ADDON_FILTER_ACTIVE"] or "Ativos", self._addonStatusFilter == "ACTIVE")
end

function ActivityView:setAddonUsageData(data)
    self._addonData = data or {
        rows = {},
        totalRegistered = 0,
        activeCount = 0,
        disabledCount = 0,
        onlineWithAddon = 0,
        onlineWithoutAddon = 0,
    }
    if not self._frame then return end
    self:renderAddonKpiCards()
    self:applyAddonUsageFilters()
end

function ActivityView:renderAddonKpiCards()
    local d = self._addonData or {}
    local curL = getCurL()

    if self._addonKpiRegCard then
        self._addonKpiRegCard.label:SetText(curL["ACTIVITY_ADDON_KPI_REGISTERED"] or "REGISTRADOS COM ADDON")
        self._addonKpiRegCard.value:SetText("|cffffd200" .. tostring(d.totalRegistered or 0) .. "|r")
        self._addonKpiRegCard.sub:SetText("|cff999999" .. (curL["ACTIVITY_ADDON_KPI_REG_SUB"] or "membros ativos já detectados") .. "|r")
    end

    if self._addonKpiActiveCard then
        self._addonKpiActiveCard.label:SetText(curL["ACTIVITY_ADDON_KPI_ACTIVE"] or "ADDON ATIVO")
        self._addonKpiActiveCard.value:SetText("|cff2ecc71" .. tostring(d.activeCount or 0) .. "|r")
        self._addonKpiActiveCard.sub:SetText("|cff999999" .. (curL["ACTIVITY_ADDON_KPI_ACTIVE_SUB"] or "em dia no último login") .. "|r")
    end

    if self._addonKpiDisabledCard then
        self._addonKpiDisabledCard.label:SetText(curL["ACTIVITY_ADDON_KPI_DISABLED"] or "ADDON DESATIVADO")
        local dis = d.disabledCount or 0
        self._addonKpiDisabledCard.value:SetText((dis > 0 and "|cffff4444" or "|cff666666") .. tostring(dis) .. "|r")
        local subFmt = curL["ACTIVITY_ADDON_KPI_DIS_SUB_FMT"] or "%d online agora sem o addon"
        self._addonKpiDisabledCard.sub:SetText("|cff999999" .. string.format(subFmt, d.onlineWithoutAddon or 0) .. "|r")
    end

    if self._addonKpiOnlineCard then
        self._addonKpiOnlineCard.label:SetText(curL["ACTIVITY_ADDON_KPI_ONLINE"] or "ONLINE COM ADDON")
        self._addonKpiOnlineCard.value:SetText("|cff33ccff" .. tostring(d.onlineWithAddon or 0) .. "|r")
        self._addonKpiOnlineCard.sub:SetText("|cff999999" .. (curL["ACTIVITY_ADDON_KPI_ONLINE_SUB"] or "conectados e confirmados agora") .. "|r")
    end
end

function ActivityView:applyAddonUsageFilters()
    local rows = (self._addonData and self._addonData.rows) or {}
    local filtered = {}
    local q = self._addonSearchText or ""
    local stFilter = self._addonStatusFilter or "ALL"

    for i = 1, #rows do
        local r = rows[i]
        if r then
            local ok = true
            if stFilter == "DISABLED" and not r.isDisabled then
                ok = false
            elseif stFilter == "ACTIVE" and r.isDisabled then
                ok = false
            end
            if ok and q ~= "" then
                local nLow = r.nameLower or (r.name or ""):lower()
                local rkLow = (r.rankName or ""):lower()
                local vLow = (r.lastVersion or ""):lower()
                if not nLow:find(q, 1, true) and not rkLow:find(q, 1, true) and not vLow:find(q, 1, true) then
                    ok = false
                end
            end
            if ok then
                filtered[#filtered + 1] = r
            end
        end
    end

    local field = self._addonSortField or "status"
    local asc = (self._addonSortAsc == true)

    table.sort(filtered, function(a, b)
        local va, vb
        if field == "name" then
            va, vb = a.nameLower or "", b.nameLower or ""
        elseif field == "rankIndex" then
            va, vb = a.rankIndex or 99, b.rankIndex or 99
        elseif field == "lastActiveAt" then
            va, vb = a.lastActiveAt or 0, b.lastActiveAt or 0
        elseif field == "lastLoginAt" then
            va, vb = a.lastLoginAt or 0, b.lastLoginAt or 0
        elseif field == "version" then
            va, vb = a.lastVersion or "", b.lastVersion or ""
        else
            va = a.isDisabled and 1 or 0
            vb = b.isDisabled and 1 or 0
        end

        if va ~= vb then
            if asc then return va < vb else return va > vb end
        end
        if a.isDisabled ~= b.isDisabled then return a.isDisabled end
        if a.isOnline ~= b.isOnline then return a.isOnline end
        if (a.lastActiveAt or 0) ~= (b.lastActiveAt or 0) then
            return (a.lastActiveAt or 0) > (b.lastActiveAt or 0)
        end
        return (a.nameLower or "") < (b.nameLower or "")
    end)

    self._addonFilteredRows = filtered
    local maxOffset = math.max(0, #filtered - ADDON_VISIBLE_ROWS)
    if self._addonOffset > maxOffset then
        self._addonOffset = maxOffset
    end
    if self._addonScrollBar then
        self._addonScrollBar:SetMinMaxValues(0, maxOffset)
        self._addonScrollBar:SetValue(self._addonOffset)
    end

    local curL = getCurL()
    local function sortSuffix(f)
        if self._addonSortField ~= f then return "" end
        return self._addonSortAsc and " ^" or " v"
    end
    if self._addonHdrMember then self._addonHdrMember.text:SetText((curL["ACTIVITY_COL_MEMBER"] or "MEMBRO") .. sortSuffix("name")) end
    if self._addonHdrRank then self._addonHdrRank.text:SetText((curL["ACTIVITY_COL_RANK"] or "CARGO") .. sortSuffix("rankIndex")) end
    if self._addonHdrStatus then self._addonHdrStatus.text:SetText("|cffffd200" .. (curL["ACTIVITY_ADDON_COL_STATUS"] or "STATUS DO ADDON") .. sortSuffix("status") .. "|r") end
    if self._addonHdrLastActive then self._addonHdrLastActive.text:SetText((curL["ACTIVITY_ADDON_COL_LAST_ACTIVE"] or "ÚLTIMO DIA ATIVO") .. sortSuffix("lastActiveAt")) end
    if self._addonHdrLastLogin then self._addonHdrLastLogin.text:SetText((curL["ACTIVITY_ADDON_COL_LAST_LOGIN"] or "ÚLTIMO LOGIN") .. sortSuffix("lastLoginAt")) end
    if self._addonHdrVersion then self._addonHdrVersion.text:SetText((curL["ACTIVITY_ADDON_COL_VERSION"] or "VERSÃO") .. sortSuffix("version")) end

    if self._addonFooterLeft then
        local fmt = curL["ACTIVITY_ADDON_FOOTER_FMT"] or "Exibindo %d de %d membro(s) registrado(s) com o addon"
        self._addonFooterLeft:SetText("|cffcccccc" .. string.format(fmt, #filtered, #rows) .. "|r")
    end

    self:renderAddonUsageRows()
end

function ActivityView:renderAddonUsageRows()
    if not self._frame then return end
    local curL = getCurL()
    local filtered = self._addonFilteredRows or {}

    if #filtered == 0 then
        if self._addonEmptyText then
            self._addonEmptyText:SetText(curL["ACTIVITY_ADDON_EMPTY"] or "Nenhum membro registrado com o addon encontrado para este filtro.")
            self._addonEmptyText:Show()
        end
    else
        if self._addonEmptyText then self._addonEmptyText:Hide() end
    end

    local statusActiveLabel = curL["ACTIVITY_ADDON_STATUS_ACTIVE"] or "ATIVO"
    local statusDisabledLabel = curL["ACTIVITY_ADDON_STATUS_DISABLED"] or "DESATIVADO"
    local statusDisabledOnlineLabel = curL["ACTIVITY_ADDON_STATUS_DISABLED_ONLINE"] or "DESATIVADO (ONLINE)"

    for i = 1, ADDON_VISIBLE_ROWS do
        local row = self._addonRows[i]
        local d = filtered[self._addonOffset + i]
        if d then
            row.rowData = d
            if d.isDisabled then
                row.bg:SetColorTexture(0.20, 0.05, 0.05, 0.55)
            else
                row.bg:SetColorTexture(row.baseColor[1], row.baseColor[2], row.baseColor[3], row.baseColor[4])
            end

            local onlineDot = d.isOnline and "|cff2ecc71●|r " or "|cff555555●|r "
            row.nameTxt:SetText(onlineDot .. colorizeMemberName(d.name, d.class))
            row.rankTxt:SetText(d.rankName ~= "" and d.rankName or "-")

            if d.isDisabled then
                local lbl = d.isOnline and statusDisabledOnlineLabel or statusDisabledLabel
                row.statusTxt:SetText("|cffff4444[" .. lbl .. "]|r")
                row.lastActTxt:SetText((d.lastActiveDate ~= "" and ("|cffff9900" .. d.lastActiveDate .. "|r")) or "|cff555555-|r")
            else
                row.statusTxt:SetText("|cff2ecc71[" .. statusActiveLabel .. "]|r")
                row.lastActTxt:SetText((d.lastActiveDate ~= "" and ("|cffcccccc" .. d.lastActiveDate .. "|r")) or "|cff555555-|r")
            end

            row.lastLogTxt:SetText((d.lastLoginDate ~= "" and ("|cffaaaaaa" .. d.lastLoginDate .. "|r")) or "|cff555555-|r")
            row.verTxt:SetText((d.lastVersion ~= "" and ("|cff33ccffv" .. d.lastVersion .. "|r")) or "|cff666666-|r")
            row:Show()
        else
            row.rowData = nil
            row:Hide()
        end
    end
end

function ActivityView:updateLocale(skipRender)
    if not self._frame then return end
    local curL = getCurL()
    if self._titleText then self._titleText:SetText(curL["ACTIVITY_TITLE"] or "|cffffd200DASHBOARD DE ATIVIDADES|r") end
    if self._subtitleText then self._subtitleText:SetText("|cffaaaaaa" .. (curL["ACTIVITY_SUBTITLE"] or "Acompanhe a atuação e os recrutamentos dos membros da guilda") .. "|r") end
    if self._permBadge then self._permBadge:SetText("|cff2ecc71" .. (curL["ACTIVITY_PERM_OFFICER_ONLY"] or "Exclusivo Líder / Oficiais") .. "|r") end
    if self._recSearchPlaceholder then self._recSearchPlaceholder:SetText(curL["ACTIVITY_SEARCH_PH"] or "Buscar por membro ou cargo...") end
    if self._recRefreshBtn then self._recRefreshBtn:SetText(curL["BTN_REFRESH"] or "Atualizar") end
    if self._recFooterRight then self._recFooterRight:SetText(curL["ACTIVITY_FOOTER_NOTE"] or "Exibe apenas membros ativos na guilda que possuem recrutamentos • Clique para abrir o perfil.") end

    if self._addonSearchPlaceholder then self._addonSearchPlaceholder:SetText(curL["ACTIVITY_ADDON_SEARCH_PH"] or "Buscar por membro, cargo ou versão...") end
    if self._addonRefreshBtn then self._addonRefreshBtn:SetText(curL["BTN_REFRESH"] or "Atualizar") end
    if self._addonVerifyBtn then self._addonVerifyBtn:SetText(curL["ACTIVITY_ADDON_BTN_VERIFY"] or "Verificar Online") end
    if self._addonFooterRight then self._addonFooterRight:SetText(curL["ACTIVITY_ADDON_FOOTER_NOTE"] or "Verifica automaticamente ao logar se membros registrados continuam com o addon ativo.") end

    if self._dgSearchPlaceholder then self._dgSearchPlaceholder:SetText(curL["ACTIVITY_DG_SEARCH_PH"] or "Buscar por jogador ou masmorra...") end
    if self._dgRefreshBtn then self._dgRefreshBtn:SetText(curL["BTN_REFRESH"] or "Atualizar") end
    if self._dgFooterRight then self._dgFooterRight:SetText(curL["ACTIVITY_DG_FOOTER_NOTE"] or "Contabiliza chefes finais abatidos em grupos com 3+ membros da guilda • Sincronizado P2P.") end

    if self._gqSearchPlaceholder then self._gqSearchPlaceholder:SetText(curL["REWARDS_GQ_SEARCH_PH"] or "Buscar por membro ou quest...") end
    if self._gqRefreshBtn then self._gqRefreshBtn:SetText(curL["BTN_REFRESH"] or "Atualizar") end
    if self._gqFooterRight then self._gqFooterRight:SetText(curL["REWARDS_GQ_FOOTER_NOTE"] or "Contabiliza quests finalizadas em grupo com membros da guilda (e colegas com o addon que ajudaram) • Sincronizado P2P.") end

    if self._gkSearchPlaceholder then self._gkSearchPlaceholder:SetText(curL["ACTIVITY_GK_SEARCH_PH"] or "Buscar por jogador, título ou cargo...") end
    if self._gkRefreshBtn then self._gkRefreshBtn:SetText(curL["BTN_REFRESH"] or "Atualizar") end
    if self._gkFooterRight then self._gkFooterRight:SetText(curL["ACTIVITY_GK_FOOTER_NOTE"] or "Módulo extra opcional • Dados lidos automaticamente do addon Grudgekeeper.") end

    self:updateSubTabButtonsVisual()
    self:updateRecruitmentFilterVisuals()
    self:updateAddonFilterVisuals()
    self:updateDungeonFilterVisuals()
    self:updateGroupQuestsFilterVisuals()
    self:updateGrudgekeeperFilterVisuals()
    if not skipRender then
        if self._activeSubTab == "ADDON_USAGE" then
            self:renderAddonKpiCards()
            self:applyAddonUsageFilters()
        elseif self._activeSubTab == "DUNGEONS" then
            self:renderDungeonKpiCards()
            self:applyDungeonFilters()
        elseif self._activeSubTab == "GROUP_QUESTS" then
            self:renderGroupQuestsKpis()
            self:applyGroupQuestsFilters()
        elseif self._activeSubTab == "GRUDGEKEEPER" then
            self:renderGrudgekeeperKpiCards()
            self:applyGrudgekeeperFilters()
        else
            self:renderKpiCards()
            self:applyRecruitmentFilters()
        end
    end
end

function ActivityView:show()
    if _G.GM and _G.GM.activityService and _G.GM.activityService.canAccessActivity and not _G.GM.activityService:canAccessActivity() then
        self:hide()
        return
    end
    if not self._frame then self:createUI() end
    if _G.GM and _G.GM.restoreWindowPosition then
        _G.GM.restoreWindowPosition(self._frame)
    end
    self:updateLocale(true)
    if self._onRefreshCallback then
        local pDays = self._recPeriodDays
        if self._activeSubTab == "DUNGEONS" then
            pDays = self._dgPeriodDays
        elseif self._activeSubTab == "GROUP_QUESTS" then
            pDays = self._gqPeriodDays
        end
        self._onRefreshCallback(pDays)
    elseif self._activeSubTab == "ADDON_USAGE" then
        self:applyAddonUsageFilters()
    elseif self._activeSubTab == "DUNGEONS" then
        self:applyDungeonFilters()
    elseif self._activeSubTab == "GROUP_QUESTS" then
        self:applyGroupQuestsFilters()
    elseif self._activeSubTab == "GRUDGEKEEPER" then
        self:applyGrudgekeeperFilters()
    else
        self:applyRecruitmentFilters()
    end
    self._frame:Show()
end

function ActivityView:hide()
    if self._frame then
        self._frame:Hide()
    end
end

-- =========================================================================
-- CONSTRUÇÃO E RENDERIZAÇÃO DA SUB-ABA: MASMORRAS EM GRUPO DA GUILDA
-- =========================================================================

function ActivityView:createDungeonsUI(parent)
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local container = CreateFrame("Frame", nil, parent)
    container:SetPoint("TOPLEFT", parent, "TOPLEFT", 16, -90)
    container:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -16, 12)
    container:Hide()
    self._dungeonsContainer = container

    -- 1. Faixa de 4 Cards KPI (altura 64px)
    local kpiBar = CreateFrame("Frame", nil, container)
    kpiBar:SetPoint("TOPLEFT", container, "TOPLEFT", 0, 0)
    kpiBar:SetPoint("TOPRIGHT", container, "TOPRIGHT", 0, 0)
    kpiBar:SetHeight(64)

    self._dgKpiRunsCard = createKpiCardHelper(kpiBar, 0, 278, 0.95, 0.72, 0.22)
    self._dgKpiPlayersCard = createKpiCardHelper(kpiBar, 290, 278, 0.25, 0.72, 0.95)
    self._dgKpiPartsCard = createKpiCardHelper(kpiBar, 580, 278, 0.18, 0.80, 0.44)
    self._dgKpiTopCard = createKpiCardHelper(kpiBar, 870, 278, 0.85, 0.55, 0.95)

    -- 2. Barra de Filtros (período + busca + atualizar)
    local filterBar = CreateFrame("Frame", nil, container)
    filterBar:SetPoint("TOPLEFT", kpiBar, "BOTTOMLEFT", 0, -6)
    filterBar:SetPoint("TOPRIGHT", kpiBar, "BOTTOMRIGHT", 0, -6)
    filterBar:SetHeight(26)

    local function createFilterPill(anchor, relPoint, xOff, width, onClick)
        local btn = CreateFrame("Button", nil, filterBar, template)
        btn:SetSize(width, 24)
        btn:SetPoint("LEFT", anchor, relPoint, xOff, 0)
        if btn.SetBackdrop then btn:SetBackdrop(SUB_CONTAINER_BACKDROP) end
        btn.text = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        btn.text:SetPoint("CENTER", btn, "CENTER", 0, 0)
        btn:SetScript("OnClick", onClick)
        return btn
    end

    self._dgPeriodBtnAll = createFilterPill(filterBar, "LEFT", 0, 114, function()
        self:setDungeonPeriod(0)
    end)
    self._dgPeriodBtn30 = createFilterPill(self._dgPeriodBtnAll, "RIGHT", 6, 120, function()
        self:setDungeonPeriod(30)
    end)
    self._dgPeriodBtn7 = createFilterPill(self._dgPeriodBtn30, "RIGHT", 6, 114, function()
        self:setDungeonPeriod(7)
    end)

    local refreshBtn = CreateFrame("Button", nil, filterBar, "UIPanelButtonTemplate")
    refreshBtn:SetSize(96, 24)
    refreshBtn:SetPoint("RIGHT", filterBar, "RIGHT", 0, 0)
    refreshBtn:SetScript("OnClick", function()
        if self._onRefreshCallback then
            self._onRefreshCallback(self._dgPeriodDays)
        end
    end)
    self._dgRefreshBtn = refreshBtn

    local searchEB = CreateFrame("EditBox", nil, filterBar, template)
    searchEB:SetSize(250, 24)
    searchEB:SetPoint("RIGHT", refreshBtn, "LEFT", -8, 0)
    styleEditBox(searchEB)
    local searchPh = searchEB:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    searchPh:SetPoint("LEFT", searchEB, "LEFT", 8, 0)
    self._dgSearchPlaceholder = searchPh

    searchEB:SetScript("OnTextChanged", function(eb)
        local txt = eb:GetText() or ""
        if txt == "" then searchPh:Show() else searchPh:Hide() end
        self._dgSearchText = txt:lower():match("^%s*(.-)%s*$") or ""
        self._dgOffset = 0
        self._dgSearchToken = (self._dgSearchToken or 0) + 1
        local tok = self._dgSearchToken
        if C_Timer and C_Timer.After then
            C_Timer.After(0.15, function()
                if self._dgSearchToken == tok and self:isShown() and self._activeSubTab == "DUNGEONS" then
                    self:applyDungeonFilters()
                end
            end)
        else
            self:applyDungeonFilters()
        end
    end)
    self._dgSearchEB = searchEB

    -- 3. Tabela principal de Ranking de Masmorras
    local tableBox = CreateFrame("Frame", nil, container, template)
    tableBox:SetPoint("TOPLEFT", filterBar, "BOTTOMLEFT", 0, -6)
    tableBox:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", 0, 24)
    if tableBox.SetBackdrop then
        tableBox:SetBackdrop(CONTAINER_BACKDROP)
        tableBox:SetBackdropColor(PALETTE.INSET_BG[1], PALETTE.INSET_BG[2], PALETTE.INSET_BG[3], PALETTE.INSET_BG[4])
        tableBox:SetBackdropBorderColor(PALETTE.INSET_BORDER[1], PALETTE.INSET_BORDER[2], PALETTE.INSET_BORDER[3], PALETTE.INSET_BORDER[4])
    end

    local colHeader = CreateFrame("Frame", nil, tableBox)
    colHeader:SetPoint("TOPLEFT", tableBox, "TOPLEFT", 8, -8)
    colHeader:SetPoint("TOPRIGHT", tableBox, "TOPRIGHT", -28, -8)
    colHeader:SetHeight(24)

    local colHeaderBg = colHeader:CreateTexture(nil, "BACKGROUND")
    colHeaderBg:SetAllPoints(colHeader)
    colHeaderBg:SetColorTexture(0.14, 0.09, 0.03, 0.92)

    local function createSortableHeader(x, width, align, sortField)
        local btn = CreateFrame("Button", nil, colHeader)
        btn:SetPoint("TOPLEFT", colHeader, "TOPLEFT", x, 0)
        btn:SetSize(width, 24)
        local txt = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        txt:SetPoint("LEFT", btn, "LEFT", 4, 0)
        txt:SetPoint("RIGHT", btn, "RIGHT", -4, 0)
        txt:SetJustifyH(align or "LEFT")
        btn.text = txt
        btn.sortField = sortField
        btn:SetScript("OnClick", function(b)
            if not b.sortField then return end
            if self._dgSortField == b.sortField then
                self._dgSortAsc = not self._dgSortAsc
            else
                self._dgSortField = b.sortField
                self._dgSortAsc = (b.sortField == "name" or b.sortField == "rankIndex")
            end
            self._dgOffset = 0
            self:applyDungeonFilters()
        end)
        return btn
    end

    self._dgHdrPos = createSortableHeader(4, 42, "CENTER", nil)
    self._dgHdrMember = createSortableHeader(50, 235, "LEFT", "name")
    self._dgHdrRank = createSortableHeader(290, 145, "LEFT", "rankIndex")
    self._dgHdrKills = createSortableHeader(440, 240, "LEFT", "totalKills")
    self._dgHdrLastDg = createSortableHeader(690, 265, "LEFT", "lastDungeon")
    self._dgHdrLastDate = createSortableHeader(960, 145, "CENTER", "lastKillAt")

    -- ScrollBar vertical (OnValueChanged SEMPRE antes de SetMinMaxValues/SetValue!)
    tableBox.SetVerticalScroll = tableBox.SetVerticalScroll or function() end
    local scrollBar = CreateFrame("Slider", "GM_ActivityDungeonScrollBar", tableBox, "UIPanelScrollBarTemplate")
    scrollBar:SetPoint("TOPRIGHT", tableBox, "TOPRIGHT", -6, -48)
    scrollBar:SetPoint("BOTTOMRIGHT", tableBox, "BOTTOMRIGHT", -6, 22)
    scrollBar:SetScript("OnValueChanged", function(_, val)
        local newOff = math.floor((val or 0) + 0.5)
        if newOff ~= self._dgOffset then
            self._dgOffset = newOff
            self:renderDungeonRows()
        end
    end)
    scrollBar:SetMinMaxValues(0, 0)
    scrollBar:SetValueStep(1)
    if scrollBar.SetObeyStepOnDrag then scrollBar:SetObeyStepOnDrag(true) end
    scrollBar:SetValue(0)

    local upBtn = _G["GM_ActivityDungeonScrollBarScrollUpButton"]
    if upBtn then
        upBtn:SetScript("OnClick", function()
            scrollBar:SetValue(math.max(0, self._dgOffset - 1))
        end)
    end
    local downBtn = _G["GM_ActivityDungeonScrollBarScrollDownButton"]
    if downBtn then
        downBtn:SetScript("OnClick", function()
            local _, maxVal = scrollBar:GetMinMaxValues()
            scrollBar:SetValue(math.min(maxVal or 0, self._dgOffset + 1))
        end)
    end
    self._dgScrollBar = scrollBar

    tableBox:EnableMouseWheel(true)
    tableBox:SetScript("OnMouseWheel", function(_, delta)
        local _, maxVal = scrollBar:GetMinMaxValues()
        local target = math.max(0, math.min(maxVal or 0, self._dgOffset - (delta * 3)))
        scrollBar:SetValue(target)
    end)

    -- Pool fixo de 12 linhas (zero frame leak)
    self._dgRows = {}
    for i = 1, DUNGEON_VISIBLE_ROWS do
        local row = CreateFrame("Button", nil, tableBox)
        row:SetPoint("TOPLEFT", colHeader, "BOTTOMLEFT", 0, -4 - ((i - 1) * DUNGEON_ROW_HEIGHT))
        row:SetPoint("TOPRIGHT", colHeader, "BOTTOMRIGHT", 0, -4 - ((i - 1) * DUNGEON_ROW_HEIGHT))
        row:SetHeight(DUNGEON_ROW_HEIGHT)

        local bg = row:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(row)
        local baseColor = (i % 2 == 0) and PALETTE.ROW_EVEN or PALETTE.ROW_ODD
        bg:SetColorTexture(baseColor[1], baseColor[2], baseColor[3], baseColor[4])
        row.bg = bg
        row.baseColor = baseColor

        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(row)
        hl:SetColorTexture(1.0, 0.78, 0.25, 0.14)

        local posTxt = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        posTxt:SetPoint("LEFT", row, "LEFT", 4, 0)
        posTxt:SetWidth(42)
        posTxt:SetJustifyH("CENTER")
        row.posTxt = posTxt

        local nameTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        nameTxt:SetPoint("LEFT", row, "LEFT", 50, 0)
        nameTxt:SetWidth(235)
        nameTxt:SetJustifyH("LEFT")
        nameTxt:SetWordWrap(false)
        row.nameTxt = nameTxt

        local rankTxt = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        rankTxt:SetPoint("LEFT", row, "LEFT", 290, 0)
        rankTxt:SetWidth(145)
        rankTxt:SetJustifyH("LEFT")
        rankTxt:SetWordWrap(false)
        row.rankTxt = rankTxt

        local barBg = row:CreateTexture(nil, "ARTWORK")
        barBg:SetPoint("LEFT", row, "LEFT", 444, 0)
        barBg:SetSize(165, 13)
        barBg:SetColorTexture(0.08, 0.06, 0.03, 0.88)
        row.barBg = barBg

        local barFill = row:CreateTexture(nil, "OVERLAY")
        barFill:SetPoint("LEFT", barBg, "LEFT", 0, 0)
        barFill:SetSize(1, 13)
        barFill:SetColorTexture(0.20, 0.78, 0.55, 0.85)
        row.barFill = barFill

        local killsTxt = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        killsTxt:SetPoint("LEFT", barBg, "RIGHT", 8, 0)
        killsTxt:SetWidth(60)
        killsTxt:SetJustifyH("LEFT")
        row.killsTxt = killsTxt

        local lastDgTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        lastDgTxt:SetPoint("LEFT", row, "LEFT", 690, 0)
        lastDgTxt:SetWidth(265)
        lastDgTxt:SetJustifyH("LEFT")
        lastDgTxt:SetWordWrap(false)
        row.lastDgTxt = lastDgTxt

        local lastDateTxt = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        lastDateTxt:SetPoint("LEFT", row, "LEFT", 960, 0)
        lastDateTxt:SetWidth(145)
        lastDateTxt:SetJustifyH("CENTER")
        row.lastDateTxt = lastDateTxt

        row:SetScript("OnEnter", function(selfBtn)
            local d = selfBtn.rowData
            if not d or not GameTooltip then return end
            local curL = getCurL()
            GameTooltip:SetOwner(selfBtn, "ANCHOR_RIGHT")
            GameTooltip:ClearLines()
            GameTooltip:AddLine(colorizeMemberName(d.name, d.class), 1, 1, 1)
            if d.rankName and d.rankName ~= "" then
                GameTooltip:AddLine(d.rankName, 0.72, 0.72, 0.72)
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine(curL["ACTIVITY_DG_TT_TOTAL"] or "Masmorras em grupo:", tostring(d.totalKills or 0), 0.85, 0.85, 0.85, 1.0, 0.82, 0.15)
            GameTooltip:AddDoubleLine(curL["ACTIVITY_DG_TT_UNIQUE"] or "Masmorras distintas:", tostring(d.uniqueDungeons or 0), 0.85, 0.85, 0.85, 0.25, 0.80, 0.95)
            if d.lastDungeonName and d.lastDungeonName ~= "" then
                GameTooltip:AddDoubleLine(curL["ACTIVITY_DG_TT_LAST_DG"] or "Última masmorra:", d.lastDungeonName, 0.85, 0.85, 0.85, 0.30, 0.90, 0.55)
            end

            if d.topDungeons and #d.topDungeons > 0 then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(curL["ACTIVITY_DG_TT_TOP_LIST"] or "Masmorras mais concluídas:", 1.0, 0.82, 0.0)
                local maxShow = math.min(#d.topDungeons, 5)
                for idx = 1, maxShow do
                    local td = d.topDungeons[idx]
                    GameTooltip:AddDoubleLine("• " .. (td.name or "?"), tostring(td.count or 0) .. "x", 0.90, 0.90, 0.90, 1.0, 0.85, 0.35)
                end
            end

            if d.recentRuns and #d.recentRuns > 0 then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(curL["ACTIVITY_DG_TT_RECENT"] or "Últimas conclusões:", 1.0, 0.82, 0.0)
                local maxR = math.min(#d.recentRuns, 5)
                for idx = 1, maxR do
                    local rr = d.recentRuns[idx]
                    local left = string.format("%s — %s", (rr.date ~= "" and rr.date or "?"), rr.dungeonName or "?")
                    local right = (rr.bossName and rr.bossName ~= "") and rr.bossName or ""
                    GameTooltip:AddDoubleLine(left, right, 0.82, 0.92, 0.85, 0.72, 0.72, 0.72)
                end
            end

            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(curL["ACTIVITY_TT_CLICK_PROFILE"] or "Clique para abrir o perfil do membro.", 0.55, 0.78, 1.0)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function()
            if GameTooltip then GameTooltip:Hide() end
        end)
        row:SetScript("OnClick", function(selfBtn)
            local d = selfBtn.rowData
            if d and self._onMemberClickCallback then
                self._onMemberClickCallback(d.member or d.name)
            end
        end)

        row:Hide()
        self._dgRows[i] = row
    end

    local emptyTxt = tableBox:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    emptyTxt:SetPoint("CENTER", tableBox, "CENTER", 0, -10)
    emptyTxt:Hide()
    self._dgEmptyText = emptyTxt

    local footerLeft = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    footerLeft:SetPoint("BOTTOMLEFT", container, "BOTTOMLEFT", 4, 2)
    self._dgFooterLeft = footerLeft

    local footerRight = container:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    footerRight:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", -4, 2)
    self._dgFooterRight = footerRight
end

function ActivityView:setDungeonPeriod(days)
    local d = tonumber(days) or 0
    if d == self._dgPeriodDays then return end
    self._dgPeriodDays = d
    self._dgOffset = 0
    self:updateDungeonFilterVisuals()
    if self._onRefreshCallback then
        self._onRefreshCallback(d)
    end
end

function ActivityView:updateDungeonFilterVisuals()
    local curL = getCurL()
    stylePillButton(self._dgPeriodBtnAll, curL["ACTIVITY_PERIOD_ALL"] or "Todo o período", self._dgPeriodDays == 0)
    stylePillButton(self._dgPeriodBtn30, curL["ACTIVITY_PERIOD_30D"] or "Últimos 30 dias", self._dgPeriodDays == 30)
    stylePillButton(self._dgPeriodBtn7, curL["ACTIVITY_PERIOD_7D"] or "Últimos 7 dias", self._dgPeriodDays == 7)
end

function ActivityView:setDungeonData(data)
    self._dgData = data or {
        rows = {},
        totalRuns = 0,
        totalParticipations = 0,
        activePlayersCount = 0,
        maxKills = 0,
        topPlayer = nil,
    }
    if not self._frame then return end
    self:renderDungeonKpiCards()
    self:applyDungeonFilters()
end

function ActivityView:renderDungeonKpiCards()
    local d = self._dgData or {}
    local curL = getCurL()

    if self._dgKpiRunsCard then
        self._dgKpiRunsCard.label:SetText(curL["ACTIVITY_DG_KPI_RUNS"] or "MASMORRAS CONCLUÍDAS")
        self._dgKpiRunsCard.value:SetText("|cffffd200" .. tostring(d.totalRuns or 0) .. "|r")
        self._dgKpiRunsCard.sub:SetText("|cff999999" .. (curL["ACTIVITY_DG_KPI_RUNS_SUB"] or "chefes finais em grupo da guilda (3+)") .. "|r")
    end

    if self._dgKpiPlayersCard then
        self._dgKpiPlayersCard.label:SetText(curL["ACTIVITY_DG_KPI_PLAYERS"] or "JOGADORES PARTICIPANTES")
        self._dgKpiPlayersCard.value:SetText("|cff33ccff" .. tostring(d.activePlayersCount or 0) .. "|r")
        self._dgKpiPlayersCard.sub:SetText("|cff999999" .. (curL["ACTIVITY_DG_KPI_PLAYERS_SUB"] or "membros com 1+ masmorra em grupo") .. "|r")
    end

    if self._dgKpiPartsCard then
        self._dgKpiPartsCard.label:SetText(curL["ACTIVITY_DG_KPI_PARTS"] or "PARTICIPAÇÕES TOTAIS")
        self._dgKpiPartsCard.value:SetText("|cff2ecc71" .. tostring(d.totalParticipations or 0) .. "|r")
        local avg = ((d.totalRuns or 0) > 0) and string.format("%.1f", (d.totalParticipations or 0) / d.totalRuns) or "0.0"
        local subFmt = curL["ACTIVITY_DG_KPI_PARTS_SUB_FMT"] or "média de %s membros da guilda por grupo"
        self._dgKpiPartsCard.sub:SetText("|cff999999" .. string.format(subFmt, avg) .. "|r")
    end

    if self._dgKpiTopCard then
        self._dgKpiTopCard.label:SetText(curL["ACTIVITY_DG_KPI_TOP"] or "LÍDER EM MASMORRAS")
        if d.topPlayer then
            self._dgKpiTopCard.value:SetText(colorizeMemberName(d.topPlayer.name, d.topPlayer.class))
            local subFmt = curL["ACTIVITY_DG_KPI_TOP_SUB_FMT"] or "%d masmorra(s) • %d distinta(s)"
            self._dgKpiTopCard.sub:SetText("|cffcccccc" .. string.format(subFmt, d.topPlayer.totalKills or 0, d.topPlayer.uniqueDungeons or 0) .. "|r")
        else
            self._dgKpiTopCard.value:SetText("|cff666666-|r")
            self._dgKpiTopCard.sub:SetText("|cff888888" .. (curL["ACTIVITY_DG_KPI_NONE"] or "Nenhuma masmorra registrada ainda") .. "|r")
        end
    end
end

function ActivityView:applyDungeonFilters()
    local rows = (self._dgData and self._dgData.rows) or {}
    local filtered = {}
    local q = self._dgSearchText or ""

    for i = 1, #rows do
        local r = rows[i]
        local ok = true
        if q ~= "" then
            local nameMatch = r.nameLower and r.nameLower:find(q, 1, true)
            local rankMatch = r.rankName and r.rankName:lower():find(q, 1, true)
            local dgMatch = r.lastDungeonName and r.lastDungeonName:lower():find(q, 1, true)
            if not nameMatch and not rankMatch and not dgMatch then
                ok = false
            end
        end
        if ok then
            filtered[#filtered + 1] = r
        end
    end

    local field = self._dgSortField or "totalKills"
    local asc = self._dgSortAsc == true

    table.sort(filtered, function(a, b)
        if field == "name" then
            if a.nameLower ~= b.nameLower then
                return asc and (a.nameLower < b.nameLower) or (a.nameLower > b.nameLower)
            end
        elseif field == "rankIndex" then
            if a.rankIndex ~= b.rankIndex then
                return asc and (a.rankIndex < b.rankIndex) or (a.rankIndex > b.rankIndex)
            end
        elseif field == "lastDungeon" then
            local da = (a.lastDungeonName or ""):lower()
            local db = (b.lastDungeonName or ""):lower()
            if da ~= db then
                return asc and (da < db) or (da > db)
            end
        elseif field == "lastKillAt" then
            if (a.lastKillAt or 0) ~= (b.lastKillAt or 0) then
                return asc and ((a.lastKillAt or 0) < (b.lastKillAt or 0)) or ((a.lastKillAt or 0) > (b.lastKillAt or 0))
            end
        else
            if a.totalKills ~= b.totalKills then
                return asc and (a.totalKills < b.totalKills) or (a.totalKills > b.totalKills)
            end
        end
        if a.totalKills ~= b.totalKills then
            return a.totalKills > b.totalKills
        end
        if (a.lastKillAt or 0) ~= (b.lastKillAt or 0) then
            return (a.lastKillAt or 0) > (b.lastKillAt or 0)
        end
        return a.nameLower < b.nameLower
    end)

    self._dgFilteredRows = filtered
    local maxOffset = math.max(0, #filtered - DUNGEON_VISIBLE_ROWS)
    if self._dgOffset > maxOffset then
        self._dgOffset = maxOffset
    end
    if self._dgScrollBar then
        self._dgScrollBar:SetMinMaxValues(0, maxOffset)
        self._dgScrollBar:SetValue(self._dgOffset)
    end

    local curL = getCurL()
    local function sortSuffix(f)
        if self._dgSortField ~= f then return "" end
        return self._dgSortAsc and " ▲" or " ▼"
    end
    if self._dgHdrPos then self._dgHdrPos.text:SetText("#") end
    if self._dgHdrMember then self._dgHdrMember.text:SetText((curL["ACTIVITY_COL_MEMBER"] or "JOGADOR") .. sortSuffix("name")) end
    if self._dgHdrRank then self._dgHdrRank.text:SetText((curL["ACTIVITY_COL_RANK"] or "CARGO") .. sortSuffix("rankIndex")) end
    if self._dgHdrKills then self._dgHdrKills.text:SetText("|cffffd200" .. (curL["ACTIVITY_DG_COL_KILLS"] or "MASMORRAS EM GRUPO") .. sortSuffix("totalKills") .. "|r") end
    if self._dgHdrLastDg then self._dgHdrLastDg.text:SetText((curL["ACTIVITY_DG_COL_LAST_DG"] or "ÚLTIMA MASMORRA") .. sortSuffix("lastDungeon")) end
    if self._dgHdrLastDate then self._dgHdrLastDate.text:SetText((curL["ACTIVITY_DG_COL_LAST_DATE"] or "ÚLTIMA KILL") .. sortSuffix("lastKillAt")) end

    if self._dgFooterLeft then
        local fmt = curL["ACTIVITY_DG_FOOTER_FMT"] or "Exibindo %d de %d jogador(es) com masmorras em grupo"
        self._dgFooterLeft:SetText("|cffcccccc" .. string.format(fmt, #filtered, #rows) .. "|r")
    end

    self:renderDungeonRows()
end

function ActivityView:renderDungeonRows()
    if not self._frame then return end
    local curL = getCurL()
    local filtered = self._dgFilteredRows or {}
    local maxKills = (self._dgData and self._dgData.maxKills) or 0
    if maxKills < 1 then maxKills = 1 end

    if #filtered == 0 then
        if self._dgEmptyText then
            self._dgEmptyText:SetText(curL["ACTIVITY_DG_EMPTY"] or "Nenhuma conclusão de masmorra em grupo da guilda registrada neste período.")
            self._dgEmptyText:Show()
        end
    else
        if self._dgEmptyText then self._dgEmptyText:Hide() end
    end

    for i = 1, DUNGEON_VISIBLE_ROWS do
        local row = self._dgRows[i]
        local d = filtered[self._dgOffset + i]
        if d then
            row.rowData = d
            local rankPos = d.rankPosition or (self._dgOffset + i)
            if rankPos == 1 then
                row.posTxt:SetText("|cffffd7001º|r")
            elseif rankPos == 2 then
                row.posTxt:SetText("|cffd9d9d92º|r")
            elseif rankPos == 3 then
                row.posTxt:SetText("|cffcd7f323º|r")
            else
                row.posTxt:SetText("|cff999999" .. tostring(rankPos) .. "º|r")
            end

            local onlineDot = d.isOnline and "|cff2ecc71●|r " or "|cff555555●|r "
            row.nameTxt:SetText(onlineDot .. colorizeMemberName(d.name, d.class))
            row.rankTxt:SetText(d.rankName ~= "" and d.rankName or "-")

            local ratio = math.min(1, math.max(0.04, (d.totalKills or 0) / maxKills))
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

            row.killsTxt:SetText("|cffffd200" .. tostring(d.totalKills or 0) .. "|r")
            row.lastDgTxt:SetText((d.lastDungeonName and d.lastDungeonName ~= "") and ("|cffcccccc" .. d.lastDungeonName .. "|r") or "|cff555555-|r")
            row.lastDateTxt:SetText((d.lastKillDate and d.lastKillDate ~= "") and ("|cffaaaaaa" .. d.lastKillDate .. "|r") or "|cff555555-|r")
            row:Show()
        else
            row.rowData = nil
            row:Hide()
        end
    end
end

-- =========================================================================
-- MÓDULO EXTRA OPCIONAL: SUB-ABA PVP (GRUDGEKEEPER)
-- =========================================================================

local function formatCopperCompact(copper)
    local c = tonumber(copper) or 0
    if c <= 0 then return "0c" end
    local g = math.floor(c / 10000)
    local s = math.floor((c % 10000) / 100)
    local cp = c % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = "|cffffd700" .. g .. "g|r" end
    if s > 0 then parts[#parts + 1] = "|cffc7c7cf" .. s .. "s|r" end
    if cp > 0 or #parts == 0 then parts[#parts + 1] = "|cffeda55f" .. cp .. "c|r" end
    return table.concat(parts, " ")
end

function ActivityView:createGrudgekeeperUI(parent)
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local container = CreateFrame("Frame", nil, parent)
    container:SetPoint("TOPLEFT", parent, "TOPLEFT", 16, -90)
    container:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -16, 12)
    container:Hide()
    self._grudgekeeperContainer = container

    -- 1. Faixa de 4 Cards KPI (altura 64px)
    local kpiBar = CreateFrame("Frame", nil, container)
    kpiBar:SetPoint("TOPLEFT", container, "TOPLEFT", 0, 0)
    kpiBar:SetPoint("TOPRIGHT", container, "TOPRIGHT", 0, 0)
    kpiBar:SetHeight(64)

    self._gkKpiPointsCard = createKpiCardHelper(kpiBar, 0, 278, 0.92, 0.28, 0.22)
    self._gkKpiKillsCard = createKpiCardHelper(kpiBar, 290, 278, 0.18, 0.80, 0.44)
    self._gkKpiPlayersCard = createKpiCardHelper(kpiBar, 580, 278, 0.25, 0.72, 0.95)
    self._gkKpiTopCard = createKpiCardHelper(kpiBar, 870, 278, 0.95, 0.72, 0.22)

    -- 2. Barra de Filtros (Esta Semana | Todo o Período + busca + atualizar)
    local filterBar = CreateFrame("Frame", nil, container)
    filterBar:SetPoint("TOPLEFT", kpiBar, "BOTTOMLEFT", 0, -6)
    filterBar:SetPoint("TOPRIGHT", kpiBar, "BOTTOMRIGHT", 0, -6)
    filterBar:SetHeight(26)

    local function createFilterPill(anchor, relPoint, xOff, width, onClick)
        local btn = CreateFrame("Button", nil, filterBar, template)
        btn:SetSize(width, 24)
        btn:SetPoint("LEFT", anchor, relPoint, xOff, 0)
        if btn.SetBackdrop then btn:SetBackdrop(SUB_CONTAINER_BACKDROP) end
        btn.text = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        btn.text:SetPoint("CENTER", btn, "CENTER", 0, 0)
        btn:SetScript("OnClick", onClick)
        return btn
    end

    self._gkModeBtnAll = createFilterPill(filterBar, "LEFT", 0, 130, function()
        self:setGrudgekeeperMode("ALL")
    end)
    self._gkModeBtnWeek = createFilterPill(self._gkModeBtnAll, "RIGHT", 6, 130, function()
        self:setGrudgekeeperMode("WEEK")
    end)

    local refreshBtn = CreateFrame("Button", nil, filterBar, "UIPanelButtonTemplate")
    refreshBtn:SetSize(96, 24)
    refreshBtn:SetPoint("RIGHT", filterBar, "RIGHT", 0, 0)
    refreshBtn:SetScript("OnClick", function()
        if self._onRefreshCallback then
            self._onRefreshCallback()
        end
    end)
    self._gkRefreshBtn = refreshBtn

    local searchEB = CreateFrame("EditBox", nil, filterBar, template)
    searchEB:SetSize(250, 24)
    searchEB:SetPoint("RIGHT", refreshBtn, "LEFT", -8, 0)
    styleEditBox(searchEB)
    local searchPh = searchEB:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    searchPh:SetPoint("LEFT", searchEB, "LEFT", 8, 0)
    self._gkSearchPlaceholder = searchPh

    searchEB:SetScript("OnTextChanged", function(eb)
        local txt = eb:GetText() or ""
        if txt == "" then searchPh:Show() else searchPh:Hide() end
        self._gkSearchText = txt:lower():match("^%s*(.-)%s*$") or ""
        self._gkOffset = 0
        self._gkSearchToken = (self._gkSearchToken or 0) + 1
        local tok = self._gkSearchToken
        if C_Timer and C_Timer.After then
            C_Timer.After(0.15, function()
                if self._gkSearchToken == tok and self:isShown() and self._activeSubTab == "GRUDGEKEEPER" then
                    self:applyGrudgekeeperFilters()
                end
            end)
        else
            self:applyGrudgekeeperFilters()
        end
    end)
    self._gkSearchEB = searchEB

    -- 3. Tabela principal do Leaderboard PvP
    local tableBox = CreateFrame("Frame", nil, container, template)
    tableBox:SetPoint("TOPLEFT", filterBar, "BOTTOMLEFT", 0, -6)
    tableBox:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", 0, 24)
    if tableBox.SetBackdrop then
        tableBox:SetBackdrop(CONTAINER_BACKDROP)
        tableBox:SetBackdropColor(PALETTE.INSET_BG[1], PALETTE.INSET_BG[2], PALETTE.INSET_BG[3], PALETTE.INSET_BG[4])
        tableBox:SetBackdropBorderColor(PALETTE.INSET_BORDER[1], PALETTE.INSET_BORDER[2], PALETTE.INSET_BORDER[3], PALETTE.INSET_BORDER[4])
    end

    local colHeader = CreateFrame("Frame", nil, tableBox)
    colHeader:SetPoint("TOPLEFT", tableBox, "TOPLEFT", 8, -8)
    colHeader:SetPoint("TOPRIGHT", tableBox, "TOPRIGHT", -28, -8)
    colHeader:SetHeight(24)

    local colHeaderBg = colHeader:CreateTexture(nil, "BACKGROUND")
    colHeaderBg:SetAllPoints(colHeader)
    colHeaderBg:SetColorTexture(0.18, 0.06, 0.04, 0.92)

    local function createSortableHeader(x, width, align, sortField)
        local btn = CreateFrame("Button", nil, colHeader)
        btn:SetPoint("TOPLEFT", colHeader, "TOPLEFT", x, 0)
        btn:SetSize(width, 24)
        local txt = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        txt:SetPoint("LEFT", btn, "LEFT", 4, 0)
        txt:SetPoint("RIGHT", btn, "RIGHT", -4, 0)
        txt:SetJustifyH(align or "LEFT")
        btn.text = txt
        btn.sortField = sortField
        btn:SetScript("OnClick", function(b)
            if not b.sortField then return end
            if self._gkSortField == b.sortField then
                self._gkSortAsc = not self._gkSortAsc
            else
                self._gkSortField = b.sortField
                self._gkSortAsc = (b.sortField == "name")
            end
            self._gkOffset = 0
            self:applyGrudgekeeperFilters()
        end)
        return btn
    end

    self._gkHdrPos = createSortableHeader(4, 42, "CENTER", nil)
    self._gkHdrMember = createSortableHeader(50, 235, "LEFT", "name")
    self._gkHdrTitle = createSortableHeader(290, 145, "LEFT", "allTimePoints")
    self._gkHdrKills = createSortableHeader(440, 75, "CENTER", "kills")
    self._gkHdrDeaths = createSortableHeader(520, 75, "CENTER", "deaths")
    self._gkHdrAssists = createSortableHeader(600, 75, "CENTER", "assists")
    self._gkHdrStreak = createSortableHeader(680, 120, "CENTER", "bestStreak")
    self._gkHdrPoints = createSortableHeader(810, 290, "LEFT", "points")

    -- ScrollBar vertical (OnValueChanged SEMPRE antes de SetMinMaxValues/SetValue!)
    tableBox.SetVerticalScroll = tableBox.SetVerticalScroll or function() end
    local scrollBar = CreateFrame("Slider", "GM_ActivityGkScrollBar", tableBox, "UIPanelScrollBarTemplate")
    scrollBar:SetPoint("TOPRIGHT", tableBox, "TOPRIGHT", -6, -48)
    scrollBar:SetPoint("BOTTOMRIGHT", tableBox, "BOTTOMRIGHT", -6, 22)
    scrollBar:SetScript("OnValueChanged", function(_, val)
        local newOff = math.floor((val or 0) + 0.5)
        if newOff ~= self._gkOffset then
            self._gkOffset = newOff
            self:renderGrudgekeeperRows()
        end
    end)
    scrollBar:SetMinMaxValues(0, 0)
    scrollBar:SetValueStep(1)
    if scrollBar.SetObeyStepOnDrag then scrollBar:SetObeyStepOnDrag(true) end
    scrollBar:SetValue(0)

    local upBtn = _G["GM_ActivityGkScrollBarScrollUpButton"]
    if upBtn then
        upBtn:SetScript("OnClick", function()
            scrollBar:SetValue(math.max(0, self._gkOffset - 1))
        end)
    end
    local downBtn = _G["GM_ActivityGkScrollBarScrollDownButton"]
    if downBtn then
        downBtn:SetScript("OnClick", function()
            local _, maxVal = scrollBar:GetMinMaxValues()
            scrollBar:SetValue(math.min(maxVal or 0, self._gkOffset + 1))
        end)
    end
    self._gkScrollBar = scrollBar

    tableBox:EnableMouseWheel(true)
    tableBox:SetScript("OnMouseWheel", function(_, delta)
        local _, maxVal = scrollBar:GetMinMaxValues()
        local target = math.max(0, math.min(maxVal or 0, self._gkOffset - (delta * 3)))
        scrollBar:SetValue(target)
    end)

    -- Pool fixo de 12 linhas (zero frame leak)
    self._gkRows = {}
    for i = 1, GK_VISIBLE_ROWS do
        local row = CreateFrame("Button", nil, tableBox)
        row:SetPoint("TOPLEFT", colHeader, "BOTTOMLEFT", 0, -4 - ((i - 1) * GK_ROW_HEIGHT))
        row:SetPoint("TOPRIGHT", colHeader, "BOTTOMRIGHT", 0, -4 - ((i - 1) * GK_ROW_HEIGHT))
        row:SetHeight(GK_ROW_HEIGHT)

        local bg = row:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(row)
        local baseColor = (i % 2 == 0) and PALETTE.ROW_EVEN or PALETTE.ROW_ODD
        bg:SetColorTexture(baseColor[1], baseColor[2], baseColor[3], baseColor[4])
        row.bg = bg
        row.baseColor = baseColor

        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(row)
        hl:SetColorTexture(0.95, 0.35, 0.25, 0.16)

        local posTxt = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        posTxt:SetPoint("LEFT", row, "LEFT", 4, 0)
        posTxt:SetWidth(42)
        posTxt:SetJustifyH("CENTER")
        row.posTxt = posTxt

        local nameTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        nameTxt:SetPoint("LEFT", row, "LEFT", 50, 0)
        nameTxt:SetWidth(235)
        nameTxt:SetJustifyH("LEFT")
        nameTxt:SetWordWrap(false)
        row.nameTxt = nameTxt

        local titleTxt = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        titleTxt:SetPoint("LEFT", row, "LEFT", 290, 0)
        titleTxt:SetWidth(145)
        titleTxt:SetJustifyH("LEFT")
        titleTxt:SetWordWrap(false)
        row.titleTxt = titleTxt

        local killsTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        killsTxt:SetPoint("LEFT", row, "LEFT", 440, 0)
        killsTxt:SetWidth(75)
        killsTxt:SetJustifyH("CENTER")
        row.killsTxt = killsTxt

        local deathsTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        deathsTxt:SetPoint("LEFT", row, "LEFT", 520, 0)
        deathsTxt:SetWidth(75)
        deathsTxt:SetJustifyH("CENTER")
        row.deathsTxt = deathsTxt

        local assistsTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        assistsTxt:SetPoint("LEFT", row, "LEFT", 600, 0)
        assistsTxt:SetWidth(75)
        assistsTxt:SetJustifyH("CENTER")
        row.assistsTxt = assistsTxt

        local streakTxt = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        streakTxt:SetPoint("LEFT", row, "LEFT", 680, 0)
        streakTxt:SetWidth(120)
        streakTxt:SetJustifyH("CENTER")
        row.streakTxt = streakTxt

        local barBg = row:CreateTexture(nil, "ARTWORK")
        barBg:SetPoint("LEFT", row, "LEFT", 814, 0)
        barBg:SetSize(185, 13)
        barBg:SetColorTexture(0.08, 0.04, 0.03, 0.88)
        row.barBg = barBg

        local barFill = row:CreateTexture(nil, "OVERLAY")
        barFill:SetPoint("LEFT", barBg, "LEFT", 0, 0)
        barFill:SetSize(1, 13)
        barFill:SetColorTexture(0.85, 0.25, 0.20, 0.88)
        row.barFill = barFill

        local ptsTxt = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        ptsTxt:SetPoint("LEFT", barBg, "RIGHT", 8, 0)
        ptsTxt:SetWidth(80)
        ptsTxt:SetJustifyH("LEFT")
        row.ptsTxt = ptsTxt

        row:SetScript("OnEnter", function(selfBtn)
            local d = selfBtn.rowData
            if not d or not GameTooltip then return end
            local curL = getCurL()
            GameTooltip:SetOwner(selfBtn, "ANCHOR_RIGHT")
            GameTooltip:ClearLines()
            GameTooltip:AddLine(colorizeMemberName(d.name, d.class), 1, 1, 1)
            local metaParts = {}
            if d.title and d.title ~= "" then metaParts[#metaParts + 1] = d.title end
            if (d.level or 0) > 0 then metaParts[#metaParts + 1] = "Nv " .. tostring(d.level) end
            if d.rankName and d.rankName ~= "" then metaParts[#metaParts + 1] = d.rankName end
            if #metaParts > 0 then
                GameTooltip:AddLine(table.concat(metaParts, " • "), 0.85, 0.72, 0.45)
            end

            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine(curL["ACTIVITY_GK_TT_ALLTIME"] or "Total Geral:",
                string.format("%d pts (%dK / %dD / %dA)", d.allTimePoints or 0, d.allTimeKills or 0, d.allTimeDeaths or 0, d.allTimeAssists or 0),
                0.85, 0.85, 0.85, 1.0, 0.82, 0.15)
            GameTooltip:AddDoubleLine(curL["ACTIVITY_GK_TT_WEEK"] or "Esta Semana:",
                string.format("%d pts (%dK / %dD / %dA)", d.weekPoints or 0, d.weekKills or 0, d.weekDeaths or 0, d.weekAssists or 0),
                0.85, 0.85, 0.85, 0.30, 0.90, 0.55)
            GameTooltip:AddDoubleLine(curL["ACTIVITY_GK_TT_KD"] or "Proporção K/D:",
                string.format("%.2f", d.kdRatio or 0),
                0.85, 0.85, 0.85, 0.35, 0.82, 1.0)

            if d.nextThreshold and d.nextTitle then
                local remain = math.max(0, d.nextThreshold - (d.allTimePoints or 0))
                local nextFmt = curL["ACTIVITY_GK_TT_NEXT_TITLE_FMT"] or "%d pt(s) para %s"
                GameTooltip:AddDoubleLine(curL["ACTIVITY_GK_TT_NEXT_TITLE"] or "Próximo Título:",
                    string.format(nextFmt, remain, d.nextTitle),
                    0.85, 0.85, 0.85, 0.95, 0.65, 0.25)
            end

            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(curL["ACTIVITY_GK_TT_HIGHLIGHTS"] or "Destaques (Grudgekeeper):", 1.0, 0.82, 0.0)
            GameTooltip:AddDoubleLine(curL["ACTIVITY_GK_TT_STREAK"] or "Kill Streak (atual / recorde):",
                string.format("%d / %d", d.streak or 0, d.bestStreak or 0),
                0.85, 0.85, 0.85, 1.0, 0.55, 0.20)
            if (d.ordersDone or 0) > 0 then
                GameTooltip:AddDoubleLine(curL["ACTIVITY_GK_TT_ORDERS"] or "Ordens de Abate cumpridas:", tostring(d.ordersDone), 0.85, 0.85, 0.85, 0.30, 0.90, 0.55)
            end
            if (d.bountyWon or 0) > 0 then
                GameTooltip:AddDoubleLine(curL["ACTIVITY_GK_TT_BOUNTY"] or "Recompensas ganhas:", formatCopperCompact(d.bountyWon), 0.85, 0.85, 0.85, 1, 1, 1)
            end
            if d.nemesis and d.nemesis ~= "" then
                GameTooltip:AddDoubleLine(curL["ACTIVITY_GK_TT_NEMESIS"] or "Nêmesis:",
                    string.format("%s (%dx)", d.nemesis, d.nemesisTimes or 1),
                    0.85, 0.85, 0.85, 1.0, 0.30, 0.30)
            end

            if d.member then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(curL["ACTIVITY_TT_CLICK_PROFILE"] or "Clique para abrir o perfil do membro.", 0.55, 0.78, 1.0)
            end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function()
            if GameTooltip then GameTooltip:Hide() end
        end)
        row:SetScript("OnClick", function(selfBtn)
            local d = selfBtn.rowData
            if d and self._onMemberClickCallback then
                self._onMemberClickCallback(d.member or d.name)
            end
        end)

        row:Hide()
        self._gkRows[i] = row
    end

    local emptyTxt = tableBox:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    emptyTxt:SetPoint("CENTER", tableBox, "CENTER", 0, -10)
    emptyTxt:Hide()
    self._gkEmptyText = emptyTxt

    local footerLeft = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    footerLeft:SetPoint("BOTTOMLEFT", container, "BOTTOMLEFT", 4, 2)
    self._gkFooterLeft = footerLeft

    local footerRight = container:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    footerRight:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", -4, 2)
    self._gkFooterRight = footerRight
end

function ActivityView:setGrudgekeeperMode(mode)
    local target = (mode == "WEEK") and "WEEK" or "ALL"
    if target == self._gkMode then return end
    self._gkMode = target
    self._gkOffset = 0
    self:updateGrudgekeeperFilterVisuals()
    if self._onRefreshCallback then
        self._onRefreshCallback()
    end
end

function ActivityView:updateGrudgekeeperFilterVisuals()
    local curL = getCurL()
    stylePillButton(self._gkModeBtnAll, curL["ACTIVITY_GK_MODE_ALL"] or "Todo o Período", self._gkMode == "ALL")
    stylePillButton(self._gkModeBtnWeek, curL["ACTIVITY_GK_MODE_WEEK"] or "Esta Semana", self._gkMode == "WEEK")
end

function ActivityView:setGrudgekeeperData(data)
    self._gkData = data or {
        available = false,
        mode = self._gkMode or "ALL",
        rows = {},
        playersCount = 0,
        totalPoints = 0,
        totalKills = 0,
        totalDeaths = 0,
        totalAssists = 0,
        maxPoints = 0,
        topPlayer = nil,
    }
    if not self._frame then return end
    self:renderGrudgekeeperKpiCards()
    self:applyGrudgekeeperFilters()
end

function ActivityView:renderGrudgekeeperKpiCards()
    local d = self._gkData or {}
    local curL = getCurL()
    local isWeek = (d.mode == "WEEK")

    if self._gkKpiPointsCard then
        self._gkKpiPointsCard.label:SetText(curL["ACTIVITY_GK_KPI_POINTS"] or "PONTOS PVP (GRUDGEKEEPER)")
        self._gkKpiPointsCard.value:SetText("|cffff6644" .. tostring(d.totalPoints or 0) .. "|r")
        local sub = isWeek and (curL["ACTIVITY_GK_KPI_SUB_WEEK"] or "pontuação acumulada nesta semana")
            or (curL["ACTIVITY_GK_KPI_SUB_ALL"] or "pontuação total acumulada na guilda")
        self._gkKpiPointsCard.sub:SetText("|cff999999" .. sub .. "|r")
    end

    if self._gkKpiKillsCard then
        self._gkKpiKillsCard.label:SetText(curL["ACTIVITY_GK_KPI_KILLS"] or "ABATES / ASSISTÊNCIAS")
        self._gkKpiKillsCard.value:SetText(string.format("|cff2ecc71%d|r |cff888888/ %dA|r", d.totalKills or 0, d.totalAssists or 0))
        local subFmt = curL["ACTIVITY_GK_KPI_KILLS_SUB_FMT"] or "%d mortes registradas no período"
        self._gkKpiKillsCard.sub:SetText("|cff999999" .. string.format(subFmt, d.totalDeaths or 0) .. "|r")
    end

    if self._gkKpiPlayersCard then
        self._gkKpiPlayersCard.label:SetText(curL["ACTIVITY_GK_KPI_PLAYERS"] or "JOGADORES NO RANKING")
        self._gkKpiPlayersCard.value:SetText("|cff33ccff" .. tostring(d.playersCount or 0) .. "|r")
        self._gkKpiPlayersCard.sub:SetText("|cff999999" .. (curL["ACTIVITY_GK_KPI_PLAYERS_SUB"] or "membros no placar do Grudgekeeper") .. "|r")
    end

    if self._gkKpiTopCard then
        self._gkKpiTopCard.label:SetText(curL["ACTIVITY_GK_KPI_TOP"] or "LÍDER PVP (#1)")
        if d.topPlayer then
            self._gkKpiTopCard.value:SetText(colorizeMemberName(d.topPlayer.name, d.topPlayer.class))
            local subFmt = curL["ACTIVITY_GK_KPI_TOP_SUB_FMT"] or "%d pts • %s"
            self._gkKpiTopCard.sub:SetText("|cffcccccc" .. string.format(subFmt, d.topPlayer.points or 0, d.topPlayer.title or "") .. "|r")
        else
            self._gkKpiTopCard.value:SetText("|cff666666-|r")
            self._gkKpiTopCard.sub:SetText("|cff888888" .. (curL["ACTIVITY_GK_KPI_NONE"] or "Sem pontuação registrada") .. "|r")
        end
    end
end

function ActivityView:applyGrudgekeeperFilters()
    local rows = (self._gkData and self._gkData.rows) or {}
    local filtered = {}
    local q = self._gkSearchText or ""

    for i = 1, #rows do
        local r = rows[i]
        local ok = true
        if q ~= "" then
            local nameMatch = r.nameLower and r.nameLower:find(q, 1, true)
            local titleMatch = r.title and r.title:lower():find(q, 1, true)
            local rankMatch = r.rankName and r.rankName:lower():find(q, 1, true)
            if not nameMatch and not titleMatch and not rankMatch then
                ok = false
            end
        end
        if ok then
            filtered[#filtered + 1] = r
        end
    end

    local field = self._gkSortField or "points"
    local asc = self._gkSortAsc == true

    table.sort(filtered, function(a, b)
        if field == "name" then
            if a.nameLower ~= b.nameLower then
                return asc and (a.nameLower < b.nameLower) or (a.nameLower > b.nameLower)
            end
        elseif field == "allTimePoints" then
            if (a.allTimePoints or 0) ~= (b.allTimePoints or 0) then
                return asc and ((a.allTimePoints or 0) < (b.allTimePoints or 0)) or ((a.allTimePoints or 0) > (b.allTimePoints or 0))
            end
        elseif field == "kills" then
            if (a.kills or 0) ~= (b.kills or 0) then
                return asc and ((a.kills or 0) < (b.kills or 0)) or ((a.kills or 0) > (b.kills or 0))
            end
        elseif field == "deaths" then
            if (a.deaths or 0) ~= (b.deaths or 0) then
                return asc and ((a.deaths or 0) < (b.deaths or 0)) or ((a.deaths or 0) > (b.deaths or 0))
            end
        elseif field == "assists" then
            if (a.assists or 0) ~= (b.assists or 0) then
                return asc and ((a.assists or 0) < (b.assists or 0)) or ((a.assists or 0) > (b.assists or 0))
            end
        elseif field == "bestStreak" then
            if (a.bestStreak or 0) ~= (b.bestStreak or 0) then
                return asc and ((a.bestStreak or 0) < (b.bestStreak or 0)) or ((a.bestStreak or 0) > (b.bestStreak or 0))
            end
        else
            if (a.points or 0) ~= (b.points or 0) then
                return asc and ((a.points or 0) < (b.points or 0)) or ((a.points or 0) > (b.points or 0))
            end
        end
        if (a.points or 0) ~= (b.points or 0) then return (a.points or 0) > (b.points or 0) end
        if (a.kills or 0) ~= (b.kills or 0) then return (a.kills or 0) > (b.kills or 0) end
        return a.nameLower < b.nameLower
    end)

    self._gkFilteredRows = filtered
    local maxOffset = math.max(0, #filtered - GK_VISIBLE_ROWS)
    if self._gkOffset > maxOffset then
        self._gkOffset = maxOffset
    end
    if self._gkScrollBar then
        self._gkScrollBar:SetMinMaxValues(0, maxOffset)
        self._gkScrollBar:SetValue(self._gkOffset)
    end

    local curL = getCurL()
    local function sortSuffix(f)
        if self._gkSortField ~= f then return "" end
        return self._gkSortAsc and " ▲" or " ▼"
    end
    if self._gkHdrPos then self._gkHdrPos.text:SetText("#") end
    if self._gkHdrMember then self._gkHdrMember.text:SetText((curL["ACTIVITY_COL_MEMBER"] or "JOGADOR") .. sortSuffix("name")) end
    if self._gkHdrTitle then self._gkHdrTitle.text:SetText((curL["ACTIVITY_GK_COL_TITLE"] or "TÍTULO PVP") .. sortSuffix("allTimePoints")) end
    if self._gkHdrKills then self._gkHdrKills.text:SetText((curL["ACTIVITY_GK_COL_K"] or "K") .. sortSuffix("kills")) end
    if self._gkHdrDeaths then self._gkHdrDeaths.text:SetText((curL["ACTIVITY_GK_COL_D"] or "D") .. sortSuffix("deaths")) end
    if self._gkHdrAssists then self._gkHdrAssists.text:SetText((curL["ACTIVITY_GK_COL_A"] or "A") .. sortSuffix("assists")) end
    if self._gkHdrStreak then self._gkHdrStreak.text:SetText((curL["ACTIVITY_GK_COL_STREAK"] or "MELHOR STREAK") .. sortSuffix("bestStreak")) end
    if self._gkHdrPoints then self._gkHdrPoints.text:SetText("|cffffd200" .. (curL["ACTIVITY_GK_COL_POINTS"] or "PONTOS") .. sortSuffix("points") .. "|r") end

    if self._gkFooterLeft then
        local fmt = curL["ACTIVITY_GK_FOOTER_FMT"] or "Exibindo %d de %d jogador(es) do placar Grudgekeeper"
        self._gkFooterLeft:SetText("|cffcccccc" .. string.format(fmt, #filtered, #rows) .. "|r")
    end

    self:renderGrudgekeeperRows()
end

function ActivityView:renderGrudgekeeperRows()
    if not self._frame or not self._grudgekeeperContainer then return end
    local curL = getCurL()
    local filtered = self._gkFilteredRows or {}
    local maxPts = (self._gkData and self._gkData.maxPoints) or 0
    if maxPts < 1 then maxPts = 1 end

    if #filtered == 0 then
        if self._gkEmptyText then
            self._gkEmptyText:SetText(curL["ACTIVITY_GK_EMPTY"] or "Nenhum dado PvP encontrado no Grudgekeeper para este filtro.")
            self._gkEmptyText:Show()
        end
    else
        if self._gkEmptyText then self._gkEmptyText:Hide() end
    end

    for i = 1, GK_VISIBLE_ROWS do
        local row = self._gkRows[i]
        local d = filtered[self._gkOffset + i]
        if d then
            row.rowData = d
            local rankPos = d.rankPosition or (self._gkOffset + i)
            if rankPos == 1 then
                row.posTxt:SetText("|cffffd7001º|r")
            elseif rankPos == 2 then
                row.posTxt:SetText("|cffd9d9d92º|r")
            elseif rankPos == 3 then
                row.posTxt:SetText("|cffcd7f323º|r")
            else
                row.posTxt:SetText("|cff999999" .. tostring(rankPos) .. "º|r")
            end

            local onlineDot = d.isOnline and "|cff2ecc71●|r " or "|cff555555●|r "
            row.nameTxt:SetText(onlineDot .. colorizeMemberName(d.name, d.class))
            row.titleTxt:SetText("|cffd4a857" .. (d.title or "-") .. "|r")
            row.killsTxt:SetText("|cff2ecc71" .. tostring(d.kills or 0) .. "|r")
            row.deathsTxt:SetText("|cffe74c3c" .. tostring(d.deaths or 0) .. "|r")
            row.assistsTxt:SetText("|cff33ccff" .. tostring(d.assists or 0) .. "|r")

            if (d.bestStreak or 0) > 0 then
                row.streakTxt:SetText("|cffffaa33" .. tostring(d.bestStreak) .. "|r")
            else
                row.streakTxt:SetText("|cff555555-|r")
            end

            local ratio = math.min(1, math.max(0.04, (d.points or 0) / maxPts))
            row.barFill:SetWidth(math.max(4, math.floor(185 * ratio)))
            if rankPos == 1 then
                row.barFill:SetColorTexture(0.95, 0.72, 0.18, 0.92)
            elseif rankPos == 2 then
                row.barFill:SetColorTexture(0.85, 0.30, 0.22, 0.88)
            elseif rankPos == 3 then
                row.barFill:SetColorTexture(0.78, 0.45, 0.20, 0.88)
            else
                row.barFill:SetColorTexture(0.72, 0.20, 0.18, 0.82)
            end

            row.ptsTxt:SetText("|cffffd200" .. tostring(d.points or 0) .. "|r")
            row:Show()
        else
            row.rowData = nil
            row:Hide()
        end
    end
end

-- =========================================================================
-- SUB-ABA: QUESTS EM GRUPO DA GUILDA
-- =========================================================================

function ActivityView:createGroupQuestsUI(parent)
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local container = CreateFrame("Frame", nil, parent)
    container:SetPoint("TOPLEFT", parent, "TOPLEFT", 16, -90)
    container:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -16, 12)
    container:Hide()
    self._groupQuestsContainer = container

    -- 1. Faixa de 4 Cards KPI (altura 64px, padrão ActivityView)
    local kpiBar = CreateFrame("Frame", nil, container)
    kpiBar:SetPoint("TOPLEFT", container, "TOPLEFT", 0, 0)
    kpiBar:SetPoint("TOPRIGHT", container, "TOPRIGHT", 0, 0)
    kpiBar:SetHeight(64)

    self._gqKpiQuestsCard = createKpiCardHelper(kpiBar, 0, 278, 0.95, 0.72, 0.22)
    self._gqKpiCreditsCard = createKpiCardHelper(kpiBar, 290, 278, 0.18, 0.80, 0.44)
    self._gqKpiPlayersCard = createKpiCardHelper(kpiBar, 580, 278, 0.25, 0.72, 0.95)
    self._gqKpiTopCard = createKpiCardHelper(kpiBar, 870, 278, 0.85, 0.55, 0.95)

    -- 2. Barra de Filtros (período + busca + atualizar)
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
            self:setGroupQuestsPeriod(days)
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
            self._onRefreshCallback(self._gqPeriodDays)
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
    tableBox:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", 0, 24)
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
    local scrollBar = CreateFrame("Slider", "GM_ActivityGroupQuestsScrollBar", tableBox, "UIPanelScrollBarTemplate")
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

    local upBtn = _G["GM_ActivityGroupQuestsScrollBarScrollUpButton"]
    if upBtn then upBtn:SetScript("OnClick", function() scrollBar:SetValue(math.max(0, self._gqOffset - 1)) end) end
    local downBtn = _G["GM_ActivityGroupQuestsScrollBarScrollDownButton"]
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
            GameTooltip:AddLine(curL["ACTIVITY_TT_CLICK_PROFILE"] or "Clique para abrir o perfil do membro.", 0.55, 0.78, 1.0)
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

function ActivityView:setGroupQuestsPeriod(days)
    local d = tonumber(days) or 0
    if d == self._gqPeriodDays then return end
    self._gqPeriodDays = d
    self._gqOffset = 0
    self:updateGroupQuestsFilterVisuals()
    if self._onRefreshCallback then
        self._onRefreshCallback(d)
    end
end

function ActivityView:updateGroupQuestsFilterVisuals()
    local curL = getCurL()
    stylePillButton(self._gqPeriodBtnAll, curL["ACTIVITY_PERIOD_ALL"] or "Todo o período", self._gqPeriodDays == 0)
    stylePillButton(self._gqPeriodBtn30, curL["ACTIVITY_PERIOD_30D"] or "Últimos 30 dias", self._gqPeriodDays == 30)
    stylePillButton(self._gqPeriodBtn7, curL["ACTIVITY_PERIOD_7D"] or "Últimos 7 dias", self._gqPeriodDays == 7)
end

function ActivityView:setGroupQuestsData(data)
    self._gqData = data or {
        rows = {},
        totalGroupQuests = 0,
        totalCredits = 0,
        activePlayersCount = 0,
        maxQuests = 0,
        topPlayer = nil,
    }
    if not self._frame then return end
    self:renderGroupQuestsKpis()
    self:applyGroupQuestsFilters()
end

function ActivityView:renderGroupQuestsKpis()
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

function ActivityView:applyGroupQuestsFilters()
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
        return self._gqSortAsc and " ^" or " v"
    end
    if self._gqHdrPos then self._gqHdrPos.text:SetText("#") end
    if self._gqHdrMember then self._gqHdrMember.text:SetText((curL["ACTIVITY_COL_MEMBER"] or "MEMBRO") .. suf("name")) end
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

function ActivityView:renderGroupQuestsRows()
    if not self._frame then return end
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

_G.ActivityView = ActivityView
