local addonName = ...

---@class LocationService
--- ServiÃ§o de comunicaÃ§Ã£o peer-to-peer em tempo real para sincronizaÃ§Ã£o de
--- coordenadas geogrÃ¡ficas, orientaÃ§Ã£o e zona entre membros da guilda com o GuildManager.
--- Transmite via Grupo (PARTY/RAID), Guilda (GUILD) e canais globais ("GMShare" e "AJShare").
--- Totalmente nativo, autÃ´nomo, seguro e compatÃ­vel com a arquitetura Zero Taint.
LocationService = {}
LocationService.__index = LocationService

local CACHED_ADDON_VERSION = nil

--- Sanitiza uma string de versão de addon recebida pela rede ou dos metadados do TOC.
---@param rawVer any
---@return string
local function sanitizeVersionString(rawVer)
    if type(rawVer) ~= "string" and type(rawVer) ~= "number" then
        return ""
    end
    local s = tostring(rawVer):gsub("[:~%s]+", "")
    s = s:gsub("^[vV]", "")
    if #s > 16 then
        s = s:sub(1, 16)
    end
    return s
end

--- Obtém a versão local do AddOn a partir dos metadados do TOC (com cache).
---@return string
function LocationService:getLocalAddonVersion()
    if CACHED_ADDON_VERSION and CACHED_ADDON_VERSION ~= "" then
        return CACHED_ADDON_VERSION
    end
    local ver = nil
    if C_AddOns and C_AddOns.GetAddOnMetadata then
        ver = C_AddOns.GetAddOnMetadata(addonName or "GuildManagerForever", "Version")
    elseif GetAddOnMetadata then
        ver = GetAddOnMetadata(addonName or "GuildManagerForever", "Version")
    end
    local clean = sanitizeVersionString(ver)
    if clean == "" then
        clean = "1.4.3"
    end
    CACHED_ADDON_VERSION = clean
    return clean
end

local function compareEmpty(v)
    return v == ""
end

--- Verifica com seguranÃ§a se um valor Ã© um "Secret Value" (WoW 11.0+ / 12.0+ / Classic Beta)
---@param val any
---@return boolean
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

local PRIMARY_PREFIX = "GM_POS"
local FALLBACK_PREFIX = "AJ_POS"
local SYNC_PREFIX = "GM_SYNC"
local COMM_CHANNEL_NAME = "AJShare"

local MOVE_THROTTLE = 1.5     -- Intervalo quando o jogador está em movimento (1.5s)
local FULL_NAME_CACHE_TTL = 60.0 -- TTL do cache de nome local (inclusive para jogadores sem sobrenome)
local IDLE_HEARTBEAT = 5.0    -- Intervalo de heartbeat quando o jogador está parado (5.0s)
local PEER_TIMEOUT = 45.0     -- Tempo sem sinal para considerar o jogador offline (45s)

--- Envia mensagem de addon com suporte a ChatThrottleLib e guarda contra InCombatLockdown / InChatMessagingLockdown
local function safeSendAddonMessage(prefix, text, channel, target, prio)
    if not prefix or not text or not channel then return end
    if InCombatLockdown and InCombatLockdown() then return end
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
        return
    end
    prio = prio or "NORMAL"
    if _G.ChatThrottleLib and _G.ChatThrottleLib.SendAddonMessage then
        pcall(_G.ChatThrottleLib.SendAddonMessage, _G.ChatThrottleLib, prio, prefix, text, channel, target)
        return
    end
    local Send = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or _G.SendAddonMessage
    if Send then
        if target then
            pcall(Send, prefix, text, channel, target)
        else
            pcall(Send, prefix, text, channel)
        end
    end
end

--- Registra com seguranÃ§a todos os prefixos de mensagem utilizados pelo AddOn
function LocationService:registerPrefixes()
    local Register = (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) or _G.RegisterAddonMessagePrefix
    if Register then
        pcall(Register, PRIMARY_PREFIX)
        pcall(Register, FALLBACK_PREFIX)
        pcall(Register, SYNC_PREFIX)
        pcall(Register, "GuildManager")
    end
end

-- Registra os prefixos de mensagem imediatamente no carregamento do arquivo
LocationService:registerPrefixes()

--- Construtor do LocationService.
---@param memberService MemberService|nil
---@return LocationService
function LocationService:new(memberService)
    local instance = setmetatable({}, self)
    instance._memberService = memberService
    instance._peers = {}
    instance._listeners = {}
    instance._channelNumber = nil
    instance._channelNumbers = {}
    instance._silencedChannels = {}
    instance._lastJoinAttempt = 0
    instance._myPlayerName = nil
    instance._myFullName = nil
    instance._myFullNameCachedBase = nil
    instance._myFullNameCachedAt = 0
    instance._lastSendTime = GetTime and GetTime() or 0
    instance._lastSentX = -1
    instance._lastSentY = -1
    instance._lastSentFacing = -1
    instance._lastSentMapID = -1
    instance._lastReqTime = 0
    instance._eventFrame = nil

    return instance
end

--- Registra um callback para ser notificado de eventos de pares (PEER_UPDATE, PEER_EXPIRED, PEER_LIST_CHANGED)
---@param callback function
function LocationService:registerListener(callback)
    if type(callback) == "function" then
        table.insert(self._listeners, callback)
    end
end

--- Alias de compatibilidade
---@param callback function
function LocationService:registerOnUsersChangedCallback(callback)
    self:registerListener(callback)
end

--- Notifica todos os listeners registrados
---@param event string
---@param peerName string|nil
---@param peerData table|nil
function LocationService:notifyListeners(event, peerName, peerData)
    for _, cb in ipairs(self._listeners) do
        pcall(cb, event, peerName, peerData)
    end
end

--- Retorna a tabela completa de pares remotos conectados
---@return table<string, table>
function LocationService:getPeers()
    return self._peers
end

