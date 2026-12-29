---@class DungeonService
---@field private _db table
---@field private _memberService MemberService|nil
---@field private _guildRosterService GuildRosterService|nil
---@field private _syncService SyncService|nil
---@field private _listeners table
DungeonService = {}
DungeonService.__index = DungeonService

local MAX_DUNGEON_RUNS = 2000
local DEDUPE_WINDOW_SECONDS = 300 -- 5 minutos para deduplicar a mesma kill reportada por vários membros do grupo
local MIN_GUILD_MEMBERS = 3       -- Jogador + pelo menos outros 2 membros da guilda

local function compareEmpty(v)
    return v == ""
end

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

local function getCurL()
    return (_G.GM and _G.GM.L) or _G.L or {}
end

local function isPtBR()
    local lang = _G.GM and _G.GM.CURRENT_LANG
    if lang then return lang == "ptBR" end
    if GetLocale then return GetLocale() == "ptBR" end
    return false
end

local function getCurrentTimestamp()
    if GetServerTime then
        local ok, ts = pcall(GetServerTime)
        if ok and ts and ts > 0 then return ts end
    end
    return time and time() or 0
end

local function formatIsoDate(ts)
    if not ts or ts <= 0 or not date then return "" end
    local ok, s = pcall(date, "%Y-%m-%d", ts)
    return ok and s or ""
end

local function cleanCharName(name)
    if not name or type(name) ~= "string" then return "" end
    local s = name:gsub("%s*%-.+$", "")
    return s:match("^%s*(.-)%s*$") or ""
end

local function canSendAddonMessageNow()
    if InCombatLockdown and InCombatLockdown() then return false end
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
        return false
    end
    return true
end

local function normalizeBossName(name)
    if not name or type(name) ~= "string" then return "" end
    local s = name:lower()
    -- Remove acentos comuns UTF-8 (PT-BR)
    s = s:gsub("á", "a"):gsub("à", "a"):gsub("â", "a"):gsub("ã", "a")
    s = s:gsub("é", "e"):gsub("ê", "e")
    s = s:gsub("í", "i")
    s = s:gsub("ó", "o"):gsub("ô", "o"):gsub("õ", "o")
    s = s:gsub("ú", "u"):gsub("ç", "c")
    s = s:gsub("Á", "a"):gsub("À", "a"):gsub("Â", "a"):gsub("Ã", "a")
    s = s:gsub("É", "e"):gsub("Ê", "e")
    s = s:gsub("Í", "i")
    s = s:gsub("Ó", "o"):gsub("Ô", "o"):gsub("Õ", "o")
    s = s:gsub("Ú", "u"):gsub("Ç", "c")
    -- Remove pontuação leve e normaliza espaços
    s = s:gsub("[,%.%-]", " ")
    s = s:gsub("%s+", " ")
    return s:match("^%s*(.-)%s*$") or ""
end

local function extractNpcIdFromGuid(guid)
    if type(guid) ~= "string" or guid == "" then return nil end
    local unitType, _, _, _, _, npcIdStr = strsplit("-", guid)
    if unitType == "Creature" or unitType == "Vehicle" then
        return tonumber(npcIdStr)
    end
    return nil
end

