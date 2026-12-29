local addonName, addonTable = ...
local ADDON_TEXTURES = "Interface\\AddOns\\" .. (addonName or "GuildManagerForever") .. "\\Textures\\"
local L = (_G.GM and _G.GM.L) or _G.L or setmetatable({}, { __index = function(_, k) return k end })

local RACE_TRANSLATION_PT = {
    ["human"] = "Humano",
    ["humano"] = "Humano",
    ["dwarf"] = "Anão",
    ["anão"] = "Anão",
    ["anao"] = "Anão",
    ["nightelf"] = "Elfo Noturno",
    ["night elf"] = "Elfo Noturno",
    ["elfo noturno"] = "Elfo Noturno",
    ["gnome"] = "Gnomo",
    ["gnomo"] = "Gnomo",
    ["draenei"] = "Draenei",
    ["orc"] = "Orc",
    ["undead"] = "Morto-vivo",
    ["scourge"] = "Morto-vivo",
    ["morto-vivo"] = "Morto-vivo",
    ["morto vivo"] = "Morto-vivo",
    ["renegado"] = "Morto-vivo",
    ["tauren"] = "Tauren",
    ["troll"] = "Troll",
    ["bloodelf"] = "Elfo Sangrento",
    ["blood elf"] = "Elfo Sangrento",
    ["elfo sangrento"] = "Elfo Sangrento",
    ["highelf"] = "Elfo Superior",
    ["high elf"] = "Elfo Superior",
    ["elfo superior"] = "Elfo Superior",
    ["skyborne"] = "Celonato da Alta Ordem",
    ["skyborne of the high order"] = "Celonato da Alta Ordem",
    ["highborne"] = "Celonato da Alta Ordem",
    ["celonato"] = "Celonato da Alta Ordem",
    ["celonato da alta ordem"] = "Celonato da Alta Ordem",
}

local CLASS_TRANSLATION_EN = {
    WARRIOR = "Warrior",
    PALADIN = "Paladin",
    HUNTER = "Hunter",
    ROGUE = "Rogue",
    PRIEST = "Priest",
    SHAMAN = "Shaman",
    MAGE = "Mage",
    WARLOCK = "Warlock",
    DRUID = "Druid",
}

local CLASS_TRANSLATION_PT = {
    WARRIOR = "Guerreiro",
    PALADIN = "Paladino",
    HUNTER = "Caçador",
    ROGUE = "Ladino",
    PRIEST = "Sacerdote",
    SHAMAN = "Xamã",
    MAGE = "Mago",
    WARLOCK = "Bruxo",
    DRUID = "Druida",
}

local function getRoleLabel()
    if _G.GM and _G.GM.GetLocale then
        if _G.GM.GetLocale() == "enUS" then return "Role:" end
        return "Função:"
    end
    if GetLocale and GetLocale() ~= "ptBR" then
        return "Role:"
    end
    return "Função:"
end


local PRIMARY_PROF_ORDER = {
    "ALCHEMY", "BLACKSMITHING", "ENCHANTING", "ENGINEERING", "LEATHERWORKING", "TAILORING",
    "MINING", "HERBALISM", "SKINNING"
}

local SECONDARY_PROF_ORDER = {
    "COOKING", "FIRST_AID", "FISHING"
}

local PROF_ORDER = {
    "ALCHEMY", "BLACKSMITHING", "ENCHANTING", "ENGINEERING", "LEATHERWORKING", "TAILORING",
    "MINING", "HERBALISM", "SKINNING",
    "COOKING", "FIRST_AID", "FISHING"
}

local PROF_NAMES_LOCALIZED = {
    ptBR = {
        ALCHEMY = "Alquimia",
        BLACKSMITHING = "Ferraria",
        ENCHANTING = "Encantamento",
        ENGINEERING = "Engenharia",
        LEATHERWORKING = "Couraria",
        TAILORING = "Alfaiataria",
        MINING = "Mineração",
        HERBALISM = "Herborismo",
        SKINNING = "Esfolamento",
        COOKING = "Culinária",
        FIRST_AID = "Primeiros Socorros",
        FISHING = "Pescaria",
    },
    enUS = {
        ALCHEMY = "Alchemy",
        BLACKSMITHING = "Blacksmithing",
        ENCHANTING = "Enchanting",
        ENGINEERING = "Engineering",
        LEATHERWORKING = "Leatherworking",
        TAILORING = "Tailoring",
        MINING = "Mining",
        HERBALISM = "Herbalism",
        SKINNING = "Skinning",
        COOKING = "Cooking",
        FIRST_AID = "First Aid",
        FISHING = "Fishing",
    }
}

local function getRolePlaceholder()
    if _G.GM and _G.GM.GetLocale then
        if _G.GM.GetLocale() == "enUS" then return "(Select Role)" end
        return "(Selecione a Função)"
    end
    if GetLocale and GetLocale() ~= "ptBR" then
        return "(Select Role)"
    end
    return "(Selecione a Função)"
end

local function getRaceInPortuguese(race)
    if not race or race == "" then return "" end
    local isEn = (_G.GM and _G.GM.GetLocale and _G.GM.GetLocale() == "enUS")
    local clean = (race:match("^%s*(.-)%s*$") or race):lower()
    if isEn then
        if clean:find("celonat") or clean:find("skyborne") or clean:find("highborne") or clean:find("alta ordem") then
            return "Skyborne"
        elseif clean:find("high elf") or clean:find("elf[oa] superior") or clean:find("altonat") or clean:find("quel'dorei") then
            return "High Elf"
        elseif clean:find("blood elf") or clean:find("elf[oa] sangrent") or clean:find("sin'dorei") then
            return "Blood Elf"
        elseif clean:find("^an") or clean:find("^dwarf") then
            return "Dwarf"
        elseif clean:find("noturn") or clean:find("night") or clean:find("elf") then
            return "Night Elf"
        elseif clean:find("^hum") then
            return "Human"
        elseif clean:find("^gnom") then
            return "Gnome"
        elseif clean:find("^orc") or clean:find("^orq") then
            return "Orc"
        elseif clean:find("^trol") then
            return "Troll"
        elseif clean:find("^taur") then
            return "Tauren"
        elseif clean:find("^mort") or clean:find("undead") or clean:find("renegad") or clean:find("forsaken") or clean:find("scourge") then
            return "Undead"
        elseif clean:find("draenei") then
            return "Draenei"
        elseif clean:find("goblin") then
            return "Goblin"
        elseif clean:find("worgen") then
            return "Worgen"
        end
        return race
    end
    return RACE_TRANSLATION_PT[clean] or race
end

local function getLocalizedClassName(member)
    if not member then return "" end
    local token = (member.getClass and member:getClass() or ""):upper()
    local display = (member.getClassDisplayName and member:getClassDisplayName()) or token
    local isEn = (_G.GM and _G.GM.GetLocale and _G.GM.GetLocale() == "enUS")
    if isEn then
        return CLASS_TRANSLATION_EN[token] or display
    else
        if CLASS_TRANSLATION_EN[token] and display == CLASS_TRANSLATION_EN[token] then
            return CLASS_TRANSLATION_PT[token] or display
        end
        return display ~= "" and display or (CLASS_TRANSLATION_PT[token] or token)
    end
end

---@class MemberView
MemberView = {}
MemberView.__index = MemberView

--- Construtor da View de Membro no padrão MVC.
---@return MemberView
function MemberView:new()
    local instance = setmetatable({}, self)

    instance._frame = nil
    instance._isLocked = false
    instance._isPopulating = false
    instance._currentMember = nil
    instance._onSaveCallback = nil
    instance._isMain = true
    instance._factionIcon = nil
    instance._raceText = nil
    instance._memberNameText = nil
    instance._mainTagBtn = nil
    instance._mainTagText = nil
    instance._levelVal = nil
    instance._classVal = nil
    instance._rankVal = nil
    instance._recruiterBtn = nil
    instance._recruiterBtnText = nil
    instance._recruiterPickerFrame = nil
    instance._roleDropdownFrame = nil
    instance._pickerRows = {}
    instance._pickerFilteredList = {}
    instance._pickerOffset = 0
    instance._guildMembersProvider = nil
    instance._memberLookupCallback = nil

    instance._altsBtn = nil
    instance._altsVal = nil
    instance._altManagerFrame = nil
    instance._altFamilyRows = {}
    instance._altFamilyList = {}
    instance._altFamilyOffset = 0
    instance._altFamilyScrollBar = nil
    instance._availableAltRows = {}
    instance._availableAltsFilteredList = {}
    instance._availableAltsOffset = 0

    instance._activeTab = "PROFILE"
    instance._inset1 = nil
    instance._inset2 = nil
    instance._rewardsTabContainer = nil
    instance._rewardRows = {}
    instance._rewardFlatList = {}
    instance._rewardOffset = 0
    instance._rewardScrollBar = nil

    -- Lazy UI: createUI() só é executado na primeira abertura de showMember()
    return instance
end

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