--- ObtÃ©m os dados de um peer pelo nome (busca flexÃ­vel com/sem sobrenome, case-insensitive)
---@param name string
---@return table|nil
function LocationService:getPeer(name)
    if not name or name == "" then return nil end
    local exact = self._peers[name]
    if exact then return exact end

    local clean = name:match("^[^-]+") or name
    clean = clean:match("^%s*(.-)%s*$") or clean
    if self._peers[clean] then return self._peers[clean] end

    local lower = clean:lower()
    for pName, p in pairs(self._peers) do
        if pName:lower() == lower or (p.name and p.name:lower() == lower) or (p.fullName and p.fullName:lower() == lower) then
            return p
        end
    end

    -- Só usa fallback por primeiro nome quando o nome buscado não possui sobrenome E existe exatamente 1 peer único correspondente
    if not clean:find("%s") then
        local firstLower = lower
        local matchedPeer = nil
        for pName, p in pairs(self._peers) do
            local pFirst = pName:match("^(%S+)")
            if (pFirst and pFirst:lower() == firstLower) or pName:lower() == firstLower then
                if not matchedPeer then
                    matchedPeer = p
                elseif matchedPeer ~= p then
                    -- Homônimos ativos com o mesmo primeiro nome: retorna nil para evitar colisão
                    return nil
                end
            end
        end
        return matchedPeer
    end

    return nil
end

--- Registra ou atualiza um peer descoberto (via SyncService, eventos ou mensagem)
---@param peerName string
---@param extraData table|nil
function LocationService:touchPeer(peerName, extraData)
    if not peerName or peerName == "" or self:isSelf(peerName) then return end
    local clean = peerName:match("^[^-]+") or peerName
    clean = clean:match("^%s*(.-)%s*$") or clean

    local now = GetTime and GetTime() or 0
    local existing = self:getPeer(clean)

    if existing then
        existing.lastSeen = now
        if extraData then
            for k, v in pairs(extraData) do
                if v ~= nil then existing[k] = v end
            end
        end
    else
        local resolvedName = clean
        if self._memberService and self._memberService.resolveFullName then
            local r = self._memberService:resolveFullName(clean)
            if r and r ~= "" then resolvedName = r end
        end

        local peerData = {
            name = resolvedName,
            fullName = resolvedName,
            senderUnit = clean,
            mapID = (extraData and extraData.mapID) or 0,
            zoneName = (extraData and extraData.zoneName) or "Azeroth",
            x = (extraData and extraData.x) or 0,
            y = (extraData and extraData.y) or 0,
            facing = (extraData and extraData.facing) or 0,
            classFile = (extraData and extraData.classFile) or "WARRIOR",
            level = (extraData and extraData.level) or 1,
            race = (extraData and extraData.race) or "Desconhecido",
            guild = (extraData and extraData.guild) or "",
            addonVersion = (extraData and extraData.addonVersion) or nil,
            channel = "P2P",
            lastSeen = now,
            lastSeenClock = time and time() or 0,
        }
        self._peers[resolvedName] = peerData
        self:notifyListeners("PEER_UPDATE", resolvedName, peerData)
        self:notifyListeners("PEER_LIST_CHANGED")
    end
end

--- Retorna a quantidade de outros membros conectados via Addon
---@return number
function LocationService:getPeerCount()
    local count = 0
    local seen = {}
    for name, p in pairs(self._peers) do
        local pClean = (p.name or name):match("^[^-]+") or (p.name or name)
        pClean = pClean:match("^%s*(.-)%s*$") or pClean
        local lower = pClean:lower()
        if not seen[lower] and not self:isSelf(name) and not p.isTest then
            seen[lower] = true
            count = count + 1
        end
    end
    return count
end

--- Retorna os membros que estÃ£o atualmente em um determinado mapa
---@param mapID number
---@return table
function LocationService:getPeersForMap(mapID)
    if not mapID or mapID <= 0 then return {} end
    local list = {}
    local seen = {}
    for _, p in pairs(self._peers) do
        if p and p.mapID == mapID and p.x and p.y and (p.x > 0 or p.y > 0) then
            local lower = (p.fullName or p.name or ""):lower()
            if not seen[lower] then
                seen[lower] = true
                table.insert(list, p)
            end
        end
    end
    return list
end

--- Retorna lista amigÃ¡vel de usuÃ¡rios do AddOn para a UI
---@return table[]
function LocationService:getGuildAddonUsers()
    local users = {}
    local now = GetTime and GetTime() or 0
    local seen = {}

    -- Adiciona o jogador local com nome completo (nome e sobrenome)
    local myFullName = self:getLocalPlayerFullName()
    local myName = (myFullName and myFullName ~= "") and myFullName or (self._myPlayerName or (UnitName and UnitName("player")) or "VocÃª")
    local _, myClass = UnitClass and UnitClass("player") or nil
    local myLevel = UnitLevel and UnitLevel("player") or 1
    local myZone = GetRealZoneText and GetRealZoneText() or ""

    local myClean = myName:match("^[^-]+") or myName
    myClean = myClean:match("^%s*(.-)%s*$") or myClean
    seen[myClean:lower()] = true

    table.insert(users, {
        name = myName,
        class = myClass or "WARRIOR",
        level = myLevel,
        zone = myZone,
        addonVersion = self:getLocalAddonVersion(),
        isSelf = true,
        lastSeen = now,
    })

    -- Adiciona os outros membros conectados
    for _, p in pairs(self._peers) do
        local pName = p.fullName or p.name
        local cleanP = (pName or ""):match("^[^-]+") or pName
        cleanP = cleanP:match("^%s*(.-)%s*$") or cleanP
        local lower = cleanP:lower()

        if cleanP ~= "" and not seen[lower] and not self:isSelf(cleanP, pName) then
            seen[lower] = true
            table.insert(users, {
                name = p.fullName or p.name,
                class = p.classFile or "WARRIOR",
                level = p.level or 1,
                zone = p.zoneName or "Azeroth",
                guild = p.guild or "",
                addonVersion = p.addonVersion,
                isSelf = false,
                lastSeen = p.lastSeen or now,
                facing = p.facing or 0,
                x = p.x or 0,
                y = p.y or 0,
                mapID = p.mapID,
            })
        end
    end

    return users