-- =========================================================================
-- CATÁLOGO DE ÚLTIMOS CHEFES DE TODAS AS MASMORRAS DO WOW FOREVER
-- (9 Masmorras Exclusivas do WoW Forever + 26 Masmorras/Alas Clássicas)
-- =========================================================================
local FINAL_BOSS_CATALOG = {
    -- ---- 9 Novas Masmorras do WoW Forever ----
    {
        key = "hall_of_thanes",
        dungeonEN = "Hall of Thanes",
        dungeonPT = "Salão dos Thanes",
        bossEN = "Durgen Dirgehammer",
        bossPT = "Durgen Dirgehammer",
        npcIds = {},
        names = { "durgen dirgehammer", "durgen martelo funebre" },
    },
    {
        key = "ruins_of_lordaeron",
        dungeonEN = "Ruins of Lordaeron",
        dungeonPT = "Ruínas de Lordaeron",
        bossEN = "Rath'mael",
        bossPT = "Rath'mael",
        npcIds = {},
        names = { "rath'mael", "rathmael" },
    },
    {
        key = "excavation_site",
        dungeonEN = "Excavation Site: Wetlands",
        dungeonPT = "Sítio de Escavação",
        bossEN = "Relic Guardian",
        bossPT = "Relic Guardian",
        npcIds = {},
        names = { "relic guardian", "guardiao da reliquia" },
    },
    {
        key = "city_of_dalaran",
        dungeonEN = "City of Dalaran",
        dungeonPT = "Cidade de Dalaran",
        bossEN = "Shade of the Archmage",
        bossPT = "Shade of the Archmage",
        npcIds = {},
        names = { "shade of the archmage", "vulto do arquimago", "sombra do arquimago" },
    },
    {
        key = "drowned_city",
        dungeonEN = "The Drowned City",
        dungeonPT = "A Cidade Afogada",
        bossEN = "Min'loth the Serpent",
        bossPT = "Min'loth the Serpent",
        npcIds = {},
        names = { "min'loth the serpent", "min'loth", "minloth the serpent", "minloth", "min'loth a serpente" },
    },
    {
        key = "kroldok_stronghold",
        dungeonEN = "Krol'dok Stronghold",
        dungeonPT = "Fortaleza de Krol'Dok",
        bossEN = "Overlord Mugg",
        bossPT = "Overlord Mugg",
        npcIds = {},
        names = { "overlord mugg", "lorde supremo mugg", "soberano mugg" },
    },
    {
        key = "alcaz_prison",
        dungeonEN = "Alcaz Prison",
        dungeonPT = "Prisão de Alcaz",
        bossEN = "Blazeroar",
        bossPT = "Blazeroar",
        npcIds = {},
        names = { "blazeroar", "rugido flamejante" },
    },
    {
        key = "blackmaw_hold",
        dungeonEN = "Blackmaw Hold",
        dungeonPT = "Gruta Bocanera",
        bossEN = "Varrox Bleakhoof",
        bossPT = "Varrox Bleakhoof",
        npcIds = {},
        names = { "varrox bleakhoof", "varrox" },
    },
    {
        key = "shapers_terrace",
        dungeonEN = "Shaper's Terrace",
        dungeonPT = "Terraço do Moldador",
        bossEN = "Nanaya",
        bossPT = "Nanaya",
        npcIds = {},
        names = { "nanaya" },
    },

    -- ---- Masmorras Clássicas ----
    {
        key = "ragefire_chasm",
        dungeonEN = "Ragefire Chasm",
        dungeonPT = "Cavernas Ígneas",
        bossEN = "Bazzalan",
        bossPT = "Bazzalan",
        npcIds = { 11519 },
        names = { "bazzalan" },
    },
    {
        key = "wailing_caverns",
        dungeonEN = "Wailing Caverns",
        dungeonPT = "Caverna Ululante",
        bossEN = "Mutanus the Devourer",
        bossPT = "Mutanus, o Devorador",
        npcIds = { 3654 },
        names = { "mutanus the devourer", "mutanus o devorador" },
    },
    {
        key = "deadmines",
        dungeonEN = "The Deadmines",
        dungeonPT = "Minas Mortas",
        bossEN = "Edwin VanCleef",
        bossPT = "Edwin VanCleef",
        npcIds = { 639 },
        names = { "edwin vancleef" },
    },
    {
        key = "shadowfang_keep",
        dungeonEN = "Shadowfang Keep",
        dungeonPT = "Bastilha da Presa Negra",
        bossEN = "Archmage Arugal",
        bossPT = "Arquimago Arugal",
        npcIds = { 4275 },
        names = { "archmage arugal", "arquimago arugal" },
    },
    {
        key = "stockade",
        dungeonEN = "The Stockade",
        dungeonPT = "O Cárcere",
        bossEN = "Bazil Thredd",
        bossPT = "Bazil Thredd",
        npcIds = { 1716 },
        names = { "bazil thredd" },
    },
    {
        key = "blackfathom_deeps",
        dungeonEN = "Blackfathom Deeps",
        dungeonPT = "Profundezas Negras",
        bossEN = "Aku'mai",
        bossPT = "Aku'mai",
        npcIds = { 4829 },
        names = { "aku'mai", "akumai" },
    },
    {
        key = "gnomeregan",
        dungeonEN = "Gnomeregan",
        dungeonPT = "Gnomeregan",
        bossEN = "Mekgineer Thermaplugg",
        bossPT = "Mekgenheiro Termaplugue",
        npcIds = { 7800 },
        names = { "mekgineer thermaplugg", "mekgenheiro termaplugue" },
    },
    {
        key = "razorfen_kraul",
        dungeonEN = "Razorfen Kraul",
        dungeonPT = "Urzal dos Tuscos",
        bossEN = "Charlga Razorflank",
        bossPT = "Charlga Flancoafiado",
        npcIds = { 4421 },
        names = { "charlga razorflank", "charlga flancoafiado" },
    },
    {
        key = "sm_graveyard",
        dungeonEN = "Scarlet Monastery: Graveyard",
        dungeonPT = "Monastério Escarlate: Cemitério",
        bossEN = "Bloodmage Thalnos",
        bossPT = "Mago Sangrento Thalnos",
        npcIds = { 4543 },
        names = { "bloodmage thalnos", "mago sangrento thalnos" },
    },
    {
        key = "sm_library",
        dungeonEN = "Scarlet Monastery: Library",
        dungeonPT = "Monastério Escarlate: Biblioteca",
        bossEN = "Arcanist Doan",
        bossPT = "Arcanista Doan",
        npcIds = { 6487 },
        names = { "arcanist doan", "arcanista doan" },
    },
    {
        key = "sm_armory",
        dungeonEN = "Scarlet Monastery: Armory",
        dungeonPT = "Monastério Escarlate: Arsenal",
        bossEN = "Herod",
        bossPT = "Herod",
        npcIds = { 3975 },
        names = { "herod" },
    },
    {
        key = "sm_cathedral",
        dungeonEN = "Scarlet Monastery: Cathedral",
        dungeonPT = "Monastério Escarlate: Catedral",
        bossEN = "High Inquisitor Whitemane",
        bossPT = "Alta-Inquisidora Cristalba",
        npcIds = { 3977 },
        names = { "high inquisitor whitemane", "alta inquisidora cristalba" },
    },
    {
        key = "razorfen_downs",
        dungeonEN = "Razorfen Downs",
        dungeonPT = "Urzal dos Mortos",
        bossEN = "Amnennar the Coldbringer",
        bossPT = "Amnennar, o Arauto do Frio",
        npcIds = { 7358 },
        names = { "amnennar the coldbringer", "amnennar o arauto do frio" },
    },
    {
        key = "uldaman",
        dungeonEN = "Uldaman",
        dungeonPT = "Uldaman",
        bossEN = "Archaedas",
        bossPT = "Archaedas",
        npcIds = { 2748 },
        names = { "archaedas" },
    },
    {
        key = "zulfarrak",
        dungeonEN = "Zul'Farrak",
        dungeonPT = "Zul'Farrak",
        bossEN = "Chief Ukorz Sandscalp",
        bossPT = "Chefe Ukorz Escalpareia",
        npcIds = { 7267 },
        names = { "chief ukorz sandscalp", "chefe ukorz escalpareia" },
    },
    {
        key = "maraudon",
        dungeonEN = "Maraudon",
        dungeonPT = "Maraudon",
        bossEN = "Princess Theradras",
        bossPT = "Princesa Theradras",
        npcIds = { 12201 },
        names = { "princess theradras", "princesa theradras" },
    },
    {
        key = "sunken_temple",
        dungeonEN = "Sunken Temple",
        dungeonPT = "Templo Submerso",
        bossEN = "Shade of Eranikus",
        bossPT = "Vulto de Eranikus",
        npcIds = { 5709 },
        names = { "shade of eranikus", "vulto de eranikus", "sombra de eranikus" },
    },
    {
        key = "brd",
        dungeonEN = "Blackrock Depths",
        dungeonPT = "Abismo Rocha Negra",
        bossEN = "Emperor Dagran Thaurissan",
        bossPT = "Imperador Dagran Thaurissan",
        npcIds = { 9019 },
        names = { "emperor dagran thaurissan", "imperador dagran thaurissan" },
    },
    {
        key = "dm_east",
        dungeonEN = "Dire Maul: East",
        dungeonPT = "Gládio Cruel: Leste",
        bossEN = "Alzzin the Wildshaper",
        bossPT = "Alzzin, o Selvagem",
        npcIds = { 11492 },
        names = { "alzzin the wildshaper", "alzzin o selvagem" },
    },
    {
        key = "dm_west",
        dungeonEN = "Dire Maul: West",
        dungeonPT = "Gládio Cruel: Oeste",
        bossEN = "Prince Tortheldrin",
        bossPT = "Príncipe Tortheldrin",
        npcIds = { 11486 },
        names = { "prince tortheldrin", "principe tortheldrin" },
    },
    {
        key = "dm_north",
        dungeonEN = "Dire Maul: North",
        dungeonPT = "Gládio Cruel: Norte",
        bossEN = "King Gordok",
        bossPT = "Rei Gordok",
        npcIds = { 11501 },
        names = { "king gordok", "rei gordok" },
    },
    {
        key = "lbrs",
        dungeonEN = "Lower Blackrock Spire",
        dungeonPT = "Pico da Rocha Negra Inferior",
        bossEN = "Overlord Wyrmthalak",
        bossPT = "Lorde Supremo Wyrmthalak",
        npcIds = { 9568 },
        names = { "overlord wyrmthalak", "lorde supremo wyrmthalak" },
    },
    {
        key = "ubrs",
        dungeonEN = "Upper Blackrock Spire",
        dungeonPT = "Pico da Rocha Negra Superior",
        bossEN = "General Drakkisath",
        bossPT = "General Drakkisath",
        npcIds = { 10363 },
        names = { "general drakkisath" },
    },
    {
        key = "scholomance",
        dungeonEN = "Scholomance",
        dungeonPT = "Scolomântia",
        bossEN = "Darkmaster Gandling",
        bossPT = "Umbromestre Gandling",
        npcIds = { 1853 },
        names = { "darkmaster gandling", "umbromestre gandling" },
    },
    {
        key = "strat_live",
        dungeonEN = "Stratholme: Live",
        dungeonPT = "Stratholme: Viva",
        bossEN = "Balnazzar",
        bossPT = "Balnazzar",
        npcIds = { 10813 },
        names = { "balnazzar" },
    },
    {
        key = "strat_undead",
        dungeonEN = "Stratholme: Undead",
        dungeonPT = "Stratholme: Mortos-Vivos",
        bossEN = "Baron Rivendare",
        bossPT = "Barão Rivendare",
        npcIds = { 10440 },
        names = { "baron rivendare", "barao rivendare" },
    },
}

