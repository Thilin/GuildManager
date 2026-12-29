---@class ActivityService
---@field private _db table
---@field private _memberService MemberService|nil
---@field private _logService LogService|nil
---@field private _guildRosterService GuildRosterService|nil
---@field private _locationService LocationService|nil
---@field private _syncService SyncService|nil
---@field private _listeners function[]
ActivityService = {}
ActivityService.__index = ActivityService

local function getCurrentTimestamp()
    if GetServerTime then
        local st = GetServerTime()
        if st and st > 0 then return st end
    end
    if time then
        local t = time()
        if t and t > 0 then return t end
    end
    if os and os.time then
        return os.time()
    end
    return 0
end

local function getMonoTime()
    return (GetTime and GetTime()) or 0
end

local function cleanCharName(name)
    if type(name) ~= "string" or name == "" then return "" end
    local clean = name:match("^[^-]+") or name
    return clean:match("^%s*(.-)%s*$") or ""
end

local cachedIsoQuarterBucket = -1
local cachedIsoDayStr = ""

local function formatIsoDate(ts)
    local t = tonumber(ts) or getCurrentTimestamp()
    if t > 0 then
        -- Bucket de 15 minutos (900s): alinhado com todos os fusos horários locais (inclusive UTC-3, UTC+5:30, UTC+5:45),
        -- evitando o bug de virada UTC às 21h BRT que retornava a data de ontem por 21 horas.
        local qBucket = math.floor(t / 900)
        if qBucket == cachedIsoQuarterBucket and cachedIsoDayStr ~= "" then
            return cachedIsoDayStr
        end
        local res = ""
        if date then
            res = date("%Y-%m-%d", t) or ""
        elseif os and os.date then
            res = os.date("%Y-%m-%d", t) or ""
        end
        if res ~= "" then
            local nowT = getCurrentTimestamp()
            if nowT > 0 and math.floor(nowT / 900) == qBucket then
                cachedIsoQuarterBucket = qBucket
                cachedIsoDayStr = res
            end
        end
        return res
    end
    if date then return date("%Y-%m-%d") end
    if os and os.date then return os.date("%Y-%m-%d") end
    return ""
end

local function parseIsoDateToTimestamp(dateStr)
    if type(dateStr) ~= "string" or dateStr == "" then return 0 end
    local y, m, d, hh, mm, ss = dateStr:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)[ T]?(%d?%d?):?(%d?%d?):?(%d?%d?)")
    if not y or not m or not d then return 0 end
    local tbl = {
        year = tonumber(y),
        month = tonumber(m),
        day = tonumber(d),
        hour = tonumber(hh) or 12,
        min = tonumber(mm) or 0,
        sec = tonumber(ss) or 0,
    }
    if time then
        local ok, ts = pcall(time, tbl)
        if ok and ts and ts > 0 then return ts end
    end
    if os and os.time then
        local ok, ts = pcall(os.time, tbl)
        if ok and ts and ts > 0 then return ts end
    end
    return 0
end

local function formatDateShort(dateStr, ts)
    if type(dateStr) == "string" and dateStr ~= "" then
        local y, m, d = dateStr:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)")
        if y and m and d then
            return y .. "-" .. m .. "-" .. d
        end
        return dateStr:sub(1, 10)
    end
    if ts and ts > 0 then
        return formatIsoDate(ts)
    end
    return ""
end

--- Construtor do serviço da Dashboard de Atividades da Guilda.
---@param db table|nil
---@param memberService MemberService|nil
---@param logService LogService|nil
---@param guildRosterService GuildRosterService|nil
---@param locationService LocationService|nil
---@param syncService SyncService|nil
---@param dungeonService DungeonService|nil
---@return ActivityService
function ActivityService:new(db, memberService, logService, guildRosterService, locationService, syncService, dungeonService)
    local instance = setmetatable({}, self)
    instance._memberService = memberService
    instance._logService = logService
    instance._guildRosterService = guildRosterService
    instance._locationService = locationService
    instance._syncService = syncService
    instance._dungeonService = dungeonService
    instance._listeners = {}
    instance._sessionActiveMono = {}
    instance._lastRecordMono = {}
    instance._lastRecordVer = {}
    instance._rawToCanonicalKey = {}
    instance._lastOnlineMap = {}
    instance._hasInitialOnlineSnapshot = false
    instance._pendingVerify = {}
    instance._pendingVerifyAfterCombat = false
    instance._lastPosReqMono = 0
    instance._lastRosterScanMono = 0
    instance._onlineSnapMono = 0
    instance._onlineSnapByLower = nil
    instance._onlineSnapByGuid = nil
    instance._onlineSnapSingleWord = nil
    instance:setDatabase(db)
    if dungeonService and dungeonService.addListener then
        dungeonService:addListener(function(ev, payload)
            instance:notifyListeners(ev or "DUNGEON_USAGE_CHANGED", payload)
        end)
    end
    return instance
end

--- Atualiza a referência da partição de banco da guilda ativa.
---@param db table|nil
function ActivityService:setDatabase(db)
    self._db = db or {}
    if type(self._db.addonUsers) ~= "table" then
        self._db.addonUsers = {}
    end
    self._lastOnlineMap = {}
    self._hasInitialOnlineSnapshot = false
    self._pendingVerify = {}
    self._lastRecordMono = {}
    self._lastRecordVer = {}
    self._rawToCanonicalKey = {}
    self._onlineSnapMono = 0
    self._onlineSnapByLower = nil
    self._onlineSnapByGuid = nil
    self._onlineSnapSingleWord = nil
end

function ActivityService:addListener(cb)
    if type(cb) ~= "function" then return end
    for _, existing in ipairs(self._listeners) do
        if existing == cb then return end
    end
    table.insert(self._listeners, cb)
end

function ActivityService:notifyListeners(event, payload)
    for _, cb in ipairs(self._listeners) do
        pcall(cb, event, payload)
    end
end

--- Verifica se o jogador local é Oficial ou Líder da Guilda (únicos autorizados a acessar a Dashboard de Atividades).
---@return boolean
function ActivityService:canAccessActivity()
    if IsInGuild and not IsInGuild() then
        return false
    end
    if self._guildRosterService and self._guildRosterService.isPlayerOfficerOrLeader then
        return self._guildRosterService:isPlayerOfficerOrLeader() == true
    end
    if IsGuildLeader and IsGuildLeader() then
        return true
    end
    if CanEditOfficerNote and CanEditOfficerNote() then
        return true
    end
    if C_GuildInfo and C_GuildInfo.CanEditOfficerNote and C_GuildInfo.CanEditOfficerNote() then
        return true
    end
    return false
end

-- =========================================================================
-- RASTREAMENTO DE USO DO ADDON (REGISTRO + DETECÇÃO DE DESATIVADO AO LOGAR)
-- =========================================================================