end

--- Garante que o cliente não utilize canais de chat personalizados (Zero Throttle)
function LocationService:ensureGlobalChannels()
    if LeaveChannelByName then
        pcall(LeaveChannelByName, COMM_CHANNEL_NAME)
    end
    self._channelNumber = nil
end

--- ObtÃ©m as coordenadas geogrÃ¡ficas normalizadas (0.0 a 1.0) e orientaÃ§Ã£o do jogador local
---@return number|nil mapID, number|nil x, number|nil y, number facing
function LocationService:getLocalPosition()
    local mapID = nil
    if C_Map and C_Map.GetBestMapForUnit then
        local ok, id = pcall(C_Map.GetBestMapForUnit, "player")
        if ok and id and id > 0 then mapID = id end
    end
    if not mapID and GetCurrentMapAreaID then
        local ok, id = pcall(GetCurrentMapAreaID)
        if ok and id and id > 0 then mapID = id end
    end
    mapID = mapID or 0

    local x, y = nil, nil
    if mapID > 0 then
        if C_Map and C_Map.GetPlayerMapPosition then
            local ok, pos = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
            if ok and pos then
                if pos.GetXY then
                    local okXY, px, py = pcall(pos.GetXY, pos)
                    if okXY and px and py then x, y = px, py end
                elseif pos.x and pos.y then
                    x, y = pos.x, pos.y
                end
            end
        end
        if not x or not y then
            if GetPlayerMapPosition then
                local ok, px, py = pcall(GetPlayerMapPosition, "player")
                if ok and px and py then x, y = px, py end
            end
        end
    end

    local facing = 0
    if GetPlayerFacing then
        local ok, f = pcall(GetPlayerFacing)
        if ok and f then facing = f end
    end

    return mapID, x or 0, y or 0, facing
end

--- Extrai o primeiro nome normalizado em minúsculas para validação de correspondência.
---@param name string|nil
---@return string
local function getFirstNameLower(name)
    if type(name) ~= "string" or name == "" then return "" end
    local clean = (name:match("^[^-]+") or name):match("^%s*(.-)%s*$") or ""
    return (clean:match("^(%S+)") or clean):lower()
end

--- Verifica se um nome completo candidato é compatível com o nome ao vivo da Blizzard.
---@param liveName string
---@param candidate string|nil
---@return boolean
local function isCompatibleFullName(liveName, candidate)
    if type(candidate) ~= "string" or candidate == "" or not candidate:find("%s") then
        return false
    end
    local liveClean = ((liveName or ""):match("^[^-]+") or (liveName or "")):match("^%s*(.-)%s*$") or ""
    if liveClean == "" then
        return true
    end
    local candClean = (candidate:match("^[^-]+") or candidate):match("^%s*(.-)%s*$") or ""
    if liveClean:find("%s") then
        return candClean:lower() == liveClean:lower()
    end
    return getFirstNameLower(candClean) == liveClean:lower()
end

--- Atualiza as chaves de um peer em self._peers quando o nome do personagem muda (evita nomes antigos ou duplicados).
---@param oldName string
---@param newName string
function LocationService:renamePeer(oldName, newName)
    if not oldName or oldName == "" or not newName or newName == "" or oldName == newName then
        return
    end
    local oldClean = (oldName:match("^[^-]+") or oldName):match("^%s*(.-)%s*$") or oldName
    local newClean = (newName:match("^[^-]+") or newName):match("^%s*(.-)%s*$") or newName
    local oldLower = oldClean:lower()
    local oldFirstLower = getFirstNameLower(oldClean)
    local newFirst = newClean:match("^(%S+)") or newClean

    local matchedPeer = nil
    local keysToRemove = {}
    for k, p in pairs(self._peers) do
        if p then
            local kLower = type(k) == "string" and k:lower() or ""
            local pNameLower = type(p.name) == "string" and p.name:lower() or ""
            local pFullLower = type(p.fullName) == "string" and p.fullName:lower() or ""
            if kLower == oldLower or pNameLower == oldLower or pFullLower == oldLower
                or (oldFirstLower ~= "" and oldClean:find("%s") and (pFullLower == oldLower or (pNameLower == oldFirstLower and pFullLower == oldLower))) then
                matchedPeer = p
                table.insert(keysToRemove, k)
            end
        end
    end

    if not matchedPeer then
        return
    end

    -- Também remove quaisquer outras chaves que apontavam para o mesmo objeto peerData
    for k, p in pairs(self._peers) do
        if p == matchedPeer then
            self._peers[k] = nil
        end
    end
    for _, k in ipairs(keysToRemove) do
        self._peers[k] = nil
    end

    matchedPeer.name = newClean
    matchedPeer.fullName = newClean
    matchedPeer.displayName = newClean
    matchedPeer.senderUnit = newFirst

    self._peers[newClean] = matchedPeer
    if newFirst ~= "" and newFirst ~= newClean then
        self._peers[newFirst] = matchedPeer
    end

    self:notifyListeners("PEER_LIST_CHANGED")
end

--- Invalida o cache do nome completo do jogador local (chamado em PLAYER_ENTERING_WORLD, renameMember, scanRoster e troca de guilda).
function LocationService:invalidateLocalPlayerFullNameCache()
    self._myFullName = nil
    self._myFullNameCachedBase = nil
    self._myFullNameCachedAt = 0
end