--- Paleta de cores oficial baseada na interface Blizzard / WoW Forever:
--- Tom médio predominante (bronze/dourado escuro): #784916 a #8C5919
--- Realces mais claros (brilho): #B57C2A
--- Sombras (metal escuro): #3A2109
local PALETTE = {
    -- Janelas principais (GuildManagerMemberFrame, RecruiterPickerFrame, AltManagerFrame)
    FRAME_BG = { 0.055, 0.035, 0.015, 1.0 },
    FRAME_BORDER = { 1.0, 0.68, 0.22, 1.0 },

    -- Painéis internos / Insets (Containers com contorno bronze calibrado aos realces #B57C2A)
    INSET_BG = { 0.035, 0.022, 0.010, 0.70 },
    INSET_BORDER = { 0.71, 0.49, 0.16, 0.95 },

    -- Linhas divisórias (Separators / Tracejados calibrados no tom médio #8C5919 / #784916)
    SEPARATOR = { 0.58, 0.37, 0.11, 0.90 },

    -- Caixas de edição e sub-containers (EditBoxes, NoteBoxes, Recruiter, Alts no tom #784916)
    SUB_BOX_BG = { 0.022, 0.014, 0.006, 0.75 },
    SUB_BOX_BORDER = { 0.62, 0.41, 0.13, 0.90 },

    -- Estados de foco e hover (Realce metálico dourado #B57C2A)
    FOCUS_BG = { 0.065, 0.045, 0.020, 0.95 },
    FOCUS_BORDER = { 0.85, 0.58, 0.20, 1.0 },
    HIGHLIGHT_TINT = { 0.71, 0.49, 0.16, 0.12 },

    -- Tags Main / Alt
    MAIN_TAG_BG = { 0.16, 0.10, 0.03, 0.95 },
    MAIN_TAG_BORDER = { 0.85, 0.58, 0.20, 1.0 },
    ALT_TAG_BG = { 0.055, 0.035, 0.015, 0.95 },
    ALT_TAG_BORDER = { 0.62, 0.41, 0.13, 0.90 },
}

--- Cria e estiliza os componentes visuais da janela de membro no padrão clássico Blizzard.
function MemberView:createUI()
    if self._frame then
        return
    end

    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local frame = CreateFrame("Frame", "GuildManagerMemberFrame", UIParent, template)
    self._frame = frame

    frame:SetSize(425, 604)
    frame:SetFrameStrata("DIALOG")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(f) f:StartMoving() end)
    frame:SetScript("OnDragStop", function(f) f:StopMovingOrSizing() end)
    frame:Hide()

    if UISpecialFrames then
        local registered = false
        for _, name in ipairs(UISpecialFrames) do
            if name == "GuildManagerMemberFrame" then
                registered = true
                break
            end
        end
        if not registered then
            table.insert(UISpecialFrames, "GuildManagerMemberFrame")
        end
    end

    -- Salvamento automático ao fechar a janela
    frame:SetScript("OnHide", function()
        self:saveCurrentMember()
        if self._recruiterPickerFrame then
            self._recruiterPickerFrame:Hide()
        end
        if self._roleDropdownFrame then
            self._roleDropdownFrame:Hide()
        end
        if self._altManagerFrame then
            self._altManagerFrame:Hide()
        end
    end)

    -- Camada sólida de base (evita qualquer vazamento do mundo 3D ou janelas de fundo)
    local solidBg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    solidBg:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -8)
    solidBg:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -8, 8)
    solidBg:SetColorTexture(0.04, 0.03, 0.02, 1.0)

    -- Textura de fundo customizada em pergaminho (Textures\background.tga convertida a partir de background.jpg)
    local bgTex = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
    bgTex:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -8)
    bgTex:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -8, 8)
    bgTex:SetTexture(ADDON_TEXTURES .. "background.tga")
    bgTex:SetHorizTile(false)
    bgTex:SetVertTile(false)
    bgTex:SetAlpha(0.50) -- Opacidade ajustada para 50%
    self._bgTex = bgTex

    -- Fundo e bordas no padrão clássico Blizzard / WoW Forever (cantos ornamentados e moldura bronze/dourada)
    if frame.SetBackdrop then
        frame:SetBackdrop(DIALOG_BACKDROP)
        frame:SetBackdropColor(PALETTE.FRAME_BG[1], PALETTE.FRAME_BG[2], PALETTE.FRAME_BG[3], 0.20)
        frame:SetBackdropBorderColor(PALETTE.FRAME_BORDER[1], PALETTE.FRAME_BORDER[2], PALETTE.FRAME_BORDER[3], PALETTE.FRAME_BORDER[4])
    end

    -- Botão Fechar ("X" clássico vermelho com moldura dourada)
    local closeBtn = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -4)
    closeBtn:SetSize(28, 28)
    closeBtn:SetScript("OnClick", function()
        self:setLocked(false)
        self:saveCurrentMember()
        self._frame:Hide()
    end)

    -- Botão Discord Contato / Bugs / Feedback (Canto Superior Direito)
    local discordBtn = CreateFrame("Button", nil, frame, template)
    discordBtn:SetSize(115, 20)
    discordBtn:SetPoint("RIGHT", closeBtn, "LEFT", -4, 0)
    if discordBtn.SetBackdrop then
        discordBtn:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = false, tileSize = 0, edgeSize = 10,
            insets = { left = 2, right = 2, top = 2, bottom = 2 }
        })
        discordBtn:SetBackdropColor(0.08, 0.08, 0.14, 0.90)
        discordBtn:SetBackdropBorderColor(0.35, 0.40, 0.95, 0.75)
    end
    local discText = discordBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    discText:SetPoint("CENTER", discordBtn, "CENTER", 0, 0)
    discText:SetText("|cff5865f2Discord:|r |cffffffffthillin_|r")

    discordBtn:SetScript("OnEnter", function(btn)
        if btn.SetBackdropBorderColor then
            btn:SetBackdropBorderColor(0.55, 0.65, 1.0, 1.0)
            btn:SetBackdropColor(0.12, 0.12, 0.22, 0.95)
        end
        GameTooltip:SetOwner(btn, "ANCHOR_TOP")
        GameTooltip:AddLine("|cff5865f2Discord:|r |cffffffffthillin_|r")
        GameTooltip:AddLine("Contato direto para dúvidas, sugestões, bugs e feedback.", 0.9, 0.9, 0.9, true)
        GameTooltip:AddLine("|cffffd200Clique para copiar no chat.|r", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    discordBtn:SetScript("OnLeave", function(btn)
        if btn.SetBackdropBorderColor then
            btn:SetBackdropBorderColor(0.35, 0.40, 0.95, 0.75)
            btn:SetBackdropColor(0.08, 0.08, 0.14, 0.90)
        end
        GameTooltip:Hide()
    end)
    discordBtn:SetScript("OnClick", function()
        if ChatFrame_OpenChat then
            ChatFrame_OpenChat("thillin_")
        end
        print("|cff5865f2[GuildManager]|r Discord para contato, bugs e feedback: |cffffffffthillin_|r (Copiado para o chat!)")
    end)

    -- Identificação do Personagem (Centralizado no topo da janela)
    local memberNameText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    memberNameText:SetPoint("TOP", frame, "TOP", 0, -18)
    memberNameText:SetJustifyH("CENTER")
    self._memberNameText = memberNameText

    -- Ícone da Facção (Alinhado ao lado esquerdo do nome do membro)
    local factionIcon = frame:CreateTexture(nil, "ARTWORK")
    factionIcon:SetSize(24, 24)
    factionIcon:SetPoint("RIGHT", memberNameText, "LEFT", -8, 0)
    self._factionIcon = factionIcon

    -- Raça do Jogador (Exibida diretamente abaixo do nome do membro)
    local raceText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    raceText:SetPoint("TOP", memberNameText, "BOTTOM", 0, -3)
    raceText:SetJustifyH("CENTER")
    self._raceText = raceText

    -- Tag interativa de Main/Alt ('M' para Main, 'A' para Alt - Alinhada ao lado direito do nome)
    local mainTagBtn = CreateFrame("Button", nil, frame, template)
    mainTagBtn:SetSize(24, 18)
    mainTagBtn:SetPoint("LEFT", memberNameText, "RIGHT", 8, 0)
    if mainTagBtn.SetBackdrop then
        mainTagBtn:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 10,
            insets = { left = 2, right = 2, top = 2, bottom = 2 }
        })
        mainTagBtn:SetBackdropColor(PALETTE.MAIN_TAG_BG[1], PALETTE.MAIN_TAG_BG[2], PALETTE.MAIN_TAG_BG[3], PALETTE.MAIN_TAG_BG[4])
        mainTagBtn:SetBackdropBorderColor(PALETTE.MAIN_TAG_BORDER[1], PALETTE.MAIN_TAG_BORDER[2], PALETTE.MAIN_TAG_BORDER[3], PALETTE.MAIN_TAG_BORDER[4])
    end

    local mainTagText = mainTagBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    mainTagText:SetPoint("CENTER", mainTagBtn, "CENTER", 0, 0)
    self._mainTagBtn = mainTagBtn
    self._mainTagText = mainTagText
    self._isMain = true

    mainTagBtn:SetScript("OnClick", function(btn)
        self:toggleMainTag(btn)
    end)
    mainTagBtn:SetScript("OnEnter", function(btn)
        if GameTooltip then
            local curL = (_G.GM and _G.GM.L) or _G.L or L
            GameTooltip:SetOwner(btn, "ANCHOR_TOP")
            if not self:canOfficerManageAlts() then
                self:showAltOfficerOnlyTooltip(btn)
            else
                if self._isMain then
                    GameTooltip:SetText(curL["MEMBER_MAIN_TAG_TT"])
                else
                    GameTooltip:SetText(curL["MEMBER_ALT_TAG_TT"])
                end
                GameTooltip:Show()
            end
        end
    end)
    mainTagBtn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)

    -- Helper de estilização de EditBox no padrão container com borda arredondada clássica
    local function styleEditBox(eb, tooltip)
        eb:SetFontObject("GameFontHighlightSmall")
        eb:SetAutoFocus(false)
        eb:SetTextInsets(6, 6, 2, 2)
        if eb.SetBackdrop then
            eb:SetBackdrop(SUB_CONTAINER_BACKDROP)
            eb:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], PALETTE.SUB_BOX_BG[4])
            eb:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], PALETTE.SUB_BOX_BORDER[4])
        end
        eb:SetScript("OnEditFocusGained", function(selfBox)
            if selfBox.SetBackdropBorderColor then
                selfBox:SetBackdropBorderColor(PALETTE.FOCUS_BORDER[1], PALETTE.FOCUS_BORDER[2], PALETTE.FOCUS_BORDER[3], PALETTE.FOCUS_BORDER[4])
            end
            if selfBox.SetBackdropColor then
                selfBox:SetBackdropColor(PALETTE.FOCUS_BG[1], PALETTE.FOCUS_BG[2], PALETTE.FOCUS_BG[3], PALETTE.FOCUS_BG[4])
            end
        end)
        eb:SetScript("OnEditFocusLost", function(selfBox)
            if selfBox.SetBackdropBorderColor then
                selfBox:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], PALETTE.SUB_BOX_BORDER[4])
            end
            if selfBox.SetBackdropColor then
                selfBox:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], PALETTE.SUB_BOX_BG[4])
            end
            self:saveCurrentMember()
        end)
        eb:SetScript("OnEscapePressed", function(selfBox)
            selfBox:ClearFocus()
        end)
        eb:SetScript("OnEnterPressed", function(selfBox)
            if not (selfBox.IsMultiLine and selfBox:IsMultiLine()) then
                selfBox:ClearFocus()
            end
        end)
        if tooltip then
            eb:SetScript("OnEnter", function(selfBox)
                if GameTooltip then
                    local curL = (_G.GM and _G.GM.L) or _G.L or L
                    GameTooltip:SetOwner(selfBox, "ANCHOR_TOP")
                    local ttText = type(tooltip) == "function" and tooltip(curL) or (curL[tooltip] or tooltip)
                    GameTooltip:SetText(ttText)
                    GameTooltip:Show()
                end
            end)
            eb:SetScript("OnLeave", function()
                if GameTooltip then GameTooltip:Hide() end
            end)
        end
    end

    -- =========================================================================
    -- BARRA DE ABAS DO PERFIL: PERFIL | RECOMPENSAS (REWARDS)
    -- =========================================================================
    local tabBar = CreateFrame("Frame", nil, frame)
    tabBar:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -60)
    tabBar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -12, -60)
    tabBar:SetHeight(26)

    local tabProfileBtn = CreateFrame("Button", nil, tabBar, template)
    tabProfileBtn:SetSize(196, 24)
    tabProfileBtn:SetPoint("LEFT", tabBar, "LEFT", 0, 0)
    if tabProfileBtn.SetBackdrop then tabProfileBtn:SetBackdrop(SUB_CONTAINER_BACKDROP) end
    tabProfileBtn.text = tabProfileBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    tabProfileBtn.text:SetPoint("CENTER", tabProfileBtn, "CENTER", 0, 0)
    tabProfileBtn:SetScript("OnClick", function()
        self:switchTab("PROFILE")
    end)
    self._tabProfileBtn = tabProfileBtn

    local tabRewardsBtn = CreateFrame("Button", nil, tabBar, template)
    tabRewardsBtn:SetSize(196, 24)
    tabRewardsBtn:SetPoint("RIGHT", tabBar, "RIGHT", 0, 0)
    if tabRewardsBtn.SetBackdrop then tabRewardsBtn:SetBackdrop(SUB_CONTAINER_BACKDROP) end
    tabRewardsBtn.text = tabRewardsBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    tabRewardsBtn.text:SetPoint("CENTER", tabRewardsBtn, "CENTER", 0, 0)
    tabRewardsBtn:SetScript("OnClick", function()
        self:switchTab("REWARDS")
    end)
    self._tabRewardsBtn = tabRewardsBtn

    -- =========================================================================
    -- PAINEL INSET 1: DETALHES DO PERSONAGEM (Nativas Blizzard)
    -- =========================================================================
    local inset1 = CreateFrame("Frame", nil, frame, template)
    self._inset1 = inset1
    inset1:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -90)
    inset1:SetPoint("RIGHT", frame, "RIGHT", -12, 0)
    inset1:SetHeight(244)
    if inset1.SetBackdrop then
        inset1:SetBackdrop(CONTAINER_BACKDROP)
        inset1:SetBackdropColor(PALETTE.INSET_BG[1], PALETTE.INSET_BG[2], PALETTE.INSET_BG[3], PALETTE.INSET_BG[4])
        inset1:SetBackdropBorderColor(PALETTE.INSET_BORDER[1], PALETTE.INSET_BORDER[2], PALETTE.INSET_BORDER[3], PALETTE.INSET_BORDER[4])
    end

    local secTitle1 = inset1:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    secTitle1:SetPoint("TOPLEFT", inset1, "TOPLEFT", 10, -8)
    secTitle1:SetText(L["MEMBER_DETAILS_HEADER"])
    self._secTitle1 = secTitle1

    local sep1 = inset1:CreateTexture(nil, "ARTWORK")
    sep1:SetPoint("TOPLEFT", inset1, "TOPLEFT", 8, -24)
    sep1:SetPoint("RIGHT", inset1, "RIGHT", -8, 0)
    sep1:SetHeight(1)
    sep1:SetColorTexture(PALETTE.SEPARATOR[1], PALETTE.SEPARATOR[2], PALETTE.SEPARATOR[3], PALETTE.SEPARATOR[4])

    -- Coluna Esquerda do Inset 1:
    -- Nível
    local levelLabel = inset1:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    levelLabel:SetPoint("TOPLEFT", sep1, "BOTTOMLEFT", 8, -6)
    levelLabel:SetText("|cffffd200" .. L["MEMBER_LEVEL"] .. "|r")
    self._levelLabel = levelLabel
    local levelVal = inset1:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    levelVal:SetPoint("LEFT", levelLabel, "RIGHT", 5, 0)
    self._levelVal = levelVal

    -- Classe
    local classLabel = inset1:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    classLabel:SetPoint("TOPLEFT", levelLabel, "BOTTOMLEFT", 0, -6)
    classLabel:SetText("|cffffd200" .. L["MEMBER_CLASS"] .. "|r")
    self._classLabel = classLabel
    local classVal = inset1:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    classVal:SetPoint("LEFT", classLabel, "RIGHT", 5, 0)
    self._classVal = classVal

    -- Cargo
    local rankLabel = inset1:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    rankLabel:SetPoint("TOPLEFT", classLabel, "BOTTOMLEFT", 0, -6)
    rankLabel:SetText("|cffffd200" .. L["MEMBER_RANK"] .. "|r")
    self._rankLabel = rankLabel
    local rankVal = inset1:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    rankVal:SetPoint("LEFT", rankLabel, "RIGHT", 5, 0)
    self._rankVal = rankVal

    -- Entrada (Data de entrada do personagem - editável ao clicar)
    local dateJoinLabel = inset1:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    dateJoinLabel:SetPoint("TOPLEFT", rankLabel, "BOTTOMLEFT", 0, -6)
    dateJoinLabel:SetText("|cffffd200" .. L["MEMBER_JOIN_DATE"] .. "|r")
    self._dateJoinLabel = dateJoinLabel
    local dateJoinEB = CreateFrame("EditBox", nil, inset1, template)
    dateJoinEB:SetPoint("LEFT", dateJoinLabel, "RIGHT", 4, 0)
    dateJoinEB:SetSize(98, 20)
    dateJoinEB:SetMaxLetters(10)
    styleEditBox(dateJoinEB, nil)
    dateJoinEB:SetTextInsets(4, 4, 1, 1)
    dateJoinEB:HookScript("OnEditFocusLost", function(eb)
        local raw = eb:GetText() or ""
        local norm = (_G.GM and _G.GM.normalizeJoinDate and _G.GM.normalizeJoinDate(raw)) or raw
        if norm ~= raw then
            eb:SetText(norm)
            if eb.SetCursorPosition then eb:SetCursorPosition(0) end
        end
    end)
    self._dateJoinEB = dateJoinEB

    local function showDateJoinTooltip(target)
        if not GameTooltip then return end
        local curL = (_G.GM and _G.GM.L) or _G.L or L
        local isEn = (_G.GM and _G.GM.GetLocale and _G.GM.GetLocale() == "enUS")
        GameTooltip:SetOwner(target, "ANCHOR_TOP")
        GameTooltip:AddLine(curL["MEMBER_JOIN_DATE_TT_TITLE"] or (isEn and "Join Date (YYYY-MM-DD)" or "Data de Entrada (AAAA-MM-DD)"), 1, 1, 1)
        local curVal = dateJoinEB:GetText() or ""
        GameTooltip:AddLine(string.format(curL["MEMBER_CURRENT_VAL_FMT"] or (isEn and "Current: %s" or "Valor atual: %s"), curVal ~= "" and curVal or (curL["MEMBER_NOT_INFORMED"] or "(Não informado)")), 0.85, 0.85, 0.85)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("|cffaaaaaa" .. (curL["MEMBER_JOIN_DATE_FORMAT_HINT"] or (isEn and "Format: YYYY-MM-DD or MM/DD/YYYY" or "Formato: AAAA-MM-DD ou DD/MM/AAAA")) .. "|r", 0.7, 0.7, 0.7)

        local canOfficer = false
        if _G.GM and _G.GM.guildRosterService and _G.GM.guildRosterService.isPlayerOfficerOrLeader then
            canOfficer = _G.GM.guildRosterService:isPlayerOfficerOrLeader()
        elseif IsGuildLeader and IsGuildLeader() then
            canOfficer = true
        elseif CanEditOfficerNote and CanEditOfficerNote() then
            canOfficer = true
        end

        if not canOfficer then
            GameTooltip:AddLine(curL["AUDIT_CELL_NO_PERM_TT"], 1, 0.3, 0.3, true)
        else
            GameTooltip:AddLine(curL["AUDIT_CELL_CLICK_EDIT_TT"], 0.2, 1.0, 0.2)
        end
        GameTooltip:Show()
    end

    dateJoinEB:SetScript("OnEnter", function(eb) showDateJoinTooltip(eb) end)
    dateJoinEB:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    dateJoinEB:HookScript("OnEditFocusGained", function(eb)
        local canOfficer = false
        if _G.GM and _G.GM.guildRosterService and _G.GM.guildRosterService.isPlayerOfficerOrLeader then
            canOfficer = _G.GM.guildRosterService:isPlayerOfficerOrLeader()
        elseif IsGuildLeader and IsGuildLeader() then
            canOfficer = true
        elseif CanEditOfficerNote and CanEditOfficerNote() then
            canOfficer = true
        end
        if not canOfficer then
            local curL = (_G.GM and _G.GM.L) or _G.L or L
            eb:ClearFocus()
            print(curL["MEMBER_JOIN_DATE_NO_PERM_MSG"])
        end
    end)

    local dateJoinHit = CreateFrame("Button", nil, inset1)
    dateJoinHit:SetPoint("TOPLEFT", dateJoinLabel, "TOPLEFT", 0, 0)
    dateJoinHit:SetPoint("BOTTOMRIGHT", dateJoinLabel, "BOTTOMRIGHT", 0, 0)
    dateJoinHit:SetScript("OnEnter", function() showDateJoinTooltip(dateJoinEB) end)
    dateJoinHit:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

    -- Coluna Direita do Inset 1 (posicionada em X=208 para espaçamento generoso e zero sobreposição):
    local RIGHT_COL_X = 208

    -- Status
    local statusLabel = inset1:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    statusLabel:SetPoint("TOPLEFT", sep1, "BOTTOMLEFT", RIGHT_COL_X, -6)
    statusLabel:SetText("|cffffd200" .. L["MEMBER_STATUS"] .. "|r")
    self._statusLabel = statusLabel
    local statusVal = inset1:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    statusVal:SetPoint("LEFT", statusLabel, "RIGHT", 5, 0)
    self._statusVal = statusVal

    -- Zona
    local zoneLabel = inset1:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    zoneLabel:SetPoint("TOPLEFT", statusLabel, "BOTTOMLEFT", 0, -6)
    zoneLabel:SetText("|cffffd200" .. L["MEMBER_ZONE"] .. "|r")
    self._zoneLabel = zoneLabel
    local zoneVal = inset1:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    zoneVal:SetPoint("LEFT", zoneLabel, "RIGHT", 5, 0)
    zoneVal:SetPoint("RIGHT", inset1, "RIGHT", -8, 0)
    zoneVal:SetJustifyH("LEFT")
    zoneVal:SetWordWrap(false)
    self._zoneVal = zoneVal

    -- Profissões (Abaixo de Zona)
    local prof1Label = inset1:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    prof1Label:SetPoint("TOPLEFT", zoneLabel, "BOTTOMLEFT", 0, -6)
    prof1Label:SetText("|cffffd200" .. (L["MEMBER_PROFESSION"] or "Profissão:") .. "|r")
    self._prof1Label = prof1Label

    local prof1Val = inset1:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    prof1Val:SetPoint("LEFT", prof1Label, "RIGHT", 5, 0)
    prof1Val:SetPoint("RIGHT", inset1, "RIGHT", -8, 0)
    prof1Val:SetJustifyH("LEFT")
    prof1Val:SetWordWrap(false)
    self._prof1Val = prof1Val

    local prof2Label = inset1:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    prof2Label:SetPoint("TOPLEFT", prof1Label, "BOTTOMLEFT", 0, -6)
    prof2Label:SetText("|cffffd200" .. (L["MEMBER_PROF_2"] or "Profissão 2:") .. "|r")
    self._prof2Label = prof2Label

    local prof2Val = inset1:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    prof2Val:SetPoint("LEFT", prof2Label, "RIGHT", 5, 0)
    prof2Val:SetPoint("RIGHT", inset1, "RIGHT", -8, 0)
    prof2Val:SetJustifyH("LEFT")
    prof2Val:SetWordWrap(false)
    self._prof2Val = prof2Val

    local profHit = CreateFrame("Button", nil, inset1)
    profHit:SetPoint("TOPLEFT", prof1Label, "TOPLEFT", 0, 0)
    profHit:SetPoint("BOTTOMRIGHT", prof2Val, "BOTTOMRIGHT", 0, 0)
    profHit:SetScript("OnEnter", function(btn)
        self:showProfessionsTooltip(btn)
    end)
    profHit:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
    self._profHit = profHit

    -- Abaixo das colunas:
    -- Nota Pública (Container no estilo Note do padrão clássico Blizzard)
    local publicNoteLabel = inset1:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    publicNoteLabel:SetPoint("TOPLEFT", dateJoinLabel, "BOTTOMLEFT", 0, -14)
    publicNoteLabel:SetText("|cffffd200" .. L["MEMBER_PUBLIC_NOTE"] .. "|r")
    self._publicNoteLabel = publicNoteLabel

    local publicNoteBox = CreateFrame("Frame", nil, inset1, template)
    publicNoteBox:SetPoint("TOPLEFT", publicNoteLabel, "BOTTOMLEFT", 0, -3)
    publicNoteBox:SetPoint("RIGHT", inset1, "RIGHT", -10, 0)
    publicNoteBox:SetHeight(38)
    if publicNoteBox.SetBackdrop then
        publicNoteBox:SetBackdrop(SUB_CONTAINER_BACKDROP)
        publicNoteBox:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], PALETTE.SUB_BOX_BG[4])
        publicNoteBox:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], PALETTE.SUB_BOX_BORDER[4])
    end

    local publicNoteVal = publicNoteBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    publicNoteVal:SetPoint("TOPLEFT", publicNoteBox, "TOPLEFT", 6, -4)
    publicNoteVal:SetPoint("BOTTOMRIGHT", publicNoteBox, "BOTTOMRIGHT", -6, 4)
    publicNoteVal:SetJustifyH("LEFT")
    if publicNoteVal.SetJustifyV then publicNoteVal:SetJustifyV("TOP") end
    if publicNoteVal.SetWordWrap then publicNoteVal:SetWordWrap(true) end
    self._publicNoteVal = publicNoteVal

    -- Nota de Oficial (Container no estilo Officer's Note do padrão clássico Blizzard)
    local officerNoteLabel = inset1:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    officerNoteLabel:SetPoint("TOPLEFT", publicNoteBox, "BOTTOMLEFT", 0, -8)
    officerNoteLabel:SetText("|cffffd200" .. L["MEMBER_OFFICER_NOTE"] .. "|r")
    self._officerNoteLabel = officerNoteLabel

    local officerNoteBox = CreateFrame("Frame", nil, inset1, template)
    officerNoteBox:SetPoint("TOPLEFT", officerNoteLabel, "BOTTOMLEFT", 0, -3)
    officerNoteBox:SetPoint("RIGHT", inset1, "RIGHT", -10, 0)
    officerNoteBox:SetHeight(38)
    if officerNoteBox.SetBackdrop then
        officerNoteBox:SetBackdrop(SUB_CONTAINER_BACKDROP)
        officerNoteBox:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], PALETTE.SUB_BOX_BG[4])
        officerNoteBox:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], PALETTE.SUB_BOX_BORDER[4])
    end

    local officerNoteVal = officerNoteBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    officerNoteVal:SetPoint("TOPLEFT", officerNoteBox, "TOPLEFT", 6, -4)
    officerNoteVal:SetPoint("BOTTOMRIGHT", officerNoteBox, "BOTTOMRIGHT", -6, 4)
    officerNoteVal:SetJustifyH("LEFT")
    if officerNoteVal.SetJustifyV then officerNoteVal:SetJustifyV("TOP") end
    if officerNoteVal.SetWordWrap then officerNoteVal:SetWordWrap(true) end
    self._officerNoteVal = officerNoteVal

    -- =========================================================================
    -- PAINEL INSET 2: INFORMAÇÕES ADICIONAIS
    -- =========================================================================
    local inset2 = CreateFrame("Frame", nil, frame, template)
    self._inset2 = inset2
    inset2:SetPoint("TOPLEFT", inset1, "BOTTOMLEFT", 0, -8)
    inset2:SetPoint("RIGHT", frame, "RIGHT", -12, 0)
    inset2:SetHeight(236)
    if inset2.SetBackdrop then
        inset2:SetBackdrop(CONTAINER_BACKDROP)
        inset2:SetBackdropColor(PALETTE.INSET_BG[1], PALETTE.INSET_BG[2], PALETTE.INSET_BG[3], PALETTE.INSET_BG[4])
        inset2:SetBackdropBorderColor(PALETTE.INSET_BORDER[1], PALETTE.INSET_BORDER[2], PALETTE.INSET_BORDER[3], PALETTE.INSET_BORDER[4])
    end

    local secTitle2 = inset2:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    secTitle2:SetPoint("TOPLEFT", inset2, "TOPLEFT", 10, -8)
    secTitle2:SetText(L["MEMBER_EXTRA_HEADER"])
    self._secTitle2 = secTitle2

    local sep2 = inset2:CreateTexture(nil, "ARTWORK")
    sep2:SetPoint("TOPLEFT", inset2, "TOPLEFT", 8, -24)
    sep2:SetPoint("RIGHT", inset2, "RIGHT", -8, 0)
    sep2:SetHeight(1)
    sep2:SetColorTexture(PALETTE.SEPARATOR[1], PALETTE.SEPARATOR[2], PALETTE.SEPARATOR[3], PALETTE.SEPARATOR[4])

    -- Coluna Esquerda do Inset 2:
    -- 1. Data de Aniversário (birthDay)
    local birthdayLabel = inset2:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    birthdayLabel:SetPoint("TOPLEFT", sep2, "BOTTOMLEFT", 2, -6)
    birthdayLabel:SetText("|cffffd200" .. L["MEMBER_BIRTHDAY"] .. "|r")
    self._birthdayLabel = birthdayLabel

    local birthdayEB = CreateFrame("EditBox", nil, inset2, template)
    birthdayEB:SetPoint("TOPLEFT", birthdayLabel, "BOTTOMLEFT", 0, -2)
    birthdayEB:SetSize(70, 20)
    birthdayEB:SetMaxLetters(5)
    styleEditBox(birthdayEB, "MEMBER_BIRTHDAY_BOX_TT")
    self._birthdayEB = birthdayEB

    -- 2. Nota Interna Customizada (customNote) - Altura Ampliada até próximo à Função/Recrutador
    local customNoteLabel = inset2:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    customNoteLabel:SetPoint("TOPLEFT", birthdayEB, "BOTTOMLEFT", 0, -6)
    customNoteLabel:SetText("|cffffd200" .. L["MEMBER_INTERNAL_NOTE"] .. "|r")
    self._customNoteLabel = customNoteLabel

    -- Container da Nota Interna com Backdrop clássico (evita o colapso nativo do EditBox multiline no motor do WoW)
    local customNoteBox = CreateFrame("Frame", nil, inset2, template)
    customNoteBox:SetPoint("TOPLEFT", customNoteLabel, "BOTTOMLEFT", 0, -2)
    customNoteBox:SetPoint("BOTTOMLEFT", inset2, "BOTTOMLEFT", 10, 62)
    customNoteBox:SetWidth(176)
    if customNoteBox.SetBackdrop then
        customNoteBox:SetBackdrop(SUB_CONTAINER_BACKDROP)
        customNoteBox:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], PALETTE.SUB_BOX_BG[4])
        customNoteBox:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], PALETTE.SUB_BOX_BORDER[4])
    end

    local customNoteEB = CreateFrame("EditBox", nil, customNoteBox)
    customNoteEB:SetPoint("TOPLEFT", customNoteBox, "TOPLEFT", 6, -4)
    customNoteEB:SetPoint("BOTTOMRIGHT", customNoteBox, "BOTTOMRIGHT", -6, 4)
    customNoteEB:SetMultiLine(true)
    customNoteEB:SetAutoFocus(false)
    customNoteEB:SetFontObject("GameFontHighlightSmall")
    customNoteEB:SetMaxLetters(250)
    customNoteEB:SetTextInsets(0, 0, 0, 0)

    -- Permite clicar em qualquer lugar da caixa para focar a edição
    customNoteBox:EnableMouse(true)
    customNoteBox:SetScript("OnMouseDown", function()
        customNoteEB:SetFocus()
    end)

    local isCustomNoteFocused = false
    local function updateCustomNoteBoxStyle(hovered)
        if not customNoteBox.SetBackdropBorderColor then return end
        if isCustomNoteFocused or hovered then
            customNoteBox:SetBackdropBorderColor(PALETTE.FOCUS_BORDER[1], PALETTE.FOCUS_BORDER[2], PALETTE.FOCUS_BORDER[3], PALETTE.FOCUS_BORDER[4])
            customNoteBox:SetBackdropColor(PALETTE.FOCUS_BG[1], PALETTE.FOCUS_BG[2], PALETTE.FOCUS_BG[3], PALETTE.FOCUS_BG[4])
        else
            customNoteBox:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], PALETTE.SUB_BOX_BORDER[4])
            customNoteBox:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], PALETTE.SUB_BOX_BG[4])
        end
    end

    local function showCustomNoteTip(owner)
        if GameTooltip then
            local curL = (_G.GM and _G.GM.L) or _G.L or L
            GameTooltip:SetOwner(owner, "ANCHOR_TOP")
            GameTooltip:SetText(curL["MEMBER_CUSTOM_NOTE_BOX_TT"])
            GameTooltip:Show()
        end
    end
    local function hideCustomNoteTip()
        if GameTooltip then GameTooltip:Hide() end
    end

    customNoteEB:SetScript("OnEditFocusGained", function()
        isCustomNoteFocused = true
        updateCustomNoteBoxStyle(false)
    end)
    customNoteEB:SetScript("OnEditFocusLost", function()
        isCustomNoteFocused = false
        updateCustomNoteBoxStyle(false)
        self:saveCurrentMember()
    end)
    customNoteEB:SetScript("OnEscapePressed", function(selfBox)
        selfBox:ClearFocus()
    end)
    customNoteEB:SetScript("OnEnter", function(eb)
        updateCustomNoteBoxStyle(true)
        showCustomNoteTip(eb)
    end)
    customNoteEB:SetScript("OnLeave", function()
        updateCustomNoteBoxStyle(false)
        hideCustomNoteTip()
    end)
    customNoteBox:SetScript("OnEnter", function(box)
        updateCustomNoteBoxStyle(true)
        showCustomNoteTip(box)
    end)
    customNoteBox:SetScript("OnLeave", function()
        updateCustomNoteBoxStyle(false)
        hideCustomNoteTip()
    end)

    self._customNoteEB = customNoteEB
    self._customNoteBox = customNoteBox

    -- Coluna Direita do Inset 2:
    -- Alts Vinculados (alts) - Altura Expandida acompanhando a Nota Interna até próximo ao Recrutador
    local altsLabelBtn = CreateFrame("Button", nil, inset2)
    altsLabelBtn:SetPoint("TOPLEFT", sep2, "BOTTOMLEFT", 192, -6)
    altsLabelBtn:SetSize(160, 14)

    local altsLabel = altsLabelBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    altsLabel:SetPoint("LEFT", altsLabelBtn, "LEFT", 0, 0)
    altsLabel:SetText("|cffffd200" .. L["MEMBER_LINKED_ALTS"] .. "|r")
    self._altsLabel = altsLabel

    local altsManageHint = altsLabelBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    altsManageHint:SetPoint("LEFT", altsLabel, "RIGHT", 4, 0)
    altsManageHint:SetText("|cffffd200" .. L["MEMBER_MANAGE_ALTS"] .. "|r")
    self._altsManageHint = altsManageHint

    altsLabelBtn:SetScript("OnClick", function(btn)
        self:toggleAltManager(btn)
    end)
    altsLabelBtn:SetScript("OnEnter", function(btn)
        if not self:canOfficerManageAlts() then
            self:showAltOfficerOnlyTooltip(btn)
        elseif GameTooltip then
            local curL = (_G.GM and _G.GM.L) or _G.L or L
            GameTooltip:SetOwner(btn, "ANCHOR_TOPLEFT")
            GameTooltip:SetText(curL["MEMBER_ALTS_LABEL_TT"])
            GameTooltip:Show()
        end
    end)
    altsLabelBtn:SetScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)

    local altsBtn = CreateFrame("Button", nil, inset2, template)
    altsBtn:SetPoint("TOPLEFT", altsLabelBtn, "BOTTOMLEFT", 0, -2)
    altsBtn:SetPoint("RIGHT", inset2, "RIGHT", -10, 0)
    altsBtn:SetPoint("BOTTOM", customNoteBox, "BOTTOM", 0, 0)
    if altsBtn.SetBackdrop then
        altsBtn:SetBackdrop(SUB_CONTAINER_BACKDROP)
        altsBtn:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], PALETTE.SUB_BOX_BG[4])
        altsBtn:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], PALETTE.SUB_BOX_BORDER[4])
    end

    local altsVal = altsBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    altsVal:SetPoint("TOPLEFT", altsBtn, "TOPLEFT", 6, -4)
    altsVal:SetPoint("BOTTOMRIGHT", altsBtn, "BOTTOMRIGHT", -6, 4)
    altsVal:SetJustifyH("LEFT")
    if altsVal.SetJustifyV then altsVal:SetJustifyV("TOP") end
    if altsVal.SetWordWrap then altsVal:SetWordWrap(true) end
    self._altsVal = altsVal
    self._altsBtn = altsBtn

    local altsHl = altsBtn:CreateTexture(nil, "HIGHLIGHT")
    altsHl:SetAllPoints(altsBtn)
    altsHl:SetColorTexture(PALETTE.HIGHLIGHT_TINT[1], PALETTE.HIGHLIGHT_TINT[2], PALETTE.HIGHLIGHT_TINT[3], PALETTE.HIGHLIGHT_TINT[4])
    altsBtn:SetHighlightTexture(altsHl)

    altsBtn:SetScript("OnClick", function(btn)
        self:toggleAltManager(btn)
    end)
    altsBtn:SetScript("OnEnter", function(btn)
        if self:canOfficerManageAlts() then
            if altsBtn.SetBackdropBorderColor then
                altsBtn:SetBackdropBorderColor(PALETTE.FOCUS_BORDER[1], PALETTE.FOCUS_BORDER[2], PALETTE.FOCUS_BORDER[3], PALETTE.FOCUS_BORDER[4])
                altsBtn:SetBackdropColor(PALETTE.FOCUS_BG[1], PALETTE.FOCUS_BG[2], PALETTE.FOCUS_BG[3], PALETTE.FOCUS_BG[4])
            end
            if GameTooltip then
                local curL = (_G.GM and _G.GM.L) or _G.L or L
                GameTooltip:SetOwner(btn, "ANCHOR_TOPLEFT")
                GameTooltip:SetText(curL["MEMBER_ALTS_BTN_TT"])
                GameTooltip:Show()
            end
        else
            self:showAltOfficerOnlyTooltip(btn)
        end
    end)
    altsBtn:SetScript("OnLeave", function(btn)
        if altsBtn.SetBackdropBorderColor then
            altsBtn:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], PALETTE.SUB_BOX_BORDER[4])
            altsBtn:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], PALETTE.SUB_BOX_BG[4])
        end
        if GameTooltip then GameTooltip:Hide() end
    end)

    -- Parte Inferior do Inset 2:
    -- 1. Recrutador (Posicionado acima da Role: y = 34)
    local recruiterBtn = CreateFrame("Button", nil, inset2, template)
    recruiterBtn:SetPoint("BOTTOMLEFT", inset2, "BOTTOMLEFT", 76, 34)
    recruiterBtn:SetPoint("RIGHT", inset2, "RIGHT", -10, 0)
    recruiterBtn:SetHeight(20)
    if recruiterBtn.SetBackdrop then
        recruiterBtn:SetBackdrop(SUB_CONTAINER_BACKDROP)
        recruiterBtn:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], PALETTE.SUB_BOX_BG[4])
        recruiterBtn:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], PALETTE.SUB_BOX_BORDER[4])
    end
    self._recruiterBtn = recruiterBtn

    local recruiterLabel = inset2:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    recruiterLabel:SetPoint("RIGHT", recruiterBtn, "LEFT", -6, 0)
    recruiterLabel:SetText("|cffffd200" .. (L["MEMBER_RECRUITER"] or "Recrutador:") .. "|r")
    self._recruiterLabel = recruiterLabel

    local recruiterLabelHit = CreateFrame("Button", nil, inset2)
    recruiterLabelHit:SetPoint("TOPLEFT", recruiterLabel, "TOPLEFT", 0, 0)
    recruiterLabelHit:SetPoint("BOTTOMRIGHT", recruiterLabel, "BOTTOMRIGHT", 0, 0)
    recruiterLabelHit:SetScript("OnEnter", function()
        if recruiterBtn and recruiterBtn:GetScript("OnEnter") then
            recruiterBtn:GetScript("OnEnter")(recruiterBtn)
        end
    end)
    recruiterLabelHit:SetScript("OnLeave", function()
        if recruiterBtn and recruiterBtn:GetScript("OnLeave") then
            recruiterBtn:GetScript("OnLeave")(recruiterBtn)
        end
    end)
    recruiterLabelHit:SetScript("OnClick", function()
        self:toggleRecruiterPicker()
    end)

    local recruiterBtnText = recruiterBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    recruiterBtnText:SetPoint("LEFT", recruiterBtn, "LEFT", 6, 0)
    recruiterBtnText:SetPoint("RIGHT", recruiterBtn, "RIGHT", -18, 0)
    recruiterBtnText:SetJustifyH("LEFT")
    self._recruiterBtnText = recruiterBtnText

    local recruiterArrow = recruiterBtn:CreateTexture(nil, "OVERLAY")
    recruiterArrow:SetSize(12, 12)
    recruiterArrow:SetPoint("RIGHT", recruiterBtn, "RIGHT", -4, 0)
    recruiterArrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
    self._recruiterArrow = recruiterArrow

    local function canOfficerEditRecruiter()
        if _G.GM and _G.GM.guildRosterService and _G.GM.guildRosterService.isPlayerOfficerOrLeader then
            return _G.GM.guildRosterService:isPlayerOfficerOrLeader() == true
        elseif IsGuildLeader and IsGuildLeader() then
            return true
        elseif CanEditOfficerNote and CanEditOfficerNote() then
            return true
        elseif C_GuildInfo and C_GuildInfo.CanEditOfficerNote and C_GuildInfo.CanEditOfficerNote() then
            return true
        end
        return false
    end

    recruiterBtn:SetScript("OnEnter", function(btn)
        local canOfficer = canOfficerEditRecruiter()
        if canOfficer then
            if btn.SetBackdropBorderColor then
                btn:SetBackdropBorderColor(PALETTE.FOCUS_BORDER[1], PALETTE.FOCUS_BORDER[2], PALETTE.FOCUS_BORDER[3], PALETTE.FOCUS_BORDER[4])
                btn:SetBackdropColor(PALETTE.FOCUS_BG[1], PALETTE.FOCUS_BG[2], PALETTE.FOCUS_BG[3], PALETTE.FOCUS_BG[4])
            end
            if recruiterArrow and recruiterArrow.SetTexture and not (self._recruiterPickerFrame and self._recruiterPickerFrame:IsShown()) then
                recruiterArrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Down")
            end
        end
        if GameTooltip then
            local curL = (_G.GM and _G.GM.L) or _G.L or L
            local isEn = (_G.GM and _G.GM.GetLocale and _G.GM.GetLocale() == "enUS") or (not (_G.GM and _G.GM.GetLocale) and GetLocale and GetLocale() ~= "ptBR")
            local rawLabel = (curL["MEMBER_RECRUITER"] or (isEn and "Recruiter" or "Recrutador")):gsub(":%s*$", "")
            GameTooltip:SetOwner(btn, "ANCHOR_TOP")
            GameTooltip:AddLine(string.format("|cffffd200%s|r", rawLabel), 1, 1, 1)
            local curRec = (self._currentMember and self._currentMember.getRecruiter and self._currentMember:getRecruiter()) or ""
            local curDisplay = (curRec ~= "") and self:formatColoredMemberName(curRec) or (curL["MEMBER_NOT_INFORMED"] or (isEn and "(Not informed)" or "(Não informado)"))
            GameTooltip:AddLine(string.format(curL["MEMBER_CURRENT_VAL_FMT"] or (isEn and "Current: %s" or "Valor atual: %s"), curDisplay), 0.85, 0.85, 0.85)
            GameTooltip:AddLine(" ")
            if canOfficer then
                GameTooltip:AddLine(curL["AUDIT_CELL_CLICK_EDIT_TT"] or (isEn and "Click to select recruiter" or "Clique para selecionar o recrutador"), 0.2, 1.0, 0.2)
            else
                GameTooltip:AddLine(curL["AUDIT_CELL_NO_PERM_TT"] or (isEn and "Only Officers or Guild Master can edit." or "Apenas Oficiais ou o Líder podem editar."), 1, 0.3, 0.3, true)
            end
            GameTooltip:Show()
        end
    end)

    recruiterBtn:SetScript("OnLeave", function(btn)
        if btn.SetBackdropBorderColor then
            btn:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], PALETTE.SUB_BOX_BORDER[4])
            btn:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], PALETTE.SUB_BOX_BG[4])
        end
        if recruiterArrow and recruiterArrow.SetTexture and not (self._recruiterPickerFrame and self._recruiterPickerFrame:IsShown()) then
            recruiterArrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
        end
        if GameTooltip then GameTooltip:Hide() end
    end)

    recruiterBtn:SetScript("OnClick", function()
        self:toggleRecruiterPicker()
    end)

    -- 2. Drop box de Role / Função (Posicionado abaixo de Recrutador: y = 8)
    local roleBtn = CreateFrame("Button", nil, inset2, template)
    roleBtn:SetPoint("BOTTOMLEFT", inset2, "BOTTOMLEFT", 76, 8)
    roleBtn:SetPoint("RIGHT", inset2, "RIGHT", -10, 0)
    roleBtn:SetHeight(20)
    if roleBtn.SetBackdrop then
        roleBtn:SetBackdrop(SUB_CONTAINER_BACKDROP)
        roleBtn:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], PALETTE.SUB_BOX_BG[4])
        roleBtn:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], PALETTE.SUB_BOX_BORDER[4])
    end
    self._roleBtn = roleBtn

    local roleLabel = inset2:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    roleLabel:SetPoint("RIGHT", roleBtn, "LEFT", -6, 0)
    roleLabel:SetText("|cffffd200" .. getRoleLabel() .. "|r")
    self._roleLabel = roleLabel

    local roleLabelHit = CreateFrame("Button", nil, inset2)
    roleLabelHit:SetPoint("TOPLEFT", roleLabel, "TOPLEFT", 0, 0)
    roleLabelHit:SetPoint("BOTTOMRIGHT", roleLabel, "BOTTOMRIGHT", 0, 0)
    roleLabelHit:SetScript("OnClick", function()
        self:toggleRoleDropdown()
    end)

    local roleBtnText = roleBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    roleBtnText:SetPoint("LEFT", roleBtn, "LEFT", 6, 0)
    roleBtnText:SetPoint("RIGHT", roleBtn, "RIGHT", -18, 0)
    roleBtnText:SetJustifyH("LEFT")
    self._roleBtnText = roleBtnText

    local roleArrow = roleBtn:CreateTexture(nil, "OVERLAY")
    roleArrow:SetSize(12, 12)
    roleArrow:SetPoint("RIGHT", roleBtn, "RIGHT", -4, 0)
    roleArrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
    self._roleArrow = roleArrow

    roleBtn:SetScript("OnEnter", function(btn)
        if btn.SetBackdropBorderColor then
            btn:SetBackdropBorderColor(PALETTE.FOCUS_BORDER[1], PALETTE.FOCUS_BORDER[2], PALETTE.FOCUS_BORDER[3], PALETTE.FOCUS_BORDER[4])
            btn:SetBackdropColor(PALETTE.FOCUS_BG[1], PALETTE.FOCUS_BG[2], PALETTE.FOCUS_BG[3], PALETTE.FOCUS_BG[4])
        end
        if roleArrow and roleArrow.SetTexture and not (self._roleDropdownFrame and self._roleDropdownFrame:IsShown()) then
            roleArrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Down")
        end
        if GameTooltip then
            GameTooltip:SetOwner(btn, "ANCHOR_TOP")
            local isEn = (_G.GM and _G.GM.GetLocale and _G.GM.GetLocale() == "enUS") or (not (_G.GM and _G.GM.GetLocale) and GetLocale and GetLocale() ~= "ptBR")
            local lbl = isEn and "Role" or "Função"
            GameTooltip:AddLine(string.format("|cffffd200%s|r", lbl), 1, 1, 1)
            local cur = (self._selectedRole and self._selectedRole ~= "") and self._selectedRole or (isEn and "(Unassigned)" or "(Não definida)")
            GameTooltip:AddLine(string.format(isEn and "Current value: |cffffffff%s|r" or "Valor atual: |cffffffff%s|r", cur), 0.85, 0.85, 0.85)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(isEn and "|cff00ff00Click to select (TANK, HEALER, DPS)|r" or "|cff00ff00Clique para abrir a seleção (TANK, HEALER, DPS)|r", 0.2, 1.0, 0.2)
            GameTooltip:Show()
        end
    end)

    roleBtn:SetScript("OnLeave", function(btn)
        if btn.SetBackdropBorderColor then
            btn:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], PALETTE.SUB_BOX_BORDER[4])
            btn:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], PALETTE.SUB_BOX_BG[4])
        end
        if roleArrow and roleArrow.SetTexture and not (self._roleDropdownFrame and self._roleDropdownFrame:IsShown()) then
            roleArrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
        end
        if GameTooltip then GameTooltip:Hide() end
    end)

    roleBtn:SetScript("OnClick", function()
        self:toggleRoleDropdown()
    end)

    -- Cria o painel da aba de Recompensas (Rewards) e aplica estado inicial das abas
    self:createRewardsTabUI()
    self:switchTab("PROFILE")