-- Índices O(1) para lookup instantâneo durante combate / sincronização
local BOSS_BY_KEY = {}
local BOSS_BY_NPC_ID = {}
local BOSS_BY_NAME = {}

for _, entry in ipairs(FINAL_BOSS_CATALOG) do
    BOSS_BY_KEY[entry.key] = entry
    for _, npcId in ipairs(entry.npcIds or {}) do
        BOSS_BY_NPC_ID[npcId] = entry
    end
    for _, nm in ipairs(entry.names or {}) do
        BOSS_BY_NAME[normalizeBossName(nm)] = entry
    end
end

--- Construtor do serviço de rastreamento de Masmorras em Grupo da Guilda.
---@param db table
---@param memberService MemberService|nil
---@param guildRosterService GuildRosterService|nil
---@param syncService SyncService|nil
---@return DungeonService
function DungeonService:new(db, memberService, guildRosterService, syncService)
    local instance = setmetatable({}, self)
    instance._db = db or { dungeonRuns = {} }
    if type(instance._db.dungeonRuns) ~= "table" then
        instance._db.dungeonRuns = {}
    end
    instance._memberService = memberService
    instance._guildRosterService = guildRosterService
    instance._syncService = syncService
    instance._listeners = {}
    instance._hooksInitialized = false

    -- Estado da instância atual
    instance._inTrackedDungeon = false
    instance._isGuildDungeonGroup = false
    instance._signaledInstanceKey = nil
    instance._currentInstanceName = ""
    instance._currentGuildMembers = {}
    instance._currentGroupSize = 0
    instance._pendingBroadcasts = {} -- [dedupeSig] = true (evita broadcast redundante se colega do grupo já transmitiu)
    instance._pendingKillBroadcastQueue = {} -- [dedupeSig] = { entry = entry, readyAt = monoTime }
    instance._pendingKillFlushScheduled = false
    instance._trackedFinalBoss = nil
    instance._pendingBossVerifyAfterCombat = false
    instance._pendingEvalAfterCombat = false
    instance._bannerFrame = nil
    instance._bannerHideToken = 0

    return instance
end

---@param db table
function DungeonService:setDatabase(db)
    self._db = db or { dungeonRuns = {} }
    if type(self._db.dungeonRuns) ~= "table" then
        self._db.dungeonRuns = {}
    end
    self:notifyListeners("DATABASE_CHANGED")
end