--- Obtém o nome completo (nome e sobrenome, ou apenas nome se o personagem não tiver sobrenome) do jogador local.
--- Totalmente O(1) com cache + TTL (nunca executa loop em GetGuildRosterInfo no caminho de CHAT_MSG_ADDON / isSelf).
---@return string
function LocationService:getLocalPlayerFullName()
    local liveRaw = UnitName and UnitName("player")
    if liveRaw and liveRaw ~= "" then
        local liveClean = (liveRaw:match("^[^-]+") or liveRaw):match("^%s*(.-)%s*$") or liveRaw
        self._myPlayerName = liveClean
        local now = (GetTime and GetTime()) or 0

        -- Se a API nativa da Blizzard já retorna nome e sobrenome, prevalece sempre sobre qualquer cache/DB
        if liveClean:find("%s") then
            self._myFullName = liveClean
            self._myFullNameCachedBase = liveClean
            self._myFullNameCachedAt = now
            return liveClean
        end

        -- Cache válido para este mesmo nome base (cobre TANTO nomes com sobrenome QUANTO jogadores sem sobrenome)
        if self._myFullName and self._myFullName ~= "" and self._myFullNameCachedBase == liveClean then
            local cleanCached = (self._myFullName:match("^[^-]+") or self._myFullName):match("^%s*(.-)%s*$") or self._myFullName
            if isCompatibleFullName(liveClean, cleanCached) then
                return cleanCached
            end
            if cleanCached == liveClean and ((now - (self._myFullNameCachedAt or 0)) < FULL_NAME_CACHE_TTL or (InCombatLockdown and InCombatLockdown())) then
                return cleanCached
            end
        elseif self._myFullName and self._myFullName ~= "" and isCompatibleFullName(liveClean, self._myFullName) then
            local cleanCached = (self._myFullName:match("^[^-]+") or self._myFullName):match("^%s*(.-)%s*$") or self._myFullName
            self._myFullName = cleanCached
            self._myFullNameCachedBase = liveClean
            self._myFullNameCachedAt = now
            return cleanCached
        end

        -- Cache expirado ou personagem trocado: resolve apenas via lookup O(1) no banco local (JAMAIS varre GetGuildRosterInfo)
        local resolved = nil
        local myGUID = UnitGUID and UnitGUID("player")
        if myGUID and myGUID ~= "" and self._memberService then
            if self._memberService.getMemberByGuid then
                local m = self._memberService:getMemberByGuid(myGUID)
                if m and m:getName() and isCompatibleFullName(liveClean, m:getName()) then
                    resolved = m:getName()
                end
            end
            if not resolved and self._memberService.resolveFullName then
                local cand = self._memberService:resolveFullName(liveClean)
                if cand and isCompatibleFullName(liveClean, cand) then
                    resolved = cand
                end
            end
        end

        -- Cacheia o resultado encontrado OU o próprio liveClean (sem sobrenome) com TTL de 60s
        local finalName = resolved or liveClean
        self._myFullName = finalName
        self._myFullNameCachedBase = liveClean
        self._myFullNameCachedAt = now
        return finalName
    end

    if self._myFullName and self._myFullName ~= "" then
        local clean = self._myFullName:match("^[^-]+") or self._myFullName
        return clean:match("^%s*(.-)%s*$") or clean
    end

    return self._myPlayerName or ""
end

--- Solicita que todos os outros membros conectados reportem imediatamente suas posições
function LocationService:requestPositions()
    local now = GetTime and GetTime() or 0
    if (now - (self._lastReqTime or 0)) < 3.0 then return end
    self._lastReqTime = now

    local myName = self:getLocalPlayerFullName()
    local myVersion = self:getLocalAddonVersion()
    local payload = string.format("POS_REQ:%s:%s", myName, myVersion)

    if IsInGuild and IsInGuild() then
        safeSendAddonMessage(PRIMARY_PREFIX, payload, "GUILD", nil, "NORMAL")
    elseif IsInRaid and IsInRaid() then
        safeSendAddonMessage(PRIMARY_PREFIX, payload, "RAID", nil, "NORMAL")
    elseif IsInGroup and IsInGroup() then
        safeSendAddonMessage(PRIMARY_PREFIX, payload, "PARTY", nil, "NORMAL")
    end
end

