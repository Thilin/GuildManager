---@class WorldMapController
---@field private _memberService MemberService
---@field private _guildRosterService GuildRosterService
---@field private _worldMapView WorldMapView
---@field private _locationService LocationService|nil
---@field private _lastMapID number|nil
---@field private _updateTicker table|nil
---@field private _eventFrame table|nil
WorldMapController = {}
WorldMapController.__index = WorldMapController

--- Construtor do Controller do Mapa Mundi.
---@param memberService MemberService @Serviço de gerenciamento de membros
---@param guildRosterService GuildRosterService @Serviço de comunicação com o roster da Blizzard
---@param worldMapView WorldMapView @Camada de visualização no mapa nativo
---@param locationService LocationService|nil @Serviço de geolocalização em tempo real
---@param mapPinsEnabled boolean|nil @Define se o sistema de pins no mapa do jogo foi ativado nesta sessão
---@return WorldMapController
function WorldMapController:new(memberService, guildRosterService, worldMapView, locationService, mapPinsEnabled)
    local instance = setmetatable({}, self)
    instance._memberService = memberService
    instance._guildRosterService = guildRosterService
    instance._worldMapView = worldMapView
    instance._locationService = locationService
    instance._mapPinsEnabled = (mapPinsEnabled ~= false)
    instance._lastMapID = nil
    instance._updateTicker = nil
    instance._eventFrame = nil
    instance._mapMetaCache = {}
    instance._pendingEventRefresh = false

    return instance
end

--- Informa se o sistema de pins no Mapa do Jogo está ativo nesta sessão.
---@return boolean
function WorldMapController:isMapPinsEnabled()
    return self._mapPinsEnabled == true
end

--- Normaliza strings para comparação (remove acentos, espaços extras e caixa alta).
---@param str string|nil
---@return string
local function cleanString(str)
    if not str or str == "" then return "" end
    local s = str:lower():match("^%s*(.-)%s*$") or ""
    s = s:gsub("á", "a"):gsub("à", "a"):gsub("â", "a"):gsub("ã", "a"):gsub("ä", "a")
    s = s:gsub("é", "e"):gsub("è", "e"):gsub("ê", "e"):gsub("ë", "e")
    s = s:gsub("í", "i"):gsub("ì", "i"):gsub("î", "i"):gsub("ï", "i")
    s = s:gsub("ó", "o"):gsub("ò", "o"):gsub("ô", "o"):gsub("õ", "o"):gsub("ö", "o")
    s = s:gsub("ú", "u"):gsub("ù", "u"):gsub("û", "u"):gsub("ü", "u")
    s = s:gsub("ç", "c")
    return s
end