end

-- =========================================================================
-- ABA DE RECOMPENSAS (REWARDS) NO PERFIL DO MEMBRO
-- =========================================================================

local REWARD_VISIBLE_ROWS = 11
local REWARD_ROW_HEIGHT = 28

local function formatRewardNum(n)
    if RewardService and RewardService.formatNumber then
        return RewardService.formatNumber(n)
    end
    local val = tonumber(n) or 0
    if math.abs(val - math.floor(val)) < 0.001 then
        return tostring(math.floor(val))
    end
    return string.format("%.2f", val)
end

--- Cria a interface da aba "Recompensas" separada da aba "Perfil".
function MemberView:createRewardsTabUI()
    if self._rewardsTabContainer or not self._frame then return end

    local frame = self._frame
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil

    local container = CreateFrame("Frame", nil, frame, template)
    container:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -90)
    container:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -12, 14)
    if container.SetBackdrop then
        container:SetBackdrop(CONTAINER_BACKDROP)
        container:SetBackdropColor(PALETTE.INSET_BG[1], PALETTE.INSET_BG[2], PALETTE.INSET_BG[3], PALETTE.INSET_BG[4])
        container:SetBackdropBorderColor(PALETTE.INSET_BORDER[1], PALETTE.INSET_BORDER[2], PALETTE.INSET_BORDER[3], PALETTE.INSET_BORDER[4])
    end
    container:Hide()
    self._rewardsTabContainer = container

    -- Aviso de compartilhamento (Main/Alts) e permissão
    local infoBar = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    infoBar:SetPoint("TOPLEFT", container, "TOPLEFT", 10, -8)
    infoBar:SetPoint("TOPRIGHT", container, "TOPRIGHT", -10, -8)
    infoBar:SetJustifyH("LEFT")
    self._rewardsInfoBar = infoBar

    -- Cartão Resumo com 3 Totalizadores: Somatório de Ganhos, Somatório de Despesas, Saldo
    local summaryBar = CreateFrame("Frame", nil, container)
    summaryBar:SetPoint("TOPLEFT", container, "TOPLEFT", 8, -26)
    summaryBar:SetPoint("TOPRIGHT", container, "TOPRIGHT", -8, -26)
    summaryBar:SetHeight(48)

    local function createSummaryBox(xOffset, width, borderR, borderG, borderB)
        local box = CreateFrame("Frame", nil, summaryBar, template)
        box:SetSize(width, 46)
        box:SetPoint("TOPLEFT", summaryBar, "TOPLEFT", xOffset, 0)
        if box.SetBackdrop then
            box:SetBackdrop(SUB_CONTAINER_BACKDROP)
            box:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], 0.90)
            box:SetBackdropBorderColor(borderR, borderG, borderB, 0.85)
        end
        local lbl = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        lbl:SetPoint("TOP", box, "TOP", 0, -6)
        lbl:SetJustifyH("CENTER")
        local val = box:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        val:SetPoint("BOTTOM", box, "BOTTOM", 0, 7)
        val:SetJustifyH("CENTER")
        box.label = lbl
        box.value = val
        return box
    end

    -- Largura útil de summaryBar = 401 - 16 = 385 => 3 caixas de 124 + 2 espaços de 6 = 384
    self._rewGainSumBox = createSummaryBox(0, 124, 0.18, 0.80, 0.44)
    self._rewExpSumBox = createSummaryBox(130, 124, 0.91, 0.30, 0.24)
    self._rewBalSumBox = createSummaryBox(260, 125, 0.95, 0.72, 0.22)

    -- Cabeçalho das colunas da tabela de Rewards do membro
    local listHeader = CreateFrame("Frame", nil, container)
    listHeader:SetPoint("TOPLEFT", summaryBar, "BOTTOMLEFT", 0, -8)
    listHeader:SetPoint("TOPRIGHT", summaryBar, "BOTTOMRIGHT", -22, -8)
    listHeader:SetHeight(20)

    local hdrBg = listHeader:CreateTexture(nil, "BACKGROUND")
    hdrBg:SetAllPoints(listHeader)
    hdrBg:SetColorTexture(0.14, 0.09, 0.03, 0.90)

    local hName = listHeader:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hName:SetPoint("LEFT", listHeader, "LEFT", 6, 0)
    hName:SetWidth(182)
    hName:SetJustifyH("LEFT")
    self._rewColName = hName

    local hMult = listHeader:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hMult:SetPoint("LEFT", hName, "RIGHT", 4, 0)
    hMult:SetWidth(90)
    hMult:SetJustifyH("CENTER")
    self._rewColMult = hMult

    local hTotal = listHeader:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hTotal:SetPoint("RIGHT", listHeader, "RIGHT", -6, 0)
    hTotal:SetWidth(68)
    hTotal:SetJustifyH("RIGHT")
    self._rewColTotal = hTotal

    -- ScrollBar da lista de Rewards do membro
    container.SetVerticalScroll = container.SetVerticalScroll or function() end
    local scrollBar = CreateFrame("Slider", "GM_MemberRewardsScrollBar", container, "UIPanelScrollBarTemplate")
    scrollBar:SetPoint("TOPRIGHT", container, "TOPRIGHT", -6, -120)
    scrollBar:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", -6, 48)
    scrollBar:SetScript("OnValueChanged", function(_, val)
        local nextOff = math.floor(val + 0.5)
        if nextOff ~= self._rewardOffset then
            self._rewardOffset = nextOff
            self:renderRewardRows()
        end
    end)
    scrollBar:SetMinMaxValues(0, 0)
    scrollBar:SetValueStep(1)
    if scrollBar.SetObeyStepOnDrag then scrollBar:SetObeyStepOnDrag(true) end
    scrollBar:SetValue(0)

    local upBtn = _G["GM_MemberRewardsScrollBarScrollUpButton"]
    if upBtn then
        upBtn:SetScript("OnClick", function()
            scrollBar:SetValue(math.max(0, (self._rewardOffset or 0) - 1))
        end)
    end
    local downBtn = _G["GM_MemberRewardsScrollBarScrollDownButton"]
    if downBtn then
        downBtn:SetScript("OnClick", function()
            local _, maxVal = scrollBar:GetMinMaxValues()
            scrollBar:SetValue(math.min(maxVal or 0, (self._rewardOffset or 0) + 1))
        end)
    end
    self._rewardScrollBar = scrollBar

    container:EnableMouseWheel(true)
    container:SetScript("OnMouseWheel", function(_, delta)
        local _, maxVal = scrollBar:GetMinMaxValues()
        local target = math.max(0, math.min(maxVal or 0, (self._rewardOffset or 0) - delta))
        scrollBar:SetValue(target)
    end)

    -- Pool fixo de linhas da lista de Rewards (zero frame leak)
    self._rewardRows = {}
    for i = 1, REWARD_VISIBLE_ROWS do
        local row = CreateFrame("Frame", nil, container)
        row:SetHeight(REWARD_ROW_HEIGHT - 2)
        row:SetPoint("TOPLEFT", listHeader, "BOTTOMLEFT", 0, -4 - ((i - 1) * REWARD_ROW_HEIGHT))
        row:SetPoint("TOPRIGHT", listHeader, "BOTTOMRIGHT", 0, -4 - ((i - 1) * REWARD_ROW_HEIGHT))
        row:EnableMouse(true)

        local bg = row:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(row)
        local baseColor = (i % 2 == 0) and { 0.075, 0.050, 0.022, 0.55 } or { 0.045, 0.030, 0.014, 0.45 }
        bg:SetColorTexture(baseColor[1], baseColor[2], baseColor[3], baseColor[4])
        row.bg = bg
        row.baseColor = baseColor

        -- Texto de cabeçalho de seção (usado em linhas do tipo SECTION)
        local sectionTxt = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        sectionTxt:SetPoint("LEFT", row, "LEFT", 6, 0)
        sectionTxt:SetPoint("RIGHT", row, "RIGHT", -6, 0)
        sectionTxt:SetJustifyH("LEFT")
        sectionTxt:Hide()
        row.sectionTxt = sectionTxt

        -- Nome do item
        local nameTxt = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        nameTxt:SetPoint("LEFT", row, "LEFT", 6, 0)
        nameTxt:SetWidth(182)
        nameTxt:SetJustifyH("LEFT")
        if nameTxt.SetWordWrap then nameTxt:SetWordWrap(false) end
        row.nameTxt = nameTxt

        -- Controles editáveis de multiplicador (Líder / Oficiais): [-] [EditBox] [+]
        local minusBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        minusBtn:SetSize(20, 20)
        minusBtn:SetPoint("LEFT", nameTxt, "RIGHT", 6, 0)
        minusBtn:SetText("-")
        row.minusBtn = minusBtn

        local multEB = CreateFrame("EditBox", nil, row, template)
        multEB:SetSize(38, 20)
        multEB:SetPoint("LEFT", minusBtn, "RIGHT", 3, 0)
        multEB:SetFontObject("GameFontHighlightSmall")
        multEB:SetAutoFocus(false)
        multEB:SetJustifyH("CENTER")
        multEB:SetMaxLetters(6)
        if multEB.SetBackdrop then
            multEB:SetBackdrop(SUB_CONTAINER_BACKDROP)
            multEB:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], 0.90)
            multEB:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], 0.85)
        end
        row.multEB = multEB

        local plusBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        plusBtn:SetSize(20, 20)
        plusBtn:SetPoint("LEFT", multEB, "RIGHT", 3, 0)
        plusBtn:SetText("+")
        row.plusBtn = plusBtn

        -- Texto somente leitura do multiplicador (para membros comuns)
        local multReadOnly = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        multReadOnly:SetPoint("LEFT", nameTxt, "RIGHT", 4, 0)
        multReadOnly:SetWidth(90)
        multReadOnly:SetJustifyH("CENTER")
        multReadOnly:Hide()
        row.multReadOnly = multReadOnly

        -- Total da linha (valor * multiplicador)
        local totalTxt = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        totalTxt:SetPoint("RIGHT", row, "RIGHT", -6, 0)
        totalTxt:SetWidth(68)
        totalTxt:SetJustifyH("RIGHT")
        row.totalTxt = totalTxt

        local function commitMultiplier(newMult)
            if not self._rewardsCanEdit or not row.entry or row.entry.isDefault or not self._currentMember then return end
            if _G.GM and _G.GM.rewardService and _G.GM.rewardService.setMemberRewardMultiplier then
                local prevMult = tonumber(row.entry.multiplier) or 0
                _G.GM.rewardService:setMemberRewardMultiplier(self._currentMember, row.entry.id, newMult)
                -- Se o valor efetivo não mudou (ex.: entrada inválida normalizada para o mesmo valor), restaura o texto do EditBox
                if row.entry and math.abs((tonumber(row.entry.multiplier) or 0) - prevMult) < 0.0001 then
                    row._populating = true
                    row.multEB:SetText(formatRewardNum(row.entry.multiplier))
                    row._populating = false
                end
            end
        end

        minusBtn:SetScript("OnClick", function()
            if not row.entry then return end
            local cur = tonumber(row.entry.multiplier) or 0
            commitMultiplier(math.max(0, cur - 1))
        end)

        plusBtn:SetScript("OnClick", function()
            if not row.entry then return end
            local cur = tonumber(row.entry.multiplier) or 0
            commitMultiplier(cur + 1)
        end)

        multEB:SetScript("OnEnterPressed", function(eb)
            eb:ClearFocus()
        end)
        multEB:SetScript("OnEscapePressed", function(eb)
            if row.entry then
                eb:SetText(formatRewardNum(row.entry.multiplier))
            end
            eb:ClearFocus()
        end)
        multEB:SetScript("OnEditFocusLost", function(eb)
            if row.entry and not row._populating then
                commitMultiplier(eb:GetText() or "0")
            end
        end)

        row:SetScript("OnEnter", function(r)
            if not r.entry then return end
            r.bg:SetColorTexture(0.18, 0.12, 0.04, 0.78)
            if GameTooltip then
                local curL = (_G.GM and _G.GM.L) or _G.L or L
                local isExp = (r.entry.type == RewardItem.TYPE_EXPENSE)
                local hex = isExp and "|cffe74c3c" or "|cff2ecc71"
                local sign = isExp and "-" or "+"
                GameTooltip:SetOwner(r, "ANCHOR_TOP")
                GameTooltip:AddLine(string.format("%s%s|r", hex, r.entry.name or ""))
                GameTooltip:AddLine(string.format("%s %s%s%s|r   |   %s |cffffffffx%s|r",
                    curL["REWARDS_UNIT_VALUE"] or "Valor unitário:",
                    hex, sign, formatRewardNum(r.entry.value),
                    curL["REWARDS_COL_MULT"] or "Mult.:",
                    formatRewardNum(r.entry.multiplier)
                ), 0.9, 0.9, 0.9)
                if r.entry.description and r.entry.description ~= "" then
                    GameTooltip:AddLine(" ")
                    GameTooltip:AddLine(r.entry.description, 0.9, 0.9, 0.9, true)
                end
                if r.entry.isDefault then
                    GameTooltip:AddLine(" ")
                    GameTooltip:AddLine("|cff33ccff" .. (curL["REWARDS_AUTO_TT_NOTE"] or "Reward padrão automática: contagem atualizada automaticamente. Apenas o valor pode ser editado.") .. "|r", 0.2, 0.8, 1.0, true)
                end
                GameTooltip:Show()
            end
        end)
        row:SetScript("OnLeave", function(r)
            if r.entry then
                r.bg:SetColorTexture(r.baseColor[1], r.baseColor[2], r.baseColor[3], r.baseColor[4])
            end
            if GameTooltip then GameTooltip:Hide() end
        end)

        row:Hide()
        table.insert(self._rewardRows, row)
    end

    -- Texto de lista vazia
    local emptyTxt = container:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    emptyTxt:SetPoint("CENTER", container, "CENTER", 0, -24)
    emptyTxt:SetWidth(330)
    emptyTxt:SetJustifyH("CENTER")
    emptyTxt:Hide()
    self._rewardsEmptyTxt = emptyTxt

    -- Rodapé de permissão / atalho para configuração
    local footerHint = container:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    footerHint:SetPoint("BOTTOMLEFT", container, "BOTTOMLEFT", 10, 10)
    footerHint:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", -10, 10)
    footerHint:SetJustifyH("CENTER")
    self._rewardsFooterHint = footerHint