--- Resolve o nome canônico e a entidade Member (se existir) para um personagem da guilda.
---@param rawName string
---@param guid string|nil
---@return string canonicalName, string lowerKey, Member|nil memberObj
function ActivityService:_resolveCanonicalMember(rawName, guid)
    local clean = cleanCharName(rawName)
    local memberObj = nil

    if self._memberService then
        if guid and guid ~= "" and self._memberService.getMemberByGuid then
            memberObj = self._memberService:getMemberByGuid(guid)
        end
        if not memberObj and clean ~= "" and self._memberService.getMember then
            memberObj = self._memberService:getMember(clean)
        end
        if not memberObj and clean ~= "" and not clean:find("%s") and self._memberService.resolveFullName then
            local resolved = self._memberService:resolveFullName(clean)
            if resolved and resolved ~= "" and resolved:find("%s") then
                clean = cleanCharName(resolved)
                if self._memberService.getMember then
                    memberObj = self._memberService:getMember(clean)
                end
            end
        end
    end

    if memberObj and memberObj.getName then
        local mName = cleanCharName(memberObj:getName())
        if mName ~= "" then
            clean = mName
        end
    end

    return clean, clean:lower(), memberObj
end

--- Migra/localiza uma entrada existente em addonUsers por chave exata, GUID ou primeiro nome legado.
---@param lowerKey string
---@param guid string|nil
---@return table|nil entry, string|nil existingKey
function ActivityService:_findAddonUserEntry(lowerKey, guid)
    if type(self._db.addonUsers) ~= "table" then
        self._db.addonUsers = {}
    end
    local store = self._db.addonUsers
    if lowerKey ~= "" and type(store[lowerKey]) == "table" then
        return store[lowerKey], lowerKey
    end
    if guid and guid ~= "" then
        for k, entry in pairs(store) do
            if type(entry) == "table" and entry.guid == guid then
                return entry, k
            end
        end
    end
    -- Verifica se existia registro legado apenas com primeiro nome (sem sobrenome) para o mesmo jogador
    local first = lowerKey:match("^(%S+)")
    if first and first ~= lowerKey and type(store[first]) == "table" then
        local cand = store[first]
        if not guid or guid == "" or not cand.guid or cand.guid == "" or cand.guid == guid then
            return cand, first
        end
    end
    return nil, nil
end

--- Registra ou atualiza um membro como usuário ATIVO do Addon (chamado em qualquer sinal GM_POS / GM_SYNC / PONG_USER).
---@param memberName string
---@param version string|nil
---@param classToken string|nil
---@param guid string|nil
function ActivityService:recordAddonActive(memberName, version, classToken, guid)
    if not memberName or memberName == "" then return end
    if IsInGuild and not IsInGuild() then return end

    local rawKey = cleanCharName(memberName):lower()
    if rawKey == "" then return end

    local nowMono = getMonoTime()
    local cleanVer = (type(version) == "string") and version:gsub("[:~%s]+", ""):gsub("^[vV]", "") or ""

    -- Fast-path O(1): se este mesmo peer já foi registrado como ativo nos últimos 30s com a mesma versão (e sem verificação pendente),
    -- atualiza o heartbeat em memória tanto na chave bruta quanto na canônica (com sobrenome) e evita escrita repetida em GM_DB.
    local canonKey = self._rawToCanonicalKey and self._rawToCanonicalKey[rawKey] or rawKey
    local lastRec = self._lastRecordMono and self._lastRecordMono[rawKey] or 0
    if lastRec > 0 and (nowMono - lastRec) < 30.0
        and not (self._pendingVerify and (self._pendingVerify[rawKey] or self._pendingVerify[canonKey]))
        and (cleanVer == "" or (self._lastRecordVer and self._lastRecordVer[rawKey] == cleanVer)) then
        self._sessionActiveMono[rawKey] = nowMono
        if canonKey ~= rawKey then
            self._sessionActiveMono[canonKey] = nowMono
        end
        return
    end

    local canonicalName, lowerKey, memberObj = self:_resolveCanonicalMember(memberName, guid)
    if lowerKey == "" then return end

    local effectiveGuid = (guid and guid ~= "" and guid) or (memberObj and memberObj.getGuid and memberObj:getGuid()) or ""
    local effectiveClass = (classToken and classToken ~= "" and classToken) or (memberObj and memberObj.getClass and memberObj:getClass()) or ""

    if type(self._db.addonUsers) ~= "table" then
        self._db.addonUsers = {}
    end

    local entry, oldKey = self:_findAddonUserEntry(lowerKey, effectiveGuid)
    local nowTs = getCurrentTimestamp()
    local todayStr = formatIsoDate(nowTs)

    local changed = false
    if not entry then
        entry = {
            name = canonicalName,
            class = effectiveClass,
            guid = effectiveGuid,
            firstSeenAt = nowTs,
            firstSeenDate = todayStr,
            lastActiveAt = nowTs,
            lastActiveDate = todayStr,
            lastLoginAt = nowTs,
            lastLoginDate = todayStr,
            lastVersion = cleanVer,
            status = "ACTIVE",
            disabledDetectedAt = 0,
            disabledDetectedDate = "",
            updatedAt = nowTs,
        }
        self._db.addonUsers[lowerKey] = entry
        changed = true
    else
        if oldKey and oldKey ~= lowerKey then
            self._db.addonUsers[oldKey] = nil
            self._db.addonUsers[lowerKey] = entry
            changed = true
        end
        if entry.name ~= canonicalName then
            entry.name = canonicalName
            changed = true
        end
        if effectiveClass ~= "" and entry.class ~= effectiveClass then
            entry.class = effectiveClass
        end
        if effectiveGuid ~= "" and entry.guid ~= effectiveGuid then
            entry.guid = effectiveGuid
        end
        if entry.status ~= "ACTIVE" then
            entry.status = "ACTIVE"
            entry.disabledDetectedAt = 0
            entry.disabledDetectedDate = ""
            changed = true
        end
        if entry.lastActiveDate ~= todayStr then
            changed = true
        end
        entry.lastActiveAt = nowTs
        entry.lastActiveDate = todayStr
        if (entry.lastLoginAt or 0) < nowTs then
            entry.lastLoginAt = nowTs
            entry.lastLoginDate = todayStr
        end
        if cleanVer ~= "" and entry.lastVersion ~= cleanVer then
            entry.lastVersion = cleanVer
            changed = true
        end
        entry.updatedAt = nowTs
    end

    self._sessionActiveMono[lowerKey] = nowMono
    self._sessionActiveMono[rawKey] = nowMono
    if self._rawToCanonicalKey then
        self._rawToCanonicalKey[rawKey] = lowerKey
    end
    if self._lastRecordMono then
        self._lastRecordMono[lowerKey] = nowMono
        self._lastRecordMono[rawKey] = nowMono
    end
    if self._lastRecordVer and cleanVer ~= "" then
        self._lastRecordVer[lowerKey] = cleanVer
        self._lastRecordVer[rawKey] = cleanVer
    end
    if oldKey and oldKey ~= lowerKey then
        self._sessionActiveMono[oldKey] = nowMono
    end
    self._pendingVerify[lowerKey] = nil
    self._pendingVerify[rawKey] = nil

    if changed then
        self:notifyListeners("ADDON_USAGE_CHANGED", entry)
    end
end

--- Registra o jogador local como usuário ATIVO do Addon.
function ActivityService:recordLocalPlayerActive()
    if IsInGuild and not IsInGuild() then return end
    local myName = (self._memberService and self._memberService.resolvePlayerFullName and self._memberService:resolvePlayerFullName())
        or (UnitName and UnitName("player")) or ""
    if myName == "" then return end
    local myClass = ""
    if UnitClass then
        local _, tok = UnitClass("player")
        myClass = tok or ""
    end
    local myGuid = UnitGUID and UnitGUID("player") or ""
    local myVer = (self._locationService and self._locationService.getLocalAddonVersion and self._locationService:getLocalAddonVersion()) or ""
    self:recordAddonActive(myName, myVer, myClass, myGuid)