---@param cb function
function DungeonService:addListener(cb)
    if type(cb) == "function" then
        self._listeners[#self._listeners + 1] = cb
    end
end

function DungeonService:notifyListeners(eventName, payload)
    for i = 1, #self._listeners do
        pcall(self._listeners[i], eventName, payload)
    end
end

--- Retorna os metadados de uma masmorra/chefe final pela chave canônica.
---@param key string
---@return table|nil
function DungeonService:getBossInfoByKey(key)
    return key and BOSS_BY_KEY[key] or nil
end

--- Retorna o nome localizado da masmorra para exibição.
---@param key string
---@param fallback string|nil
---@return string
function DungeonService:getDungeonDisplayName(key, fallback)
    local info = key and BOSS_BY_KEY[key]
    if info then
        return isPtBR() and (info.dungeonPT or info.dungeonEN) or (info.dungeonEN or info.dungeonPT)
    end
    return (fallback and fallback ~= "") and fallback or (key or "?")
end

--- Retorna o nome localizado do chefe final para exibição.
---@param key string
---@param fallback string|nil
---@return string
function DungeonService:getBossDisplayName(key, fallback)
    local info = key and BOSS_BY_KEY[key]
    if info then
        return isPtBR() and (info.bossPT or info.bossEN) or (info.bossEN or info.bossPT)
    end
    return (fallback and fallback ~= "") and fallback or ""
end

--- Resolve o nome canônico completo (com sobrenome do WoW Forever) de uma unidade do grupo,
--- validando rigorosamente via GuildRosterService:validateGroupUnitInGuild (GUID ou Nome + Sobrenome completo).
---@param unit string
---@return string canonicalName, boolean isGuildMate
function DungeonService:_inspectGroupUnit(unit, myGuildLower)
    if not UnitExists or not UnitExists(unit) then
        return "", false
    end

    local rosterSvc = self._guildRosterService or (_G.GM and _G.GM.guildRosterService)
    if rosterSvc and rosterSvc.validateGroupUnitInGuild then
        local isMate, canonicalName = rosterSvc:validateGroupUnitInGuild(unit)
        return canonicalName or "", isMate == true
    end

    -- Fallback estrito (sem _firstNameCache) caso GuildRosterService ainda não esteja disponível
    local rawName = UnitName and UnitName(unit) or ""
    local clean = (not isSecretValue(rawName)) and cleanCharName(rawName) or ""
    local rawGuid = UnitGUID and UnitGUID(unit) or ""
    local guid = (type(rawGuid) == "string" and not isSecretValue(rawGuid)) and rawGuid or ""

    if unit == "player" then
        local myFull = (self._memberService and self._memberService.resolvePlayerFullName and cleanCharName(self._memberService:resolvePlayerFullName(true) or "")) or clean
        return (myFull ~= "" and myFull or clean), (myGuildLower ~= "")
    end

    local blizzSameGuild = false
    if GetGuildInfo and myGuildLower ~= "" then
        local ok, uGuild = pcall(GetGuildInfo, unit)
        if ok and type(uGuild) == "string" and not isSecretValue(uGuild) and uGuild ~= "" then
            if uGuild:lower() ~= myGuildLower then
                return "", false
            end
            blizzSameGuild = true
        end
    end

    local memberObj = nil
    if self._memberService then
        if guid ~= "" and self._memberService.getMemberByGuid then
            memberObj = self._memberService:getMemberByGuid(guid)
        end
        if not memberObj and clean ~= "" and self._memberService.getMemberExact then
            memberObj = self._memberService:getMemberExact(clean)
        end
    end

    if memberObj and (not memberObj.isInGuild or memberObj:isInGuild() == true) then
        local memGuid = memberObj.getGuid and memberObj:getGuid() or ""
        if guid ~= "" and memGuid ~= "" and memGuid ~= guid then
            return "", false
        end
        if guid ~= "" or clean:find("%s") or blizzSameGuild then
            local mName = memberObj.getName and cleanCharName(memberObj:getName()) or clean
            return (mName ~= "" and mName or clean), true
        end
    end

    if blizzSameGuild and clean ~= "" then
        return clean, true
    end

    return "", false
end

--- Escaneia o grupo atual e retorna os membros da guilda presentes.
---@return table guildMembersList, number totalGroupSize, number otherGuildMembersCount
function DungeonService:scanCurrentGroupGuildMembers()
    if not (IsInGuild and IsInGuild()) then
        return {}, 0, 0
    end
    local myGuild = GetGuildInfo and GetGuildInfo("player") or ""
    if type(myGuild) ~= "string" or myGuild == "" then
        return {}, 0, 0
    end
    local myGuildLower = myGuild:lower()

    local inRaid = IsInRaid and IsInRaid() or false
    local numGroup = GetNumGroupMembers and GetNumGroupMembers() or 0
    if numGroup <= 1 then
        return {}, 1, 0
    end

    local guildMembers = {}
    local seenLower = {}
    local otherCount = 0

    local function addUnit(unit, isSelf)
        local name, isMate = self:_inspectGroupUnit(unit, myGuildLower)
        if isMate and name ~= "" then
            local low = name:lower()
            if not seenLower[low] then
                seenLower[low] = true
                guildMembers[#guildMembers + 1] = name
                if not isSelf then
                    otherCount = otherCount + 1
                end
            end
        end
    end

    addUnit("player", true)

    if inRaid then
        local limit = math.min(numGroup, 10)
        for i = 1, limit do
            local unit = "raid" .. i
            if UnitExists and UnitExists(unit) and not (UnitIsUnit and UnitIsUnit(unit, "player")) then
                addUnit(unit, false)
            end
        end
    else
        for i = 1, 4 do
            local unit = "party" .. i
            if UnitExists and UnitExists(unit) then
                addUnit(unit, false)
            end
        end
    end

    table.sort(guildMembers, function(a, b) return a:lower() < b:lower() end)
    return guildMembers, numGroup, otherCount
end

--- Garante a criação do banner visual singleton (zero frame leak) para sinalizar Grupo da Guilda / Kill de Chefe Final.
function DungeonService:_ensureBannerFrame()
    if self._bannerFrame then
        return self._bannerFrame
    end
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local f = CreateFrame("Frame", "GM_DungeonGuildBannerFrame", UIParent, template)
    f:SetSize(440, 74)
    f:SetPoint("TOP", UIParent, "TOP", 0, -135)
    f:SetFrameStrata("DIALOG")
    f:SetFrameLevel(185)
    f:SetClampedToScreen(true)
    f:Hide()

    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 14,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        f:SetBackdropColor(0.05, 0.04, 0.02, 0.94)
        f:SetBackdropBorderColor(0.95, 0.75, 0.20, 1.0)
    end

    local iconBg = CreateFrame("Frame", nil, f, template)
    iconBg:SetSize(44, 44)
    iconBg:SetPoint("LEFT", f, "LEFT", 14, 0)
    if iconBg.SetBackdrop then
        iconBg:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 8, edgeSize = 10,
            insets = { left = 2, right = 2, top = 2, bottom = 2 },
        })
        iconBg:SetBackdropColor(0.08, 0.06, 0.03, 1.0)
        iconBg:SetBackdropBorderColor(0.90, 0.72, 0.22, 0.95)
    end
    local iconTex = iconBg:CreateTexture(nil, "ARTWORK")
    iconTex:SetPoint("TOPLEFT", iconBg, "TOPLEFT", 3, -3)
    iconTex:SetPoint("BOTTOMRIGHT", iconBg, "BOTTOMRIGHT", -3, 3)
    iconTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    iconTex:SetTexture("Interface\\Icons\\INV_Misc_GroupLooking")
    f.iconTex = iconTex
    f.iconBg = iconBg

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", iconBg, "TOPRIGHT", 12, -2)
    title:SetPoint("RIGHT", f, "RIGHT", -14, 0)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    f.titleText = title

    local sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
    sub:SetPoint("RIGHT", f, "RIGHT", -14, 0)
    sub:SetJustifyH("LEFT")
    sub:SetWordWrap(true)
    f.subText = sub

    self._bannerFrame = f
    return f
end

--- Exibe o banner visual de notificação de masmorra da guilda.
---@param title string
---@param subtitle string
---@param isVictory boolean|nil
function DungeonService:_showBanner(title, subtitle, isVictory)
    local f = self:_ensureBannerFrame()
    if not f then return end

    if isVictory then
        if f.SetBackdropBorderColor then f:SetBackdropBorderColor(0.20, 0.88, 0.45, 1.0) end
        if f.iconBg and f.iconBg.SetBackdropBorderColor then f.iconBg:SetBackdropBorderColor(0.20, 0.88, 0.45, 0.95) end
        if f.iconTex then f.iconTex:SetTexture("Interface\\Icons\\Achievement_Boss_CThun") end
        f.titleText:SetTextColor(0.25, 0.95, 0.50)
    else
        if f.SetBackdropBorderColor then f:SetBackdropBorderColor(0.95, 0.75, 0.20, 1.0) end
        if f.iconBg and f.iconBg.SetBackdropBorderColor then f.iconBg:SetBackdropBorderColor(0.95, 0.75, 0.20, 0.95) end
        if f.iconTex then f.iconTex:SetTexture("Interface\\Icons\\INV_Misc_GroupLooking") end
        f.titleText:SetTextColor(1.0, 0.82, 0.15)
    end

    f.titleText:SetText(title or "")
    f.subText:SetText(subtitle or "")
    f:SetAlpha(1.0)
    f:Show()

    if PlaySound then
        pcall(PlaySound, isVictory and 888 or 8960)
    end

    self._bannerHideToken = (self._bannerHideToken or 0) + 1
    local tok = self._bannerHideToken
    if C_Timer and C_Timer.After then
        C_Timer.After(6.5, function()
            if self._bannerHideToken == tok and self._bannerFrame then
                self._bannerFrame:Hide()
            end
        end)
    end