end

--- Alterna entre a aba de Perfil ("PROFILE") e a aba de Recompensas ("REWARDS").
---@param tabId string @"PROFILE"|"REWARDS"
function MemberView:switchTab(tabId)
    local target = (tabId == "REWARDS") and "REWARDS" or "PROFILE"
    self._activeTab = target

    if target == "REWARDS" then
        if self._inset1 then self._inset1:Hide() end
        if self._inset2 then self._inset2:Hide() end
        if self._recruiterPickerFrame then self._recruiterPickerFrame:Hide() end
        if self._altManagerFrame then self._altManagerFrame:Hide() end
        if self._roleDropdownFrame then self._roleDropdownFrame:Hide() end
        if self._rewardsTabContainer then self._rewardsTabContainer:Show() end
        self:refreshRewardsTab()
    else
        if self._rewardsTabContainer then self._rewardsTabContainer:Hide() end
        if self._inset1 then self._inset1:Show() end
        if self._inset2 then self._inset2:Show() end
    end

    self:updateTabButtonsVisual()
end

function MemberView:updateTabButtonsVisual()
    local curL = (_G.GM and _G.GM.L) or _G.L or L
    local isProfile = (self._activeTab ~= "REWARDS")

    if self._tabProfileBtn then
        local lbl = curL["MEMBER_TAB_PROFILE"] or "Perfil"
        self._tabProfileBtn.text:SetText((isProfile and "|cffffd200" or "|cffaaaaaa") .. lbl .. "|r")
        if self._tabProfileBtn.SetBackdropBorderColor then
            if isProfile then
                self._tabProfileBtn:SetBackdropBorderColor(PALETTE.FOCUS_BORDER[1], PALETTE.FOCUS_BORDER[2], PALETTE.FOCUS_BORDER[3], 1.0)
                self._tabProfileBtn:SetBackdropColor(0.16, 0.11, 0.04, 0.95)
            else
                self._tabProfileBtn:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], 0.70)
                self._tabProfileBtn:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], 0.75)
            end
        end
    end

    if self._tabRewardsBtn then
        local lbl = curL["MEMBER_TAB_REWARDS"] or "Recompensas"
        self._tabRewardsBtn.text:SetText(((not isProfile) and "|cffffd200" or "|cffaaaaaa") .. lbl .. "|r")
        if self._tabRewardsBtn.SetBackdropBorderColor then
            if not isProfile then
                self._tabRewardsBtn:SetBackdropBorderColor(PALETTE.FOCUS_BORDER[1], PALETTE.FOCUS_BORDER[2], PALETTE.FOCUS_BORDER[3], 1.0)
                self._tabRewardsBtn:SetBackdropColor(0.16, 0.11, 0.04, 0.95)
            else
                self._tabRewardsBtn:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], 0.70)
                self._tabRewardsBtn:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], 0.75)
            end
        end
    end
end