end

--- Verifica na API do roster da Blizzard se um membro está online neste momento,
--- usando snapshot cacheado por 2s para evitar O(M × N) chamadas GetGuildRosterInfo em verificações em lote.
---@param memberName string
---@param memberGuid string|nil
---@return boolean
function ActivityService:isMemberCurrentlyOnline(memberName, memberGuid)
    if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
        return false
    end
    if not (IsInGuild and IsInGuild()) or not (GetNumGuildMembers and GetGuildRosterInfo) then
        return false
    end

    local nowMono = getMonoTime()
    if not self._onlineSnapByLower or (nowMono - (self._onlineSnapMono or 0)) >= 2.0 then
        local byLower = {}
        local byGuid = {}
        local singleWord = {}
        local num = GetNumGuildMembers() or 0
        for i = 1, num do
            local gName, _, _, _, _, _, _, _, isOnline, _, _, _, _, _, _, _, gGuid = GetGuildRosterInfo(i)
            if isOnline == true then
                if gGuid and gGuid ~= "" then
                    byGuid[gGuid] = true
                end
                if gName then
                    local gClean = cleanCharName(gName)
                    local gLower = gClean:lower()
                    if gLower ~= "" then
                        byLower[gLower] = true
                        if not gClean:find("%s") then
                            singleWord[gLower] = true
                        end
                    end
                end
            end
        end
        self._onlineSnapMono = nowMono
        self._onlineSnapByLower = byLower
        self._onlineSnapByGuid = byGuid
        self._onlineSnapSingleWord = singleWord
    end

    if memberGuid and memberGuid ~= "" and self._onlineSnapByGuid[memberGuid] then
        return true
    end
    local clean = cleanCharName(memberName)
    if clean == "" then return false end
    local targetLower = clean:lower()
    if self._onlineSnapByLower[targetLower] then
        return true
    end
    if not clean:find("%s") and self._onlineSnapSingleWord[targetLower] then
        return true
    end
    return false
end

--- Verifica se o nome/GUID corresponde ao próprio jogador local.
---@param memberName string
---@param memberGuid string|nil
---@return boolean
function ActivityService:_isLocalPlayer(memberName, memberGuid)
    local myGuid = UnitGUID and UnitGUID("player")
    if myGuid and myGuid ~= "" and memberGuid and memberGuid ~= "" then
        return myGuid == memberGuid
    end
    if self._locationService and self._locationService.isSelf then
        return self._locationService:isSelf(memberName, memberName)
    end
    local myName = (UnitName and UnitName("player")) or ""
    return myName ~= "" and cleanCharName(memberName):lower() == cleanCharName(myName):lower()
end

--- Verifica se um personagem específico (sem expandir família) está registrado/ativo com o addon.
---@param rawName string
---@param guid string|nil
---@return boolean
function ActivityService:_singleCharHasAddon(rawName, guid)
    local clean = cleanCharName(rawName or "")
    if clean == "" and (not guid or guid == "") then return false end
    if self:_isLocalPlayer(clean, guid) then
        return true
    end
    local low = clean:lower()
    if low ~= "" and (self._sessionActiveMono[low] or 0) > 0 then
        return true
    end
    if clean ~= "" and self._locationService and self._locationService.getPeer then
        local peer = self._locationService:getPeer(clean)
        if peer and not peer.isTest then
            return true
        end
    end
    local entry = self:_findAddonUserEntry(low, guid)
    if type(entry) == "table" and entry.status ~= "DISABLED" then
        return true
    end
    return false
end

--- Constrói em passada única O(N) um conjunto [memberNameLower] = true de todos os membros
--- cuja família (próprio personagem, Main ou qualquer Alt vinculado) possui o addon ativo.
--- Substitui chamadas repetidas de memberHasAddon(m, true) em loop (que reconstruíam getAltFamily em O(N^2)).
---@param members Member[]
---@return table<string, boolean>
function ActivityService:buildAddonUsersFamilySet(members)
    local result = {}
    if type(members) ~= "table" or #members == 0 then
        return result
    end

    local directHasAddon = {}
    local adj = {}
    local firstToUnique = {}

    for i = 1, #members do
        local m = members[i]
        if m and m.getName then
            local clean = cleanCharName(m:getName())
            if clean ~= "" then
                local low = clean:lower()
                local guid = (m.getGuid and m:getGuid()) or ""
                if self:_singleCharHasAddon(clean, guid) then
                    directHasAddon[low] = true
                end
                local first = (clean:match("^(%S+)") or clean):lower()
                if firstToUnique[first] == nil then
                    firstToUnique[first] = low
                elseif firstToUnique[first] ~= low then
                    firstToUnique[first] = false
                end
            end
        end
    end

    local function link(a, b)
        if a == "" or b == "" or a == b then return end
        local la = adj[a]
        if not la then la = {}; adj[a] = la end
        la[b] = true
        local lb = adj[b]
        if not lb then lb = {}; adj[b] = lb end
        lb[a] = true
    end

    for i = 1, #members do
        local m = members[i]
        if m and m.getName and m.getAlts then
            local clean = cleanCharName(m:getName())
            local low = clean:lower()
            local alts = m:getAlts()
            if low ~= "" and type(alts) == "table" and #alts > 0 then
                for j = 1, #alts do
                    local aClean = cleanCharName(alts[j] or "")
                    if aClean ~= "" then
                        local aLow = aClean:lower()
                        if not aClean:find("%s") and type(firstToUnique[aLow]) == "string" then
                            aLow = firstToUnique[aLow]
                        end
                        if not directHasAddon[aLow] and self:_singleCharHasAddon(aClean, "") then
                            directHasAddon[aLow] = true
                        end
                        link(low, aLow)
                    end
                end
            end
        end
    end

    -- BFS multi-fonte O(V + E) a partir de todos os personagens com addon ativo
    local queue = {}
    local head = 1
    local tail = 0
    for low in pairs(directHasAddon) do
        result[low] = true
        tail = tail + 1
        queue[tail] = low
    end
    while head <= tail do
        local cur = queue[head]
        head = head + 1
        local neighbors = adj[cur]
        if neighbors then
            for nb in pairs(neighbors) do
                if not result[nb] then
                    result[nb] = true
                    tail = tail + 1
                    queue[tail] = nb
                end
            end
        end
    end

    return result
end