--- Dicionário de regiões, cidades e instâncias por continente do World of Warcraft (PT e EN).
local CONTINENT_ZONES = {
    eastern_kingdoms = {
        -- Floresta de Elwynn
        "floresta de elwynn", "elwynn forest", "elwynn", "vale norte", "northshire", "vila d'ouro", "goldshire", "azora", "brackwell",
        -- Cerro Oeste
        "cerro oeste", "westfall", "morro da sentinela", "sentinel hill", "riacho da lua", "moonbrook", "costa dourada", "gold coast",
        -- Montanhas Cristarrubra
        "montanhas cristarrubra", "cristarrubra", "redridge mountains", "redridge", "vila do lago", "lakeshire", "pedra vigia", "stonewatch",
        -- Floresta do Crepúsculo
        "floresta do crepusculo", "crepusculo", "duskwood", "vila sombria", "darkshire", "colina dos corvos", "raven hill",
        -- Loch Modan
        "loch modan", "thelsamar",
        -- Dun Morogh
        "dun morogh", "kharanos", "vale de cristalgida", "coldridge valley", "grilloferreo",
        -- Pantanal
        "pantanal", "wetlands", "porto de menethil", "menethil harbor", "menethil", "whelgar",
        -- Planalto de Arathi
        "planalto de arathi", "arathi highlands", "arathi", "refugio", "refuge pointe", "ruina do martelo", "hammerfall",
        -- Contrafortes de Eira dos Montes
        "contrafortes de eira dos montes", "eira dos montes", "hillsbrad foothills", "hillsbrad", "costasul", "southshore", "moinho de tarren", "tarren mill", "durnholde",
        -- Montanhas de Alterac
        "montanhas de alterac", "alterac mountains", "alterac",
        -- Terras Agrestes
        "terras agrestes", "badlands", "kargath",
        -- Pântano das Mágoas
        "pantano das magoas", "swamp of sorrows", "pedregal", "stonard",
        -- Barreira do Inferno
        "barreira do inferno", "blasted lands", "nethergarde", "forte esmagamento",
        -- Garganta de Fogo
        "garganta de fogo", "searing gorge", "vigilia do torio", "thorium point",
        -- Estepes Ardentes
        "estepes ardentes", "burning steppes", "vigilia da morgan", "morgan's vigil", "flame crest",
        -- Terras Pestilentas Ocidentais
        "terras pestilentas ocidentais", "western plaguelands", "plaguelands", "andorhal",
        -- Terras Pestilentas Orientais
        "terras pestilentas orientais", "eastern plaguelands", "capela esperanca da luz", "light's hope chapel", "tyr's hand",
        -- Clareiras de Tirisfal
        "clareiras de tirisfal", "tirisfal glades", "tirisfal", "brill", "plangente", "deathknell",
        -- Floresta de Pinho de Prata
        "floresta de pinho de prata", "pinho de prata", "silverpine forest", "silverpine", "o sepulcro", "the sepulcher", "pirobrasa", "pyrewood",
        -- Selva do Espinhaço / Vale do Espinhaço
        "selva do espinhaco", "vale do espinhaco", "espinhaco", "stranglethorn vale", "stranglethorn", "angra do butim", "booty bay", "grom'gol", "gromgol", "cabo do espinhaco", "the cape of stranglethorn", "selva de espinhaco setentrional", "northern stranglethorn",
        -- Passagem de Ventomorto
        "passagem de ventomorto", "deadwind pass",
        -- TBC / expansões nos Reinos do Leste
        "floresta de petramargem", "eversong woods", "terra fantasma", "ghostlands", "tranquillien", "ilha de quel'danas", "isle of quel'danas", "terras altas do crepusculo", "twilight highlands",
        -- Capitais
        "cidade de ventobravo", "ventobravo", "stormwind city", "stormwind",
        "altaforja", "ironforge",
        "cidade baixa", "undercity",
        "luaprata", "cidade de luaprata", "silvermoon city", "silvermoon",
        -- Masmorras e Raides
        "minas mortas", "deadmines",
        "masmorras de ventobravo", "the stockade", "carcere de ventobravo", "stockade",
        "gnomeregan",
        "monasterio escarlate", "scarlet monastery",
        "bastilha da presa negra", "shadowfang keep",
        "uldaman",
        "templo de atal'hakkar", "sunken temple", "templo submerso",
        "abobadas negras", "blackrock depths", "cavernas da rocha negra", "brd",
        "pico da rocha negra", "blackrock spire", "brs", "lbrs", "ubrs",
        "nucleo derretido", "molten core",
        "covil asa negra", "blackwing lair", "bwl",
        "stratholme", "strat",
        "scolomantia", "scholomance", "scholo",
        "zul'gurub", "zg",
        "karazhan",
        "naxxramas", "naxx",
        -- Campos de Batalha
        "vale de alterac", "alterac valley", "av",
        "bacia arathi", "arathi basin", "ab",
    },
    kalimdor = {
        -- Durotar
        "durotar", "monte navalha", "razor hill", "vale dos desafios", "valley of trials", "sen'jin",
        -- Os Sertões
        "os sertoes", "sertoes", "sertao", "the barrens", "barrens", "encruzilhada", "the crossroads", "crossroads", "catraca", "ratchet", "taurajo", "sertoes setentrionais", "northern barrens", "sertoes meridionais", "southern barrens",
        -- Mulgore
        "mulgore", "aldeia casco sangrento", "bloodhoof village", "mesa vermelha", "red cloud mesa",
        -- Teldrassil
        "teldrassil", "dolanaar", "varzea das sombras", "shadowglen",
        -- Costa Negra
        "costa negra", "darkshore", "auberdine",
        -- Vale Gris
        "vale gris", "ashenvale", "astranaar", "splintertree",
        -- Cordilheira das Pedras Altas
        "cordilheira das pedras altas", "pedras altas", "stonetalon mountains", "stonetalon", "sol-pedra", "sun rock",
        -- Desolação
        "desolacao", "desolace", "nijel",
        -- Pântano Vulpino
        "pantano vulpino", "dustwallow marsh", "dustwallow", "theramore", "brackenwall",
        -- Feralas
        "feralas", "plumaluna", "feathermoon", "mojache",
        -- Mil Agulhas
        "mil agulhas", "thousand needles", "pista de corrida cintilante", "shimmering flats", "vento livre", "freewind post",
        -- Tanaris
        "tanaris", "geringotz", "gadgetzan", "porto de bondebico", "steamwheedle port",
        -- Cratera de Un'Goro
        "cratera de un'goro", "un'goro crater", "un'goro", "ungoro",
        -- Silithus
        "silithus", "forte cenariano", "cenarion hold",
        -- Hibérnia
        "hibernia", "winterspring", "visteterna", "everlook",
        -- Clareira da Lua
        "clareira da lua", "moonglade", "nighthaven",
        -- Mata Malevolente
        "mata malevolente", "felwood",
        -- Azshara
        "azshara", "valormok",
        -- Ilhas Draenei
        "ilha nevoa lazuli", "azuremyst isle", "azuremyst", "ilha nevoa sangrenta", "bloodmyst isle", "bloodmyst",
        -- Capitais
        "orgrimmar",
        "penhasco do trovao", "thunder bluff",
        "darnassus",
        "exodar", "o exodar",
        -- Masmorras e Raides
        "cavernas do braseiro", "ragefire chasm", "rfc",
        "cavernas dos lamentos", "wailing caverns", "wc",
        "profundezas negras", "blackfathom deeps", "bfd",
        "coroa dos espinhos", "razorfen kraul", "rfk",
        "labirinto dos espinhos", "razorfen downs", "rfd",
        "zul'farrak", "zf",
        "maraudon", "mara",
        "glug-glug", "dire maul", "dm",
        "ruinas de ahn'qiraj", "ruins of ahn'qiraj", "aq20",
        "templo de ahn'qiraj", "templo de ahnqiraj", "temple of ahn'qiraj", "aq40",
        "covil de onyxia", "onyxia's lair", "onyxia",
        -- Campos de Batalha
        "ravina brado guerreiro", "warsong gulch", "wsg",
    },
    outland = {
        "terralem", "outland",
        "peninsula fogo do inferno", "hellfire peninsula", "hellfire",
        "pantano zingaro", "zangarmarsh",
        "mata terokkar", "terokkar forest", "terokkar",
        "nagrand",
        "montanhas da lamina afiada", "blade's edge mountains", "blade's edge",
        "vale da lua negra", "shadowmoon valley", "shadowmoon",
        "eternevoa", "netherstorm",
        "shattrath", "cidade de shattrath", "shattrath city",
    },
    northrend = {
        "nortundria", "northrend",
        "fiorde uivante", "howling fjord",
        "tundra boreana", "borean tundra",
        "ermo das serpentes", "dragonblight",
        "colinas pardas", "grizzly hills",
        "zul'drak", "zuldrak",
        "bacia sholazar", "sholazar basin", "sholazar",
        "picos tempestuosos", "the storm peaks", "storm peaks",
        "coroa de gelo", "icecrown",
        "floresta do canto cristalino", "crystalsong forest",
        "conquista do inverno", "wintergrasp",
        "dalaran",
    }
}