end

--- Verifica se a unidade (target) corresponde a algum chefe final do catálogo, retornando sua entrada.
---@param unit string
---@return table|nil
function DungeonService:_matchUnitFinalBoss(unit)
    if not UnitExists or not UnitExists(unit) then return nil end
    if UnitGUID then
        local guid = UnitGUID(unit)
        if guid and not isSecretValue(guid) then
            local npcId = extractNpcIdFromGuid(guid)
            if npcId and BOSS_BY_NPC_ID[npcId] then
                return BOSS_BY_NPC_ID[npcId]
            end
        end
    end
    if not (InCombatLockdown and InCombatLockdown()) and UnitName then
        local name = UnitName(unit)
        if name and not isSecretValue(name) and type(name) == "string" and name ~= "" then
            local matched = BOSS_BY_NAME[normalizeBossName(name)]
            if matched then
                return matched
            end
        end
    end
    return nil
end

--- Ativa ou desativa a escuta 100% Blizzard-safe (sem CLEU e sem mouseover) apenas em masmorras de grupo da guilda.
--- Nota: PLAYER_REGEN_ENABLED permanece sempre registrado em initHooks() para acordar _pendingEvalAfterCombat.
function DungeonService:_updateCombatListeners(shouldEnable)
    if not self._eventFrame then return end
    if shouldEnable then
        if not self._combatListening then
            pcall(self._eventFrame.RegisterEvent, self._eventFrame, "BOSS_KILL")
            pcall(self._eventFrame.RegisterEvent, self._eventFrame, "ENCOUNTER_END")
            pcall(self._eventFrame.RegisterEvent, self._eventFrame, "PLAYER_TARGET_CHANGED")
            pcall(self._eventFrame.RegisterEvent, self._eventFrame, "LOOT_READY")
            pcall(self._eventFrame.RegisterEvent, self._eventFrame, "LOOT_OPENED")
            self._combatListening = true
        end
    else
        self._trackedFinalBoss = nil
        self._pendingBossVerifyAfterCombat = false
        self._creditedDeadGuids = nil
        if self._combatListening then
            pcall(self._eventFrame.UnregisterEvent, self._eventFrame, "BOSS_KILL")
            pcall(self._eventFrame.UnregisterEvent, self._eventFrame, "ENCOUNTER_END")
            pcall(self._eventFrame.UnregisterEvent, self._eventFrame, "PLAYER_TARGET_CHANGED")
            pcall(self._eventFrame.UnregisterEvent, self._eventFrame, "LOOT_READY")
            pcall(self._eventFrame.UnregisterEvent, self._eventFrame, "LOOT_OPENED")
            self._combatListening = false
        end
    end
end