--- Verifica se um membro da guilda (ou, opcionalmente, qualquer personagem vinculado da família Main+Alt) possui o addon ativo.
---@param memberOrName Member|string
---@param includeFamily boolean|nil @padrão true
---@return boolean
function ActivityService:memberHasAddon(memberOrName, includeFamily)
    if not memberOrName then return false end
    local checkFamily = (includeFamily ~= false)
    local memberObj = nil
    local rawName = ""
    local guid = ""

    if type(memberOrName) == "table" then
        memberObj = memberOrName
        rawName = (memberObj.getName and memberObj:getName()) or ""
        guid = (memberObj.getGuid and memberObj:getGuid()) or ""
    elseif type(memberOrName) == "string" then
        rawName = memberOrName
        if self._memberService and self._memberService.getMember then
            memberObj = self._memberService:getMember(rawName)
            if memberObj and memberObj.getGuid then
                guid = memberObj:getGuid() or ""
            end
        end
    end

    if self:_singleCharHasAddon(rawName, guid) then
        return true
    end

    if checkFamily and memberObj then
        -- Verifica alts diretamente vinculados
        local alts = memberObj.getAlts and memberObj:getAlts()
        if type(alts) == "table" then
            for _, altName in ipairs(alts) do
                if type(altName) == "string" and altName ~= "" then
                    local altMem = self._memberService and self._memberService.getMember and self._memberService:getMember(altName)
                    local altGuid = (altMem and altMem.getGuid and altMem:getGuid()) or ""
                    if self:_singleCharHasAddon(altName, altGuid) then
                        return true
                    end
                end
            end
        end
        -- Verifica também a família completa via RewardService (caso seja um Alt cujo Main usa o addon)
        if _G.GM and _G.GM.rewardService and _G.GM.rewardService.getFamilyMembers then
            local fam = _G.GM.rewardService:getFamilyMembers(memberObj)
            if type(fam) == "table" then
                for _, fm in ipairs(fam) do
                    if fm and fm ~= memberObj then
                        local fName = (fm.getName and fm:getName()) or ""
                        local fGuid = (fm.getGuid and fm:getGuid()) or ""
                        if self:_singleCharHasAddon(fName, fGuid) then
                            return true
                        end
                    end
                end
            end
        end
    end

    return false
end

--- Envia ping leve direcionado (PING_USER) e opcionalmente POS_REQ throttled para verificar se o membro usa o addon.
---@param memberName string
function ActivityService:_sendVerificationPing(memberName)
    if not (IsInGuild and IsInGuild()) then return end
    if self._syncService and self._syncService.sendAddonPingToUser then
        self._syncService:sendAddonPingToUser(memberName)
    end
    -- Também dispara POS_REQ (com throttle de 15s) para compatibilidade com versões antigas (< 1.3.2)
    local nowMono = getMonoTime()
    if self._locationService and self._locationService.requestPositions and (nowMono - (self._lastPosReqMono or 0)) >= 15.0 then
        self._lastPosReqMono = nowMono
        pcall(function() self._locationService:requestPositions() end)
    end
end

--- Agenda a verificação de um membro registrado que acabou de logar (ou está online).
--- Aguarda carregamento + ping direcionado + janela de 30s; se continuar online sem sinal do addon, marca como DESATIVADO.
---@param lowerKey string
---@param memberName string
---@param memberGuid string|nil
---@param pingDelay number|nil
---@param finalizeDelay number|nil
function ActivityService:scheduleLoginVerification(lowerKey, memberName, memberGuid, pingDelay, finalizeDelay)
    if not lowerKey or lowerKey == "" or self:_isLocalPlayer(memberName, memberGuid) then
        return
    end
    if self._pendingVerify[lowerKey] then
        return
    end

    local startedMono = getMonoTime()
    -- Se já recebemos sinal do addon deste membro nos últimos 15s, ele já está ativo
    local lastSig = self._sessionActiveMono[lowerKey] or 0
    if lastSig > 0 and (startedMono - lastSig) <= 15.0 then
        return
    end

    local token = startedMono + math.random()
    self._pendingVerify[lowerKey] = {
        token = token,
        startedMono = startedMono,
        name = memberName,
        guid = memberGuid,
    }

    local waitPing = pingDelay or 10.0
    local waitFinal = finalizeDelay or 20.0

    local function finalizeCheck()
        local pending = self._pendingVerify[lowerKey]
        if not pending or pending.token ~= token then
            return
        end
        -- Nunca varre GetGuildRosterInfo nem reagenda timers em loop durante combate ou instância:
        -- adia via flag única _pendingVerifyAfterCombat para revalidar quando o combate/instância terminar.
        if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
            self._pendingVerify[lowerKey] = nil
            self._pendingVerifyAfterCombat = true
            return
        end
        self._pendingVerify[lowerKey] = nil

        -- 1. Recebeu qualquer sinal de addon durante a janela?
        local latestSig = self._sessionActiveMono[lowerKey] or 0
        if latestSig >= (startedMono - 5.0) then
            return
        end

        -- 2. Verifica também se está vivo no LocationService
        if self._locationService and self._locationService.getPeer then
            local peer = self._locationService:getPeer(memberName)
            if peer and (peer.lastSeen or 0) >= (startedMono - 5.0) then
                self:recordAddonActive(memberName, peer.addonVersion, peer.classFile, memberGuid)
                return
            end
        end

        -- 3. Só marca como DESATIVADO se o membro CONTINUA ONLINE na guilda (evita falso positivo se deslogou/caiu)
        if not self:isMemberCurrentlyOnline(memberName, memberGuid) then
            return
        end

        local entry = self:_findAddonUserEntry(lowerKey, memberGuid)
        if not entry then return end

        local nowTs = getCurrentTimestamp()
        local todayStr = formatIsoDate(nowTs)
        entry.status = "DISABLED"
        entry.disabledDetectedAt = nowTs
        entry.disabledDetectedDate = todayStr
        entry.lastLoginAt = nowTs
        entry.lastLoginDate = todayStr
        entry.updatedAt = nowTs
        -- Mantém entry.lastActiveAt e entry.lastActiveDate intactos (último dia em que o addon esteve ativo!)

        self:notifyListeners("ADDON_USAGE_CHANGED", entry)
    end

    if C_Timer and C_Timer.After then
        local function runPingStep()
            local pending = self._pendingVerify[lowerKey]
            if not pending or pending.token ~= token then return end

            local latestSig = self._sessionActiveMono[lowerKey] or 0
            if latestSig >= (startedMono - 5.0) then
                self._pendingVerify[lowerKey] = nil
                return
            end

            -- Nunca executa varredura de roster, envio de ping nem loop de timers em combate ou instância
            if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                self._pendingVerify[lowerKey] = nil
                self._pendingVerifyAfterCombat = true
                return
            end

            if not self:isMemberCurrentlyOnline(memberName, memberGuid) then
                self._pendingVerify[lowerKey] = nil
                return
            end

            self:_sendVerificationPing(memberName)
            C_Timer.After(waitFinal, finalizeCheck)
        end
        C_Timer.After(waitPing, runPingStep)
    else
        if not (InCombatLockdown and InCombatLockdown()) then
            self:_sendVerificationPing(memberName)
        end
    end
end