--- Transmite as coordenadas do jogador em tempo real para todos os canais disponíveis
---@param force boolean|nil
function LocationService:sendPosition(force)
    local now = GetTime and GetTime() or 0
    local minThrottle = force and 0.5 or 1.0
    if (now - self._lastSendTime) < minThrottle then return end

    -- Otimização AFK/parado: com WorldMap fechado e velocidade 0, evita chamar C_Map / alocar Vector2D a cada 0.75s
    if not force then
        local mapOpen = WorldMapFrame and WorldMapFrame:IsShown()
        if not mapOpen and self._lastSentX and self._lastSentX >= 0 then
            local speed = GetUnitSpeed and GetUnitSpeed("player") or nil
            if speed == 0 and (now - (self._lastPosPollTime or 0)) < 5.0 then
                return
            end
        end
    end
    self._lastPosPollTime = now

    local mapID, x, y, facing = self:getLocalPosition()
    mapID = mapID or 0
    x = x or 0
    y = y or 0
    facing = facing or 0

    -- Detecção de movimento significativo se coordenadas estiverem disponíveis
    local isMoving = false
    if x > 0 and y > 0 and self._lastSentX and self._lastSentY and self._lastSentX >= 0 then
        local dx = math.abs(x - self._lastSentX)
        local dy = math.abs(y - self._lastSentY)
        local df = math.abs(facing - self._lastSentFacing)
        local mapChanged = (mapID ~= self._lastSentMapID)
        isMoving = (dx > 0.0008 or dy > 0.0008 or df > 0.15 or mapChanged)
    end

    -- Se não estiver forçando envio nem se movendo:
    -- Só transmite heartbeat periódico se o WorldMapFrame estiver aberto para outros visualizarem
    if not force and not isMoving then
        local mapOpen = WorldMapFrame and WorldMapFrame:IsShown()
        if not mapOpen then
            return
        end
    end

    local interval = isMoving and MOVE_THROTTLE or IDLE_HEARTBEAT

    if not force and (now - self._lastSendTime) < interval then
        return
    end

    self._lastSendTime = now
    self._lastSentX = x
    self._lastSentY = y
    self._lastSentFacing = facing
    self._lastSentMapID = mapID

    -- Atributos do jogador com cache local para evitar chamadas de API repetidas
    if not self._cachedClass and UnitClass then
        local ok, _, cFile = pcall(UnitClass, "player")
        if ok and cFile and type(cFile) == "string" then self._cachedClass = cFile end
    end
    local myClass = self._cachedClass or "WARRIOR"

    if not self._cachedRace and UnitRace then
        local ok, r = pcall(UnitRace, "player")
        if ok and r and type(r) == "string" then self._cachedRace = r:gsub(":", "") end
    end
    local myRace = self._cachedRace or "Desconhecido"

    if not self._cachedGuild and GetGuildInfo then
        local ok, g = pcall(GetGuildInfo, "player")
        if ok and g and type(g) == "string" then self._cachedGuild = g:gsub(":", "") end
    end
    local myGuild = self._cachedGuild or ""

    local myLevel = self._cachedLevel or 1
    if (not self._cachedLevel or force) and UnitLevel then
        local ok, lvl = pcall(UnitLevel, "player")
        if ok and lvl then
            myLevel = tonumber(lvl) or 1
            self._cachedLevel = myLevel
        end
    end

    -- Payload oficial compacto: POS:mapID:x:y:facing:class:level:race:guild:fullName:addonVersion
    local myFullName = self:getLocalPlayerFullName()
    local myVersion = self:getLocalAddonVersion()
    local payload = string.format("POS:%d:%.4f:%.4f:%.2f:%s:%d:%s:%s:%s:%s",
        mapID, x, y, facing, myClass, myLevel, myRace, myGuild, myFullName, myVersion
    )

    if IsInGuild and IsInGuild() then
        safeSendAddonMessage(PRIMARY_PREFIX, payload, "GUILD", nil, "BULK")
    elseif IsInRaid and IsInRaid() then
        safeSendAddonMessage(PRIMARY_PREFIX, payload, "RAID", nil, "BULK")
    elseif IsInGroup and IsInGroup() then
        safeSendAddonMessage(PRIMARY_PREFIX, payload, "PARTY", nil, "BULK")
    end
end

--- Verifica com precisÃ£o se o remetente Ã© o prÃ³prio jogador local (evita ghosting)
--- Valida obrigatoriamente nome e sobrenome para evitar falsos positivos entre membros com mesmo primeiro nome.
---@param sender string
---@param rawFullName string|nil
---@return boolean
function LocationService:isSelf(sender, rawFullName)
    if not sender or sender == "" then return true end
    local senderClean = sender:match("^([^-]+)") or sender
    senderClean = senderClean:match("^%s*(.-)%s*$") or senderClean

    if UnitIsUnit then
        local ok1, u1 = pcall(UnitIsUnit, sender, "player")
        if ok1 and u1 == true then return true end
        if senderClean ~= sender then
            local ok2, u2 = pcall(UnitIsUnit, senderClean, "player")
            if ok2 and u2 == true then return true end
        end
    end

    local myName = self._myPlayerName
    if not myName and UnitName then
        myName = UnitName("player")
        self._myPlayerName = myName
    end
    local myFullName = self:getLocalPlayerFullName()

    local sLower = senderClean:lower()
    local mLower = (myName or ""):lower()
    local mfLower = (myFullName or ""):lower()

    -- 1. Se rawFullName (do payload da mensagem) foi fornecido, valida prioritariamente nome e sobrenome
    if rawFullName and rawFullName ~= "" then
        local rBase = rawFullName:match("^([^-]+)") or rawFullName
        local rClean = (rBase:match("^%s*(.-)%s*$") or rBase):lower()
        if rClean ~= "" and mfLower ~= "" then
            if rClean:find("%s") and mfLower:find("%s") then
                return rClean == mfLower
            elseif rClean == mfLower then
                return true
            end
        end
    end

    -- 2. Se ambos têm nome e sobrenome, valida obrigatoriamente nome e sobrenome
    if mfLower ~= "" and mfLower:find("%s") and sLower:find("%s") then
        return sLower == mfLower
    end

    -- 3. Se o remetente confere exatamente com o nome completo local
    if mfLower ~= "" and sLower == mfLower then
        return true
    end

    -- 4. Se o sender da Blizzard (UnitName único no reino) confere com UnitName("player") local
    -- (cobre jogador solo cujo nome no roster tem sobrenome RP, mas CHAT_MSG_ADDON entrega UnitName sem sobrenome)
    if mLower ~= "" and sLower == mLower then
        return true
    end

    return false
end

--- Processa uma mensagem de coordenadas recebida de outro jogador
---@param prefix string
---@param message string
---@param channel string
---@param sender string
local MAP_NAME_CACHE = {}