--- Recalcula e re-renderiza todos os Ganhos, Despesas, Multiplicadores e Somatórios do membro atual.
function MemberView:refreshRewardsTab()
    if not self._rewardsTabContainer then return end
    local curL = (_G.GM and _G.GM.L) or _G.L or L
    local rewardService = _G.GM and _G.GM.rewardService
    local member = self._currentMember

    local canEdit = (rewardService and rewardService.canManageRewards and rewardService:canManageRewards()) or false
    self._rewardsCanEdit = canEdit

    if self._rewColName then self._rewColName:SetText(curL["REWARDS_COL_NAME"] or "NOME") end
    if self._rewColMult then self._rewColMult:SetText(curL["REWARDS_COL_MULT"] or "MULT.") end
    if self._rewColTotal then self._rewColTotal:SetText(curL["REWARDS_COL_TOTAL"] or "TOTAL") end
    if self._rewGainSumBox then self._rewGainSumBox.label:SetText(curL["REWARDS_SUM_GAINS"] or "Total Ganhos") end
    if self._rewExpSumBox then self._rewExpSumBox.label:SetText(curL["REWARDS_SUM_EXPENSES"] or "Total Despesas") end
    if self._rewBalSumBox then self._rewBalSumBox.label:SetText(curL["REWARDS_SUM_BALANCE"] or "Saldo") end

    local summary = (rewardService and member) and rewardService:calculateMemberSummary(member) or {
        gains = {},
        expenses = {},
        gainsTotal = 0,
        expensesTotal = 0,
        balance = 0,
        familyCount = 1,
        primaryMember = member,
    }

    if self._rewardsInfoBar then
        if (summary.familyCount or 1) > 1 and summary.primaryMember then
            local fmt = curL["REWARDS_SHARED_FAMILY_FMT"] or "|cff4aa0e0Compartilhado com Main: |cffffffff%s|r (%d personagens)|r"
            self._rewardsInfoBar:SetText(string.format(fmt, summary.primaryMember:getName() or "", summary.familyCount))
        elseif canEdit then
            self._rewardsInfoBar:SetText("|cff2ecc71" .. (curL["REWARDS_PERM_MANAGE"] or "Líder / Oficial (Edição liberada)") .. "|r")
        else
            self._rewardsInfoBar:SetText("|cffff9900" .. (curL["REWARDS_PERM_READONLY"] or "Somente Leitura (Líder/Oficiais editam)") .. "|r")
        end
    end

    if self._rewardsFooterHint then
        if canEdit then
            self._rewardsFooterHint:SetText(curL["REWARDS_MEMBER_FOOTER_EDIT"] or "Edite os multiplicadores acima. Alterações sincronizam com toda a guilda.")
        else
            self._rewardsFooterHint:SetText("|cffff9900" .. (curL["REWARDS_MEMBER_FOOTER_VIEW"] or "Apenas o Líder da Guilda e Oficiais podem alterar os multiplicadores.") .. "|r")
        end
    end

    if self._rewGainSumBox then
        local gt = summary.gainsTotal or 0
        self._rewGainSumBox.value:SetText(gt > 0 and ("|cff2ecc71+" .. formatRewardNum(gt) .. "|r") or "|cff8888880|r")
    end
    if self._rewExpSumBox then
        local et = summary.expensesTotal or 0
        self._rewExpSumBox.value:SetText(et > 0 and ("|cffe74c3c-" .. formatRewardNum(et) .. "|r") or "|cff8888880|r")
    end
    if self._rewBalSumBox then
        local bal = summary.balance or 0
        local balColor = (bal > 0) and "|cff2ecc71+" or ((bal < 0) and "|cffe74c3c" or "|cffffd200")
        self._rewBalSumBox.value:SetText(balColor .. formatRewardNum(bal) .. "|r")
    end

    -- Monta lista plana: seção Ganhos + itens de Ganho + seção Despesas + itens de Despesa
    local flat = {}
    if #summary.gains > 0 then
        table.insert(flat, {
            isSection = true,
            isExpense = false,
            title = string.format("|cff2ecc71%s (%d)|r", (curL["REWARDS_SECTION_GAINS"] or "GANHOS"):upper(), #summary.gains),
        })
        for _, entry in ipairs(summary.gains) do
            table.insert(flat, { isSection = false, entry = entry })
        end
    end
    if #summary.expenses > 0 then
        table.insert(flat, {
            isSection = true,
            isExpense = true,
            title = string.format("|cffe74c3c%s (%d)|r", (curL["REWARDS_SECTION_EXPENSES"] or "DESPESAS"):upper(), #summary.expenses),
        })
        for _, entry in ipairs(summary.expenses) do
            table.insert(flat, { isSection = false, entry = entry })
        end
    end

    self._rewardFlatList = flat
    local maxOffset = math.max(0, #flat - REWARD_VISIBLE_ROWS)
    if (self._rewardOffset or 0) > maxOffset then
        self._rewardOffset = maxOffset
    end
    if self._rewardScrollBar then
        self._rewardScrollBar:SetMinMaxValues(0, maxOffset)
        self._rewardScrollBar:SetValue(self._rewardOffset or 0)
    end

    self:renderRewardRows()
end

--- Renderiza as linhas visíveis da aba de Recompensas do membro.
function MemberView:renderRewardRows()
    local curL = (_G.GM and _G.GM.L) or _G.L or L
    local flat = self._rewardFlatList or {}
    local canEdit = (self._rewardsCanEdit == true)

    if #flat == 0 then
        if self._rewardsEmptyTxt then
            self._rewardsEmptyTxt:SetText(curL["REWARDS_MEMBER_EMPTY"] or "Nenhum Ganho ou Despesa configurado ainda. Cadastre itens na aba de Configuração de Rewards.")
            self._rewardsEmptyTxt:Show()
        end
    else
        if self._rewardsEmptyTxt then self._rewardsEmptyTxt:Hide() end
    end

    for i = 1, REWARD_VISIBLE_ROWS do
        local row = self._rewardRows[i]
        local item = flat[(self._rewardOffset or 0) + i]
        -- Limpa foco antes de reaproveitar a linha do pool para impedir gravação no item/membro errado via OnEditFocusLost
        row._populating = true
        if row.multEB and row.multEB.HasFocus and row.multEB:HasFocus() then
            row.multEB:ClearFocus()
        end
        if item then
            if item.isSection then
                row.entry = nil
                if item.isExpense then
                    row.bg:SetColorTexture(0.20, 0.05, 0.05, 0.65)
                else
                    row.bg:SetColorTexture(0.05, 0.16, 0.08, 0.65)
                end
                row.sectionTxt:SetText(item.title)
                row.sectionTxt:Show()
                row.nameTxt:Hide()
                row.minusBtn:Hide()
                row.multEB:Hide()
                row.plusBtn:Hide()
                row.multReadOnly:Hide()
                row.totalTxt:Hide()
            else
                local entry = item.entry
                row.entry = entry
                row.bg:SetColorTexture(row.baseColor[1], row.baseColor[2], row.baseColor[3], row.baseColor[4])
                row.sectionTxt:Hide()

                local isExp = (entry.type == RewardItem.TYPE_EXPENSE)
                local isDef = (entry.isDefault == true)
                local colorHex = isExp and "|cffe74c3c" or "|cff2ecc71"
                local sign = isExp and "-" or "+"
                row.nameTxt:SetText(string.format("%s |cff888888(%s%s)|r", entry.name or "", sign, formatRewardNum(entry.value)))
                row.nameTxt:Show()

                if canEdit and not isDef then
                    row.multEB:SetText(formatRewardNum(entry.multiplier))
                    row.minusBtn:Enable()
                    row.plusBtn:Enable()
                    row.multEB:EnableMouse(true)
                    row.minusBtn:Show()
                    row.multEB:Show()
                    row.plusBtn:Show()
                    row.multReadOnly:Hide()
                else
                    row.multEB:ClearFocus()
                    row.multEB:EnableMouse(false)
                    row.minusBtn:Disable()
                    row.plusBtn:Disable()
                    row.minusBtn:Hide()
                    row.multEB:Hide()
                    row.plusBtn:Hide()
                    if isDef then
                        local autoBadge = curL["REWARDS_AUTO_BADGE"] or "AUTO"
                        row.multReadOnly:SetText("|cff33ccff[" .. autoBadge .. "]|r |cffffffffx" .. formatRewardNum(entry.multiplier) .. "|r")
                    else
                        row.multReadOnly:SetText("|cffffffffx" .. formatRewardNum(entry.multiplier) .. "|r")
                    end
                    row.multReadOnly:Show()
                end

                if (entry.total or 0) > 0 then
                    row.totalTxt:SetText(string.format("%s%s%s|r", colorHex, sign, formatRewardNum(entry.total)))
                else
                    row.totalTxt:SetText("|cff6666660|r")
                end
                row.totalTxt:Show()
            end
            row:Show()
        else
            row.entry = nil
            row:Hide()
        end
        row._populating = false
    end
end

--- Salva as alterações feitas nos campos customizados da View de forma automática.
function MemberView:saveCurrentMember()
    if self._isPopulating then
        return
    end
    local member = self._currentMember
    if not member or type(member) ~= "table" or type(member.getName) ~= "function" then
        return
    end

    local canOfficer = false
    if _G.GM and _G.GM.guildRosterService and _G.GM.guildRosterService.isPlayerOfficerOrLeader then
        canOfficer = _G.GM.guildRosterService:isPlayerOfficerOrLeader()
    elseif IsGuildLeader and IsGuildLeader() then
        canOfficer = true
    elseif CanEditOfficerNote and CanEditOfficerNote() then
        canOfficer = true
    end

    local origDateJoin = (type(member.getDateJoin) == "function" and member:getDateJoin()) or ""
    local origRecruiter = (type(member.getRecruiter) == "function" and member:getRecruiter()) or ""

    local dateJoinVal = origDateJoin
    if canOfficer and self._dateJoinEB and self._dateJoinEB.GetText then
        local rawDate = self._dateJoinEB:GetText() or ""
        dateJoinVal = (_G.GM and _G.GM.normalizeJoinDate and _G.GM.normalizeJoinDate(rawDate)) or rawDate
        if dateJoinVal ~= rawDate then
            self._dateJoinEB:SetText(dateJoinVal)
            if self._dateJoinEB.SetCursorPosition then self._dateJoinEB:SetCursorPosition(0) end
        end
    end

    local recruiterVal = origRecruiter
    if canOfficer and type(member.getRecruiter) == "function" then
        recruiterVal = member:getRecruiter() or ""
    end

    local updatedFields = {
        isMain = (self._isMain == true),
        birthday = self._birthdayEB and self._birthdayEB.GetText and self._birthdayEB:GetText() or "",
        dateJoin = dateJoinVal,
        customNote = self._customNoteEB and self._customNoteEB.GetText and self._customNoteEB:GetText() or "",
        recruiter = recruiterVal,
        role = self._selectedRole or "",
    }

    if self._onSaveCallback then
        self._onSaveCallback(member, updatedFields)
    end
end

--- Atualiza visualmente a tag de Main/Alt com cores e bordas distintas.
---@param isMain boolean
function MemberView:updateMainTagVisual(isMain)
    self._isMain = (isMain == true)
    if not self._mainTagBtn or not self._mainTagText then
        return
    end

    if self._isMain then
        self._mainTagText:SetText("|cffffd200M|r")
        if self._mainTagBtn.SetBackdropColor then
            self._mainTagBtn:SetBackdropColor(PALETTE.MAIN_TAG_BG[1], PALETTE.MAIN_TAG_BG[2], PALETTE.MAIN_TAG_BG[3], PALETTE.MAIN_TAG_BG[4])
            self._mainTagBtn:SetBackdropBorderColor(PALETTE.MAIN_TAG_BORDER[1], PALETTE.MAIN_TAG_BORDER[2], PALETTE.MAIN_TAG_BORDER[3], PALETTE.MAIN_TAG_BORDER[4])
        end
    else
        self._mainTagText:SetText("|cffffffffA|r")
        if self._mainTagBtn.SetBackdropColor then
            self._mainTagBtn:SetBackdropColor(PALETTE.ALT_TAG_BG[1], PALETTE.ALT_TAG_BG[2], PALETTE.ALT_TAG_BG[3], PALETTE.ALT_TAG_BG[4])
            self._mainTagBtn:SetBackdropBorderColor(PALETTE.ALT_TAG_BORDER[1], PALETTE.ALT_TAG_BORDER[2], PALETTE.ALT_TAG_BORDER[3], PALETTE.ALT_TAG_BORDER[4])
        end
    end
end

--- Alterna o status entre Main e Alt ao clicar na tag e persiste a alteração imediatamente.
--- Verifica se o jogador atual é Oficial ou Líder da Guilda (permissão para vincular/gerenciar alts).
---@return boolean
function MemberView:canOfficerManageAlts()
    if IsInGuild and not IsInGuild() then
        return false
    end
    if _G.GM and _G.GM.guildRosterService and _G.GM.guildRosterService.isPlayerOfficerOrLeader then
        return _G.GM.guildRosterService:isPlayerOfficerOrLeader() == true
    elseif IsGuildLeader and IsGuildLeader() then
        return true
    elseif CanEditOfficerNote and CanEditOfficerNote() then
        return true
    elseif C_GuildInfo and C_GuildInfo.CanEditOfficerNote and C_GuildInfo.CanEditOfficerNote() then
        return true
    end
    return false
end

--- Exibe o tooltip informando que apenas Oficiais ou o Líder podem vincular alts
--- e orientando o jogador a informar um oficial.
---@param owner table|nil
function MemberView:showAltOfficerOnlyTooltip(owner)
    local curL = (_G.GM and _G.GM.L) or _G.L or L
    local title = curL["MEMBER_ALTS_OFFICER_ONLY_TITLE"] or "Vínculo de Alts (Restrito)"
    local desc = curL["MEMBER_ALTS_OFFICER_ONLY_DESC"] or "Apenas Oficiais ou o Líder da Guilda podem vincular ou gerenciar alts."
    local hint = curL["MEMBER_ALTS_OFFICER_ONLY_HINT"] or "Informe um Oficial da guilda para adicionar o seu alt."

    if GameTooltip and owner then
        GameTooltip:SetOwner(owner, "ANCHOR_TOP")
        GameTooltip:ClearLines()
        GameTooltip:AddLine("|cffffd200" .. title .. "|r", 1, 1, 1)
        GameTooltip:AddLine(desc, 1, 0.3, 0.3, true)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(hint, 1, 1, 1, true)
        GameTooltip:Show()
    end
end

--- Alterna o status Main/Alt do membro atual (permitido apenas para Oficiais ou Líder).
---@param triggerBtn table|nil
function MemberView:toggleMainTag(triggerBtn)
    if not self._currentMember then
        return
    end
    if not self:canOfficerManageAlts() then
        self:showAltOfficerOnlyTooltip(triggerBtn or self._mainTagBtn)
        return
    end

    local newState = not self._isMain
    local memberService = _G.GM and _G.GM.memberService
    local family = memberService and memberService.getAltFamily and memberService:getAltFamily(self._currentMember) or {}

    if #family > 1 and memberService then
        local familyNames = {}
        for _, m in ipairs(family) do
            table.insert(familyNames, m:getName())
        end

        local newMainName = ""
        if newState == true then
            -- Este membro virou Main -> todos os outros viram Alt automaticamente
            newMainName = self._currentMember:getName()
        else
            -- Este membro virou Alt -> elege o primeiro alt disponível da lista como novo Main
            for _, m in ipairs(family) do
                if (m:getName() or ""):lower() ~= (self._currentMember:getName() or ""):lower() then
                    newMainName = m:getName()
                    break
                end
            end
            if newMainName == "" then
                newMainName = self._currentMember:getName()
                newState = true
            end
        end

        memberService:syncAltFamily(familyNames, newMainName)
        local refreshed = memberService:getMember(self._currentMember:getName())
        if refreshed then
            self._currentMember = refreshed
        end
        self:updateMainTagVisual(self._currentMember:isMain())
        self:updateAltsVisual()
        if self._altManagerFrame and self._altManagerFrame:IsShown() then
            self:refreshAltManager()
        end
    else
        self:updateMainTagVisual(newState)
        self._currentMember:setMain(newState)
        if self._onSaveCallback then
            self._onSaveCallback(self._currentMember, { isMain = newState })
        end
    end
end

--- Registra o callback que será chamado quando as alterações forem salvas.
---@param callback fun(member: Member, updatedData: table)
function MemberView:setOnSaveCallback(callback)
    self._onSaveCallback = callback
end

--- Atualiza dinamicamente todos os textos da interface do perfil do membro.
function MemberView:updateLocale()
    local L = (_G.GM and _G.GM.L) or _G.L or setmetatable({}, { __index = function(_, k) return k end })
    if not self._frame then return end

    if self._secTitle1 then self._secTitle1:SetText(L["MEMBER_DETAILS_HEADER"]) end
    if self._levelLabel then self._levelLabel:SetText("|cffffd200" .. L["MEMBER_LEVEL"] .. "|r") end
    if self._classLabel then self._classLabel:SetText("|cffffd200" .. L["MEMBER_CLASS"] .. "|r") end
    if self._rankLabel then self._rankLabel:SetText("|cffffd200" .. L["MEMBER_RANK"] .. "|r") end
    if self._dateJoinLabel then self._dateJoinLabel:SetText("|cffffd200" .. L["MEMBER_JOIN_DATE"] .. "|r") end
    if self._statusLabel then self._statusLabel:SetText("|cffffd200" .. L["MEMBER_STATUS"] .. "|r") end
    if self._zoneLabel then self._zoneLabel:SetText("|cffffd200" .. L["MEMBER_ZONE"] .. "|r") end
    if self._publicNoteLabel then self._publicNoteLabel:SetText("|cffffd200" .. L["MEMBER_PUBLIC_NOTE"] .. "|r") end
    if self._officerNoteLabel then self._officerNoteLabel:SetText("|cffffd200" .. L["MEMBER_OFFICER_NOTE"] .. "|r") end
    if self._secTitle2 then self._secTitle2:SetText(L["MEMBER_EXTRA_HEADER"]) end
    if self._birthdayLabel then self._birthdayLabel:SetText("|cffffd200" .. L["MEMBER_BIRTHDAY"] .. "|r") end
    if self._customNoteLabel then self._customNoteLabel:SetText("|cffffd200" .. L["MEMBER_INTERNAL_NOTE"] .. "|r") end
    if self._altsLabel then self._altsLabel:SetText("|cffffd200" .. L["MEMBER_LINKED_ALTS"] .. "|r") end
    if self._altsManageHint then self._altsManageHint:SetText("|cffffd200" .. L["MEMBER_MANAGE_ALTS"] .. "|r") end
    if self._recruiterLabel then self._recruiterLabel:SetText("|cffffd200" .. L["MEMBER_RECRUITER"] .. "|r") end
    if self._roleLabel then self._roleLabel:SetText("|cffffd200" .. getRoleLabel() .. "|r") end
    self:updateRoleButtonVisual(self._selectedRole)
    self:updateTabButtonsVisual()
    if self._activeTab == "REWARDS" then
        self:refreshRewardsTab()
    end

    if self._pickerTitle then self._pickerTitle:SetText(L["MEMBER_PICKER_TITLE"]) end
    if self._pickerSearchEB and self._pickerSearchEB.hint then
        self._pickerSearchEB.hint:SetText(L["MEMBER_PICKER_SEARCH_HINT"])
    end
    if self._altManagerTitle then self._altManagerTitle:SetText(L["MEMBER_ALT_MGR_TITLE"]) end
    if self._altManagerSec1Title then self._altManagerSec1Title:SetText(L["MEMBER_ALT_MGR_LINKED_HEADER"]) end
    if self._altManagerSec1Hint then self._altManagerSec1Hint:SetText(L["MEMBER_ALT_MGR_MAIN_HINT"]) end
    if self._familyEmptyNotice then self._familyEmptyNotice:SetText(L["MEMBER_ALT_MGR_EMPTY_NOTICE"]) end
    if self._altManagerSec2Title then self._altManagerSec2Title:SetText(L["MEMBER_ALT_MGR_LINK_NEW_HEADER"]) end
    if self._availableAltsSearchEB and self._availableAltsSearchEB.hint then
        self._availableAltsSearchEB.hint:SetText(L["MEMBER_ALT_MGR_SEARCH_HINT"])
    end
    if self._availableAltRows then
        for _, r in ipairs(self._availableAltRows) do
            if r.linkBtn and r.linkBtn.text then
                r.linkBtn.text:SetText(L["MEMBER_ALT_MGR_LINK_BTN"])
            end
        end
    end

    if self._currentMember and self._frame:IsShown() then
        self:updateProfessionsVisual(self._currentMember)
        self:showMember(self._currentMember, self._isLocked)
    end
end

--- Preenche a interface com os dados de uma entidade Member e a exibe.
--- Ao trocar de membro, salva as alterações do membro anterior automaticamente.
---@param member Member @Instância do membro a ser exibido
---@param isLocked boolean @Se true, trava a janela naquele membro
function MemberView:showMember(member, isLocked)
    if not member then
        return
    end

    if type(member) == "string" then
        if _G.GM and _G.GM.memberService and _G.GM.memberService.getMember then
            member = _G.GM.memberService:getMember(member)
        end
    end

    if not member or type(member) ~= "table" then
        return
    end

    if not self._frame then
        self:createUI()
    end

    -- Se já estiver exibindo um membro diferente, salva as alterações do membro anterior automaticamente
    if self._currentMember and self._currentMember ~= member then
        self:saveCurrentMember()
    end

    -- Bloqueia qualquer saveCurrentMember() disparado por eventos/helpers durante a troca e população dos campos
    self._isPopulating = true
    self._currentMember = member
    if isLocked ~= nil then
        self:setLocked(isLocked)
    end

    -- Se o membro exibido for o jogador local, garante scan imediato das perícias (coleta e fabricação)
    local isLocalPlayer = false
    local myGUID = UnitGUID and UnitGUID("player")
    local memberGUID = member and member.getGuid and member:getGuid()
    if myGUID and myGUID ~= "" and memberGUID and memberGUID ~= "" then
        isLocalPlayer = (memberGUID == myGUID)
    else
        local pName = (_G.GM and _G.GM.memberService and _G.GM.memberService.resolvePlayerFullName and _G.GM.memberService:resolvePlayerFullName())
            or (UnitName and UnitName("player"))
        if pName and pName ~= "" and member and member.getName then
            local mName = member:getName() or ""
            local cleanM = (mName:match("^[^-]+") or mName):lower():gsub("%s+", "")
            local cleanP = (pName:match("^[^-]+") or pName):lower():gsub("%s+", "")
            if cleanM ~= "" and cleanM == cleanP then
                isLocalPlayer = true
            end
        end
    end

    if isLocalPlayer and _G.GM and _G.GM.professionService then
        pcall(function()
            if _G.GM.professionService.scanPlayerSkills then
                _G.GM.professionService:scanPlayerSkills(member)
            end
        end)
    end

    local function getFactionTexture(m)
        local faction = nil
        if m then
            local r = (m.getRace and m:getRace() or ""):lower()
            if r:find("orc") or r:find("troll") or r:find("tauren") or r:find("undead") or r:find("renegad") or r:find("morto") or r:find("sangrent") or r:find("blood") or r:find("goblin") then
                faction = "Horde"
            elseif r:find("human") or r:find("dwarf") or r:find("anão") or r:find("anao") or r:find("elf") or r:find("gnom") or r:find("draenei") or r:find("worgen") or r:find("celonat") or r:find("skyborne") or r:find("highborne") then
                faction = "Alliance"
            end
        end

        if not faction and UnitFactionGroup then
            faction = UnitFactionGroup("player")
        end

        if faction == "Horde" then
            return ADDON_TEXTURES .. "Horde-Logo.tga"
        else
            return ADDON_TEXTURES .. "Alliance-Logo.tga"
        end
    end

    -- Ícone da Facção (Leão da Aliança / Símbolo da Horda exibido à esquerda do nome)
    if self._factionIcon then
        self._factionIcon:SetTexture(getFactionTexture(member))
        if self._factionIcon.SetTexCoord then
            self._factionIcon:SetTexCoord(0, 1, 0, 1)
        end
        self._factionIcon:Show()
    end

    -- Raça do Jogador exibida em português diretamente abaixo do ícone da facção
    local race = (member.getRace and member:getRace()) or ""
    if race == "" and member.getGuid and member:getGuid() and GetPlayerInfoByGUID then
        local _, _, locRace = GetPlayerInfoByGUID(member:getGuid())
        if locRace and locRace ~= "" then
            race = locRace
            if member.setRace then
                member:setRace(race)
            end
        end
    end

    local racePt = getRaceInPortuguese(race)
    if self._raceText then
        local raceDisplay = racePt ~= "" and racePt or race
        if raceDisplay ~= "" then
            self._raceText:SetText(string.format("|cffffffff%s|r", raceDisplay))
            self._raceText:Show()
        else
            self._raceText:SetText("")
            self._raceText:Hide()
        end
    end

    -- Cabeçalho com o nome do personagem na cor da sua respectiva classe
    local rawName = member:getName() or ""
    local classColor = RAID_CLASS_COLORS and member.getClass and RAID_CLASS_COLORS[member:getClass()]
    if classColor then
        local r = math.floor((classColor.r or 1) * 255)
        local g = math.floor((classColor.g or 1) * 255)
        local b = math.floor((classColor.b or 1) * 255)
        self._memberNameText:SetText(string.format("|cff%02x%02x%02x%s|r", r, g, b, rawName))
    else
        self._memberNameText:SetText(self:formatColoredMemberName(rawName))
    end

    -- Reposiciona e atualiza a tag M/A dinamicamente ao lado do nome do membro
    local textWidth = (self._memberNameText.GetStringWidth and self._memberNameText:GetStringWidth()) or 0
    self._mainTagBtn:ClearAllPoints()
    if textWidth and textWidth > 0 then
        self._mainTagBtn:SetPoint("LEFT", self._memberNameText, "LEFT", textWidth + 8, 0)
    else
        self._mainTagBtn:SetPoint("LEFT", self._memberNameText, "RIGHT", 6, 0)
    end
    self:updateMainTagVisual(member:isMain())

    -- Seção DETALHES DO PERSONAGEM
    local level = member:getLevel() or 1
    self._levelVal:SetText(tostring(level))

    local classDisplay = getLocalizedClassName(member)
    local classColor = RAID_CLASS_COLORS and RAID_CLASS_COLORS[member:getClass()]
    if classColor then
        local r = math.floor(classColor.r * 255)
        local g = math.floor(classColor.g * 255)
        local b = math.floor(classColor.b * 255)
        self._classVal:SetText(string.format("|cff%02x%02x%02x%s|r", r, g, b, classDisplay))
    else
        local isEn = (_G.GM and _G.GM.GetLocale and _G.GM.GetLocale() == "enUS")
        self._classVal:SetText(classDisplay ~= "" and classDisplay or (isEn and "Unknown" or "Desconhecida"))
    end

    local isEn = (_G.GM and _G.GM.GetLocale and _G.GM.GetLocale() == "enUS")
    local rankName = member:getRankName() or ""
    self._rankVal:SetText(rankName ~= "" and rankName or (isEn and "Member" or "Membro"))

    if member:isOnline() then
        self._statusVal:SetText("|cff40ff40Online|r")
    else
        self._statusVal:SetText("|cffffffffOffline|r")
    end

    local zone = member:getZone()
    self._zoneVal:SetText(zone ~= "" and zone or (isEn and "Unknown" or "Desconhecida"))
    self:updateProfessionsVisual(member)

    local publicNote = member:getPublicNote()
    self._publicNoteVal:SetText(publicNote ~= "" and publicNote or (isEn and "|cff888888(None)|r" or "|cff888888(Nenhuma)|r"))

    local canOfficer = false
    if _G.GM and _G.GM.guildRosterService and _G.GM.guildRosterService.isPlayerOfficerOrLeader then
        canOfficer = _G.GM.guildRosterService:isPlayerOfficerOrLeader()
    elseif IsGuildLeader and IsGuildLeader() then
        canOfficer = true
    elseif CanEditOfficerNote and CanEditOfficerNote() then
        canOfficer = true
    end

    if canOfficer then
        local officerNote = member:getOfficerNote()
        self._officerNoteVal:SetText(officerNote ~= "" and officerNote or (isEn and "|cff888888(None)|r" or "|cff888888(Nenhuma)|r"))
    else
        local curL = (_G.GM and _G.GM.L) or _G.L or L
        self._officerNoteVal:SetText(curL["OFFICERS_ONLY_TAG"])
    end

    self:updateAltsVisual()
    self:updateRecruiterButtonVisual()
    if self._recruiterPickerFrame then
        self._recruiterPickerFrame:Hide()
    end
    if self._roleDropdownFrame then
        self._roleDropdownFrame:Hide()
    end
    if self._altManagerFrame and self._altManagerFrame:IsShown() then
        self:refreshAltManager()
    end

    if self._dateJoinEB then
        self._dateJoinEB:EnableMouse(true)
        if canOfficer then
            self._dateJoinEB:SetTextColor(1.0, 1.0, 1.0)
        else
            self._dateJoinEB:ClearFocus()
            self._dateJoinEB:SetTextColor(0.55, 0.55, 0.55)
        end
    end

    if self._recruiterBtn then
        self._recruiterBtn:EnableMouse(true)
        if canOfficer then
            self._recruiterBtn:SetAlpha(1.0)
            if self._recruiterArrow and self._recruiterArrow.SetAlpha then self._recruiterArrow:SetAlpha(1.0) end
        else
            self._recruiterBtn:SetAlpha(0.6)
            if self._recruiterArrow and self._recruiterArrow.SetAlpha then self._recruiterArrow:SetAlpha(0.3) end
        end
    end

    -- Seção Customizada do Addon
    if self._roleLabel then self._roleLabel:SetText("|cffffd200" .. getRoleLabel() .. "|r") end
    self._selectedRole = (member.getRole and member:getRole() or ""):upper()
    self:updateRoleButtonVisual(self._selectedRole)
        self._birthdayEB:SetText(member:getBirthday() or "")
        if self._birthdayEB.SetCursorPosition then self._birthdayEB:SetCursorPosition(0) end
    local dJoin = member:getDateJoin() or ""
    self._dateJoinEB:SetText(dJoin)
    if self._dateJoinEB.SetCursorPosition then self._dateJoinEB:SetCursorPosition(0) end
    self._customNoteEB:SetText(member:getCustomNote() or "")
    if self._customNoteEB.SetCursorPosition then self._customNoteEB:SetCursorPosition(0) end

    -- Oculta o painel de detalhes nativo do WoW Classic (apenas fora de combate para evitar taint)
    if not (InCombatLockdown and InCombatLockdown()) and GuildMemberDetailFrame and GuildMemberDetailFrame.Hide then
        GuildMemberDetailFrame:Hide()
    end

    self:anchorToGuildFrame()
    if self._activeTab == "REWARDS" then
        self._rewardOffset = 0
        self:refreshRewardsTab()
    end
    self._isPopulating = false
    self._frame:Show()
end

--- Posiciona a janela de forma elegante ao lado do painel de guilda (suporta CommunitiesFrame e GuildFrame).
function MemberView:anchorToGuildFrame()
    local target = nil
    if CommunitiesFrame and CommunitiesFrame.IsVisible and CommunitiesFrame:IsVisible() then
        target = CommunitiesFrame
    elseif GuildFrame and GuildFrame.IsVisible and GuildFrame:IsVisible() then
        target = GuildFrame
    elseif FriendsFrame and FriendsFrame.IsVisible and FriendsFrame:IsVisible() then
        target = FriendsFrame
    end

    if target then
        self._frame:ClearAllPoints()
        self._frame:SetPoint("TOPLEFT", target, "TOPRIGHT", 6, -12)
    elseif not (self._frame.GetPoint and self._frame:GetPoint()) then
        self._frame:ClearAllPoints()
        self._frame:SetPoint("CENTER", UIParent, "CENTER", 200, 0)
    end
end

--- Define o estado de fixação/trava da janela (controlado sob os panos).
---@param locked boolean
function MemberView:setLocked(locked)
    self._isLocked = (locked == true)
end

--- Verifica se a janela de ficha do membro está atualmente visível.
---@return boolean
function MemberView:isShown()
    return self._frame and self._frame:IsShown() or false
end

--- Verifica se a janela está travada em um membro selecionado.
---@return boolean
function MemberView:isLocked()
    return self._isLocked
end

--- Oculta a janela se não estiver travada (dispara salvamento automático via OnHide).
function MemberView:hide()
    if self._recruiterPickerFrame then
        self._recruiterPickerFrame:Hide()
    end
    if self._roleDropdownFrame then
        self._roleDropdownFrame:Hide()
    end
    if self._altManagerFrame then
        self._altManagerFrame:Hide()
    end
    if self._frame and not self._isLocked then
        self._frame:Hide()
    end
end

--- Força o fechamento da janela independente de estar travada.
function MemberView:forceHide()
    self:setLocked(false)
    if self._recruiterPickerFrame then
        self._recruiterPickerFrame:Hide()
    end
    if self._roleDropdownFrame then
        self._roleDropdownFrame:Hide()
    end
    if self._altManagerFrame then
        self._altManagerFrame:Hide()
    end
    if self._frame then
        self._frame:Hide()
    end
end

--- Registra a função que fornece a lista atual de membros ativos da guilda.
---@param provider fun(): Member[]
function MemberView:setGuildMembersProvider(provider)
    self._guildMembersProvider = provider
end

--- Registra o callback para busca de entidade Member por nome.
---@param callback fun(name: string): Member|nil
function MemberView:setMemberLookupCallback(callback)
    self._memberLookupCallback = callback
end

--- Formata o nome do membro com a cor da sua classe para exibição rica.
---@param name string
---@return string
function MemberView:formatColoredMemberName(name)
    local curL = (_G.GM and _G.GM.L) or _G.L or L
    if not name or name == "" then
        return "|cff666666" .. curL["MEMBER_NOT_INFORMED"] .. "|r"
    end

    local clean = name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("[%.,!]+$", "")
    clean = clean:match("^[^-]+") or clean
    clean = clean:match("^%s*(.-)%s*$") or clean
    if clean == "" then
        return "|cff666666" .. curL["MEMBER_NOT_INFORMED"] .. "|r"
    end

    -- 1. Tenta buscar no serviço/repositório de membros (busca exata)
    local member = nil
    if self._memberLookupCallback then
        member = self._memberLookupCallback(clean)
    end
    if not member and _G.GM and _G.GM.memberService then
        member = _G.GM.memberService:getMember(clean)
    end

    -- 2. Se não encontrou, resolve via resolveFullName (validação rigorosa de nome e sobrenome)
    if not member and _G.GM and _G.GM.memberService and _G.GM.memberService.resolveFullName then
        local resolved = _G.GM.memberService:resolveFullName(clean)
        if resolved and resolved ~= "" and resolved:find("%s") then
            member = _G.GM.memberService:getMember(resolved)
        end
    end

    if member and member.getColoredName then
        return member:getColoredName()
    end

    -- 3. Tenta buscar no Roster da Blizzard se disponível (validação de nome e sobrenome)
    if GetNumGuildMembers and GetGuildRosterInfo then
        local num = GetNumGuildMembers() or 0
        local cleanLower = clean:lower()
        for i = 1, num do
            local gName, _, _, _, _, _, _, _, _, _, gClass = GetGuildRosterInfo(i)
            if gName then
                local gClean = gName:match("^[^-]+") or gName
                gClean = gClean:match("^%s*(.-)%s*$") or gClean
                if gClean:lower() == cleanLower then
                    if gClass and RAID_CLASS_COLORS and RAID_CLASS_COLORS[gClass] then
                        local color = RAID_CLASS_COLORS[gClass]
                        local r = math.floor((color.r or 1) * 255)
                        local g = math.floor((color.g or 1) * 255)
                        local b = math.floor((color.b or 1) * 255)
                        return string.format("|cff%02x%02x%02x%s|r", r, g, b, gClean)
                    end
                    return gClean
                end
            end
        end
    end

    return clean
end

--- Atualiza o texto do botão de recrutador aplicando a cor da classe do membro que recrutou.
function MemberView:updateRecruiterButtonVisual()
    if not self._recruiterBtnText then
        return
    end

    local rec = self._currentMember and self._currentMember:getRecruiter() or ""
    local colored = self:formatColoredMemberName(rec)
    self._recruiterBtnText:SetText(colored)
end

--- Cria a janela suspensa (picker) para listagem e seleção do recrutador da guilda.
function MemberView:createRecruiterPickerUI()
    if self._recruiterPickerFrame then
        return
    end

    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local picker = CreateFrame("Frame", "GuildManagerRecruiterPickerFrame", self._frame, template)
    self._recruiterPickerFrame = picker
    picker.SetVerticalScroll = function() end

    picker:SetSize(250, 270)
    picker:SetFrameStrata("DIALOG")
    picker:SetToplevel(true)
    picker:SetClampedToScreen(true)
    picker:EnableMouse(true)
    picker:SetScript("OnHide", function()
        if self._recruiterArrow and self._recruiterArrow.SetTexture then
            self._recruiterArrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
        end
    end)
    picker:Hide()

    if picker.SetBackdrop then
        picker:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true,
            tileSize = 24,
            edgeSize = 24,
            insets = { left = 8, right = 8, top = 8, bottom = 8 },
        })
        picker:SetBackdropColor(PALETTE.FRAME_BG[1], PALETTE.FRAME_BG[2], PALETTE.FRAME_BG[3], PALETTE.FRAME_BG[4])
        picker:SetBackdropBorderColor(PALETTE.FRAME_BORDER[1], PALETTE.FRAME_BORDER[2], PALETTE.FRAME_BORDER[3], PALETTE.FRAME_BORDER[4])
    end

    -- Permite fechar a janela ao pressionar Escape
    if UISpecialFrames then
        table.insert(UISpecialFrames, "GuildManagerRecruiterPickerFrame")
    end

    -- Título
    local curL = (_G.GM and _G.GM.L) or _G.L or L
    local title = picker:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    title:SetPoint("TOPLEFT", picker, "TOPLEFT", 14, -12)
    title:SetText(curL["MEMBER_PICKER_TITLE"])
    self._pickerTitle = title

    -- Botão Fechar ("X")
    local closeBtn = CreateFrame("Button", nil, picker, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", picker, "TOPRIGHT", -4, -4)
    closeBtn:SetSize(24, 24)
    closeBtn:SetScript("OnClick", function()
        picker:Hide()
    end)

    -- Campo de Busca (Filtro por nome em tempo real)
    local searchEB = CreateFrame("EditBox", nil, picker, template)
    searchEB:SetPoint("TOPLEFT", picker, "TOPLEFT", 12, -32)
    searchEB:SetPoint("RIGHT", picker, "RIGHT", -12, 0)
    searchEB:SetHeight(22)
    searchEB:SetFontObject("GameFontHighlightSmall")
    searchEB:SetAutoFocus(false)
    searchEB:SetTextInsets(6, 6, 1, 1)
    if searchEB.SetBackdrop then
        searchEB:SetBackdrop(SUB_CONTAINER_BACKDROP)
        searchEB:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], PALETTE.SUB_BOX_BG[4])
        searchEB:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], PALETTE.SUB_BOX_BORDER[4])
    end
    searchEB:SetScript("OnEditFocusGained", function(box)
        if box.SetBackdropBorderColor then
            box:SetBackdropBorderColor(PALETTE.FOCUS_BORDER[1], PALETTE.FOCUS_BORDER[2], PALETTE.FOCUS_BORDER[3], PALETTE.FOCUS_BORDER[4])
        end
        if box.SetBackdropColor then
            box:SetBackdropColor(PALETTE.FOCUS_BG[1], PALETTE.FOCUS_BG[2], PALETTE.FOCUS_BG[3], PALETTE.FOCUS_BG[4])
        end
    end)
    searchEB:SetScript("OnEditFocusLost", function(box)
        if box.SetBackdropBorderColor then
            box:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], PALETTE.SUB_BOX_BORDER[4])
        end
        if box.SetBackdropColor then
            box:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], PALETTE.SUB_BOX_BG[4])
        end
    end)

    local searchHint = searchEB:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    searchHint:SetPoint("LEFT", searchEB, "LEFT", 8, 0)
    searchHint:SetText(curL["MEMBER_PICKER_SEARCH_HINT"])
    searchEB.hint = searchHint

    searchEB:SetScript("OnTextChanged", function(box)
        local txt = box:GetText()
        if txt and txt ~= "" then
            searchHint:Hide()
        else
            searchHint:Show()
        end
        self:refreshRecruiterPickerList(txt)
    end)
    searchEB:SetScript("OnEscapePressed", function(box)
        box:ClearFocus()
        picker:Hide()
    end)

    self._pickerSearchEB = searchEB

    -- Rolagem com a roda do mouse
    picker:EnableMouseWheel(true)
    picker:SetScript("OnMouseWheel", function(_, delta)
        self:scrollRecruiterPicker(delta)
    end)

    -- Scrollbar lateral
    local scrollBar = CreateFrame("Slider", "GM_RecruiterPickerScrollBar", picker, "UIPanelScrollBarTemplate")
    scrollBar:SetPoint("TOPRIGHT", picker, "TOPRIGHT", -6, -56)
    scrollBar:SetPoint("BOTTOMRIGHT", picker, "BOTTOMRIGHT", -6, 10)
    scrollBar:SetWidth(16)
    scrollBar:SetScript("OnValueChanged", function(_, val)
        self._pickerOffset = math.floor(val)
        self:renderRecruiterPickerRows()
    end)
    scrollBar:SetMinMaxValues(0, 1)
    scrollBar:SetValueStep(1)

    local upBtn = _G["GM_RecruiterPickerScrollBarScrollUpButton"] or (scrollBar and scrollBar.ScrollUpButton)
    if upBtn then
        upBtn:SetScript("OnClick", function()
            self:scrollRecruiterPicker(1)
        end)
    end
    local downBtn = _G["GM_RecruiterPickerScrollBarScrollDownButton"] or (scrollBar and scrollBar.ScrollDownButton)
    if downBtn then
        downBtn:SetScript("OnClick", function()
            self:scrollRecruiterPicker(-1)
        end)
    end
    self._pickerScrollBar = scrollBar

    -- Linhas visíveis (tabela de botões reciclados)
    self._pickerRows = {}
    local numRows = 8
    local rowHeight = 22

    for i = 1, numRows do
        local btn = CreateFrame("Button", nil, picker)
        btn:SetHeight(rowHeight)
        btn:SetPoint("TOPLEFT", searchEB, "BOTTOMLEFT", 0, -4 - (i - 1) * rowHeight)
        btn:SetPoint("RIGHT", scrollBar, "LEFT", -4, 0)

        local hl = btn:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(btn)
        hl:SetColorTexture(PALETTE.HIGHLIGHT_TINT[1], PALETTE.HIGHLIGHT_TINT[2], PALETTE.HIGHLIGHT_TINT[3], 0.12)
        btn:SetHighlightTexture(hl)

        local txt = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        txt:SetPoint("LEFT", btn, "LEFT", 6, 0)
        txt:SetPoint("RIGHT", btn, "RIGHT", -6, 0)
        txt:SetJustifyH("LEFT")
        btn.text = txt

        btn:EnableMouseWheel(true)
        btn:SetScript("OnMouseWheel", function(_, delta)
            self:scrollRecruiterPicker(delta)
        end)

        btn:SetScript("OnClick", function(b)
            if b.itemData then
                if b.itemData.isClear then
                    self:selectRecruiter("")
                else
                    self:selectRecruiter(b.itemData.name)
                end
            end
        end)

        self._pickerRows[i] = btn
    end