--- Varre o roster online da Blizzard para detectar quando membros registrados no addon acabaram de logar.
function ActivityService:onGuildRosterUpdate(force)
    if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then return end
    if not (IsInGuild and IsInGuild()) or not (GetNumGuildMembers and GetGuildRosterInfo) then return end

    local nowMono = getMonoTime()
    if not force and self._hasInitialOnlineSnapshot and (nowMono - (self._lastRosterScanMono or 0)) < 5.0 then
        return
    end
    self._lastRosterScanMono = nowMono

    local num = GetNumGuildMembers() or 0
    if num == 0 then return end

    self:recordLocalPlayerActive()

    local currentOnline = {}
    local onlineInfo = {}
    local onlineByGuid = {}

    for i = 1, num do
        local gName, _, _, _, _, _, _, _, isOnline, _, gClass, _, _, _, _, _, gGuid = GetGuildRosterInfo(i)
        if gName and isOnline then
            local canonicalName, lowerKey = self:_resolveCanonicalMember(gName, gGuid)
            if lowerKey ~= "" then
                currentOnline[lowerKey] = true
                onlineInfo[lowerKey] = {
                    name = canonicalName,
                    class = gClass or "",
                    guid = gGuid or "",
                }
                if gGuid and gGuid ~= "" then
                    onlineByGuid[gGuid] = lowerKey
                end
            end
        end
    end

    if type(self._db.addonUsers) == "table" then
        local nowTs = getCurrentTimestamp()
        local todayStr = formatIsoDate(nowTs)
        local keysToCheck = {}
        for key in pairs(self._db.addonUsers) do
            keysToCheck[#keysToCheck + 1] = key
        end

        for i = 1, #keysToCheck do
            local key = keysToCheck[i]
            local entry = self._db.addonUsers[key]
            if type(entry) == "table" then
                local effectiveKey = key
                if not currentOnline[effectiveKey] and entry.guid and entry.guid ~= "" and onlineByGuid[entry.guid] then
                    effectiveKey = onlineByGuid[entry.guid]
                    if effectiveKey ~= key and not self._db.addonUsers[effectiveKey] then
                        self._db.addonUsers[effectiveKey] = entry
                        self._db.addonUsers[key] = nil
                    end
                end

                local isNowOnline = currentOnline[effectiveKey] == true
                local wasOnline = (self._lastOnlineMap[effectiveKey] == true) or (self._lastOnlineMap[key] == true)
                local info = onlineInfo[effectiveKey]

                if isNowOnline and not wasOnline then
                    entry.lastLoginAt = nowTs
                    entry.lastLoginDate = todayStr
                    if info then
                        if info.name and info.name ~= "" then entry.name = info.name end
                        if info.class ~= "" then entry.class = info.class end
                        if info.guid ~= "" then entry.guid = info.guid end
                    end
                    -- Só agenda verificação automática em transições offline -> online após o snapshot inicial
                    -- (os já online no momento do login são verificados após o warmup inicial de 24s)
                    if self._hasInitialOnlineSnapshot then
                        self:scheduleLoginVerification(effectiveKey, (info and info.name) or entry.name, (info and info.guid) or entry.guid, 10.0, 20.0)
                    end
                end
            end
        end
    end

    self._lastOnlineMap = currentOnline
    self._hasInitialOnlineSnapshot = true
end

--- Verifica ativamente todos os membros registrados que estão online neste momento.
--- Chamado automaticamente após o warmup de login e manualmente pelo botão "Verificar Online".
---@return number @Quantidade de verificações agendadas
function ActivityService:verifyOnlineRegisteredMembers()
    if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
        self._pendingVerifyAfterCombat = true
        return 0
    end
    if not (IsInGuild and IsInGuild()) or not (GetNumGuildMembers and GetGuildRosterInfo) then
        return 0
    end
    if type(self._db.addonUsers) ~= "table" then
        return 0
    end

    self:recordLocalPlayerActive()

    local num = GetNumGuildMembers() or 0
    if num == 0 then return 0 end

    local nowMono = getMonoTime()
    local nowTs = getCurrentTimestamp()
    local todayStr = formatIsoDate(nowTs)
    local scheduled = 0

    for i = 1, num do
        local gName, _, _, _, _, _, _, _, isOnline, _, gClass, _, _, _, _, _, gGuid = GetGuildRosterInfo(i)
        if gName and isOnline then
            local canonicalName, lowerKey = self:_resolveCanonicalMember(gName, gGuid)
            local entry = self:_findAddonUserEntry(lowerKey, gGuid)
            if entry and not self:_isLocalPlayer(canonicalName, gGuid) then
                entry.lastLoginAt = nowTs
                entry.lastLoginDate = todayStr
                if gClass and gClass ~= "" then entry.class = gClass end
                if gGuid and gGuid ~= "" then entry.guid = gGuid end

                local lastSig = self._sessionActiveMono[lowerKey] or 0
                local peer = self._locationService and self._locationService.getPeer and self._locationService:getPeer(canonicalName)
                if (lastSig > 0 and (nowMono - lastSig) <= 45.0) or (peer and (nowMono - (peer.lastSeen or 0)) <= 45.0) then
                    self:recordAddonActive(canonicalName, peer and peer.addonVersion, gClass, gGuid)
                else
                    -- Escalonamento suave (1.2s por membro) para acompanhar SEND_QUEUE_INTERVAL (0.8s/pkt),
                    -- evitando congelamento de 80x GetGuildRosterInfo no mesmo frame e falsos "DISABLED" por fila cheia.
                    local pingDelay = 1.0 + (scheduled * 1.2)
                    local finalizeDelay = 22.0 + math.min(20.0, scheduled * 0.4)
                    self:scheduleLoginVerification(lowerKey, canonicalName, gGuid, pingDelay, finalizeDelay)
                    scheduled = scheduled + 1
                end
            end
        end
    end

    return scheduled
end

--- Retorna os dados consolidados da aba "Uso do Addon" (apenas membros atualmente ativos na guilda).
---@return table
function ActivityService:getAddonUsageDashboardData()
    local allMembers = (self._memberService and self._memberService.getAllMembers and self._memberService:getAllMembers()) or {}
    if #allMembers == 0 and IsInGuild and IsInGuild() and self._guildRosterService and self._guildRosterService.scanRoster then
        self._guildRosterService:scanRoster()
        allMembers = (self._memberService and self._memberService.getAllMembers and self._memberService:getAllMembers()) or {}
    end

    self:recordLocalPlayerActive()

    -- Indexa membros ativos na guilda por lowerName e GUID
    local activeByLower = {}
    local activeByGuid = {}
    for i = 1, #allMembers do
        local m = allMembers[i]
        if m and (not m.isInGuild or m:isInGuild()) then
            local mName = cleanCharName(m:getName() or "")
            if mName ~= "" then
                activeByLower[mName:lower()] = m
            end
            local g = m.getGuid and m:getGuid()
            if g and g ~= "" then
                activeByGuid[g] = m
            end
        end
    end

    -- Sincroniza também peers atualmente vivos no LocationService (com sinal recente)
    if self._locationService and self._locationService.getPeers then
        local peers = self._locationService:getPeers() or {}
        local nowMono = getMonoTime()
        local seenRefs = {}
        for _, p in pairs(peers) do
            if type(p) == "table" and not p.isTest and not seenRefs[p] and (nowMono - (p.lastSeen or 0)) <= 45.0 then
                seenRefs[p] = true
                local pName = p.fullName or p.name
                if pName and pName ~= "" then
                    local low = cleanCharName(pName):lower()
                    local existing = self._db and self._db.addonUsers and self._db.addonUsers[low]
                    local skipStaleOverDisabled = existing and existing.status == "DISABLED"
                        and (tonumber(p.lastSeenClock) or 0) > 0
                        and (tonumber(p.lastSeenClock) or 0) < (tonumber(existing.disabledDetectedAt) or 0)
                    if activeByLower[low] and not skipStaleOverDisabled then
                        self:recordAddonActive(pName, p.addonVersion, p.classFile, activeByLower[low]:getGuid())
                    end
                end
            end
        end
    end

    local rows = {}
    local activeCount = 0
    local disabledCount = 0
    local onlineWithAddon = 0
    local onlineWithoutAddon = 0
    local store = (type(self._db.addonUsers) == "table") and self._db.addonUsers or {}

    for key, entry in pairs(store) do
        if type(entry) == "table" then
            local mem = activeByLower[key] or (entry.guid and entry.guid ~= "" and activeByGuid[entry.guid]) or nil
            -- Exibe apenas membros que estão atualmente na guilda
            if mem then
                local mName = cleanCharName(mem:getName() or entry.name or key)
                local isOnline = (mem.isOnline and mem:isOnline()) or false
                local status = (entry.status == "DISABLED") and "DISABLED" or "ACTIVE"

                if status == "DISABLED" then
                    disabledCount = disabledCount + 1
                    if isOnline then onlineWithoutAddon = onlineWithoutAddon + 1 end
                else
                    activeCount = activeCount + 1
                    if isOnline then onlineWithAddon = onlineWithAddon + 1 end
                end

                local ver = entry.lastVersion or ""
                if ver == "" and self._locationService and self._locationService.getPeer then
                    local peer = self._locationService:getPeer(mName)
                    if peer and peer.addonVersion then
                        ver = peer.addonVersion
                    end
                end

                rows[#rows + 1] = {
                    member = mem,
                    name = mName,
                    nameLower = mName:lower(),
                    class = (mem.getClass and mem:getClass()) or entry.class or "",
                    rankName = (mem.getRankName and mem:getRankName()) or "",
                    rankIndex = (mem.getRankIndex and mem:getRankIndex()) or 99,
                    isOnline = isOnline,
                    status = status,
                    isDisabled = (status == "DISABLED"),
                    lastActiveAt = tonumber(entry.lastActiveAt) or 0,
                    lastActiveDate = (entry.lastActiveDate and entry.lastActiveDate ~= "") and entry.lastActiveDate or formatDateShort("", entry.lastActiveAt),
                    lastLoginAt = tonumber(entry.lastLoginAt) or 0,
                    lastLoginDate = (entry.lastLoginDate and entry.lastLoginDate ~= "") and entry.lastLoginDate or formatDateShort("", entry.lastLoginAt),
                    firstSeenDate = entry.firstSeenDate or "",
                    disabledDetectedDate = entry.disabledDetectedDate or "",
                    lastVersion = ver,
                }
            end
        end
    end

    -- Ordenação padrão: Desativados primeiro, depois Online, depois último ativo mais recente, depois nome
    table.sort(rows, function(a, b)
        if a.isDisabled ~= b.isDisabled then
            return a.isDisabled
        end
        if a.isOnline ~= b.isOnline then
            return a.isOnline
        end
        if a.lastActiveAt ~= b.lastActiveAt then
            return a.lastActiveAt > b.lastActiveAt
        end
        return a.nameLower < b.nameLower
    end)

    return {
        rows = rows,
        totalRegistered = #rows,
        activeCount = activeCount,
        disabledCount = disabledCount,
        onlineWithAddon = onlineWithAddon,
        onlineWithoutAddon = onlineWithoutAddon,
    }
end

-- =========================================================================
-- RANKING DE RECRUTAMENTO (APENAS MEMBROS ATIVOS COM >= 1 RECRUTAMENTO)
-- =========================================================================

--- Consolida o ranking de recrutamentos em O(N), exibindo exclusivamente membros
--- atualmente na guilda que possuem >= 1 recrutamento, ordenados do que mais recrutou para o que menos recrutou.
---@param periodDays number|nil @nil ou 0 = todos; > 0 = últimos N dias
---@return table
function ActivityService:getRecruitmentDashboardData(periodDays)
    local allMembers = (self._memberService and self._memberService.getAllMembers and self._memberService:getAllMembers()) or {}
    if #allMembers == 0 and IsInGuild and IsInGuild() and self._guildRosterService and self._guildRosterService.scanRoster then
        self._guildRosterService:scanRoster()
        allMembers = (self._memberService and self._memberService.getAllMembers and self._memberService:getAllMembers()) or {}
    end
    local nowTs = getCurrentTimestamp()
    local cutoffTs = (periodDays and periodDays > 0 and nowTs > 0) and (nowTs - (periodDays * 86400)) or 0

    -- 1. Indexa apenas membros ATUALMENTE na guilda (recrutadores elegíveis)
    local activeByLower = {}
    local activeByFirst = {} -- firstLower -> lowerName (ou false se ambíguo)
    local statsByLower = {}
    local countedRecruits = {} -- [recruiterLower][recruitLower] = entry
    local totalActiveMembers = 0

    for i = 1, #allMembers do
        local m = allMembers[i]
        if m and (not m.isInGuild or m:isInGuild()) then
            local mName = cleanCharName(m:getName() or "")
            if mName ~= "" then
                local mLower = mName:lower()
                activeByLower[mLower] = m
                totalActiveMembers = totalActiveMembers + 1

                local first = (mName:match("^(%S+)") or mName):lower()
                if activeByFirst[first] == nil then
                    activeByFirst[first] = mLower
                elseif activeByFirst[first] ~= mLower then
                    activeByFirst[first] = false
                end

                statsByLower[mLower] = {
                    member = m,
                    name = mName,
                    nameLower = mLower,
                    class = (m.getClass and m:getClass()) or "",
                    level = (m.getLevel and m:getLevel()) or 1,
                    rankName = (m.getRankName and m:getRankName()) or "",
                    rankIndex = (m.getRankIndex and m:getRankIndex()) or 99,
                    isOnline = (m.isOnline and m:isOnline()) or false,
                    totalRecruits = 0,
                    activeRecruits = 0,
                    leftRecruits = 0,
                    retentionPct = 0,
                    lastRecruitDate = "",
                    lastRecruitTs = 0,
                    recruits = {},
                }
                countedRecruits[mLower] = {}
            end
        end
    end

    local function resolveActiveRecruiterLower(rawRecruiter)
        local clean = cleanCharName(rawRecruiter)
        if clean == "" then return nil end
        local low = clean:lower()
        if low == "desconhecido" or low == "unknown" or low == "-" then return nil end

        if activeByLower[low] then
            return low
        end
        if not clean:find("%s") then
            local uniqueMatch = activeByFirst[low]
            if type(uniqueMatch) == "string" and activeByLower[uniqueMatch] then
                return uniqueMatch
            end
        end
        return nil
    end

    local function registerRecruitment(recruiterLower, recruitName, recruitClass, isRecruitActive, dateStr, ts)
        local recStats = statsByLower[recruiterLower]
        if not recStats then return end

        local cleanRecruit = cleanCharName(recruitName)
        if cleanRecruit == "" then return end
        local recruitLower = cleanRecruit:lower()
        if recruitLower == recruiterLower then return end

        local effectiveTs = tonumber(ts) or 0
        if effectiveTs <= 0 and dateStr and dateStr ~= "" then
            effectiveTs = parseIsoDateToTimestamp(dateStr)
        end

        if cutoffTs > 0 then
            if effectiveTs <= 0 or effectiveTs < cutoffTs then
                return
            end
        end

        local seenMap = countedRecruits[recruiterLower]
        local existing = seenMap[recruitLower]
        if existing then
            if effectiveTs > (existing.timestamp or 0) then
                existing.timestamp = effectiveTs
                existing.date = formatDateShort(dateStr, effectiveTs)
                if effectiveTs > recStats.lastRecruitTs then
                    recStats.lastRecruitTs = effectiveTs
                    recStats.lastRecruitDate = existing.date
                end
            end
            if (existing.class == "" or not existing.class) and recruitClass and recruitClass ~= "" then
                existing.class = recruitClass
            end
            return
        end

        local formattedDate = formatDateShort(dateStr, effectiveTs)
        local recEntry = {
            name = cleanRecruit,
            class = recruitClass or "",
            isInGuild = (isRecruitActive == true),
            date = formattedDate,
            timestamp = effectiveTs,
        }
        seenMap[recruitLower] = recEntry
        recStats.recruits[#recStats.recruits + 1] = recEntry

        recStats.totalRecruits = recStats.totalRecruits + 1
        if isRecruitActive then
            recStats.activeRecruits = recStats.activeRecruits + 1
        else
            recStats.leftRecruits = recStats.leftRecruits + 1
        end

        if effectiveTs > recStats.lastRecruitTs then
            recStats.lastRecruitTs = effectiveTs
            recStats.lastRecruitDate = formattedDate
        elseif recStats.lastRecruitDate == "" and formattedDate ~= "" then
            recStats.lastRecruitDate = formattedDate
        end
    end

    -- 2. Contabiliza a partir da base de membros (ativos e ex-membros)
    for i = 1, #allMembers do
        local m = allMembers[i]
        if m and m.getRecruiter then
            local rawRec = m:getRecruiter()
            if rawRec and rawRec ~= "" then
                local recruiterLower = resolveActiveRecruiterLower(rawRec)
                if recruiterLower then
                    local isRecruitActive = (not m.isInGuild) or (m:isInGuild() == true)
                    local joinDate = (m.getDateJoin and m:getDateJoin()) or ""
                    local mClass = (m.getClass and m:getClass()) or ""
                    registerRecruitment(recruiterLower, m:getName() or "", mClass, isRecruitActive, joinDate, 0)
                end
            end
        end
    end

    -- 3. Complementa com logs JOINED / REJOINED lendo diretamente a tabela raw (evita alocar até 4.000 objetos Log:new())
    local rawLogs = nil
    if self._logService and self._logService._repository and self._logService._repository.getAllRaw then
        rawLogs = self._logService._repository:getAllRaw()
    elseif _G.GM and _G.GM.logRepository and _G.GM.logRepository.getAllRaw then
        rawLogs = _G.GM.logRepository:getAllRaw()
    end

    if type(rawLogs) == "table" then
        for i = 1, #rawLogs do
            local lg = rawLogs[i]
            if type(lg) == "table" then
                local ev = lg.event
                if ev == "JOINED" or ev == "REJOINED" then
                    local rawRec = lg.recruiter or ""
                    if rawRec ~= "" then
                        local recruiterLower = resolveActiveRecruiterLower(rawRec)
                        if recruiterLower then
                            local targetName = lg.name or ""
                            local targetClean = cleanCharName(targetName)
                            local targetLower = targetClean:lower()
                            local targetActiveMember = activeByLower[targetLower]
                            local isTargetActive = (targetActiveMember ~= nil)
                            local targetClass = (targetActiveMember and targetActiveMember.getClass and targetActiveMember:getClass())
                                or lg.class or ""
                            local logTs = tonumber(lg.timestamp) or 0
                            local logDate = lg.date or ""
                            registerRecruitment(recruiterLower, targetClean, targetClass, isTargetActive, logDate, logTs)
                        end
                    end
                end
            end
        end
    elseif self._logService and self._logService.getAllLogs then
        local allLogs = self._logService:getAllLogs() or {}
        for i = 1, #allLogs do
            local lg = allLogs[i]
            if lg and lg.getEvent then
                local ev = lg:getEvent()
                if ev == "JOINED" or ev == "REJOINED" then
                    local rawRec = lg.getRecruiter and lg:getRecruiter() or ""
                    if rawRec ~= "" then
                        local recruiterLower = resolveActiveRecruiterLower(rawRec)
                        if recruiterLower then
                            local targetName = (lg.getName and lg:getName()) or ""
                            local targetClean = cleanCharName(targetName)
                            local targetLower = targetClean:lower()
                            local targetActiveMember = activeByLower[targetLower]
                            local isTargetActive = (targetActiveMember ~= nil)
                            local targetClass = (targetActiveMember and targetActiveMember.getClass and targetActiveMember:getClass())
                                or (lg.getClass and lg:getClass()) or ""
                            local logTs = (lg.getTimestamp and lg:getTimestamp()) or 0
                            local logDate = (lg.getDate and lg:getDate()) or ""
                            registerRecruitment(recruiterLower, targetClean, targetClass, isTargetActive, logDate, logTs)
                        end
                    end
                end
            end
        end
    end

    -- 4. Inclui APENAS membros atualmente na guilda que possuem >= 1 recrutamento, ordenados do maior para o menor
    local rows = {}
    local totalRecruitments = 0
    local totalActiveRecruits = 0
    local maxRecruits = 0

    for _, st in pairs(statsByLower) do
        if st.totalRecruits > 0 then
            st.retentionPct = math.floor(((st.activeRecruits / st.totalRecruits) * 100) + 0.5)
            totalRecruitments = totalRecruitments + st.totalRecruits
            totalActiveRecruits = totalActiveRecruits + st.activeRecruits
            if st.totalRecruits > maxRecruits then
                maxRecruits = st.totalRecruits
            end
            if #st.recruits > 1 then
                table.sort(st.recruits, function(a, b)
                    if (a.timestamp or 0) ~= (b.timestamp or 0) then
                        return (a.timestamp or 0) > (b.timestamp or 0)
                    end
                    return (a.name or ""):lower() < (b.name or ""):lower()
                end)
            end
            rows[#rows + 1] = st
        end
    end

    table.sort(rows, function(a, b)
        if a.totalRecruits ~= b.totalRecruits then
            return a.totalRecruits > b.totalRecruits
        end
        if a.activeRecruits ~= b.activeRecruits then
            return a.activeRecruits > b.activeRecruits
        end
        if a.rankIndex ~= b.rankIndex then
            return a.rankIndex < b.rankIndex
        end
        return a.nameLower < b.nameLower
    end)

    for idx = 1, #rows do
        rows[idx].rankPosition = idx
    end

    local overallRetentionPct = (totalRecruitments > 0)
        and math.floor(((totalActiveRecruits / totalRecruitments) * 100) + 0.5)
        or 0

    local topRecruiter = (rows[1] and rows[1].totalRecruits > 0) and rows[1] or nil

    return {
        rows = rows,
        totalActiveMembers = totalActiveMembers,
        activeRecruitersCount = #rows,
        totalRecruitments = totalRecruitments,
        totalActiveRecruits = totalActiveRecruits,
        overallRetentionPct = overallRetentionPct,
        maxRecruits = maxRecruits,
        topRecruiter = topRecruiter,
        periodDays = periodDays or 0,
    }
end

-- =========================================================================
-- RANKING DE MASMORRAS EM GRUPO DA GUILDA
-- =========================================================================

--- Consolida o ranking de jogadores que mais completam masmorras em grupo da guilda (3+ membros),
--- ordenado do que mais concluiu para o que menos concluiu.
---@param periodDays number|nil @nil ou 0 = todos; > 0 = últimos N dias
---@return table
function ActivityService:getDungeonDashboardData(periodDays)
    local allMembers = (self._memberService and self._memberService.getAllMembers and self._memberService:getAllMembers()) or {}
    if #allMembers == 0 and IsInGuild and IsInGuild() and self._guildRosterService and self._guildRosterService.scanRoster then
        self._guildRosterService:scanRoster()
        allMembers = (self._memberService and self._memberService.getAllMembers and self._memberService:getAllMembers()) or {}
    end

    local nowTs = getCurrentTimestamp()
    local cutoffTs = (periodDays and periodDays > 0 and nowTs > 0) and (nowTs - (periodDays * 86400)) or 0

    -- Indexa membros ativos da guilda por nome completo e primeiro nome não ambíguo
    local activeByLower = {}
    local activeByFirst = {}
    for i = 1, #allMembers do
        local m = allMembers[i]
        if m and (not m.isInGuild or m:isInGuild()) then
            local mName = cleanCharName(m:getName() or "")
            if mName ~= "" then
                local low = mName:lower()
                activeByLower[low] = m
                local first = (mName:match("^(%S+)") or mName):lower()
                if activeByFirst[first] == nil then
                    activeByFirst[first] = low
                elseif activeByFirst[first] ~= low then
                    activeByFirst[first] = false
                end
            end
        end
    end

    local runs = {}
    if self._dungeonService and self._dungeonService.getAllDungeonRuns then
        runs = self._dungeonService:getAllDungeonRuns() or {}
    elseif self._db and type(self._db.dungeonRuns) == "table" then
        runs = self._db.dungeonRuns
    end

    local statsByLower = {}
    local totalRuns = 0
    local totalParticipations = 0

    local function resolveDisplayDungeon(key, fallback)
        if self._dungeonService and self._dungeonService.getDungeonDisplayName then
            return self._dungeonService:getDungeonDisplayName(key, fallback)
        end
        return (fallback and fallback ~= "") and fallback or (key or "?")
    end

    local function resolveDisplayBoss(key, fallback)
        if self._dungeonService and self._dungeonService.getBossDisplayName then
            return self._dungeonService:getBossDisplayName(key, fallback)
        end
        return fallback or ""
    end

    for i = 1, #runs do
        local run = runs[i]
        if type(run) == "table" and type(run.members) == "table" and #run.members >= 3 then
            local ts = tonumber(run.timestamp) or 0
            if cutoffTs <= 0 or ts <= 0 or ts >= cutoffTs then
                totalRuns = totalRuns + 1
                local dKey = tostring(run.dungeonKey or "")
                local dName = resolveDisplayDungeon(dKey, run.dungeonName)
                local bName = resolveDisplayBoss(dKey, run.bossName)
                local dDate = (run.date and run.date ~= "") and run.date or formatDateShort("", ts)

                local seenInRun = {}
                for _, rawParticipant in ipairs(run.members) do
                    local cleanP = cleanCharName(tostring(rawParticipant or ""))
                    if cleanP ~= "" then
                        local low = cleanP:lower()
                        local mem = activeByLower[low]
                        if not mem and not cleanP:find("%s") then
                            local resolvedLow = activeByFirst[low]
                            if type(resolvedLow) == "string" and activeByLower[resolvedLow] then
                                low = resolvedLow
                                mem = activeByLower[resolvedLow]
                            end
                        end

                        if not seenInRun[low] then
                            seenInRun[low] = true
                            totalParticipations = totalParticipations + 1

                            local st = statsByLower[low]
                            if not st then
                                local dispName = (mem and mem.getName and cleanCharName(mem:getName())) or cleanP
                                st = {
                                    member = mem,
                                    name = dispName,
                                    nameLower = dispName:lower(),
                                    class = (mem and mem.getClass and mem:getClass()) or "",
                                    rankName = (mem and mem.getRankName and mem:getRankName()) or "",
                                    rankIndex = (mem and mem.getRankIndex and mem:getRankIndex()) or 99,
                                    isOnline = (mem and mem.isOnline and mem:isOnline()) or false,
                                    isInGuild = (mem ~= nil),
                                    totalKills = 0,
                                    uniqueDungeonKeys = {},
                                    uniqueDungeons = 0,
                                    dungeonCounts = {},
                                    lastKillAt = 0,
                                    lastKillDate = "",
                                    lastDungeonName = "",
                                    lastBossName = "",
                                    recentRuns = {},
                                }
                                statsByLower[low] = st
                            end

                            st.totalKills = st.totalKills + 1
                            if dKey ~= "" and not st.uniqueDungeonKeys[dKey] then
                                st.uniqueDungeonKeys[dKey] = true
                                st.uniqueDungeons = st.uniqueDungeons + 1
                            end
                            st.dungeonCounts[dName] = (st.dungeonCounts[dName] or 0) + 1

                            if ts >= st.lastKillAt then
                                st.lastKillAt = ts
                                st.lastKillDate = dDate
                                st.lastDungeonName = dName
                                st.lastBossName = bName
                            end

                            if #st.recentRuns < 10 then
                                st.recentRuns[#st.recentRuns + 1] = {
                                    date = dDate,
                                    timestamp = ts,
                                    dungeonName = dName,
                                    bossName = bName,
                                    members = run.members,
                                }
                            end
                        end
                    end
                end
            end
        end
    end

    local rows = {}
    local maxKills = 0
    for _, st in pairs(statsByLower) do
        if st.totalKills > 0 then
            local topDungeons = {}
            for dgName, cnt in pairs(st.dungeonCounts) do
                topDungeons[#topDungeons + 1] = { name = dgName, count = cnt }
            end
            table.sort(topDungeons, function(a, b)
                if a.count ~= b.count then return a.count > b.count end
                return a.name < b.name
            end)
            st.topDungeons = topDungeons

            table.sort(st.recentRuns, function(a, b)
                return (a.timestamp or 0) > (b.timestamp or 0)
            end)

            if st.totalKills > maxKills then
                maxKills = st.totalKills
            end
            rows[#rows + 1] = st
        end
    end

    -- Ordena do que mais fez masmorra em grupo para o que menos fez
    table.sort(rows, function(a, b)
        if a.totalKills ~= b.totalKills then
            return a.totalKills > b.totalKills
        end
        if a.lastKillAt ~= b.lastKillAt then
            return a.lastKillAt > b.lastKillAt
        end
        return a.nameLower < b.nameLower
    end)

    for idx = 1, #rows do
        rows[idx].rankPosition = idx
    end

    return {
        rows = rows,
        totalRuns = totalRuns,
        totalParticipations = totalParticipations,
        activePlayersCount = #rows,
        maxKills = maxKills,
        topPlayer = rows[1],
        periodDays = periodDays or 0,
    }
end

_G.ActivityService = ActivityService