function LocationService:onAddonMessage(prefix, message, channel, sender)
    if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
        return
    end
    if not prefix or isSecretValue(prefix) then
        return
    end
    if prefix ~= PRIMARY_PREFIX and prefix ~= FALLBACK_PREFIX and prefix ~= "GuildManager" and prefix ~= "GUILDMANAGER" and prefix ~= SYNC_PREFIX then
        return
    end
    if not message or isSecretValue(message) or (sender and isSecretValue(sender)) then
        return
    end
    if type(message) ~= "string" or not sender or sender == "" then return end

    local pUpper = prefix

    local senderClean = sender:match("^([^-]+)") or sender
    senderClean = senderClean:match("^%s*(.-)%s*$") or senderClean

    -- Se for sinal vindo do GM_SYNC, só extrai versão em LOGIN/HELLO (SyncService já registra touchPeer nos demais pacotes)
    if pUpper == SYNC_PREFIX then
        if (message:find("^LOGIN~") or message:find("^HELLO~")) and not self:isSelf(sender) then
            local extra = nil
            local _, _, syncVer = strsplit("~", message)
            if syncVer and not isSecretValue(syncVer) then
                local cleanVer = sanitizeVersionString(syncVer)
                if cleanVer ~= "" then
                    extra = { addonVersion = cleanVer }
                end
            end
            self:touchPeer(senderClean, extra)
        end
        return
    end

    local tag, raw1, raw2, raw3, raw4, raw5, raw6, raw7, raw8, raw9, raw10 = strsplit(":", message)

    -- Requisição de posições em tempo real (com jitter aleatório e supressão anti-duplicata)
    if tag == "POS_REQ" then
        if not self:isSelf(sender, raw1) then
            local extra = nil
            if raw2 and not isSecretValue(raw2) then
                local cleanVer = sanitizeVersionString(raw2)
                if cleanVer ~= "" then
                    extra = { addonVersion = cleanVer }
                end
            end
            self:touchPeer(senderClean, extra)

            if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                return
            end
            local now = (GetTime and GetTime()) or 0
            -- Supressão anti-duplicata: ignora se já enviou posição recentemente ou já há resposta agendada
            if self._posReqResponseScheduled or (self._lastSendTime and (now - self._lastSendTime) < 4.0) then
                return
            end
            self._posReqResponseScheduled = true
            local jitter = 0.4 + (math.random(0, 28) / 10.0)
            local function replyPos()
                self._posReqResponseScheduled = false
                if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                    return
                end
                local fireNow = (GetTime and GetTime()) or 0
                if self._lastSendTime and (fireNow - self._lastSendTime) < 3.0 then
                    return
                end
                self:sendPosition(true)
            end
            if C_Timer and C_Timer.After then
                C_Timer.After(jitter, replyPos)
            else
                replyPos()
            end
        end
        return
    end

    -- Ignora rigorosamente o prÃ³prio jogador validando nome e sobrenome
    if tag == "POS" then
        local rawMapID, rawX, rawY, rawFacing, classFile, rawLevel, race, guild, rawFullName, rawVersion = raw1, raw2, raw3, raw4, raw5, raw6, raw7, raw8, raw9, raw10
        local cleanVersion = (rawVersion and not isSecretValue(rawVersion)) and sanitizeVersionString(rawVersion) or ""

        if self:isSelf(sender, rawFullName) then
            return
        end

        local mapID = tonumber(rawMapID) or 0
        local x = tonumber(rawX) or 0
        local y = tonumber(rawY) or 0
        local facing = tonumber(rawFacing) or 0
        local level = tonumber(rawLevel) or 1
        classFile = classFile or "WARRIOR"
        race = race or "Desconhecido"
        guild = guild or ""

        local now = GetTime and GetTime() or 0
        local clock = time and time() or 0

        -- ValidaÃ§Ã£o rigorosa de Nome e Sobrenome contra o sender oficial da Blizzard
        -- Evita que um payload desatualizado (nome antigo em cache no remetente) sobrescreva um personagem renomeado.
        local resolvedFullName = nil
        if senderClean:find("%s") then
            -- O servidor Blizzard já entregou nome e sobrenome atualizados no sender
            resolvedFullName = senderClean
        else
            -- 1. Prioriza o nome completo atual do roster/repositório local quando não-ambíguo e compatível com senderClean
            if self._memberService and self._memberService.resolveFullName then
                local resolved = self._memberService:resolveFullName(senderClean)
                if resolved and isCompatibleFullName(senderClean, resolved) then
                    resolvedFullName = resolved
                end
            end
            -- 2. Fallback (ex: homônimos com mesmo primeiro nome ou membro ainda fora do cache): usa rawFullName
            --    SOMENTE se o primeiro nome coincidir com o senderClean atual vindo da Blizzard
            if not resolvedFullName and rawFullName and not isSecretValue(rawFullName) and rawFullName ~= "" then
                local cleanRaw = (rawFullName:match("^[^-]+") or rawFullName):match("^%s*(.-)%s*$") or ""
                if isCompatibleFullName(senderClean, cleanRaw) then
                    resolvedFullName = cleanRaw
                end
            end
        end

        local finalName = resolvedFullName or senderClean

        -- Nome amigável da zona (com cache local para evitar alocações repetidas)
        local zoneName = "Azeroth"
        if mapID and mapID > 0 then
            if MAP_NAME_CACHE[mapID] then
                zoneName = MAP_NAME_CACHE[mapID]
            elseif C_Map and C_Map.GetMapInfo then
                local ok, info = pcall(C_Map.GetMapInfo, mapID)
                if ok and info and info.name then
                    zoneName = info.name
                    MAP_NAME_CACHE[mapID] = zoneName
                end
            end
        end

        local peerData = self._peers[finalName]
        local migratedFromShort = false
        if not peerData and finalName ~= senderClean then
            local shortPeer = self._peers[senderClean]
            if shortPeer and (shortPeer.fullName == senderClean or shortPeer.name == senderClean) then
                peerData = shortPeer
                self._peers[senderClean] = nil
                migratedFromShort = true
            end
        end
        local isNewPeer = (peerData == nil)
        local nameChanged = migratedFromShort
        if peerData then
            local prevFullName = peerData.fullName or peerData.name
            if prevFullName and prevFullName ~= "" and prevFullName ~= finalName then
                nameChanged = true
                if self._peers[prevFullName] == peerData then
                    self._peers[prevFullName] = nil
                end
            end
            peerData.name = finalName
            peerData.fullName = finalName
            peerData.displayName = finalName
            peerData.senderUnit = senderClean
            peerData.mapID = mapID
            peerData.zoneName = zoneName
            peerData.x = x
            peerData.y = y
            peerData.facing = facing
            peerData.classFile = classFile
            peerData.level = level
            peerData.race = race
            peerData.guild = guild
            if cleanVersion ~= "" then
                peerData.addonVersion = cleanVersion
            end
            peerData.channel = channel
            peerData.lastSeen = now
            peerData.lastSeenClock = clock
        else
            peerData = {
                name = finalName,
                fullName = finalName,
                displayName = finalName,
                senderUnit = senderClean,
                mapID = mapID,
                zoneName = zoneName,
                x = x,
                y = y,
                facing = facing,
                classFile = classFile,
                level = level,
                race = race,
                guild = guild,
                addonVersion = (cleanVersion ~= "" and cleanVersion) or nil,
                channel = channel,
                lastSeen = now,
                lastSeenClock = clock,
            }
        end

        self._peers[finalName] = peerData
        if _G.GM and _G.GM.activityService and _G.GM.activityService.recordAddonActive then
            _G.GM.activityService:recordAddonActive(finalName, peerData.addonVersion, peerData.classFile)
        end
        self:notifyListeners("PEER_UPDATE", finalName, peerData)
        if isNewPeer or nameChanged then
            self:notifyListeners("PEER_LIST_CHANGED")
        end

    -- Parsing do payload formato legado LOC:version:name:x:y:mapID:worldX:worldY:instanceID:class:level:zone
    elseif tag == "LOC" then
        if self:isSelf(sender) then return end
        local _, rawLocVer, _, rawX, rawY, rawMapID, _, _, _, classToken, rawLevel, rawZone = strsplit(":", message)
        local cleanLocVer = (rawLocVer and not isSecretValue(rawLocVer)) and sanitizeVersionString(rawLocVer) or ""
        if cleanLocVer ~= "" and not cleanLocVer:find("%.") then
            cleanLocVer = ""
        end
        local mapID = tonumber(rawMapID) or 0
        local x = tonumber(rawX) or 0
        local y = tonumber(rawY) or 0
        local now = GetTime and GetTime() or 0
        local finalName = senderClean
        if not senderClean:find("%s") and self._memberService and self._memberService.resolveFullName then
            local resolved = self._memberService:resolveFullName(senderClean)
            if resolved and isCompatibleFullName(senderClean, resolved) then
                finalName = resolved
            end
        end
        local peerData = self._peers[finalName]
        local migratedFromShort = false
        if not peerData and finalName ~= senderClean then
            local shortPeer = self._peers[senderClean]
            if shortPeer and (shortPeer.fullName == senderClean or shortPeer.name == senderClean) then
                peerData = shortPeer
                self._peers[senderClean] = nil
                migratedFromShort = true
            end
        end
        local isNewPeer = (peerData == nil)
        local nameChanged = migratedFromShort
        if peerData then
            local prevFullName = peerData.fullName or peerData.name
            if prevFullName and prevFullName ~= "" and prevFullName ~= finalName then
                nameChanged = true
                if self._peers[prevFullName] == peerData then
                    self._peers[prevFullName] = nil
                end
            end
            peerData.name = finalName
            peerData.fullName = finalName
            peerData.displayName = finalName
            peerData.senderUnit = senderClean
            peerData.mapID = mapID
            peerData.zoneName = rawZone or "Azeroth"
            peerData.x = x
            peerData.y = y
            peerData.facing = 0
            peerData.classFile = classToken or "WARRIOR"
            peerData.level = tonumber(rawLevel) or 1
            peerData.race = "Desconhecido"
            peerData.guild = ""
            if cleanLocVer ~= "" then
                peerData.addonVersion = cleanLocVer
            end
            peerData.channel = channel
            peerData.lastSeen = now
            peerData.lastSeenClock = time and time() or 0
        else
            peerData = {
                name = finalName,
                fullName = finalName,
                displayName = finalName,
                senderUnit = senderClean,
                mapID = mapID,
                zoneName = rawZone or "Azeroth",
                x = x,
                y = y,
                facing = 0,
                classFile = classToken or "WARRIOR",
                level = tonumber(rawLevel) or 1,
                race = "Desconhecido",
                guild = "",
                addonVersion = (cleanLocVer ~= "" and cleanLocVer) or nil,
                channel = channel,
                lastSeen = now,
                lastSeenClock = time and time() or 0,
            }
        end

        self._peers[finalName] = peerData
        if _G.GM and _G.GM.activityService and _G.GM.activityService.recordAddonActive then
            _G.GM.activityService:recordAddonActive(finalName, peerData.addonVersion, peerData.classFile)
        end
        self:notifyListeners("PEER_UPDATE", finalName, peerData)
        if isNewPeer or nameChanged then
            self:notifyListeners("PEER_LIST_CHANGED")
        end
    end