end

--- Atualiza o estado visual dos botões de função/role (TANK, HEALER, DPS).
--- Atualiza o texto e visual do botão de Role.
---@param role string|nil
function MemberView:updateRoleButtonVisual(role)
    if not self._roleBtnText then return end
    local r = (role or ""):upper()
    self._selectedRole = r
    if r == "TANK" then
        self._roleBtnText:SetText("|cff4a90e2TANK|r")
    elseif r == "HEALER" then
        self._roleBtnText:SetText("|cff2ecc71HEALER|r")
    elseif r == "DPS" then
        self._roleBtnText:SetText("|cffe74c3cDPS|r")
    else
        self._roleBtnText:SetText(string.format("|cff888888%s|r", getRolePlaceholder()))
    end
end

--- Seleciona uma função/role específica (TANK, HEALER, DPS), atualiza a interface e salva.
---@param role string
function MemberView:selectRole(role)
    if self._roleDropdownFrame then
        self._roleDropdownFrame:Hide()
    end
    if not self._currentMember or (self._frame and not self._frame:IsShown()) then
        return
    end
    self._selectedRole = role or ""
    self:updateRoleButtonVisual(self._selectedRole)
    if self._roleArrow and self._roleArrow.SetTexture then
        self._roleArrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
    end
    self:saveCurrentMember()
end

--- Abre ou fecha o menu drop box de seleção de Role (TANK, HEALER, DPS).
function MemberView:toggleRoleDropdown()
    if not self._roleDropdownFrame then
        local template = BackdropTemplateMixin and "BackdropTemplate" or nil
        local drop = CreateFrame("Frame", nil, UIParent, template)
        drop:SetFrameStrata("TOOLTIP")
        drop:SetFrameLevel(200)
        drop:SetClampedToScreen(true)
        drop:SetScript("OnHide", function()
            if self._roleArrow and self._roleArrow.SetTexture then
                self._roleArrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
            end
        end)
        if drop.SetBackdrop then
            drop:SetBackdrop(CONTAINER_BACKDROP)
            drop:SetBackdropColor(PALETTE.FRAME_BG[1], PALETTE.FRAME_BG[2], PALETTE.FRAME_BG[3], 0.98)
            drop:SetBackdropBorderColor(PALETTE.FRAME_BORDER[1], PALETTE.FRAME_BORDER[2], PALETTE.FRAME_BORDER[3], 1.0)
        end

        local roles = {
            { id = "TANK",   text = "|cff4a90e2TANK|r",   color = { 0.29, 0.56, 0.88 } },
            { id = "HEALER", text = "|cff2ecc71HEALER|r", color = { 0.18, 0.80, 0.44 } },
            { id = "DPS",    text = "|cffe74c3cDPS|r",    color = { 0.91, 0.30, 0.24 } },
        }

        drop.buttons = {}
        for i, rDef in ipairs(roles) do
            local btn = CreateFrame("Button", nil, drop, template)
            btn:SetHeight(20)
            btn:SetPoint("TOPLEFT", drop, "TOPLEFT", 6, -6 - ((i - 1) * 22))
            btn:SetPoint("RIGHT", drop, "RIGHT", -6, 0)
            if btn.SetBackdrop then
                btn:SetBackdrop(SUB_CONTAINER_BACKDROP)
                btn:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], 0.9)
                btn:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], 0.8)
            end

            local t = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            t:SetPoint("LEFT", btn, "LEFT", 8, 0)
            t:SetText(rDef.text)
            btn.text = t

            btn:SetScript("OnEnter", function(b)
                if b.SetBackdropBorderColor then
                    b:SetBackdropBorderColor(rDef.color[1], rDef.color[2], rDef.color[3], 1.0)
                    b:SetBackdropColor(PALETTE.FOCUS_BG[1], PALETTE.FOCUS_BG[2], PALETTE.FOCUS_BG[3], 0.95)
                end
            end)
            btn:SetScript("OnLeave", function(b)
                if b.SetBackdropBorderColor then
                    b:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], 0.8)
                    b:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], 0.9)
                end
            end)
            btn:SetScript("OnClick", function()
                self:selectRole(rDef.id)
            end)
            table.insert(drop.buttons, btn)
        end

        self._roleDropdownFrame = drop
    end

    if self._roleDropdownFrame:IsShown() then
        self._roleDropdownFrame:Hide()
        if self._roleArrow and self._roleArrow.SetTexture then
            self._roleArrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
        end
    else
        if self._recruiterPickerFrame then
            self._recruiterPickerFrame:Hide()
        end
        self._roleDropdownFrame:ClearAllPoints()
        self._roleDropdownFrame:SetPoint("TOPLEFT", self._roleBtn, "BOTTOMLEFT", 0, -2)
        self._roleDropdownFrame:SetPoint("RIGHT", self._roleBtn, "RIGHT", 0, 0)
        self._roleDropdownFrame:SetHeight(76)
        self._roleDropdownFrame:Show()
        if self._roleArrow and self._roleArrow.SetTexture then
            self._roleArrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Down")
        end
    end
end

--- Abre ou fecha a janela de seleção de recrutador.
function MemberView:toggleRecruiterPicker()
    local canOfficer = false
    if _G.GM and _G.GM.guildRosterService and _G.GM.guildRosterService.isPlayerOfficerOrLeader then
        canOfficer = _G.GM.guildRosterService:isPlayerOfficerOrLeader()
    elseif IsGuildLeader and IsGuildLeader() then
        canOfficer = true
    elseif CanEditOfficerNote and CanEditOfficerNote() then
        canOfficer = true
    elseif C_GuildInfo and C_GuildInfo.CanEditOfficerNote and C_GuildInfo.CanEditOfficerNote() then
        canOfficer = true
    end

    if not canOfficer then
        local curL = (_G.GM and _G.GM.L) or _G.L or L
        print(curL["MEMBER_RECRUITER_NO_PERM_MSG"])
        return
    end

    if self._roleDropdownFrame then
        self._roleDropdownFrame:Hide()
    end

    self:createRecruiterPickerUI()
    if not self._recruiterPickerFrame then
        return
    end

    if self._recruiterPickerFrame:IsShown() then
        self._recruiterPickerFrame:Hide()
    else
        self._recruiterPickerFrame:ClearAllPoints()
        self._recruiterPickerFrame:SetPoint("BOTTOMLEFT", self._recruiterBtn, "TOPLEFT", 0, 4)
        if self._pickerSearchEB then
            self._pickerSearchEB:SetText("")
        end
        self._pickerOffset = 0
        self:refreshRecruiterPickerList("")
        self._recruiterPickerFrame:Show()
        if self._recruiterArrow and self._recruiterArrow.SetTexture then
            self._recruiterArrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Down")
        end
    end
end