--- Obtém o ID do mapa atual exibido no WorldMapFrame nativo.
---@return number|nil
function WorldMapController:getCurrentMapID()
    if WorldMapFrame and WorldMapFrame.GetMapID then
        local id = WorldMapFrame:GetMapID()
        if id and id > 0 then return id end
    end
    if C_Map and C_Map.GetBestMapForUnit then
        local id = C_Map.GetBestMapForUnit("player")
        if id and id > 0 then return id end
    end
    if GetCurrentMapAreaID then
        local id = GetCurrentMapAreaID()
        if id and id > 0 then return id end
    end
    return nil
end

--- Obtém o nome legível da região ou continente do mapa visualizado.
---@param mapID number|nil
---@return string
function WorldMapController:getCurrentMapName(mapID)
    if not mapID then
        mapID = self:getCurrentMapID()
    end
    if mapID and C_Map and C_Map.GetMapInfo then
        local info = C_Map.GetMapInfo(mapID)
        if info and info.name and info.name ~= "" then
            return info.name
        end
    end
    if GetRealZoneText then
        local z = GetRealZoneText()
        if z and z ~= "" then return z end
    end
    if GetZoneText then
        local z = GetZoneText()
        if z and z ~= "" then return z end
    end
    local curL = (_G.GM and _G.GM.L) or _G.L or L
    return (curL and curL["CURRENT_REGION"]) or "Current Region"
end