end

--- Alterna um jogador de teste simulado para validaÃ§Ã£o imediata no mapa oficial
---@return boolean
function LocationService:toggleTestPeer()
    local testName = "AventureiroTeste"
    if self._peers[testName] then
        self._peers[testName] = nil
        self:notifyListeners("PEER_EXPIRED", testName)
        self:notifyListeners("PEER_LIST_CHANGED")
        if DEFAULT_CHAT_FRAME then
            DEFAULT_CHAT_FRAME:AddMessage("|cffffd200[GuildManager]|r Membro de teste desativado.")
        end
        return false
    end

    local mapID = GetCurrentMapAreaID and GetCurrentMapAreaID()
    if not mapID or mapID <= 0 then
        if C_Map and C_Map.GetBestMapForUnit then
            mapID = C_Map.GetBestMapForUnit("player")
        end
    end
    if not mapID or mapID <= 0 then
        if WorldMapFrame and WorldMapFrame:IsShown() and WorldMapFrame.GetMapID then
            local ok, id = pcall(WorldMapFrame.GetMapID, WorldMapFrame)
            if ok and id and id > 0 and id ~= 947 and id ~= 946 and id ~= 1414 and id ~= 1415 then
                mapID = id
            end
        end
    end
    mapID = mapID or 1429

    local px, py = select(2, self:getLocalPosition()), select(3, self:getLocalPosition())
    if not px or not py or (px == 0 and py == 0) then
        px, py = 0.50, 0.50
    else
        px = px + 0.012
        py = py + 0.012
    end

    local peerData = {
        name = testName,
        fullName = testName .. "-Forever",
        mapID = mapID,
        zoneName = (C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID) and C_Map.GetMapInfo(mapID).name) or "Azeroth",
        x = px,
        y = py,
        baseX = px,
        baseY = py,
        facing = 1.57,
        classFile = "MAGE",
        level = 60,
        race = "Humano",
        guild = "GuildManager",
        addonVersion = self:getLocalAddonVersion(),
        channel = "GMShare",
        lastSeen = GetTime and GetTime() or 0,
        lastSeenClock = time and time() or 0,
        isTest = true,
    }

    self._peers[testName] = peerData
    self:notifyListeners("PEER_UPDATE", testName, peerData)
    self:notifyListeners("PEER_LIST_CHANGED")
    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage(string.format(
            "|cffffd200[GuildManager]|r Membro de teste '|cff00ff00%s|r' ativado em (%.1f, %.1f)! Abra o Mapa da Blizzard (M) para vÃª-lo em tempo real.",
            testName, px * 100, py * 100
        ))
    end
    return true