--- Atualiza a lista filtrada de membros e redesenha os botões visíveis.
---@param filterText string|nil
function MemberView:refreshRecruiterPickerList(filterText)
    local query = filterText and filterText:lower():match("^%s*(.-)%s*$") or ""

    -- 1. Coleta os membros da guilda através do provedor
    local members = {}
    if self._guildMembersProvider then
        members = self._guildMembersProvider()
    elseif _G.GM and _G.GM.memberService then
        local all = _G.GM.memberService:getAllMembers()
        for _, m in ipairs(all) do
            if m:isInGuild() then
                table.insert(members, m)
            end
        end
        table.sort(members, function(a, b)
            return (a:getName() or ""):lower() < (b:getName() or ""):lower()
        end)
    end

    local currentName = self._currentMember and self._currentMember:getName() or ""
    local currentRecruiter = self._currentMember and self._currentMember:getRecruiter() or ""

    local items = {}

    -- Opção de limpar/remover recrutador se já houver um configurado
    local curL = (_G.GM and _G.GM.L) or _G.L or L
    if currentRecruiter ~= "" and (query == "" or ("remover"):find(query, 1, true) or ("nenhum"):find(query, 1, true) or ("remove"):find(query, 1, true) or ("none"):find(query, 1, true)) then
        table.insert(items, {
            isClear = true,
            displayName = curL["MEMBER_PICKER_REMOVE_OPT"],
        })
    end

    for _, m in ipairs(members) do
        local mName = m:getName()
        -- Não inclui o próprio membro (um membro não pode recrutar a si mesmo)
        if mName and mName ~= "" and mName:lower() ~= currentName:lower() then
            if query == "" or mName:lower():find(query, 1, true) then
                local coloredName = m:getColoredName()
                local rank = m:getRankName()
                local rankStr = (rank and rank ~= "") and string.format(" |cff777777(%s)|r", rank) or ""
                table.insert(items, {
                    isClear = false,
                    name = mName,
                    displayName = coloredName .. rankStr,
                })
            end
        end
    end

    self._pickerFilteredList = items

    -- Ajusta o limite da barra de rolagem
    local numRows = #(self._pickerRows or {})
    local maxOffset = math.max(0, #items - numRows)
    if (self._pickerOffset or 0) > maxOffset then
        self._pickerOffset = maxOffset
    end

    if self._pickerScrollBar then
        self._pickerScrollBar:SetMinMaxValues(0, maxOffset)
        self._pickerScrollBar:SetValue(self._pickerOffset or 0)
        if maxOffset == 0 then
            self._pickerScrollBar:Hide()
        else
            self._pickerScrollBar:Show()
        end
    end

    self:renderRecruiterPickerRows()
end

--- Renderiza as linhas visíveis do seletor de recrutadores com base no offset atual.
function MemberView:renderRecruiterPickerRows()
    if not self._pickerRows or not self._pickerFilteredList then
        return
    end

    local offset = self._pickerOffset or 0
    local items = self._pickerFilteredList

    for i, btn in ipairs(self._pickerRows) do
        local index = offset + i
        local item = items[index]
        if item then
            btn.itemData = item
            btn.text:SetText(item.displayName or "")
            btn:Show()
        else
            btn.itemData = nil
            btn.text:SetText("")
            btn:Hide()
        end
    end
end

--- Realiza a rolagem da lista de membros do seletor.
---@param delta number
function MemberView:scrollRecruiterPicker(delta)
    local items = self._pickerFilteredList or {}
    local numRows = #(self._pickerRows or {})
    local maxOffset = math.max(0, #items - numRows)
    if maxOffset <= 0 then
        return
    end

    local newOffset = (self._pickerOffset or 0) - delta
    if newOffset < 0 then newOffset = 0 end
    if newOffset > maxOffset then newOffset = maxOffset end

    self._pickerOffset = newOffset
    if self._pickerScrollBar then
        self._pickerScrollBar:SetValue(newOffset)
    end
    self:renderRecruiterPickerRows()
end

--- Seleciona e define o recrutador único do membro.
---@param selectedName string
function MemberView:selectRecruiter(selectedName)
    if not self._currentMember then
        return
    end

    local newRecruiter = selectedName or ""
    self._currentMember:setRecruiter(newRecruiter)

    self:updateRecruiterButtonVisual()
    self:saveCurrentMember()

    if self._recruiterPickerFrame then
        self._recruiterPickerFrame:Hide()
    end

    local curL = (_G.GM and _G.GM.L) or _G.L or L
    if newRecruiter ~= "" then
        print(string.format(curL["MEMBER_RECRUITER_CHANGED_FMT"],
            self._currentMember:getName(),
            self:formatColoredMemberName(newRecruiter)
        ))
    else
        print(string.format(curL["MEMBER_RECRUITER_REMOVED_FMT"],
            self._currentMember:getName()
        ))
    end
end

--- Atualiza a exibição da lista de alts vinculados na janela principal do membro.
function MemberView:updateAltsVisual()
    if not self._altsVal then
        return
    end

    local curL = (_G.GM and _G.GM.L) or _G.L or L
    if not self._currentMember then
        self._altsVal:SetText("|cff666666" .. curL["MEMBER_NONE_ALTS"] .. "|r")
        return
    end

    local memberService = _G.GM and _G.GM.memberService
    local family = memberService and memberService.getAltFamily and memberService:getAltFamily(self._currentMember) or {}
    local myNameLower = (self._currentMember:getName() or ""):lower()

    local formattedAlts = {}
    for _, m in ipairs(family) do
        local mName = m:getName()
        if mName and mName ~= "" and mName:lower() ~= myNameLower then
            local colored = self:formatColoredMemberName(mName)
            if m.isMain and m:isMain() then
                colored = colored .. " |cffffd200[MAIN]|r"
            end
            table.insert(formattedAlts, colored)
        end
    end

    if #formattedAlts == 0 then
        -- Fallback direto para getAlts()
        for _, altName in ipairs(self._currentMember:getAlts() or {}) do
            if altName and altName ~= "" and altName:lower() ~= myNameLower then
                table.insert(formattedAlts, self:formatColoredMemberName(altName))
            end
        end
    end

    if #formattedAlts == 0 then
        self._altsVal:SetText("|cff666666" .. curL["MEMBER_NONE_ALTS"] .. "|r")
        return
    end

    self._altsVal:SetText(table.concat(formattedAlts, ", "))
end

--- Cria a janela de gerenciamento de alts vinculados (AltManagerFrame).
function MemberView:createAltManagerUI()
    if self._altManagerFrame then
        return
    end

    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local manager = CreateFrame("Frame", "GuildManagerAltManagerFrame", self._frame, template)
    self._altManagerFrame = manager
    manager.SetVerticalScroll = function() end

    manager:SetSize(350, 480)
    manager:SetFrameStrata("DIALOG")
    manager:SetToplevel(true)
    manager:SetClampedToScreen(true)
    manager:EnableMouse(true)
    manager:Hide()

    if manager.SetBackdrop then
        manager:SetBackdrop(DIALOG_BACKDROP)
        manager:SetBackdropColor(PALETTE.FRAME_BG[1], PALETTE.FRAME_BG[2], PALETTE.FRAME_BG[3], PALETTE.FRAME_BG[4])
        manager:SetBackdropBorderColor(PALETTE.FRAME_BORDER[1], PALETTE.FRAME_BORDER[2], PALETTE.FRAME_BORDER[3], PALETTE.FRAME_BORDER[4])
    end

    -- Permite fechar a janela ao pressionar Escape
    if UISpecialFrames then
        table.insert(UISpecialFrames, "GuildManagerAltManagerFrame")
    end

    -- Título da Janela (Centralizado, Dourado)
    local curL = (_G.GM and _G.GM.L) or _G.L or L
    local title = manager:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOP", manager, "TOP", 0, -12)
    title:SetText(curL["MEMBER_ALT_MGR_TITLE"])
    self._altManagerTitle = title

    -- Subtítulo com o nome do membro inspecionado
    local subtitle = manager:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subtitle:SetPoint("TOPLEFT", manager, "TOPLEFT", 18, -28)
    subtitle:SetText(curL["MEMBER_ALT_MGR_SUBTITLE_DEFAULT"])
    self._altManagerSubtitle = subtitle

    -- Botão Fechar ("X" clássico vermelho com moldura)
    local closeBtn = CreateFrame("Button", nil, manager, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", manager, "TOPRIGHT", -4, -4)
    closeBtn:SetSize(26, 26)
    closeBtn:SetScript("OnClick", function()
        manager:Hide()
    end)

    -- =========================================================================
    -- INSET 1: PERSONAGENS VINCULADOS (Membros da mesma família)
    -- =========================================================================
    local inset1 = CreateFrame("Frame", nil, manager, template)
    inset1:SetPoint("TOPLEFT", manager, "TOPLEFT", 12, -46)
    inset1:SetPoint("RIGHT", manager, "RIGHT", -12, 0)
    inset1:SetHeight(188)
    if inset1.SetBackdrop then
        inset1:SetBackdrop(CONTAINER_BACKDROP)
        inset1:SetBackdropColor(PALETTE.INSET_BG[1], PALETTE.INSET_BG[2], PALETTE.INSET_BG[3], PALETTE.INSET_BG[4])
        inset1:SetBackdropBorderColor(PALETTE.INSET_BORDER[1], PALETTE.INSET_BORDER[2], PALETTE.INSET_BORDER[3], PALETTE.INSET_BORDER[4])
    end

    local sec1Title = inset1:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    sec1Title:SetPoint("TOPLEFT", inset1, "TOPLEFT", 10, -8)
    sec1Title:SetText(curL["MEMBER_ALT_MGR_LINKED_HEADER"])
    self._altManagerSec1Title = sec1Title

    local sep1 = inset1:CreateTexture(nil, "ARTWORK")
    sep1:SetPoint("TOPLEFT", inset1, "TOPLEFT", 8, -24)
    sep1:SetPoint("RIGHT", inset1, "RIGHT", -8, 0)
    sep1:SetHeight(1)
    sep1:SetColorTexture(PALETTE.SEPARATOR[1], PALETTE.SEPARATOR[2], PALETTE.SEPARATOR[3], PALETTE.SEPARATOR[4])

    local sec1Hint = inset1:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    sec1Hint:SetPoint("TOPLEFT", sep1, "BOTTOMLEFT", 2, -4)
    sec1Hint:SetText(curL["MEMBER_ALT_MGR_MAIN_HINT"])
    self._altManagerSec1Hint = sec1Hint

    -- Mensagem informativa caso não haja alts vinculados ainda
    local emptyNotice = inset1:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    emptyNotice:SetPoint("TOPLEFT", sec1Hint, "BOTTOMLEFT", 6, -18)
    emptyNotice:SetPoint("RIGHT", inset1, "RIGHT", -12, 0)
    emptyNotice:SetJustifyH("LEFT")
    emptyNotice:SetText(curL["MEMBER_ALT_MGR_EMPTY_NOTICE"])
    emptyNotice:Hide()
    self._familyEmptyNotice = emptyNotice

    -- Scrollbar lateral da lista de personagens vinculados (Família de Alts)
    local familyScrollBar = CreateFrame("Slider", "GM_AltFamilyScrollBar", inset1, "UIPanelScrollBarTemplate")
    familyScrollBar:SetPoint("TOPRIGHT", inset1, "TOPRIGHT", -4, -46)
    familyScrollBar:SetPoint("BOTTOMRIGHT", inset1, "BOTTOMRIGHT", -4, 8)
    familyScrollBar:SetWidth(16)
    familyScrollBar:SetScript("OnValueChanged", function(_, val)
        self._altFamilyOffset = math.floor(val)
        self:renderLinkedFamilyRows()
    end)
    familyScrollBar:SetMinMaxValues(0, 1)
    familyScrollBar:SetValueStep(1)
    familyScrollBar:Hide()

    local familyUpBtn = _G["GM_AltFamilyScrollBarScrollUpButton"] or (familyScrollBar and familyScrollBar.ScrollUpButton)
    if familyUpBtn then
        familyUpBtn:SetScript("OnClick", function()
            self:scrollAltFamily(1)
        end)
    end
    local familyDownBtn = _G["GM_AltFamilyScrollBarScrollDownButton"] or (familyScrollBar and familyScrollBar.ScrollDownButton)
    if familyDownBtn then
        familyDownBtn:SetScript("OnClick", function()
            self:scrollAltFamily(-1)
        end)
    end
    self._altFamilyScrollBar = familyScrollBar

    -- Suporte à roda do mouse no container da família de alts
    inset1:EnableMouseWheel(true)
    inset1:SetScript("OnMouseWheel", function(_, delta)
        self:scrollAltFamily(delta)
    end)

    -- Linhas da Família de Personagens Vinculados (5 visíveis com paginação por scroll)
    self._altFamilyRows = {}
    local numFamilyRows = 5
    local familyRowHeight = 22

    for i = 1, numFamilyRows do
        local row = CreateFrame("Frame", nil, inset1)
        row:SetHeight(familyRowHeight)
        row:SetPoint("TOPLEFT", sec1Hint, "BOTTOMLEFT", 0, -4 - (i - 1) * (familyRowHeight + 2))
        row:SetPoint("RIGHT", familyScrollBar, "LEFT", -4, 0)
        row:EnableMouseWheel(true)
        row:SetScript("OnMouseWheel", function(_, delta)
            self:scrollAltFamily(delta)
        end)

        -- Highlight suave ao passar o mouse
        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(row)
        hl:SetColorTexture(PALETTE.HIGHLIGHT_TINT[1], PALETTE.HIGHLIGHT_TINT[2], PALETTE.HIGHLIGHT_TINT[3], 0.08)

        -- Botão Main/Alt Tag [M] / [A]
        local mainBtn = CreateFrame("Button", nil, row, template)
        mainBtn:SetSize(22, 18)
        mainBtn:SetPoint("LEFT", row, "LEFT", 2, 0)
        if mainBtn.SetBackdrop then
            mainBtn:SetBackdrop({
                bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
                edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                tile = true, tileSize = 16, edgeSize = 10,
                insets = { left = 2, right = 2, top = 2, bottom = 2 }
            })
            mainBtn:SetBackdropColor(PALETTE.ALT_TAG_BG[1], PALETTE.ALT_TAG_BG[2], PALETTE.ALT_TAG_BG[3], PALETTE.ALT_TAG_BG[4])
            mainBtn:SetBackdropBorderColor(PALETTE.ALT_TAG_BORDER[1], PALETTE.ALT_TAG_BORDER[2], PALETTE.ALT_TAG_BORDER[3], PALETTE.ALT_TAG_BORDER[4])
        end

        local mainText = mainBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        mainText:SetPoint("CENTER", mainBtn, "CENTER", 0, 0)
        mainBtn.text = mainText

        mainBtn:SetScript("OnClick", function()
            if row.memberName then
                if row.isMain then
                    local cL = (_G.GM and _G.GM.L) or _G.L or L
                    print(string.format(cL["MEMBER_ALT_MGR_ALREADY_MAIN_FMT"] or "|cffffd200[GuildManager]|r %s is already the Main character of this family.",
                        row.memberName
                    ))
                else
                    self:setFamilyMain(row.memberName)
                end
            end
        end)

        mainBtn:SetScript("OnEnter", function(btn)
            if GameTooltip and row.memberName then
                local cL = (_G.GM and _G.GM.L) or _G.L or L
                GameTooltip:SetOwner(btn, "ANCHOR_TOPLEFT")
                if row.isMain then
                    GameTooltip:SetText(string.format(cL["MEMBER_ALT_MGR_MAIN_ROW_TT_FMT"] or "%s is currently the Main character of this family.", row.memberName))
                else
                    GameTooltip:SetText(string.format(cL["MEMBER_ALT_MGR_ALT_ROW_TT_FMT"] or "Click to promote %s as the Main character of this family.", row.memberName))
                end
                GameTooltip:Show()
            end
        end)
        mainBtn:SetScript("OnLeave", function()
            if GameTooltip then GameTooltip:Hide() end
        end)

        row.mainBtn = mainBtn

        -- Botão Desvincular [X]
        local unlinkBtn = CreateFrame("Button", nil, row, template)
        unlinkBtn:SetSize(18, 18)
        unlinkBtn:SetPoint("RIGHT", row, "RIGHT", -2, 0)
        if unlinkBtn.SetBackdrop then
            unlinkBtn:SetBackdrop({
                bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
                edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                tile = true, tileSize = 16, edgeSize = 8,
                insets = { left = 2, right = 2, top = 2, bottom = 2 }
            })
            unlinkBtn:SetBackdropColor(0.18, 0.06, 0.05, 0.90)
            unlinkBtn:SetBackdropBorderColor(0.65, 0.25, 0.20, 0.90)
        end

        local unlinkText = unlinkBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        unlinkText:SetPoint("CENTER", unlinkBtn, "CENTER", 0, 0)
        unlinkText:SetText("|cffff4444X|r")

        unlinkBtn:SetScript("OnClick", function()
            if row.memberName then
                self:unlinkAltFromCurrentFamily(row.memberName)
            end
        end)
        unlinkBtn:SetScript("OnEnter", function(btn)
            if unlinkBtn.SetBackdropBorderColor then
                unlinkBtn:SetBackdropBorderColor(1.0, 0.25, 0.25, 1.0)
            end
            if GameTooltip and row.memberName then
                local cL = (_G.GM and _G.GM.L) or _G.L or L
                GameTooltip:SetOwner(btn, "ANCHOR_TOPRIGHT")
                GameTooltip:SetText(string.format(cL["MEMBER_ALT_MGR_UNLINK_TT_FMT"] or "Unlink %s from this alt family.", row.memberName))
                GameTooltip:Show()
            end
        end)
        unlinkBtn:SetScript("OnLeave", function(btn)
            if unlinkBtn.SetBackdropBorderColor then
                unlinkBtn:SetBackdropBorderColor(0.55, 0.22, 0.18, 0.85)
            end
            if GameTooltip then GameTooltip:Hide() end
        end)

        row.unlinkBtn = unlinkBtn

        -- Nome do membro e rank/nível
        local nameText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        nameText:SetPoint("LEFT", mainBtn, "RIGHT", 6, 0)
        nameText:SetPoint("RIGHT", unlinkBtn, "LEFT", -4, 0)
        nameText:SetJustifyH("LEFT")
        row.nameText = nameText

        row:Hide()
        self._altFamilyRows[i] = row
    end

    -- =========================================================================
    -- INSET 2: VINCULAR NOVO ALT
    -- =========================================================================
    local inset2 = CreateFrame("Frame", nil, manager, template)
    inset2:SetPoint("TOPLEFT", inset1, "BOTTOMLEFT", 0, -8)
    inset2:SetPoint("RIGHT", manager, "RIGHT", -12, 0)
    inset2:SetHeight(218)
    if inset2.SetBackdrop then
        inset2:SetBackdrop(CONTAINER_BACKDROP)
        inset2:SetBackdropColor(PALETTE.INSET_BG[1], PALETTE.INSET_BG[2], PALETTE.INSET_BG[3], PALETTE.INSET_BG[4])
        inset2:SetBackdropBorderColor(PALETTE.INSET_BORDER[1], PALETTE.INSET_BORDER[2], PALETTE.INSET_BORDER[3], PALETTE.INSET_BORDER[4])
    end

    local sec2Title = inset2:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    sec2Title:SetPoint("TOPLEFT", inset2, "TOPLEFT", 10, -8)
    sec2Title:SetText(curL["MEMBER_ALT_MGR_LINK_NEW_HEADER"])
    self._altManagerSec2Title = sec2Title

    local sep2 = inset2:CreateTexture(nil, "ARTWORK")
    sep2:SetPoint("TOPLEFT", inset2, "TOPLEFT", 8, -24)
    sep2:SetPoint("RIGHT", inset2, "RIGHT", -8, 0)
    sep2:SetHeight(1)
    sep2:SetColorTexture(PALETTE.SEPARATOR[1], PALETTE.SEPARATOR[2], PALETTE.SEPARATOR[3], PALETTE.SEPARATOR[4])

    -- Campo de Busca de Membros
    local searchEB = CreateFrame("EditBox", nil, inset2, template)
    searchEB:SetPoint("TOPLEFT", sep2, "BOTTOMLEFT", 2, -4)
    searchEB:SetPoint("RIGHT", inset2, "RIGHT", -8, 0)
    searchEB:SetHeight(22)
    searchEB:SetFontObject("GameFontHighlightSmall")
    searchEB:SetAutoFocus(false)
    searchEB:SetTextInsets(6, 6, 1, 1)
    if searchEB.SetBackdrop then
        searchEB:SetBackdrop(SUB_CONTAINER_BACKDROP)
        searchEB:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], PALETTE.SUB_BOX_BG[4])
        searchEB:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], PALETTE.SUB_BOX_BORDER[4])
    end
    searchEB:SetScript("OnEditFocusGained", function(box)
        if box.SetBackdropBorderColor then
            box:SetBackdropBorderColor(PALETTE.FOCUS_BORDER[1], PALETTE.FOCUS_BORDER[2], PALETTE.FOCUS_BORDER[3], PALETTE.FOCUS_BORDER[4])
        end
        if box.SetBackdropColor then
            box:SetBackdropColor(PALETTE.FOCUS_BG[1], PALETTE.FOCUS_BG[2], PALETTE.FOCUS_BG[3], PALETTE.FOCUS_BG[4])
        end
    end)
    searchEB:SetScript("OnEditFocusLost", function(box)
        if box.SetBackdropBorderColor then
            box:SetBackdropBorderColor(PALETTE.SUB_BOX_BORDER[1], PALETTE.SUB_BOX_BORDER[2], PALETTE.SUB_BOX_BORDER[3], PALETTE.SUB_BOX_BORDER[4])
        end
        if box.SetBackdropColor then
            box:SetBackdropColor(PALETTE.SUB_BOX_BG[1], PALETTE.SUB_BOX_BG[2], PALETTE.SUB_BOX_BG[3], PALETTE.SUB_BOX_BG[4])
        end
    end)

    local searchHint = searchEB:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    searchHint:SetPoint("LEFT", searchEB, "LEFT", 8, 0)
    searchHint:SetText(curL["MEMBER_ALT_MGR_SEARCH_HINT"])
    searchEB.hint = searchHint

    searchEB:SetScript("OnTextChanged", function(box)
        local txt = box:GetText()
        if txt and txt ~= "" then
            searchHint:Hide()
        else
            searchHint:Show()
        end
        self:refreshAvailableAltsList(txt)
    end)
    searchEB:SetScript("OnEscapePressed", function(box)
        box:ClearFocus()
        manager:Hide()
    end)
    self._availableAltsSearchEB = searchEB

    -- Rolagem com a roda do mouse na janela
    manager:EnableMouseWheel(true)
    manager:SetScript("OnMouseWheel", function(_, delta)
        self:scrollAvailableAlts(delta)
    end)

    -- Scrollbar lateral da lista de disponíveis
    local scrollBar = CreateFrame("Slider", "GM_AvailableAltsScrollBar", inset2, "UIPanelScrollBarTemplate")
    scrollBar:SetPoint("TOPRIGHT", inset2, "TOPRIGHT", -4, -58)
    scrollBar:SetPoint("BOTTOMRIGHT", inset2, "BOTTOMRIGHT", -4, 8)
    scrollBar:SetWidth(16)
    scrollBar:SetScript("OnValueChanged", function(_, val)
        self._availableAltsOffset = math.floor(val)
        self:renderAvailableAltRows()
    end)
    scrollBar:SetMinMaxValues(0, 1)
    scrollBar:SetValueStep(1)

    local upBtn = _G["GM_AvailableAltsScrollBarScrollUpButton"] or (scrollBar and scrollBar.ScrollUpButton)
    if upBtn then
        upBtn:SetScript("OnClick", function()
            self:scrollAvailableAlts(1)
        end)
    end
    local downBtn = _G["GM_AvailableAltsScrollBarScrollDownButton"] or (scrollBar and scrollBar.ScrollDownButton)
    if downBtn then
        downBtn:SetScript("OnClick", function()
            self:scrollAvailableAlts(-1)
        end)
    end
    self._availableAltsScrollBar = scrollBar

    -- Linhas da Lista de Membros Disponíveis para Vincular (6 visíveis)
    self._availableAltRows = {}
    local numAvailableRows = 6
    local availableRowHeight = 22

    for i = 1, numAvailableRows do
        local row = CreateFrame("Frame", nil, inset2)
        row:SetHeight(availableRowHeight)
        row:SetPoint("TOPLEFT", searchEB, "BOTTOMLEFT", 0, -4 - (i - 1) * (availableRowHeight + 2))
        row:SetPoint("RIGHT", scrollBar, "LEFT", -4, 0)

        -- Highlight suave ao passar o mouse
        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(row)
        hl:SetColorTexture(PALETTE.HIGHLIGHT_TINT[1], PALETTE.HIGHLIGHT_TINT[2], PALETTE.HIGHLIGHT_TINT[3], 0.08)

        -- Botão Vincular [+ Vincular]
        local linkBtn = CreateFrame("Button", nil, row, template)
        linkBtn:SetSize(72, 18)
        linkBtn:SetPoint("RIGHT", row, "RIGHT", -2, 0)
        if linkBtn.SetBackdrop then
            linkBtn:SetBackdrop({
                bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
                edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                tile = true, tileSize = 16, edgeSize = 8,
                insets = { left = 2, right = 2, top = 2, bottom = 2 }
            })
            linkBtn:SetBackdropColor(0.08, 0.14, 0.06, 0.90)
            linkBtn:SetBackdropBorderColor(0.35, 0.65, 0.25, 0.85)
        end

        local linkBtnText = linkBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        linkBtnText:SetPoint("CENTER", linkBtn, "CENTER", 0, 0)
        linkBtnText:SetText(curL["MEMBER_ALT_MGR_LINK_BTN"])
        linkBtn.text = linkBtnText

        linkBtn:SetScript("OnClick", function(btn)
            if btn.memberName then
                self:linkAltToCurrentFamily(btn.memberName)
            end
        end)
        linkBtn:SetScript("OnEnter", function(btn)
            if linkBtn.SetBackdropBorderColor then
                linkBtn:SetBackdropBorderColor(0.45, 0.85, 0.35, 1.0)
            end
            if GameTooltip and btn.memberName then
                local cL = (_G.GM and _G.GM.L) or _G.L or L
                GameTooltip:SetOwner(btn, "ANCHOR_TOPRIGHT")
                GameTooltip:SetText(string.format(cL["MEMBER_ALT_MGR_LINK_TT_FMT"] or "Link %s as an Alt of this family.", btn.memberName))
                GameTooltip:Show()
            end
        end)
        linkBtn:SetScript("OnLeave", function(btn)
            if linkBtn.SetBackdropBorderColor then
                linkBtn:SetBackdropBorderColor(0.35, 0.55, 0.25, 0.85)
            end
            if GameTooltip then GameTooltip:Hide() end
        end)

        row.linkBtn = linkBtn

        -- Nome do membro disponível e detalhes
        local nameText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        nameText:SetPoint("LEFT", row, "LEFT", 4, 0)
        nameText:SetPoint("RIGHT", linkBtn, "LEFT", -4, 0)
        nameText:SetJustifyH("LEFT")
        row.nameText = nameText

        row:EnableMouseWheel(true)
        row:SetScript("OnMouseWheel", function(_, delta)
            self:scrollAvailableAlts(delta)
        end)

        row:Hide()
        self._availableAltRows[i] = row
    end
end

--- Abre ou fecha a janela de gerenciamento de alts vinculados (restrito a Oficiais ou Líder).
---@param triggerBtn table|nil
function MemberView:toggleAltManager(triggerBtn)
    if not self:canOfficerManageAlts() then
        if self._altManagerFrame and self._altManagerFrame:IsShown() then
            self._altManagerFrame:Hide()
        end
        self:showAltOfficerOnlyTooltip(triggerBtn or self._altsBtn)
        return
    end

    self:createAltManagerUI()
    if not self._altManagerFrame then
        return
    end

    if self._altManagerFrame:IsShown() then
        self._altManagerFrame:Hide()
    else
        self._altManagerFrame:ClearAllPoints()
        self._altManagerFrame:SetPoint("TOPLEFT", self._frame, "TOPRIGHT", 6, 0)

        if self._availableAltsSearchEB then
            self._availableAltsSearchEB:SetText("")
        end
        self._altFamilyOffset = 0
        self._availableAltsOffset = 0
        self:refreshAltManager()
        self._altManagerFrame:Show()
    end
end

--- Atualiza todos os dados e listas da janela de gerenciamento de alts.
function MemberView:refreshAltManager()
    if not self._altManagerFrame or not self._currentMember then
        return
    end

    if self._altManagerSubtitle then
        local curL = (_G.GM and _G.GM.L) or _G.L or L
        local coloredName = self:formatColoredMemberName(self._currentMember:getName())
        self._altManagerSubtitle:SetText(string.format(curL["MEMBER_ALT_MGR_SUBTITLE_FMT"], coloredName))
    end

    self:renderLinkedFamilyRows()
    local searchTxt = self._availableAltsSearchEB and self._availableAltsSearchEB:GetText() or ""
    self:refreshAvailableAltsList(searchTxt)
end