--- Drena broadcasts de DG_KILL pendentes apenas quando fora de combate e fora de InChatMessagingLockdown().
function DungeonService:_flushPendingKillBroadcasts()
    if not self._pendingKillBroadcastQueue or next(self._pendingKillBroadcastQueue) == nil then
        return
    end

    if not canSendAddonMessageNow() then
        if not self._pendingKillFlushScheduled and C_Timer and C_Timer.After then
            self._pendingKillFlushScheduled = true
            C_Timer.After(2.0, function()
                self._pendingKillFlushScheduled = false
                self:_flushPendingKillBroadcasts()
            end)
        end
        return
    end

    local nowMono = (GetTime and GetTime()) or 0
    local earliestNext = nil
    local toSend = nil

    for dedupeSig, item in pairs(self._pendingKillBroadcastQueue) do
        if not self._pendingBroadcasts[dedupeSig] then
            self._pendingKillBroadcastQueue[dedupeSig] = nil
        elseif nowMono >= (item.readyAt or 0) then
            toSend = toSend or {}
            toSend[#toSend + 1] = { sig = dedupeSig, entry = item.entry }
            self._pendingKillBroadcastQueue[dedupeSig] = nil
            self._pendingBroadcasts[dedupeSig] = nil
        else
            local rem = (item.readyAt or 0) - nowMono
            if not earliestNext or rem < earliestNext then
                earliestNext = rem
            end
        end
    end

    if toSend and self._syncService and self._syncService.broadcastDungeonKill then
        for i = 1, #toSend do
            if canSendAddonMessageNow() then
                self._syncService:broadcastDungeonKill(toSend[i].entry, true)
            else
                -- Recoloca se o combate/lockdown voltou no meio do loop
                self._pendingBroadcasts[toSend[i].sig] = true
                self._pendingKillBroadcastQueue[toSend[i].sig] = { entry = toSend[i].entry, readyAt = nowMono + 2.0 }
                earliestNext = 2.0
            end
        end
    end

    if earliestNext and not self._pendingKillFlushScheduled and C_Timer and C_Timer.After then
        self._pendingKillFlushScheduled = true
        C_Timer.After(math.max(0.5, earliestNext + 0.1), function()
            self._pendingKillFlushScheduled = false
            self:_flushPendingKillBroadcasts()
        end)
    end
end

--- Avalia se o jogador está dentro de uma masmorra com pelo menos outros 2 membros da guilda (total >= 3).
function DungeonService:evaluateInstanceState()
    if InCombatLockdown and InCombatLockdown() then
        self._pendingEvalAfterCombat = true
        return
    end
    self._pendingEvalAfterCombat = false

    local inInstance, instanceType = false, "none"
    if IsInInstance then
        inInstance, instanceType = IsInInstance()
    end

    local numGroup = GetNumGroupMembers and GetNumGroupMembers() or 0
    -- Aceita masmorras de 5 jogadores ("party") e UBRS (raid de até 10 jogadores); ignora raides > 10
    local isDungeonInstance = inInstance and (
        instanceType == "party"
        or (instanceType == "raid" and numGroup > 0 and numGroup <= 10)
    )

    if not isDungeonInstance then
        self._inTrackedDungeon = false
        self._isGuildDungeonGroup = false
        self._signaledInstanceKey = nil
        self._currentInstanceName = ""
        self._currentGuildMembers = {}
        self._currentGroupSize = 0
        self:_updateCombatListeners(false)
        self:_flushPendingKillBroadcasts()
        return
    end

    local instName, _, _, _, _, _, _, instanceID = "", nil, nil, nil, nil, nil, nil, 0
    if GetInstanceInfo then
        instName, _, _, _, _, _, _, instanceID = GetInstanceInfo()
    end
    instName = (type(instName) == "string" and instName ~= "") and instName or (GetRealZoneText and GetRealZoneText()) or "Dungeon"
    local instanceSessionKey = tostring(instanceID or 0) .. ":" .. instName

    local guildMembers, totalSize, otherCount = self:scanCurrentGroupGuildMembers()
    self._inTrackedDungeon = true
    self._currentInstanceName = instName
    self._currentGuildMembers = guildMembers
    self._currentGroupSize = totalSize

    -- Pelo menos outros 2 membros da guilda no grupo (total >= 3 membros da guilda)
    if otherCount >= 2 and #guildMembers >= MIN_GUILD_MEMBERS then
        local wasGuildGroup = self._isGuildDungeonGroup
        self._isGuildDungeonGroup = true
        self:_updateCombatListeners(true)

        -- Sinaliza uma vez por entrada na masmorra (ou quando o 3º membro da guilda entra no grupo dentro da masmorra)
        if self._signaledInstanceKey ~= instanceSessionKey or not wasGuildGroup then
            self._signaledInstanceKey = instanceSessionKey
            local curL = getCurL()
            local bannerTitle = curL["DUNGEON_GUILD_GROUP_BANNER_TITLE"] or "Grupo da Guilda Detectado!"
            local subFmt = curL["DUNGEON_GUILD_GROUP_BANNER_SUB_FMT"] or "%s (%d/%d membros da guilda) — Chefe final será contabilizado!"
            local subText = string.format(subFmt, instName, #guildMembers, math.max(totalSize, #guildMembers))
            self:_showBanner(bannerTitle, subText, false)

            local chatFmt = curL["DUNGEON_GUILD_GROUP_CHAT_FMT"] or "|cff2ecc71[GuildManager]|r |cffffd100Grupo da Guilda detectado|r em |cff00ccff%s|r (%d/%d membros da guilda: %s). A kill do chefe final será contabilizada!"
            if print then
                print(string.format(chatFmt, instName, #guildMembers, math.max(totalSize, #guildMembers), table.concat(guildMembers, ", ")))
            end
        end
    else
        self._isGuildDungeonGroup = false
        self:_updateCombatListeners(false)
    end
end

--- Verifica se uma masmorra/kill corresponde a uma já registrada na janela de deduplicação (5 min + mesmo chefe + membro em comum).
---@param dungeonKey string
---@param timestamp number
---@param membersList table
---@param runId string|nil
---@return table|nil existingRun
function DungeonService:_findDuplicateRun(dungeonKey, timestamp, membersList, runId)
    local runs = self._db and self._db.dungeonRuns
    if type(runs) ~= "table" then return nil end

    local incomingSet = {}
    for _, m in ipairs(membersList or {}) do
        if type(m) == "string" and m ~= "" then
            incomingSet[m:lower()] = true
        end
    end

    for i = 1, #runs do
        local r = runs[i]
        if type(r) == "table" then
            if runId and runId ~= "" and r.id == runId then
                return r
            end
            if r.dungeonKey == dungeonKey and math.abs((tonumber(r.timestamp) or 0) - timestamp) <= DEDUPE_WINDOW_SECONDS then
                -- Verifica se há pelo menos 1 membro em comum (mesma run reportada por colegas diferentes do grupo)
                for _, em in ipairs(r.members or {}) do
                    if type(em) == "string" and incomingSet[em:lower()] then
                        return r
                    end
                end
            end
        end
    end
    return nil
end

--- Mescla nomes faltantes em uma run já existente (caso um colega tenha resolvido o nome de alguém que o outro não tinha).
local function mergeRunMembers(existingRun, incomingMembers)
    if type(existingRun.members) ~= "table" then existingRun.members = {} end
    local seen = {}
    for _, m in ipairs(existingRun.members) do
        if type(m) == "string" and m ~= "" then
            seen[m:lower()] = true
        end
    end
    local added = false
    for _, m in ipairs(incomingMembers or {}) do
        if type(m) == "string" and m ~= "" then
            local clean = cleanCharName(m)
            if clean ~= "" and not seen[clean:lower()] then
                seen[clean:lower()] = true
                existingRun.members[#existingRun.members + 1] = clean
                added = true
            end
        end
    end
    if added then
        table.sort(existingRun.members, function(a, b) return a:lower() < b:lower() end)
    end
    return added
end

--- Registra uma kill de chefe final (local ou sincronizada via P2P), com deduplicação rigorosa.
---@param runData table
---@param isFromSync boolean|nil
---@return table|nil entry, boolean isNew
function DungeonService:recordDungeonKill(runData, isFromSync)
    if type(runData) ~= "table" then return nil, false end
    local dungeonKey = tostring(runData.dungeonKey or "")
    if dungeonKey == "" then return nil, false end

    local ts = tonumber(runData.timestamp) or getCurrentTimestamp()
    if ts <= 0 then ts = getCurrentTimestamp() end

    -- Sanitiza e ordena a lista de membros da guilda presentes no grupo
    local cleanMembers = {}
    local seen = {}
    for _, m in ipairs(runData.members or {}) do
        local c = cleanCharName(tostring(m or ""))
        if c ~= "" and not seen[c:lower()] then
            seen[c:lower()] = true
            cleanMembers[#cleanMembers + 1] = c
        end
    end
    if #cleanMembers < MIN_GUILD_MEMBERS then
        return nil, false
    end
    table.sort(cleanMembers, function(a, b) return a:lower() < b:lower() end)

    if type(self._db.dungeonRuns) ~= "table" then
        self._db.dungeonRuns = {}
    end

    local runId = tostring(runData.id or "")
    if runId == "" then
        local bucket = math.floor(ts / 60)
        local firstTag = (cleanMembers[1]:lower():gsub("[^a-z0-9]", "")):sub(1, 8)
        runId = string.format("%s_%d_%s", dungeonKey:sub(1, 10), bucket, firstTag)
    end

    -- Marca assinatura para cancelar broadcast redundante caso outro colega do grupo já tenha transmitido
    -- (compara janela real de DEDUPE_WINDOW_SECONDS em vez de apenas bucket de 300s para evitar erro na borda de 5 min)
    local dedupeSig = dungeonKey .. ":" .. tostring(math.floor(ts / DEDUPE_WINDOW_SECONDS))
    if isFromSync then
        self._pendingBroadcasts[dedupeSig] = nil
        if self._pendingKillBroadcastQueue then
            self._pendingKillBroadcastQueue[dedupeSig] = nil
            for qSig, qItem in pairs(self._pendingKillBroadcastQueue) do
                if qItem and qItem.entry and qItem.entry.dungeonKey == dungeonKey
                    and math.abs((tonumber(qItem.entry.timestamp) or 0) - ts) <= DEDUPE_WINDOW_SECONDS then
                    self._pendingKillBroadcastQueue[qSig] = nil
                    self._pendingBroadcasts[qSig] = nil
                end
            end
        end
    end

    local existing = self:_findDuplicateRun(dungeonKey, ts, cleanMembers, runId)
    if existing then
        local merged = mergeRunMembers(existing, cleanMembers)
        if merged then
            self._revision = (self._revision or 0) + 1
            if _G.GM and _G.GM.rewardService and _G.GM.rewardService.invalidateAutoCountsCache then
                _G.GM.rewardService:invalidateAutoCountsCache()
            end
            self:notifyListeners("DUNGEON_KILL_UPDATED", existing)
        end
        return existing, false
    end

    local info = BOSS_BY_KEY[dungeonKey]
    local dungeonName = (runData.dungeonName and runData.dungeonName ~= "") and runData.dungeonName
        or (info and (info.dungeonEN or info.dungeonPT)) or dungeonKey
    local bossName = (runData.bossName and runData.bossName ~= "") and runData.bossName
        or (info and (info.bossEN or info.bossPT)) or ""

    local entry = {
        id = runId,
        dungeonKey = dungeonKey,
        dungeonName = dungeonName,
        bossName = bossName,
        timestamp = ts,
        date = (runData.date and runData.date ~= "") and runData.date or formatIsoDate(ts),
        members = cleanMembers,
        recordedBy = cleanCharName(tostring(runData.recordedBy or "")) or "",
    }

    -- Insere mantendo ordenação mais recente primeiro
    local runs = self._db.dungeonRuns
    if #runs == 0 or (tonumber(runs[1].timestamp) or 0) <= ts then
        table.insert(runs, 1, entry)
    else
        local inserted = false
        for i = 1, #runs do
            if (tonumber(runs[i].timestamp) or 0) <= ts then
                table.insert(runs, i, entry)
                inserted = true
                break
            end
        end
        if not inserted then
            runs[#runs + 1] = entry
        end
    end

    while #runs > MAX_DUNGEON_RUNS do
        table.remove(runs)
    end

    self._revision = (self._revision or 0) + 1
    if _G.GM and _G.GM.rewardService and _G.GM.rewardService.invalidateAutoCountsCache then
        _G.GM.rewardService:invalidateAutoCountsCache()
    end
    self:notifyListeners("DUNGEON_KILL_RECORDED", entry)

    if not isFromSync then
        local curL = getCurL()
        local dispDungeon = self:getDungeonDisplayName(dungeonKey, dungeonName)
        local dispBoss = self:getBossDisplayName(dungeonKey, bossName)
        local bannerTitle = curL["DUNGEON_KILL_BANNER_TITLE"] or "Masmorra da Guilda Concluída!"
        local subFmt = curL["DUNGEON_KILL_BANNER_SUB_FMT"] or "%s derrotado em %s — Kill registrada para %d membros!"
        self:_showBanner(bannerTitle, string.format(subFmt, dispBoss, dispDungeon, #cleanMembers), true)

        local chatFmt = curL["DUNGEON_KILL_CHAT_FMT"] or "|cff2ecc71[GuildManager]|r |cff00ff88Chefe final derrotado!|r |cffffd100%s|r (%s) — Kill registrada e compartilhada para: |cff00ccff%s|r"
        if print then
            print(string.format(chatFmt, dispBoss, dispDungeon, table.concat(cleanMembers, ", ")))
        end

        -- Compartilha com toda a guilda SOMENTE fora de combate e fora de InChatMessagingLockdown() (zero ADDON_ACTION_BLOCKED)
        self._pendingBroadcasts[dedupeSig] = true
        self._pendingKillBroadcastQueue = self._pendingKillBroadcastQueue or {}
        local isLeader = UnitIsGroupLeader and UnitIsGroupLeader("player")
        local delay = isLeader and 2.5 or (3.5 + math.random() * 2.5)
        local nowMono = (GetTime and GetTime()) or 0
        self._pendingKillBroadcastQueue[dedupeSig] = {
            entry = entry,
            readyAt = nowMono + delay,
        }
        if C_Timer and C_Timer.After then
            C_Timer.After(delay, function()
                self:_flushPendingKillBroadcasts()
            end)
        else
            self:_flushPendingKillBroadcasts()
        end
    end

    return entry, true
end

--- Processa a detecção de morte de um chefe final (chamado via UNIT_DIED ou ENCOUNTER_END).
---@param bossEntry table
function DungeonService:_handleMatchedFinalBoss(bossEntry)
    if not bossEntry or not self._isGuildDungeonGroup then return end

    -- Reescaneia o grupo no momento exato da kill para registrar todos os membros da guilda presentes
    local guildMembers, _, otherCount = self:scanCurrentGroupGuildMembers()
    if otherCount < 2 or #guildMembers < MIN_GUILD_MEMBERS then
        -- Fallback para a lista cacheada caso algum membro tenha ficado fora de alcance no instante exato
        if self._currentGuildMembers and #self._currentGuildMembers >= MIN_GUILD_MEMBERS then
            guildMembers = self._currentGuildMembers
        else
            return
        end
    end

    local myName = (self._memberService and self._memberService.resolvePlayerFullName and self._memberService:resolvePlayerFullName())
        or (UnitName and UnitName("player")) or ""

    local ts = getCurrentTimestamp()
    self:recordDungeonKill({
        dungeonKey = bossEntry.key,
        dungeonName = bossEntry.dungeonEN,
        bossName = bossEntry.bossEN,
        timestamp = ts,
        date = formatIsoDate(ts),
        members = guildMembers,
        recordedBy = cleanCharName(myName),
    }, false)
end

--- Retorna todas as kills de masmorras armazenadas (mais recente primeiro).
---@return table
function DungeonService:getAllDungeonRuns()
    if type(self._db.dungeonRuns) ~= "table" then
        self._db.dungeonRuns = {}
    end
    return self._db.dungeonRuns
end

--- Inicializa os hooks de eventos do WoW para detecção automática de masmorras e chefes finais.
function DungeonService:initHooks()
    if self._hooksInitialized then return end
    self._hooksInitialized = true

    local frame = CreateFrame("Frame")
    frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    frame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    frame:RegisterEvent("GROUP_ROSTER_UPDATE")
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")

    local function markCorpseCredited(guid)
        if not guid or guid == "" or isSecretValue(guid) then return true end
        self._creditedDeadGuids = self._creditedDeadGuids or {}
        if self._creditedDeadGuids[guid] then
            return false
        end
        self._creditedDeadGuids[guid] = true
        return true
    end

    local function scheduleEvaluate()
        if InCombatLockdown and InCombatLockdown() then
            self._pendingEvalAfterCombat = true
            return
        end
        if C_Timer and C_Timer.After then
            if self._evalPending then return end
            self._evalPending = true
            C_Timer.After(0.6, function()
                self._evalPending = false
                self:evaluateInstanceState()
            end)
        else
            self:evaluateInstanceState()
        end
    end

    local function checkDeadFinalBossFallback(fromLootOrVerifiedEncounter)
        if not self._isGuildDungeonGroup then return end
        if InCombatLockdown and InCombatLockdown() then return end

        -- 1. Verifica se o alvo atual é um chefe final morto (cobre Classic + todas as 9 masmorras do WoW Forever por nome)
        if UnitExists and UnitExists("target") and UnitIsDead and UnitIsDead("target") then
            local matched = self:_matchUnitFinalBoss("target")
            if matched then
                local tGuid = UnitGUID and UnitGUID("target") or nil
                if markCorpseCredited(tGuid) then
                    self._trackedFinalBoss = nil
                    self._pendingBossVerifyAfterCombat = false
                    self:_handleMatchedFinalBoss(matched)
                end
                return
            end
        end

        -- 2. Verifica todas as fontes de loot (GetLootSourceInfo retorna pares guid, count) em todos os slots
        if GetNumLootItems and GetLootSourceInfo then
            local okNum, numItems = pcall(GetNumLootItems)
            if okNum and type(numItems) == "number" and numItems > 0 then
                for slot = 1, numItems do
                    local srcs = { pcall(GetLootSourceInfo, slot) }
                    if srcs[1] then
                        for idx = 2, #srcs, 2 do
                            local srcGuid = srcs[idx]
                            if srcGuid and not isSecretValue(srcGuid) then
                                local npcId = extractNpcIdFromGuid(srcGuid)
                                if npcId and BOSS_BY_NPC_ID[npcId] then
                                    if markCorpseCredited(srcGuid) then
                                        self._trackedFinalBoss = nil
                                        self._pendingBossVerifyAfterCombat = false
                                        self:_handleMatchedFinalBoss(BOSS_BY_NPC_ID[npcId])
                                    end
                                    return
                                end
                            end
                        end
                    end
                end
            end
        end

        -- 3. Fallback para healers / jogadores que não miraram o cadáver e para as 9 masmorras do WoW Forever sem npcId:
        -- se o chefe final foi mirado recentemente antes/durante a luta e houve confirmação de encontro/loot pós-combate
        if fromLootOrVerifiedEncounter and self._trackedFinalBoss and self._trackedFinalBoss.entry then
            local nowMono = (GetTime and GetTime()) or 0
            local age = nowMono - (self._trackedFinalBoss.seenAt or 0)
            if age >= 0 and age <= 300 then
                local trackedGuid = self._trackedFinalBoss.guid
                local trackedEntry = self._trackedFinalBoss.entry
                self._trackedFinalBoss = nil
                self._pendingBossVerifyAfterCombat = false
                if markCorpseCredited(trackedGuid) then
                    self:_handleMatchedFinalBoss(trackedEntry)
                end
            end
        end
    end

    frame:SetScript("OnEvent", function(_, event, ...)
        if event == "PLAYER_TARGET_CHANGED" then
            if not self._isGuildDungeonGroup then return end
            if InCombatLockdown and InCombatLockdown() then return end
            local matched = self:_matchUnitFinalBoss("target")
            if matched then
                local tGuid = UnitGUID and UnitGUID("target") or nil
                if tGuid and isSecretValue(tGuid) then tGuid = nil end
                if UnitIsDead and UnitIsDead("target") then
                    if markCorpseCredited(tGuid) then
                        self._trackedFinalBoss = nil
                        self:_handleMatchedFinalBoss(matched)
                    end
                else
                    self._trackedFinalBoss = {
                        entry = matched,
                        guid = tGuid,
                        seenAt = (GetTime and GetTime()) or 0,
                    }
                end
            end

        elseif event == "PLAYER_REGEN_ENABLED" then
            if self._pendingEvalAfterCombat then
                scheduleEvaluate()
            end
            if self._isGuildDungeonGroup then
                local verifiedEncounter = (self._pendingBossVerifyAfterCombat == true)
                checkDeadFinalBossFallback(verifiedEncounter)
                if verifiedEncounter or self._trackedFinalBoss then
                    self._pendingBossVerifyAfterCombat = false
                    if C_Timer and C_Timer.After then
                        C_Timer.After(0.5, function()
                            if not (InCombatLockdown and InCombatLockdown()) then
                                checkDeadFinalBossFallback(verifiedEncounter)
                            end
                        end)
                    end
                end
            end
            self:_flushPendingKillBroadcasts()

        elseif event == "LOOT_READY" or event == "LOOT_OPENED" then
            if self._isGuildDungeonGroup and not (InCombatLockdown and InCombatLockdown()) then
                checkDeadFinalBossFallback(true)
            end

        elseif event == "BOSS_KILL" then
            if not self._isGuildDungeonGroup then return end
            local _, encounterName = ...
            local matched = nil
            if encounterName and not isSecretValue(encounterName) and type(encounterName) == "string" and encounterName ~= "" then
                matched = BOSS_BY_NAME[normalizeBossName(encounterName)]
            end
            if matched then
                self._trackedFinalBoss = nil
                self._pendingBossVerifyAfterCombat = false
                self:_handleMatchedFinalBoss(matched)
            elseif self._trackedFinalBoss then
                self._pendingBossVerifyAfterCombat = true
            end

        elseif event == "ENCOUNTER_END" then
            if not self._isGuildDungeonGroup then return end
            local _, encounterName, _, _, success = ...
            if isSecretValue(success) or success ~= 1 then return end
            local matched = nil
            if encounterName and not isSecretValue(encounterName) and type(encounterName) == "string" and encounterName ~= "" then
                matched = BOSS_BY_NAME[normalizeBossName(encounterName)]
            end
            if matched then
                self._trackedFinalBoss = nil
                self._pendingBossVerifyAfterCombat = false
                self:_handleMatchedFinalBoss(matched)
            elseif self._trackedFinalBoss then
                self._pendingBossVerifyAfterCombat = true
            end

        elseif event == "GROUP_ROSTER_UPDATE" then
            -- Ignora em combate ou em raides > 10 jogadores (zero CPU no pull de raides 20/40)
            if InCombatLockdown and InCombatLockdown() then
                if IsInInstance and IsInInstance() then
                    self._pendingEvalAfterCombat = true
                end
                return
            end
            if IsInRaid and IsInRaid() and (GetNumGroupMembers and GetNumGroupMembers() or 0) > 10 then
                if self._inTrackedDungeon or self._isGuildDungeonGroup then
                    self:evaluateInstanceState()
                end
                return
            end
            scheduleEvaluate()

        elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
            scheduleEvaluate()
            -- Reavalia após 3s ao entrar na instância (garante que GetGuildInfo dos colegas já carregou)
            if C_Timer and C_Timer.After then
                C_Timer.After(3.0, function()
                    if not (InCombatLockdown and InCombatLockdown()) then
                        self:evaluateInstanceState()
                    end
                end)
            end
        end
    end)

    self._eventFrame = frame
    scheduleEvaluate()
end

_G.DungeonService = DungeonService