end

--- Remove pares que nÃ£o enviaram sinal recente
function LocationService:purgeExpiredPeers()
    local now = GetTime and GetTime() or 0
    local removedAny = false

    for name, p in pairs(self._peers) do
        if not p.isTest and (now - (p.lastSeen or 0)) > PEER_TIMEOUT then
            self._peers[name] = nil
            removedAny = true
            self:notifyListeners("PEER_EXPIRED", name, p)
        end
    end

    if removedAny then
        self:notifyListeners("PEER_LIST_CHANGED")
    end
end

--- Inicializa os ganchos de eventos e timers do LocationService
function LocationService:initHooks()
    if self._eventFrame then return end

    self:registerPrefixes()

    local frame = CreateFrame("Frame")
    frame:RegisterEvent("PLAYER_LOGIN")
    frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    frame:RegisterEvent("PLAYER_GUILD_UPDATE")
    frame:RegisterEvent("PLAYER_LEVEL_UP")
    frame:RegisterEvent("PLAYER_REGEN_DISABLED")
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")

    local function setupSession()
        if self._sessionInitialized then return end
        self._sessionInitialized = true

        self:registerPrefixes()
        if UnitName then
            self._myPlayerName = UnitName("player")
        end
        if UnitFullName then
            local ok, n, r = pcall(UnitFullName, "player")
            if ok and n then
                self._myFullName = (r and r ~= "") and (n .. "-" .. r) or n
            end
        end
        self:ensureGlobalChannels()
    end

    local purgeAccum = 0
    local function runLocationTick(stepSeconds)
        if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
            return
        end
        self:sendPosition(false)

        -- Animação em tempo real para peer de teste se ativo
        local testPeer = self._peers["AventureiroTeste"]
        if testPeer and testPeer.isTest then
            local now = GetTime and GetTime() or 0
            testPeer.lastSeen = now
            local t = now * 0.9
            testPeer.x = testPeer.baseX + math.sin(t) * 0.005
            testPeer.y = testPeer.baseY + math.cos(t) * 0.005
            testPeer.facing = (t + math.pi / 2) % (2 * math.pi)
            self:notifyListeners("PEER_UPDATE", "AventureiroTeste", testPeer)
        end

        purgeAccum = purgeAccum + stepSeconds
        if purgeAccum >= 5.0 then
            purgeAccum = 0
            self:purgeExpiredPeers()
        end
    end

    local function syncCombatAndInstanceState()
        local shouldHibernate = (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance())
        if shouldHibernate then
            if self._addonMsgRegistered then
                pcall(frame.UnregisterEvent, frame, "CHAT_MSG_ADDON")
                self._addonMsgRegistered = false
            end
            if self._posTicker then
                self._posTicker:Cancel()
                self._posTicker = nil
            end
            if not (C_Timer and C_Timer.NewTicker) then
                frame:Hide()
            end
        else
            if not self._addonMsgRegistered then
                pcall(frame.RegisterEvent, frame, "CHAT_MSG_ADDON")
                self._addonMsgRegistered = true
            end
            if C_Timer and C_Timer.NewTicker then
                if not self._posTicker then
                    self._posTicker = C_Timer.NewTicker(0.75, function()
                        runLocationTick(0.75)
                    end)
                end
            else
                frame:Show()
            end
        end
    end

    frame:SetScript("OnEvent", function(_, event, ...)
        if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
            self:invalidateLocalPlayerFullNameCache()
            setupSession()
            syncCombatAndInstanceState()
        elseif event == "PLAYER_GUILD_UPDATE" then
            local unitArg = ...
            if not unitArg or unitArg == "player" then
                self:invalidateLocalPlayerFullNameCache()
                self._cachedGuild = nil
            end
        elseif event == "PLAYER_LEVEL_UP" then
            local newLvl = ...
            self._cachedLevel = tonumber(newLvl) or nil
        elseif event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
            syncCombatAndInstanceState()
        elseif event == "CHAT_MSG_ADDON" then
            local prefix, msg, ch, sender = ...
            self:onAddonMessage(prefix, msg, ch, sender)
        end
    end)

    -- Inicializa imediatamente sem depender de PLAYER_LOGIN (vital para /reload)
    if (IsLoggedIn and IsLoggedIn()) or (UnitName and UnitName("player")) then
        setupSession()
    end

    if not (C_Timer and C_Timer.NewTicker) then
        local ticker = 0
        frame:SetScript("OnUpdate", function(_, elapsed)
            ticker = ticker + elapsed
            if ticker >= 0.75 then
                local dt = ticker
                ticker = 0
                runLocationTick(dt)
            end
        end)
    end

    self._eventFrame = frame
    syncCombatAndInstanceState()
end

--- Limpa todos os peers conhecidos e invalida o cache da guilda (usado na troca de guilda ou personagem)
function LocationService:clearPeers()
    self._peers = {}
    self._cachedGuild = nil
    self:invalidateLocalPlayerFullNameCache()
    self:notifyListeners("PEER_LIST_CHANGED")
end