--- Renderiza a lista de personagens que pertencem à família de alts atual.
function MemberView:renderLinkedFamilyRows()
    if not self._currentMember then
        return
    end

    local memberService = _G.GM and _G.GM.memberService
    local family = {}
    if memberService then
        family = memberService:getAltFamily(self._currentMember)
    else
        table.insert(family, self._currentMember)
    end

    self._altFamilyList = family

    local numRows = #(self._altFamilyRows or {})
    local maxOffset = math.max(0, #family - numRows)
    local offset = self._altFamilyOffset or 0
    if offset > maxOffset then
        offset = maxOffset
        self._altFamilyOffset = offset
    end

    if self._altFamilyScrollBar then
        self._altFamilyScrollBar:SetMinMaxValues(0, maxOffset)
        local curVal = math.floor(self._altFamilyScrollBar:GetValue() or 0)
        if curVal ~= offset then
            self._altFamilyScrollBar:SetValue(offset)
        end
        if maxOffset > 0 then
            self._altFamilyScrollBar:Show()
        else
            self._altFamilyScrollBar:Hide()
        end
    end

    local currentNameLower = (self._currentMember:getName() or ""):lower()

    for i, row in ipairs(self._altFamilyRows) do
        local index = offset + i
        local m = family[index]
        if m then
            local mName = m:getName()
            local isThisMemberCurrent = (mName:lower() == currentNameLower)
            local isThisMain = m:isMain()

            row.memberName = mName
            row.isMain = isThisMain

            -- Atualiza visual da tag M / A
            if isThisMain then
                row.mainBtn.text:SetText("|cffffd200M|r")
                if row.mainBtn.SetBackdropColor then
                    row.mainBtn:SetBackdropColor(PALETTE.MAIN_TAG_BG[1], PALETTE.MAIN_TAG_BG[2], PALETTE.MAIN_TAG_BG[3], PALETTE.MAIN_TAG_BG[4])
                    row.mainBtn:SetBackdropBorderColor(PALETTE.MAIN_TAG_BORDER[1], PALETTE.MAIN_TAG_BORDER[2], PALETTE.MAIN_TAG_BORDER[3], PALETTE.MAIN_TAG_BORDER[4])
                end
            else
                row.mainBtn.text:SetText("|cffffffffA|r")
                if row.mainBtn.SetBackdropColor then
                    row.mainBtn:SetBackdropColor(PALETTE.ALT_TAG_BG[1], PALETTE.ALT_TAG_BG[2], PALETTE.ALT_TAG_BG[3], PALETTE.ALT_TAG_BG[4])
                    row.mainBtn:SetBackdropBorderColor(PALETTE.ALT_TAG_BORDER[1], PALETTE.ALT_TAG_BORDER[2], PALETTE.ALT_TAG_BORDER[3], PALETTE.ALT_TAG_BORDER[4])
                end
            end

            -- Nome colorido por classe + detalhes de nível e cargo
            local curL = (_G.GM and _G.GM.L) or _G.L or L
            local lvlPrefix = curL["MEMBER_ALT_MGR_LVL_PREFIX"] or "Nv"
            local coloredName = self:formatColoredMemberName(mName)
            local lvl = m.getLevel and m:getLevel() or 0
            local rank = m.getRankName and m:getRankName() or ""
            local details = ""
            if lvl > 0 and rank ~= "" then
                details = string.format(" |cff888888(%s %d • %s)|r", lvlPrefix, lvl, rank)
            elseif lvl > 0 then
                details = string.format(" |cff888888(%s %d)|r", lvlPrefix, lvl)
            end
            if isThisMemberCurrent then
                details = details .. " " .. curL["MEMBER_ALT_MGR_CURRENT_TAG"]
            end
            row.nameText:SetText(coloredName .. details)

            -- Botão desvincular: visível para todos exceto o membro atual da janela
            if isThisMemberCurrent then
                row.unlinkBtn:Hide()
            else
                row.unlinkBtn:Show()
            end

            row:Show()
        else
            row.memberName = nil
            row:Hide()
        end
    end

    if #family <= 1 then
        if self._familyEmptyNotice then
            self._familyEmptyNotice:Show()
        end
    else
        if self._familyEmptyNotice then
            self._familyEmptyNotice:Hide()
        end
    end
end

--- Atualiza a lista filtrada de membros disponíveis para vincular como alts.
---@param filterText string|nil
function MemberView:refreshAvailableAltsList(filterText)
    local query = filterText and filterText:lower():match("^%s*(.-)%s*$") or ""

    -- 1. Cria mapa com todos os membros já pertencentes à família para excluí-los da busca
    local familyNamesMap = {}
    if self._currentMember then
        local memberService = _G.GM and _G.GM.memberService
        local family = memberService and memberService.getAltFamily and memberService:getAltFamily(self._currentMember) or {}
        for _, m in ipairs(family) do
            familyNamesMap[(m:getName() or ""):lower()] = true
        end
        familyNamesMap[(self._currentMember:getName() or ""):lower()] = true
    end

    -- 2. Coleta todos os membros da guilda através do provedor
    local guildMembers = {}
    if self._guildMembersProvider then
        guildMembers = self._guildMembersProvider()
    end

    -- Fallback: busca diretamente no Roster da Blizzard caso o provider esteja vazio
    if #guildMembers == 0 and GetNumGuildMembers then
        local num = GetNumGuildMembers() or 0
        for i = 1, num do
            local gName, gRank, _, gLevel, _, _, _, _, _, _, gClass = GetGuildRosterInfo(i)
            if gName then
                local clean = gName:match("^[^-]+") or gName
                clean = clean:match("^%s*(.-)%s*$") or clean
                table.insert(guildMembers, {
                    name = clean,
                    displayName = clean,
                    level = gLevel or 1,
                    rankName = gRank or "",
                    class = gClass,
                })
            end
        end
    end

    local filtered = {}
    local seen = {}

    for _, gm in ipairs(guildMembers) do
        local rawName = type(gm.getName) == "function" and gm:getName() or gm.name
        if rawName and rawName ~= "" then
            local clean = rawName:match("^[^-]+") or rawName
            clean = clean:match("^%s*(.-)%s*$") or clean
            local cleanLower = clean:lower()

            if not familyNamesMap[cleanLower] and not seen[cleanLower] then
                seen[cleanLower] = true

                if query == "" or cleanLower:find(query, 1, true) then
                    local lvl = type(gm.getLevel) == "function" and gm:getLevel() or gm.level or 1
                    local rnk = type(gm.getRankName) == "function" and gm:getRankName() or gm.rankName or ""
                    local cls = type(gm.getClass) == "function" and gm:getClass() or gm.class or ""
                    table.insert(filtered, {
                        name = clean,
                        level = lvl,
                        rankName = rnk,
                        class = cls,
                    })
                end
            end
        end
    end

    table.sort(filtered, function(a, b)
        return (a.name or "") < (b.name or "")
    end)

    self._availableAltsFilteredList = filtered

    local numRows = #(self._availableAltRows or {})
    local maxOffset = math.max(0, #filtered - numRows)
    if (self._availableAltsOffset or 0) > maxOffset then
        self._availableAltsOffset = maxOffset
    end

    if self._availableAltsScrollBar then
        self._availableAltsScrollBar:SetMinMaxValues(0, maxOffset)
        self._availableAltsScrollBar:SetValue(self._availableAltsOffset or 0)
    end

    self:renderAvailableAltRows()
end

--- Renderiza as linhas visíveis da lista de membros disponíveis.
function MemberView:renderAvailableAltRows()
    local offset = self._availableAltsOffset or 0
    local items = self._availableAltsFilteredList or {}
    local curL = (_G.GM and _G.GM.L) or _G.L or L
    local lvlPrefix = curL["MEMBER_ALT_MGR_LVL_PREFIX"] or "Nv"

    for i, row in ipairs(self._availableAltRows) do
        local index = offset + i
        local item = items[index]
        if item then
            row.itemData = item
            local coloredName = self:formatColoredMemberName(item.name)
            local details = ""
            if item.level and item.level > 0 and item.rankName and item.rankName ~= "" then
                details = string.format(" |cff888888(%s %d • %s)|r", lvlPrefix, item.level, item.rankName)
            elseif item.level and item.level > 0 then
                details = string.format(" |cff888888(%s %d)|r", lvlPrefix, item.level)
            end
            row.nameText:SetText(coloredName .. details)
            row.linkBtn.memberName = item.name
            row:Show()
        else
            row.itemData = nil
            row.nameText:SetText("")
            row:Hide()
        end
    end
end

--- Realiza a rolagem da lista de personagens vinculados (família de alts).
---@param delta number
function MemberView:scrollAltFamily(delta)
    local items = self._altFamilyList or {}
    local numRows = #(self._altFamilyRows or {})
    local maxOffset = math.max(0, #items - numRows)
    if maxOffset <= 0 then
        return
    end

    local newOffset = (self._altFamilyOffset or 0) - delta
    if newOffset < 0 then newOffset = 0 end
    if newOffset > maxOffset then newOffset = maxOffset end

    if newOffset ~= self._altFamilyOffset then
        self._altFamilyOffset = newOffset
        if self._altFamilyScrollBar then
            self._altFamilyScrollBar:SetValue(newOffset)
        end
        self:renderLinkedFamilyRows()
    end
end

--- Realiza a rolagem da lista de membros disponíveis para vincular.
---@param delta number
function MemberView:scrollAvailableAlts(delta)
    local items = self._availableAltsFilteredList or {}
    local numRows = #(self._availableAltRows or {})
    local maxOffset = math.max(0, #items - numRows)
    if maxOffset <= 0 then
        return
    end

    local newOffset = (self._availableAltsOffset or 0) - delta
    if newOffset < 0 then newOffset = 0 end
    if newOffset > maxOffset then newOffset = maxOffset end

    self._availableAltsOffset = newOffset
    if self._availableAltsScrollBar then
        self._availableAltsScrollBar:SetValue(newOffset)
    end
    self:renderAvailableAltRows()
end

--- Vincula um novo personagem à família de alts do membro atual.
--- Garante a regra de negócio: mantém o Main atual e adiciona o novo como Alt.
---@param targetName string
function MemberView:linkAltToCurrentFamily(targetName)
    if not self:canOfficerManageAlts() then
        self:showAltOfficerOnlyTooltip(self._altsBtn)
        return
    end
    if not self._currentMember or not targetName or targetName == "" then
        return
    end

    local curL = (_G.GM and _G.GM.L) or _G.L or L
    local memberService = _G.GM and _G.GM.memberService
    if not memberService then
        print(curL["MEMBER_ALT_MGR_ERR_SERVICE"])
        return
    end

    local family = memberService:getAltFamily(self._currentMember)
    local familyNames = {}
    local currentMainName = ""

    for _, m in ipairs(family) do
        table.insert(familyNames, m:getName())
        if m:isMain() then
            currentMainName = m:getName()
        end
    end

    if currentMainName == "" then
        currentMainName = self._currentMember:getName()
    end

    table.insert(familyNames, targetName)

    -- Sincroniza garantindo unicidade do Main: apenas currentMainName é Main, todos os outros são Alts
    memberService:syncAltFamily(familyNames, currentMainName)

    local refreshed = memberService:getMember(self._currentMember:getName())
    if refreshed then
        self._currentMember = refreshed
    end

    self:updateMainTagVisual(self._currentMember:isMain())
    self:updateAltsVisual()
    self:refreshAltManager()

    print(string.format(curL["MEMBER_ALT_MGR_LINKED_MSG_FMT"],
        self:formatColoredMemberName(targetName),
        self:formatColoredMemberName(currentMainName)
    ))
end

--- Define um personagem da família como o Main ÚNICO, transformando automaticamente todos os outros em Alts.
---@param targetName string
function MemberView:setFamilyMain(targetName)
    if not self:canOfficerManageAlts() then
        self:showAltOfficerOnlyTooltip(self._altsBtn)
        return
    end
    if not self._currentMember or not targetName or targetName == "" then
        return
    end

    local memberService = _G.GM and _G.GM.memberService
    if not memberService then
        return
    end

    local family = memberService:getAltFamily(self._currentMember)
    local familyNames = {}
    for _, m in ipairs(family) do
        table.insert(familyNames, m:getName())
    end

    -- Sincroniza a família inteira: targetName torna-se o único Main, todos os outros tornam-se Alts
    memberService:syncAltFamily(familyNames, targetName)

    local refreshed = memberService:getMember(self._currentMember:getName())
    if refreshed then
        self._currentMember = refreshed
    end

    self:updateMainTagVisual(self._currentMember:isMain())
    self:updateAltsVisual()
    self:refreshAltManager()

    local curL = (_G.GM and _G.GM.L) or _G.L or L
    print(string.format(curL["MEMBER_ALT_MGR_NEW_MAIN_MSG_FMT"],
        self:formatColoredMemberName(targetName)
    ))
end

--- Desvincula um personagem da família de alts atual.
---@param targetName string
function MemberView:unlinkAltFromCurrentFamily(targetName)
    if not self:canOfficerManageAlts() then
        self:showAltOfficerOnlyTooltip(self._altsBtn)
        return
    end
    if not self._currentMember or not targetName or targetName == "" then
        return
    end

    local memberService = _G.GM and _G.GM.memberService
    if not memberService then
        return
    end

    memberService:unlinkAltFromFamily(self._currentMember, targetName)

    local refreshed = memberService:getMember(self._currentMember:getName())
    if refreshed then
        self._currentMember = refreshed
    end

    self:updateMainTagVisual(self._currentMember:isMain())
    self:updateAltsVisual()
    self:refreshAltManager()

    local curL = (_G.GM and _G.GM.L) or _G.L or L
    print(string.format(curL["MEMBER_ALT_MGR_UNLINKED_MSG_FMT"],
        self:formatColoredMemberName(targetName)
    ))
end

--- Retorna a referência do Frame raiz.
---@return table
function MemberView:getFrame()
    return self._frame
end

-- Função global para compatibilidade com inicializações funcionais
function memberView()
    return MemberView:new()
end


local function getLocalizedProfName(profKey, fallbackName)
    if not profKey or profKey == "" then return fallbackName or "" end
    local isEn = (_G.GM and _G.GM.GetLocale and _G.GM.GetLocale() == "enUS") or (not (_G.GM and _G.GM.GetLocale) and GetLocale and GetLocale() ~= "ptBR")
    local uKey = tostring(profKey):upper()
    local dict = isEn and PROF_NAMES_LOCALIZED.enUS or PROF_NAMES_LOCALIZED.ptBR
    if dict and dict[uKey] then
        return dict[uKey]
    end
    return fallbackName or profKey
end

--- Exibe tooltip rica detalhando as profissões e receitas do membro atual.
---@param anchor table
function MemberView:showProfessionsTooltip(anchor)
    if not GameTooltip or not self._currentMember then return end
    GameTooltip:SetOwner(anchor, "ANCHOR_TOP")
    local isEn = (_G.GM and _G.GM.GetLocale and _G.GM.GetLocale() == "enUS") or (not (_G.GM and _G.GM.GetLocale) and GetLocale and GetLocale() ~= "ptBR")
    GameTooltip:AddLine(isEn and "|cffffd200Character Professions|r" or "|cffffd200Profissões do Personagem|r", 1, 0.82, 0)

    local profs = self._currentMember.getProfessions and self._currentMember:getProfessions()
    local hasAny = false
    if type(profs) == "table" then
        local seen = {}
        for _, pKey in ipairs(PROF_ORDER) do
            local pData = profs[pKey] or profs[pKey:lower()] or profs[pKey:sub(1,1):upper() .. pKey:sub(2):lower()]
            if pData and ((pData.rank and pData.rank > 0) or (pData.recipes and next(pData.recipes))) then
                hasAny = true
                seen[pKey:upper()] = true
                local pName = getLocalizedProfName(pKey, pData.name)
                local rk = pData.rank or 0
                local mx = pData.maxRank or 300
                local recCount = 0
                if type(pData.recipes) == "table" then
                    for _ in pairs(pData.recipes) do recCount = recCount + 1 end
                end
                if recCount > 0 then
                    local recLabel = isEn and "recipes" or "receitas"
                    GameTooltip:AddLine(string.format("• |cffffffff%s:|r |cff00ff00%d/%d|r |cffaaaaaa(%d %s)|r", pName, rk, mx, recCount, recLabel), 0.9, 0.9, 0.9)
                else
                    GameTooltip:AddLine(string.format("• |cffffffff%s:|r |cff00ff00%d/%d|r", pName, rk, mx), 0.9, 0.9, 0.9)
                end
            end
        end
        for pKey, pData in pairs(profs) do
            local uKey = tostring(pKey):upper()
            if not seen[uKey] and type(pData) == "table" and ((pData.rank and pData.rank > 0) or (pData.recipes and next(pData.recipes))) then
                hasAny = true
                seen[uKey] = true
                local pName = getLocalizedProfName(pKey, pData.name)
                local rk = pData.rank or 0
                local mx = pData.maxRank or 300
                GameTooltip:AddLine(string.format("• |cffffffff%s:|r |cff00ff00%d/%d|r", pName, rk, mx), 0.9, 0.9, 0.9)
            end
        end
    end
    if not hasAny then
        GameTooltip:AddLine(isEn and "|cff888888No professions recorded for this character.|r" or "|cff888888Nenhuma profissão registrada para este personagem.|r", 0.7, 0.7, 0.7)
    end
    GameTooltip:Show()
end

--- Atualiza as informações visuais das profissões do membro exibido.
---@param member Member
function MemberView:updateProfessionsVisual(member)
    if not self._prof1Label or not self._prof1Val then return end

    local isEn = (_G.GM and _G.GM.GetLocale and _G.GM.GetLocale() == "enUS") or (not (_G.GM and _G.GM.GetLocale) and GetLocale and GetLocale() ~= "ptBR")
    local curL = (_G.GM and _G.GM.L) or _G.L or L

    if not member or not member.getProfessions then
        self._prof1Label:SetText("|cffffd200" .. (curL["MEMBER_PROFESSION"] or "Profissão:") .. "|r")
        self._prof1Val:SetText("|cff888888" .. (curL["MEMBER_NO_PROFESSIONS"] or "(Nenhuma)") .. "|r")
        if self._prof2Label then self._prof2Label:Hide() end
        if self._prof2Val then self._prof2Val:Hide() end
        return
    end

    local profs = member:getProfessions()
    local primaryList = {}
    local secondaryList = {}
    local seen = {}

    if type(profs) == "table" then
        -- 1. Coleta prioritariamente as 9 Profissões Primárias (Fabricação + Coleta)
        for _, pKey in ipairs(PRIMARY_PROF_ORDER) do
            local pData = profs[pKey] or profs[pKey:lower()] or profs[pKey:sub(1,1):upper() .. pKey:sub(2):lower()]
            local rank = (pData and tonumber(pData.rank)) or 0
            if pData and rank > 0 then
                seen[pKey:upper()] = true
                local pName = getLocalizedProfName(pKey, pData.name)
                local uTs = tonumber(pData.updatedAt) or 0
                table.insert(primaryList, { key = pKey:upper(), name = pName, rank = rank, maxRank = pData.maxRank or 300, updatedAt = uTs })
            end
        end

        -- 2. Qualquer outra profissão primária não capturada
        for pKey, pData in pairs(profs) do
            local uKey = tostring(pKey):upper()
            local rank = (type(pData) == "table" and tonumber(pData.rank)) or 0
            if not seen[uKey] and rank > 0 then
                local isSec = false
                for _, sKey in ipairs(SECONDARY_PROF_ORDER) do
                    if sKey == uKey then isSec = true break end
                end
                if not isSec then
                    seen[uKey] = true
                    local pName = getLocalizedProfName(pKey, pData.name)
                    local uTs = tonumber(pData.updatedAt) or 0
                    table.insert(primaryList, { key = uKey, name = pName, rank = rank, maxRank = pData.maxRank or 300, updatedAt = uTs })
                end
            end
        end

        -- Em WoW Classic, um personagem possui no MÁXIMO 2 profissões primárias!
        -- Se houver mais de 2 salvas no banco (ex: profissão antiga desaprendida e substituída),
        -- ordena pelas mais recentemente atualizadas e remove as obsoletas!
        if #primaryList > 2 then
            table.sort(primaryList, function(a, b) return (a.updatedAt or 0) > (b.updatedAt or 0) end)
            for i = 3, #primaryList do
                if member.removeProfession then
                    member:removeProfession(primaryList[i].key)
                end
                primaryList[i] = nil
            end
        end

        -- 3. Coleta as Profissões Secundárias (Culinária, Primeiros Socorros, Pescaria)
        for _, pKey in ipairs(SECONDARY_PROF_ORDER) do
            local pData = profs[pKey] or profs[pKey:lower()] or profs[pKey:sub(1,1):upper() .. pKey:sub(2):lower()]
            local rank = (pData and tonumber(pData.rank)) or 0
            if pData and rank > 0 then
                local pName = getLocalizedProfName(pKey, pData.name)
                table.insert(secondaryList, { key = pKey:upper(), name = pName, rank = rank, maxRank = pData.maxRank or 300 })
            end
        end
    end

    -- Preenche a lista com as profissões primárias ativas (as duas profissões do personagem)
    local list = {}
    for _, p in ipairs(primaryList) do
        table.insert(list, p)
        if #list == 2 then break end
    end
    -- Apenas se o membro tiver menos de 2 primárias ativas, completa com secundárias para exibir se houver
    if #list < 2 then
        for _, p in ipairs(secondaryList) do
            table.insert(list, p)
            if #list == 2 then break end
        end
    end

    if #list == 0 then
        self._prof1Label:SetText("|cffffd200" .. (curL["MEMBER_PROFESSION"] or "Profissão:") .. "|r")
        self._prof1Val:SetText("|cff888888" .. (curL["MEMBER_NO_PROFESSIONS"] or "(Nenhuma)") .. "|r")
        if self._prof2Label then self._prof2Label:Hide() end
        if self._prof2Val then self._prof2Val:Hide() end
    elseif #list == 1 then
        local p = list[1]
        self._prof1Label:SetText("|cffffd200" .. (curL["MEMBER_PROFESSION"] or "Profissão:") .. "|r")
        self._prof1Val:SetText(string.format("|cffffffff%s|r |cff00ff00(%d/%d)|r", p.name, p.rank, p.maxRank))
        if self._prof2Label then self._prof2Label:Hide() end
        if self._prof2Val then self._prof2Val:Hide() end
    else
        local p1 = list[1]
        local p2 = list[2]
        self._prof1Label:SetText("|cffffd200" .. (curL["MEMBER_PROF_1"] or (isEn and "Prof. 1:" or "Profissão 1:")) .. "|r")
        self._prof1Val:SetText(string.format("|cffffffff%s|r |cff00ff00(%d/%d)|r", p1.name, p1.rank, p1.maxRank))
        if self._prof2Label then
            self._prof2Label:SetText("|cffffd200" .. (curL["MEMBER_PROF_2"] or (isEn and "Prof. 2:" or "Profissão 2:")) .. "|r")
            self._prof2Label:Show()
        end
        if self._prof2Val then
            self._prof2Val:SetText(string.format("|cffffffff%s|r |cff00ff00(%d/%d)|r", p2.name, p2.rank, p2.maxRank))
            self._prof2Val:Show()
        end
    end
end