--- Obtém (ou constrói e cacheia 1 vez por mapID) os metadados do mapa e a lista de filhos limpos de C_Map.GetMapChildrenInfo.
---@param currentMapID number|nil
---@param currentMapName string|nil
---@return table
function WorldMapController:_getMapMeta(currentMapID, currentMapName)
    self._mapMetaCache = self._mapMetaCache or {}
    local cacheKey = (currentMapID and currentMapID > 0) and currentMapID or ("N:" .. tostring(currentMapName or ""))
    local cached = self._mapMetaCache[cacheKey]
    if cached then
        return cached
    end

    local cleanCurrent = cleanString(currentMapName)
    local mapInfo = currentMapID and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(currentMapID)
    local mapType = mapInfo and mapInfo.mapType

    local isWorld = false
    local isContinent = false
    local continentKey = nil

    -- Detecção de Mundo / Azeroth / Cósmico
    if mapType == 0 or mapType == 1 or currentMapID == 947 or currentMapID == 946
        or cleanCurrent == "azeroth" or cleanCurrent == "mundo" or cleanCurrent == "world" then
        isWorld = true
    -- Detecção de Continente
    elseif mapType == 2
        or currentMapID == 1415 or currentMapID == 1414 or currentMapID == 1945 or currentMapID == 113
        or cleanCurrent:find("reinos do leste", 1, true) or cleanCurrent:find("eastern kingdoms", 1, true)
        or cleanCurrent:find("kalimdor", 1, true)
        or cleanCurrent:find("terralem", 1, true) or cleanCurrent:find("outland", 1, true)
        or cleanCurrent:find("nortundria", 1, true) or cleanCurrent:find("northrend", 1, true) then
        isContinent = true
    end

    local cleanChildren = {}
    if isContinent then
        if currentMapID == 1415 or cleanCurrent:find("reinos do leste", 1, true) or cleanCurrent:find("eastern kingdoms", 1, true) then
            continentKey = "eastern_kingdoms"
        elseif currentMapID == 1414 or cleanCurrent:find("kalimdor", 1, true) then
            continentKey = "kalimdor"
        elseif currentMapID == 1945 or cleanCurrent:find("terralem", 1, true) or cleanCurrent:find("outland", 1, true) then
            continentKey = "outland"
        elseif currentMapID == 113 or cleanCurrent:find("nortundria", 1, true) or cleanCurrent:find("northrend", 1, true) then
            continentKey = "northrend"
        end

        if currentMapID and C_Map and C_Map.GetMapChildrenInfo then
            local children = C_Map.GetMapChildrenInfo(currentMapID)
            if children and type(children) == "table" then
                local seenChild = {}
                for _, child in ipairs(children) do
                    if child and child.name and child.name ~= "" then
                        local cleanChild = cleanString(child.name)
                        if cleanChild ~= "" and not seenChild[cleanChild] then
                            seenChild[cleanChild] = true
                            cleanChildren[#cleanChildren + 1] = cleanChild
                        end
                    end
                end
            end
        end
    end

    local meta = {
        cleanCurrent = cleanCurrent,
        mapType = mapType,
        isWorld = isWorld,
        isContinent = isContinent,
        continentKey = continentKey,
        cleanChildren = cleanChildren,
        zoneMatchCache = {},
        zoneMatchCount = 0,
    }
    self._mapMetaCache[cacheKey] = meta
    return meta
end

local function isShortWordMatch(haystack, needle)
    local escaped = needle:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
    return ((" " .. haystack .. " "):find("[^%w]" .. escaped .. "[^%w]") ~= nil)
end

local function isZonePatternMatch(cleanMZone, zonePattern)
    if cleanMZone == "" or zonePattern == "" then return false end
    if cleanMZone == zonePattern then return true end
    if #zonePattern <= 3 then
        return isShortWordMatch(cleanMZone, zonePattern)
    end
    if #cleanMZone <= 3 then
        return isShortWordMatch(zonePattern, cleanMZone)
    end
    return (cleanMZone:find(zonePattern, 1, true) ~= nil) or (zonePattern:find(cleanMZone, 1, true) ~= nil)
end

--- Verifica se a zona do membro pertence à região, continente ou mundo visualizado no mapa.
---@param memberZone string|nil
---@param currentMapName string
---@param currentMapID number|nil
---@return boolean, boolean, boolean @matches, isContinent, isWorld
function WorldMapController:isZoneMatch(memberZone, currentMapName, currentMapID)
    local meta = self:_getMapMeta(currentMapID, currentMapName)
    local isWorld = meta.isWorld
    local isContinent = meta.isContinent

    local cleanMZone = cleanString(memberZone)
    if cleanMZone == "" then
        return false, isContinent, isWorld
    end

    -- Se for visão global do Mundo: qualquer membro online na guilda é considerado presente
    if isWorld then
        return true, false, true
    end

    local cachedRes = meta.zoneMatchCache[cleanMZone]
    if cachedRes ~= nil then
        return cachedRes, isContinent, false
    end

    local matched = false

    -- Se for visão de Continente: usa dicionário pré-definido + filhos já normalizados e cacheados por mapID
    if isContinent then
        local continentKey = meta.continentKey
        if continentKey and CONTINENT_ZONES[continentKey] then
            local patterns = CONTINENT_ZONES[continentKey]
            for i = 1, #patterns do
                local zonePattern = patterns[i]
                if isZonePatternMatch(cleanMZone, zonePattern) then
                    matched = true
                    break
                end
            end
        end

        if not matched and meta.cleanChildren then
            local children = meta.cleanChildren
            for i = 1, #children do
                local cleanChild = children[i]
                if isZonePatternMatch(cleanMZone, cleanChild) then
                    matched = true
                    break
                end
            end
        end
    else
        -- 3. Visão de Zona específica regular
        local cleanCurrent = meta.cleanCurrent
        if cleanCurrent ~= "" then
            if isZonePatternMatch(cleanMZone, cleanCurrent) then
                matched = true
            end
        end
    end

    if meta.zoneMatchCount < 256 then
        meta.zoneMatchCache[cleanMZone] = matched
        meta.zoneMatchCount = meta.zoneMatchCount + 1
    end

    return matched, isContinent, false
end

--- Inicializa os ganchos com a interface do WorldMapFrame da Blizzard e eventos.
function WorldMapController:initHooks()
    if not WorldMapFrame then
        return
    end

    -- Vincula callbacks da View
    self._worldMapView:setOnScanCallback(function()
        if self._guildRosterService and self._guildRosterService.requestRosterUpdate then
            self._guildRosterService:requestRosterUpdate()
        end
        self:scanCurrentZone()
    end)

    self._worldMapView:setOnMemberClickCallback(function(memberData)
        if memberData and memberData.name then
            ChatFrame_OpenChat("/w " .. memberData.name .. " ")
        end
    end)

    -- Registra listener do LocationService para atualizar pinos em mudanças de lista/expiração
    -- (PEER_UPDATE já é consolidado pelo OnUpdate de 0.15s da WorldMapView, evitando redesenhos duplicados)
    if self._mapPinsEnabled and self._locationService and self._locationService.registerListener then
        self._locationService:registerListener(function(event)
            if event == "PEER_UPDATE" then
                return
            end
            if InCombatLockdown and InCombatLockdown() then
                return
            end
            if WorldMapFrame and WorldMapFrame:IsShown() and self._worldMapView then
                if IsInGuild and not IsInGuild() then
                    self._worldMapView:clearPins()
                else
                    self._worldMapView:updateRealtimePins()
                end
            end
        end)
    end

    -- Hook do WorldMapFrame OnShow: inicializa UI, exibe o painel e varre os membros da região (bloqueado em combate para evitar UI Taint)
    WorldMapFrame:HookScript("OnShow", function()
        if InCombatLockdown and InCombatLockdown() then
            return
        end
        local showBtn = true
        local autoScan = true
        if _G.GM and _G.GM.settingsService then
            if _G.GM.settingsService:get("showWorldMapButton") == false then
                showBtn = false
            end
            if _G.GM.settingsService:get("autoScanWorldMap") == false then
                autoScan = false
            end
        end

        if not self._mapPinsEnabled and not showBtn then
            return
        end

        self._worldMapView:initWorldMapUI()

        if IsInGuild and not IsInGuild() then
            self._worldMapView:renderNoGuild()
            if showBtn then
                self._worldMapView:showPanel()
            else
                self._worldMapView:hidePanel()
            end
            return
        end

        -- Garante que o banco de dados da guilda ativa está carregado para o personagem atual
        if _G.GM and _G.GM.switchActiveGuild then
            _G.GM.switchActiveGuild()
        end
        if self._guildRosterService and self._guildRosterService.requestRosterUpdate then
            self._guildRosterService:requestRosterUpdate()
        end

        if self._mapPinsEnabled then
            if self._locationService and self._locationService.requestPositions then
                self._locationService:requestPositions()
            end
            self._worldMapView:updateRealtimePins()
        end

        if showBtn then
            -- Passa skipScan = true para respeitar autoScanWorldMap e evitar scanCurrentZone() duplicado no mesmo frame
            self._worldMapView:showPanel(true)
        else
            self._worldMapView:hidePanel()
        end

        if autoScan and showBtn then
            if not (InCombatLockdown and InCombatLockdown()) then
                self:scanCurrentZone()
            end
            self:startPeriodicUpdate()
        elseif self._mapPinsEnabled then
            self._worldMapView:updateRealtimePins()
        end

        if self._mapPinsEnabled and C_Timer and C_Timer.After then
            C_Timer.After(0.15, function()
                if InCombatLockdown and InCombatLockdown() then return end
                if WorldMapFrame and WorldMapFrame:IsShown() then
                    if self._locationService and self._locationService.requestPositions then
                        self._locationService:requestPositions()
                    end
                    self._worldMapView:updateRealtimePins()
                end
            end)
        end
    end)

    -- Apenas 1 hook oficial de troca de mapa (OnMapChanged ou fallback SetMapID), com guarda de combate
    local function handleMapChanged()
        if InCombatLockdown and InCombatLockdown() then return end
        if not (WorldMapFrame and WorldMapFrame:IsShown()) then return end
        if IsInGuild and not IsInGuild() then
            if self._worldMapView then self._worldMapView:renderNoGuild() end
        else
            if self._mapPinsEnabled and self._worldMapView then
                self._worldMapView:updateRealtimePins()
            end
            if self._worldMapView and self._worldMapView:isPanelShown() then
                self:scanCurrentZone()
            end
        end
    end

    if WorldMapFrame.OnMapChanged then
        pcall(hooksecurefunc, WorldMapFrame, "OnMapChanged", handleMapChanged)
    elseif WorldMapFrame.SetMapID then
        pcall(hooksecurefunc, WorldMapFrame, "SetMapID", handleMapChanged)
    end

    -- Hook do WorldMapFrame OnHide: interrompe atualizações periódicas e garante limpeza de pinos
    WorldMapFrame:HookScript("OnHide", function()
        self:stopPeriodicUpdate()
        self._pendingEventRefresh = false
        if self._mapPinsEnabled and not (InCombatLockdown and InCombatLockdown()) then
            self._worldMapView:clearPins()
        end
    end)

    -- Frame de eventos para monitorar atualizações de mapa e roster da guilda (com guarda de combate + debounce)
    local eventFrame = CreateFrame("Frame")
    eventFrame:RegisterEvent("ZONE_CHANGED")
    eventFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    eventFrame:RegisterEvent("ZONE_CHANGED_INDOORS")
    eventFrame:RegisterEvent("PLAYER_LOGIN")
    eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
    eventFrame:RegisterEvent("GUILD_ROSTER_UPDATE")
    eventFrame:RegisterEvent("PLAYER_GUILD_UPDATE")
    pcall(function() eventFrame:RegisterEvent("WORLD_MAP_UPDATE") end)

    local function runDebouncedMapEventRefresh()
        if InCombatLockdown and InCombatLockdown() then return end
        if not (WorldMapFrame and WorldMapFrame:IsShown()) then return end
        if IsInGuild and not IsInGuild() then
            self._worldMapView:renderNoGuild()
        else
            local showBtn = not (_G.GM and _G.GM.settingsService and _G.GM.settingsService:get("showWorldMapButton") == false)
            if showBtn then
                self:scanCurrentZone()
            end
            if self._mapPinsEnabled then
                if self._locationService and self._locationService.requestPositions then
                    self._locationService:requestPositions()
                end
                self._worldMapView:updateRealtimePins()
            end
        end
    end

    eventFrame:SetScript("OnEvent", function(_, event, arg1)
        if event == "PLAYER_GUILD_UPDATE" and arg1 and arg1 ~= "player" then
            return
        end
        if event == "PLAYER_GUILD_UPDATE" or event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_LOGIN" then
            if _G.GM and _G.GM.switchActiveGuild then
                _G.GM.switchActiveGuild()
            end
        end
        if InCombatLockdown and InCombatLockdown() then return end
        if not (WorldMapFrame and WorldMapFrame:IsShown()) then return end

        if C_Timer and C_Timer.After then
            if not self._pendingEventRefresh then
                self._pendingEventRefresh = true
                C_Timer.After(0.15, function()
                    self._pendingEventRefresh = false
                    runDebouncedMapEventRefresh()
                end)
            end
        else
            runDebouncedMapEventRefresh()
        end
    end)

    self._eventFrame = eventFrame

    -- Inicializa a UI caso o mapa já esteja visível
    if WorldMapFrame:IsShown() then
        local showBtn = not (_G.GM and _G.GM.settingsService and _G.GM.settingsService:get("showWorldMapButton") == false)
        if self._mapPinsEnabled or showBtn then
            self._worldMapView:initWorldMapUI()
            if showBtn then
                self._worldMapView:showPanel()
            end
            if IsInGuild and not IsInGuild() then
                self._worldMapView:renderNoGuild()
            else
                if self._mapPinsEnabled then
                    if self._locationService and self._locationService.requestPositions then
                        self._locationService:requestPositions()
                    end
                    self._worldMapView:updateRealtimePins()
                end
                if showBtn then
                    self:scanCurrentZone()
                end
            end
        end
    end
end

--- Inicia o timer de atualização enquanto o WorldMapFrame estiver aberto.
function WorldMapController:startPeriodicUpdate()
    if self._updateTicker then return end

    if C_Timer and C_Timer.NewTicker then
        self._updateTicker = C_Timer.NewTicker(2.5, function()
            if InCombatLockdown and InCombatLockdown() then return end
            if WorldMapFrame and WorldMapFrame:IsShown() then
                if IsInGuild and not IsInGuild() then
                    self._worldMapView:renderNoGuild()
                elseif self._worldMapView and self._worldMapView:isPanelShown() then
                    self:scanCurrentZone()
                end
            else
                self:stopPeriodicUpdate()
            end
        end)
    end
end

--- Interrompe o timer de atualização.
function WorldMapController:stopPeriodicUpdate()
    if self._updateTicker then
        self._updateTicker:Cancel()
        self._updateTicker = nil
    end
end

--- Varre e filtra os membros da guilda presentes no mapa/região/continente atual.
function WorldMapController:scanCurrentZone()
    if InCombatLockdown and InCombatLockdown() then
        return
    end
    if IsInGuild and not IsInGuild() then
        if self._worldMapView then
            self._worldMapView:renderNoGuild()
        end
        return
    end

    local currentMapID = self:getCurrentMapID()
    local currentMapName = self:getCurrentMapName(currentMapID)
    self._lastMapID = currentMapID

    local regionMembers = {}

    -- Determina o escopo do mapa visualizado (Continente, Mundo ou Zona) via metadados cacheados por mapID
    local mapMeta = self:_getMapMeta(currentMapID, currentMapName)
    local isContinent = mapMeta.isContinent
    local isWorld = mapMeta.isWorld

    -- Identificação rigorosa do jogador local por GUID e Nome Completo (nome e sobrenome)
    local myGUID = UnitGUID and UnitGUID("player")
    local rawMyName = UnitName and UnitName("player") or ""
    local myName = (rawMyName:match("^[^-]+") or rawMyName):match("^%s*(.-)%s*$") or ""
    local myNameLower = myName:lower()
    local myFullName = ""

    local function matchesMyFirstName(candidate)
        if type(candidate) ~= "string" or candidate == "" or not candidate:find("%s") then
            return false
        end
        if myNameLower == "" then return true end
        local candFirst = (candidate:match("^(%S+)") or candidate):lower()
        return candFirst == myNameLower
    end

    if myName:find("%s") then
        myFullName = myName
    else
        if myGUID and myGUID ~= "" and self._memberService then
            if self._memberService.getMemberByGuid then
                local mByGuid = self._memberService:getMemberByGuid(myGUID)
                if mByGuid and mByGuid:getName() and matchesMyFirstName(mByGuid:getName()) then
                    myFullName = mByGuid:getName()
                end
            end
            if myFullName == "" and self._memberService.resolvePlayerFullName then
                local resolved = self._memberService:resolvePlayerFullName(true)
                if resolved and matchesMyFirstName(resolved) then
                    myFullName = resolved
                end
            end
        end

        if myFullName == "" and _G.GM and _G.GM.memberController and _G.GM.memberController.resolvePlayerFullName then
            local resolved = _G.GM.memberController:resolvePlayerFullName(true)
            if resolved and matchesMyFirstName(resolved) then
                myFullName = resolved
            end
        end

        if myFullName == "" and self._memberService and self._memberService.resolveFullName then
            local resolved = self._memberService:resolveFullName(myName)
            if resolved and matchesMyFirstName(resolved) then
                myFullName = resolved
            end
        end
    end

    if myFullName == "" then
        myFullName = myName
    end

    -- Pré-calcula cleanString do jogador local uma única vez fora dos loops
    local cMyFull = cleanString(myFullName)
    local cMyFullHasSpace = (cMyFull:find("%s") ~= nil)
    local cMyName = cleanString(myName)

    local addedByName = {}
    local addedByGuid = {}

    local function registerAddedMember(name, guid)
        if guid and guid ~= "" then
            addedByGuid[guid] = true
        end
        if name and name ~= "" then
            local lower = name:lower():match("^%s*(.-)%s*$")
            if lower and lower ~= "" then
                addedByName[lower] = true
            end
            local clean = cleanString(name)
            if clean ~= "" then
                addedByName[clean] = true
            end
        end
    end

    local function isLocalPlayer(name, guid)
        if guid and myGUID and guid ~= "" and guid == myGUID then
            return true
        end
        if not name or name == "" then return false end
        local cName = cleanString(name)
        if cMyFull ~= "" and cName == cMyFull then
            return true
        end
        -- Se name for apenas primeiro nome e bater com myName, mas o jogador tiver nome e sobrenome,
        -- só considera o jogador local se resolver para myFullName
        if not cName:find("%s") and self._memberService and self._memberService.resolveFullName then
            local res = self._memberService:resolveFullName(name)
            if res and res ~= "" and res:find("%s") then
                return cleanString(res) == cMyFull
            end
        end
        if not cName:find("%s") and not cMyFullHasSpace and cName == cMyName then
            return true
        end
        return false
    end

    -- Busca O(1) do jogador local (evita varrer getAllMembers() + 19 gsub por membro a cada 2.5s)
    local myMember = nil
    if self._memberService then
        if myGUID and myGUID ~= "" and self._memberService.getMemberByGuid then
            myMember = self._memberService:getMemberByGuid(myGUID)
        end
        if not myMember and myFullName ~= "" and self._memberService.getMemberExact then
            myMember = self._memberService:getMemberExact(myFullName)
        end
        if not myMember and myFullName ~= "" and self._memberService.getMember then
            myMember = self._memberService:getMember(myFullName)
        end
    end

    if myGUID and myGUID ~= "" then
        addedByGuid[myGUID] = true
    end
    if myFullName ~= "" then
        registerAddedMember(myFullName, myGUID)
    end
    if myMember then
        registerAddedMember(myMember:getName(), myMember:getGuid())
    end
    if myName ~= "" and not myFullName:find("%s") then
        registerAddedMember(myName, myGUID)
    end

    -- 1. Verifica se o jogador local está na região / continente / mundo visualizado no mapa
    local myZone = GetRealZoneText() or GetZoneText() or ""
    local isLocalInZone = self:isZoneMatch(myZone, currentMapName, currentMapID)

    if isLocalInZone and (myFullName ~= "" or myName ~= "") then
        local _, unitClassToken = UnitClass("player")
        local displayName = (myFullName ~= "") and myFullName or ((myMember and myMember:getName() and myMember:getName() ~= "") and myMember:getName() or myName)
        local myRank = myMember and myMember:getRankName()
        local highlightSelf = true
        if _G.GM and _G.GM.settingsService and _G.GM.settingsService:get("highlightSelfOnMap") == false then
            highlightSelf = false
        end
        local isPtLoc = (_G.GM and _G.GM.GetLocale and _G.GM.GetLocale() == "ptBR")
        local selfTag = isPtLoc and "Você" or "You"
        local rankDisplay = (myRank and myRank ~= "") and myRank or (isPtLoc and "Membro" or "Member")
        if highlightSelf then
            rankDisplay = (myRank and myRank ~= "") and (myRank .. " (" .. selfTag .. ")") or selfTag
        end
        local myLevel = (myMember and myMember:getLevel() and myMember:getLevel() > 0) and myMember:getLevel() or (UnitLevel("player") or 1)
        local myClass = (myMember and myMember:getClass() and myMember:getClass() ~= "") and myMember:getClass() or (unitClassToken or "")
        local myClassDisplay = (myMember and myMember:getClassDisplayName() and myMember:getClassDisplayName() ~= "") and myMember:getClassDisplayName() or (UnitClass("player") or "")

        local myData = {
            name = displayName,
            level = myLevel,
            class = myClass,
            classDisplayName = myClassDisplay,
            rankName = rankDisplay,
            publicNote = myMember and myMember:getPublicNote() or "",
            officerNote = myMember and myMember:getOfficerNote() or "",
            zone = myZone,
            isOnline = true,
            isSelf = highlightSelf,
        }
        table.insert(regionMembers, myData)
        registerAddedMember(displayName, myGUID)
    end

    -- 2. Varre diretamente a API do Roster nativo da Blizzard (dados ao vivo de quem está online)
    -- Valida e resolve nome e sobrenome rigorosamente para garantir a presença e distinção de homônimos
    local activeNames = self._guildRosterService and self._guildRosterService.getActiveRosterNames and self._guildRosterService:getActiveRosterNames()
    local activeGuids = self._guildRosterService and self._guildRosterService.getActiveRosterGuids and self._guildRosterService:getActiveRosterGuids()

    if GetNumGuildMembers and GetGuildRosterInfo then
        local num = GetNumGuildMembers() or 0
        if num == 0 and self._guildRosterService and self._guildRosterService.requestRosterUpdate then
            self._guildRosterService:requestRosterUpdate()
        end
        for i = 1, num do
            local gName, gRankName, _, gLevel, gClassDisplayName, gZone,
                  gPublicNote, gOfficerNote, gIsOnline, _, gClassFileName,
                  _, _, _, _, _, gGuid = GetGuildRosterInfo(i)
            if gName then
                local gClean = gName:match("^[^-]+") or gName
                gClean = gClean:match("^%s*(.-)%s*$") or gClean

                -- Completa sobrenome via GUID/repositório SOMENTE quando o roster veio sem sobrenome
                -- e o primeiro nome coincide (evita sobrescrever nome recém-alterado pelo membro)
                if not gClean:find("%s") then
                    local gCleanFirstLower = gClean:lower()
                    if gGuid and gGuid ~= "" and self._memberService and self._memberService.getMemberByGuid then
                        local gm = self._memberService:getMemberByGuid(gGuid)
                        if gm and gm:getName() and gm:getName():find("%s") then
                            local gmFirst = (gm:getName():match("^(%S+)") or ""):lower()
                            if gmFirst == gCleanFirstLower then
                                gClean = gm:getName()
                            end
                        end
                    end
                    if not gClean:find("%s") and self._memberService and self._memberService.resolveFullName then
                        local res = self._memberService:resolveFullName(gClean)
                        if res and res ~= "" and res:find("%s") then
                            local resFirst = (res:match("^(%S+)") or ""):lower()
                            if resFirst == gCleanFirstLower then
                                gClean = res
                            end
                        end
                    end
                end

                local gLower = gClean:lower()
                local gCleanStr = cleanString(gClean)
                local isOnline = (gIsOnline == 1 or gIsOnline == true)

                if isOnline
                    and not isLocalPlayer(gClean, gGuid)
                    and not (gGuid and gGuid ~= "" and addedByGuid[gGuid])
                    and not addedByName[gLower]
                    and not addedByName[gCleanStr] then

                    local match = self:isZoneMatch(gZone, currentMapName, currentMapID)
                    if match then
                        local peer = self._locationService and self._locationService:getPeer(gClean)
                        local isAddon = (peer ~= nil)
                        local finalZone = (peer and peer.zoneName and peer.zoneName ~= "" and peer.zoneName ~= "Azeroth") and peer.zoneName or (gZone or "")
                        local data = {
                            name = gClean,
                            level = tonumber(gLevel) or 1,
                            class = gClassFileName or "",
                            classDisplayName = gClassDisplayName or gClassFileName or "",
                            rankName = gRankName or "",
                            publicNote = gPublicNote or "",
                            officerNote = gOfficerNote or "",
                            zone = finalZone,
                            isOnline = true,
                            isSelf = false,
                            isAddonUser = isAddon,
                            peerData = peer,
                            x = peer and peer.x,
                            y = peer and peer.y,
                            facing = peer and peer.facing,
                            mapID = peer and peer.mapID,
                        }
                        table.insert(regionMembers, data)
                        registerAddedMember(gClean, gGuid)
                    end
                end
            end
        end
    end

    -- 3. Membros que usam o AddOn (LocationService peers, incluindo simulações de teste como /gmloc test)
    if self._locationService then
        local peers = self._locationService:getPeers() or {}
        local seenPeers = {}
        for pName, p in pairs(peers) do
            if p and not seenPeers[p] then
                seenPeers[p] = true
                local peerFullName = p.fullName or p.name or pName
                if self._memberService and not peerFullName:find("%s") and self._memberService.resolveFullName then
                    local res = self._memberService:resolveFullName(peerFullName)
                    if res and res ~= "" and res:find("%s") then
                        local resFirst = (res:match("^(%S+)") or ""):lower()
                        if resFirst == peerFullName:lower() then
                            peerFullName = res
                        end
                    end
                end
                local cleanPName = cleanString(peerFullName)
                local lowerPName = peerFullName:lower():match("^%s*(.-)%s*$")
                local pGuid = p.guid

                -- Garante que o peer pertença à guilda atual ativa
                local inRoster = true
                if activeNames and next(activeNames) ~= nil then
                    inRoster = activeNames[lowerPName] or activeNames[cleanPName] or (p.name and activeNames[p.name:lower()])
                end

                if inRoster
                    and not isLocalPlayer(peerFullName, pGuid)
                    and not (pGuid and pGuid ~= "" and addedByGuid[pGuid])
                    and not addedByName[lowerPName]
                    and not addedByName[cleanPName]
                    and not (self._locationService.isSelf and self._locationService:isSelf(pName, peerFullName)) then
                    local peerZone = p.zoneName or ""
                    local match = isWorld or self:isZoneMatch(peerZone, currentMapName, currentMapID)
                    if match then
                        local pData = {
                            name = peerFullName,
                            level = p.level or 1,
                            class = p.classFile or "WARRIOR",
                            classDisplayName = p.classFile or "Warrior",
                            rankName = (p.guild and p.guild ~= "") and p.guild or "GPS AddOn",
                            publicNote = "Sincronizado via GPS AddOn",
                            officerNote = "",
                            zone = peerZone,
                            isOnline = true,
                            isSelf = false,
                            isAddonUser = true,
                        }
                        table.insert(regionMembers, pData)
                        registerAddedMember(peerFullName, pGuid)
                    end
                end
            end
        end
    end

    -- Ordenação: Jogador local primeiro, depois por nível decrescente, depois por nome alfabético
    table.sort(regionMembers, function(a, b)
        if a.isSelf then return true end
        if b.isSelf then return false end
        if (a.level or 0) ~= (b.level or 0) then
            return (a.level or 0) > (b.level or 0)
        end
        return (a.name or ""):lower() < (b.name or ""):lower()
    end)

    -- Atualiza a View do Mapa passando os flags de continente e mundo
    self._worldMapView:renderMembers(regionMembers, currentMapName, isContinent, isWorld)
end
