---@class GuildRosterService
---@field private _memberService MemberService
GuildRosterService = {}
GuildRosterService.__index = GuildRosterService

--- Construtor do serviço de comunicação com a API de Guilda da Blizzard.
---@param memberService MemberService @Instância do serviço de membros
---@return GuildRosterService
function GuildRosterService:new(memberService)
    local instance = setmetatable({}, self)
    instance._memberService = memberService
    return instance
end

--- Solicita à Blizzard a atualização do roster da guilda via servidor.
---@return boolean @Retorna true se a requisição foi enviada
function GuildRosterService:requestRosterUpdate()
    if not IsInGuild or not IsInGuild() then
        return false
    end

    -- No WoW Classic 1.15, GuildRoster() é o método principal
    if GuildRoster then
        GuildRoster()
    end

    if C_GuildInfo and C_GuildInfo.GuildRoster then
        pcall(C_GuildInfo.GuildRoster)
    end

    return true
end

local ROSTER_SCAN_THROTTLE = 15.0

--- Varre todos os membros do roster da guilda através da API da Blizzard,
--- transformando os dados recebidos em entidades Member persistidas pelo MemberService.
--- Em guilds grandes usa throttle de 15s com varredura final agendada (trailing) para evitar picos de CPU.
---@param force boolean|nil @Se verdadeiro, ignora o intervalo mínimo de throttle entre varreduras
---@return number @Quantidade de membros processados com sucesso
function GuildRosterService:scanRoster(force)
    if not IsInGuild or not IsInGuild() then
        return 0
    end

    if not force and InCombatLockdown and InCombatLockdown() then
        if _G.GM and _G.GM.memberController then
            _G.GM.memberController._pendingRosterScanAfterCombat = true
        end
        return self._activeMemberList and #self._activeMemberList or 0
    end

    local now = GetTime and GetTime() or 0
    local elapsed = now - (self._lastScanTime or 0)
    if not force and self._activeMemberList and #self._activeMemberList > 0 and elapsed < ROSTER_SCAN_THROTTLE then
        if not self._trailingScanScheduled and C_Timer and C_Timer.After then
            self._trailingScanScheduled = true
            local waitTime = math.max(0.5, ROSTER_SCAN_THROTTLE - elapsed + 0.1)
            C_Timer.After(waitTime, function()
                self._trailingScanScheduled = false
                if InCombatLockdown and InCombatLockdown() then
                    if _G.GM and _G.GM.memberController then
                        _G.GM.memberController._pendingRosterScanAfterCombat = true
                    end
                    return
                end
                if IsInGuild and IsInGuild() then
                    self:scanRoster(false)
                    if _G.GM and _G.GM.auditController and _G.GM.auditController.refreshAudit and _G.GM.auditView and _G.GM.auditView.isShown and _G.GM.auditView:isShown() then
                        _G.GM.auditController:refreshAudit(true)
                    end
                end
            end)
        end
        return #self._activeMemberList
    end

    -- Garante que membros offline também sejam listados pela API
    if SetGuildRosterShowOffline and GetGuildRosterShowOffline and not GetGuildRosterShowOffline() then
        SetGuildRosterShowOffline(true)
    end

    local numMembers = GetNumGuildMembers and GetNumGuildMembers() or 0
    if numMembers == 0 then
        return 0
    end

    self._lastScanTime = now
    self._trailingScanScheduled = false
    self._officerCacheValue = nil
    self._officerCacheTime = nil

    -- Pré-passagem O(N): constrói índice firstName -> fullName (ou false se ambíguo) antes de processar membros,
    -- eliminando varreduras aninhadas O(N^2) em GetGuildRosterInfo durante o 1º scanRoster().
    local rosterFirstNameMap = {}
    if GetGuildRosterInfo then
        for i = 1, numMembers do
            local rName = GetGuildRosterInfo(i)
            if rName and rName ~= "" then
                local rClean = rName:match("^[^-]+") or rName
                rClean = rClean:match("^%s*(.-)%s*$") or rClean
                if rClean:find("%s") then
                    local first = (rClean:match("^(%S+)") or rClean):lower()
                    if first ~= "" then
                        if rosterFirstNameMap[first] == nil then
                            rosterFirstNameMap[first] = rClean
                        elseif rosterFirstNameMap[first] ~= rClean then
                            rosterFirstNameMap[first] = false
                        end
                    end
                end
            end
        end
    end

    local activeMemberList = {}
    local activeRosterNames = {}
    local activeRosterGuids = {}
    local processedCount = 0
    local guildLeaderName = nil

    self._isScanningRoster = true
    self._scanFirstNameMap = rosterFirstNameMap

    local okLoop, loopErr = pcall(function()
        for i = 1, numMembers do
            local member, rawCleanName, rawGuid = self:getAndProcessMember(i, rosterFirstNameMap)
            if member then
                table.insert(activeMemberList, member)
                local cleanName = member:getName() or rawCleanName or ""
                local guid = member:getGuid() or rawGuid or ""
                if tonumber(member:getRankIndex()) == 0 and cleanName ~= "" then
                    guildLeaderName = cleanName
                end

                if cleanName ~= "" then
                    activeRosterNames[cleanName] = true
                    activeRosterNames[cleanName:lower()] = true

                    local baseName = cleanName:match("^[^-]+") or cleanName
                    baseName = baseName:match("^%s*(.-)%s*$") or baseName
                    if baseName ~= "" then
                        activeRosterNames[baseName] = true
                        activeRosterNames[baseName:lower()] = true
                    end
                end

                if rawCleanName and rawCleanName ~= "" then
                    activeRosterNames[rawCleanName] = true
                    activeRosterNames[rawCleanName:lower()] = true
                    local rawBase = rawCleanName:match("^[^-]+") or rawCleanName
                    rawBase = rawBase:match("^%s*(.-)%s*$") or rawBase
                    if rawBase ~= "" then
                        activeRosterNames[rawBase] = true
                        activeRosterNames[rawBase:lower()] = true
                    end
                end

                if guid and guid ~= "" then
                    activeRosterGuids[guid] = true
                end
                processedCount = processedCount + 1
            end
        end
    end)

    self._isScanningRoster = false
    self._scanFirstNameMap = nil

    if not okLoop and loopErr and geterrorhandler then
        geterrorhandler()(loopErr)
    end

    -- Reconcilia membros que saíram da guilda desde a última varredura
    if processedCount > 0 then
        self._activeMemberList = activeMemberList
        self._activeRosterNames = activeRosterNames
        self._activeRosterGuids = activeRosterGuids
        if guildLeaderName then
            self._guildLeaderName = guildLeaderName
            self._guildLeaderCacheTime = now
        end
        self._memberService:reconcileGuildMembers(activeRosterNames, activeRosterGuids)
        if _G.GM then
            if _G.GM.locationService and _G.GM.locationService.invalidateLocalPlayerFullNameCache then
                _G.GM.locationService:invalidateLocalPlayerFullNameCache()
            end
            if _G.GM.memberController and _G.GM.memberController.invalidatePlayerFullNameCache then
                _G.GM.memberController:invalidatePlayerFullNameCache()
            end
            if _G.GM.memberService and _G.GM.memberService.invalidatePlayerFullNameCache then
                _G.GM.memberService:invalidatePlayerFullNameCache()
            end
        end
        if self._memberService and self._memberService._repository and self._memberService._repository._db then
            self._memberService._repository._db.rosterInitialized = true
        end
        if _G.GM and _G.GM.database and _G.GM.database.migrateLegacyCustomData and self._memberService and self._memberService._repository then
            local db = self._memberService._repository._db
            if db and not db._legacyMigratedSession then
                db._legacyMigratedSession = true
                pcall(_G.GM.database.migrateLegacyCustomData, _G.GM.database, db, activeRosterNames)
            end
        end
        if not (IsInInstance and IsInInstance()) and (now - (self._lastLogCleanTime or 0)) >= 300 then
            local logRepo = _G.GM and _G.GM.logRepository
            local logsDirty = (not logRepo) or (not logRepo.isDirtySinceLastClean) or logRepo:isDirtySinceLastClean()
            if logsDirty then
                self._lastLogCleanTime = now
                if _G.GM and _G.GM.logService then
                    if _G.GM.logService.cleanInvalidInviteJoinedLogs then
                        _G.GM.logService:cleanInvalidInviteJoinedLogs(self._memberService)
                    end
                    if _G.GM.logService.cleanInvalidLeftLogs then
                        _G.GM.logService:cleanInvalidLeftLogs(self._memberService, activeRosterNames)
                    end
                    if _G.GM.logService.cleanInvertedKickLogs then
                        _G.GM.logService:cleanInvertedKickLogs(self._memberService)
                    end
                    if _G.GM.logService.cleanDuplicateAndSpuriousLogs then
                        _G.GM.logService:cleanDuplicateAndSpuriousLogs(self._memberService)
                    end
                end
                if logRepo and logRepo.markCleaned then
                    logRepo:markCleaned()
                end
            end
        end
    end

    return processedCount
end

--- Obtém os dados de um membro específico pelo índice do roster da guilda,
--- processa através do MemberService e retorna a entidade Member pronta e salva.
---@param index number @Índice do membro no GetGuildRosterInfo
---@param rosterFirstNameMap table|nil @Mapa pré-computado O(1) firstName -> fullName
---@return Member|nil
function GuildRosterService:getAndProcessMember(index, rosterFirstNameMap)
    if not index or index <= 0 or not GetGuildRosterInfo then
        return nil
    end

    local name, rankName, rankIndex, level, classDisplayName, zone,
          publicNote, officerNote, isOnline, status, class,
          achievementPoints, achievementRank, isMobile, canSoR,
          _, guid = GetGuildRosterInfo(index)

    if not name or name == "" then
        return nil
    end

    local cleanName = name
    if Ambiguate then
        local amb = Ambiguate(name, "none")
        if amb and amb ~= "" then
            if not (name:find("%s") and not amb:find("%s")) then
                cleanName = amb
            end
        end
    end
    cleanName = cleanName:match("^[^-]+") or cleanName
    cleanName = cleanName:match("^%s*(.-)%s*$") or cleanName

    -- Se o roster retornar apenas o primeiro nome (sem sobrenome), tenta completar o sobrenome em O(1)
    -- SOMENTE quando o primeiro nome coincidir (evitando sobrescrever um nome recém-alterado pelo jogador).
    if not cleanName:find("%s") then
        local cleanLower = cleanName:lower()
        if guid and guid ~= "" and self._memberService and self._memberService.getMemberByGuid then
            local gm = self._memberService:getMemberByGuid(guid)
            if gm and gm:getName() and gm:getName():find("%s") then
                local gmFirst = (gm:getName():match("^(%S+)") or ""):lower()
                if gmFirst == cleanLower then
                    cleanName = gm:getName()
                end
            end
        end
        if not cleanName:find("%s") and type(rosterFirstNameMap) == "table" then
            local mappedFull = rosterFirstNameMap[cleanLower]
            if type(mappedFull) == "string" and mappedFull:find("%s") then
                cleanName = mappedFull
            end
        end
        if not cleanName:find("%s") and guid and UnitGUID and guid == UnitGUID("player") and self._memberService and self._memberService.resolvePlayerFullName then
            local myFull = self._memberService:resolvePlayerFullName(true)
            if myFull and myFull ~= "" and myFull:find("%s") then
                local myFirst = (myFull:match("^(%S+)") or ""):lower()
                if myFirst == cleanLower then
                    cleanName = myFull
                end
            end
        end
        if not cleanName:find("%s") and self._memberService and self._memberService.resolveFullName then
            local resolved = self._memberService:resolveFullName(cleanName)
            if resolved and resolved ~= "" and resolved:find("%s") then
                local resFirst = (resolved:match("^(%S+)") or ""):lower()
                if resFirst == cleanLower then
                    cleanName = resolved
                end
            end
        end
    end

    -- Cache de raça: evita chamar GetPlayerInfoByGUID para todos os 1.000 membros quando o membro já possui raça salva
    local race = ""
    local existingForRace = nil
    if self._memberService then
        if guid and guid ~= "" and self._memberService.getMemberByGuid then
            existingForRace = self._memberService:getMemberByGuid(guid)
        end
        if not existingForRace and self._memberService.getMemberExact then
            existingForRace = self._memberService:getMemberExact(cleanName)
        end
    end
    if existingForRace and existingForRace.getRace then
        local cachedRace = existingForRace:getRace()
        if type(cachedRace) == "string" and cachedRace ~= "" then
            race = cachedRace
        end
    end
    if race == "" and guid and guid ~= "" and GetPlayerInfoByGUID then
        local _, _, locRace = GetPlayerInfoByGUID(guid)
        if locRace and locRace ~= "" then
            race = locRace
        end
    end

    local isOnlineBool = (isOnline == true)
    local lastOnlineText = ""
    if not isOnlineBool then
        local years, months, days, hours = 0, 0, 0, 0
        if GetGuildRosterLastOnline then
            years, months, days, hours = GetGuildRosterLastOnline(index)
        elseif C_GuildInfo and C_GuildInfo.GetGuildRosterLastOnline then
            years, months, days, hours = C_GuildInfo.GetGuildRosterLastOnline(index)
        end
        lastOnlineText = self:formatLastOnline(years, months, days, hours)
    end

    local canViewOfficer = (CanViewOfficerNote and CanViewOfficerNote() == true)
        or (C_GuildInfo and C_GuildInfo.CanViewOfficerNote and C_GuildInfo.CanViewOfficerNote() == true)
        or (IsGuildLeader and IsGuildLeader() == true)

    local rosterData = {
        name = cleanName,
        race = race,
        raceID = race,
        rankName = rankName or "",
        rankIndex = rankIndex or 0,
        level = level or 1,
        classDisplayName = classDisplayName or "",
        zone = zone or "",
        publicNote = publicNote or "",
        -- Só passa officerNote se o personagem atual tem permissão de visualização (evita alt não-oficial apagar notas salvas)
        officerNote = canViewOfficer and (officerNote or "") or nil,
        isOnline = isOnlineBool,
        lastOnline = lastOnlineText,
        status = status or 0,
        class = class or "",
        achievementPoints = achievementPoints or 0,
        achievementRank = achievementRank or 0,
        guid = guid or "",
        isInGuild = true,
    }

    return self._memberService:processRosterMember(rosterData), cleanName, guid
end

--- Formata o tempo decorrido desde a última vez que o membro esteve online.
---@param years number|nil
---@param months number|nil
---@param days number|nil
---@param hours number|nil
---@return string
function GuildRosterService:formatLastOnline(years, months, days, hours)
    years = tonumber(years) or 0
    months = tonumber(months) or 0
    days = tonumber(days) or 0
    hours = tonumber(hours) or 0

    local isEn = (_G.GM and _G.GM.GetLocale and _G.GM.GetLocale() == "enUS")
    if isEn then
        if years > 0 then
            return string.format(years == 1 and "%d yr ago" or "%d yrs ago", years)
        elseif months > 0 then
            return string.format(months == 1 and "%d mo ago" or "%d mos ago", months)
        elseif days > 0 then
            return string.format("%d d ago", days)
        elseif hours > 0 then
            return string.format("%d h ago", hours)
        else
            return "< 1 hr"
        end
    end

    if years > 0 then
        return string.format(years == 1 and "%d ano atrás" or "%d anos atrás", years)
    elseif months > 0 then
        return string.format(months == 1 and "%d mês atrás" or "%d meses atrás", months)
    elseif days > 0 then
        return string.format(days == 1 and "%d d atrás" or "%d d atrás", days)
    elseif hours > 0 then
        return string.format(hours == 1 and "%d h atrás" or "%d h atrás", hours)
    else
        return "< 1 hora"
    end
end

--- Retorna a tabela hash de nomes de membros ativos encontrados no último scan.
---@return table<string, boolean>|nil
function GuildRosterService:getActiveRosterNames()
    return self._activeRosterNames
end

--- Retorna a tabela hash dos GUIDs de membros ativos encontrados no último scan.
---@return table<string, boolean>|nil
function GuildRosterService:getActiveRosterGuids()
    return self._activeRosterGuids
end

--- Retorna a lista de entidades Member processadas diretamente do roster ativo da Blizzard.
---@return Member[]
function GuildRosterService:getActiveMemberList()
    return self._activeMemberList or {}
end

--- Limpa o cache do roster ativo em memória (usado na troca de guilda ou personagem)
function GuildRosterService:clearActiveRoster()
    self._activeMemberList = nil
    self._activeRosterNames = nil
    self._activeRosterGuids = nil
    self._guildLeaderName = nil
    self._guildLeaderCacheTime = nil
    self._lastScanTime = nil
    self._officerCacheValue = nil
    self._officerCacheTime = nil
end

--- Retorna o nome do Mestre da Guilda (Guild Master, rankIndex == 0) com cache de 60s.
---@return string|nil
function GuildRosterService:getGuildLeaderName()
    if IsInGuild and not IsInGuild() then
        return nil
    end

    local now = GetTime and GetTime() or 0
    if self._guildLeaderName and self._guildLeaderName ~= ""
        and self._guildLeaderCacheTime and (now - self._guildLeaderCacheTime) < 60 then
        return self._guildLeaderName
    end

    if IsGuildLeader and IsGuildLeader() then
        local myName = UnitName and UnitName("player")
        if myName and myName ~= "" then
            local clean = (myName:match("^[^-]+") or myName):match("^%s*(.-)%s*$") or myName
            self._guildLeaderName = clean
            self._guildLeaderCacheTime = now
            return clean
        end
    end

    if self._activeMemberList then
        for _, m in ipairs(self._activeMemberList) do
            if tonumber(m:getRankIndex()) == 0 and m:getName() and m:getName() ~= "" then
                self._guildLeaderName = m:getName()
                self._guildLeaderCacheTime = now
                return self._guildLeaderName
            end
        end
    end

    local numMembers = GetNumGuildMembers and GetNumGuildMembers() or 0
    for i = 1, numMembers do
        local name, _, rankIndex = GetGuildRosterInfo(i)
        if name and rankIndex == 0 then
            local clean = (name:match("^[^-]+") or name):match("^%s*(.-)%s*$") or name
            self._guildLeaderName = clean
            self._guildLeaderCacheTime = now
            return clean
        end
    end

    if self._memberService and self._memberService.getAllMembers then
        local members = self._memberService:getAllMembers()
        for _, m in ipairs(members) do
            if m:getRankIndex() == 0 and m:getName() and m:getName() ~= "" then
                self._guildLeaderName = m:getName()
                self._guildLeaderCacheTime = now
                return self._guildLeaderName
            end
        end
    end

    return nil
end

--- Verifica se o jogador local possui cargo de Oficial ou Líder da Guilda.
--- Considera:
--- 1. Líder da guilda nativo da Blizzard (IsGuildLeader).
--- 2. Permissão nativa da Blizzard para editar notas de oficial (CanEditOfficerNote).
--- 3. Cargo no roster nativo ou MemberService com rankIndex <= 1 ou nome contendo oficial/lider/mestre.
---@return boolean
function GuildRosterService:isPlayerOfficerOrLeader()
    if IsInGuild and not IsInGuild() then
        return false
    end

    local now = GetTime and GetTime() or 0
    if self._officerCacheValue ~= nil and self._officerCacheTime and (now - self._officerCacheTime) < 5 then
        return self._officerCacheValue
    end

    -- 1. Líder da guilda nativo (Guild Master)
    if IsGuildLeader and IsGuildLeader() then
        self._officerCacheValue = true
        self._officerCacheTime = now
        return true
    end

    -- 2. Permissão nativa para notas de oficiais (benchmark de cargos de oficial no WoW)
    if CanEditOfficerNote and CanEditOfficerNote() then
        self._officerCacheValue = true
        self._officerCacheTime = now
        return true
    end
    if C_GuildInfo and C_GuildInfo.CanEditOfficerNote and C_GuildInfo.CanEditOfficerNote() then
        self._officerCacheValue = true
        self._officerCacheTime = now
        return true
    end

    -- 3. Verificação no banco de membros / roster local prioritariamente por GUID (evita homônimos)
    local myGUID = UnitGUID and UnitGUID("player")
    local myName = UnitName and UnitName("player")
    if (myGUID and myGUID ~= "") or (myName and myName ~= "") then
        local myClean = myName and ((myName:match("^[^-]+") or myName):match("^%s*(.-)%s*$") or myName) or ""
        local myLower = myClean:lower()

        if self._memberService then
            local me = nil
            if myGUID and myGUID ~= "" and self._memberService.getMemberByGuid then
                me = self._memberService:getMemberByGuid(myGUID)
            end
            if not me and myClean ~= "" and self._memberService.getMember then
                local candidate = self._memberService:getMember(myClean)
                if candidate then
                    local cGuid = candidate.getGuid and candidate:getGuid()
                    if not myGUID or myGUID == "" or not cGuid or cGuid == "" or cGuid == myGUID then
                        me = candidate
                    end
                end
            end
            if me then
                local rIdx = me:getRankIndex()
                if rIdx and rIdx <= 1 then
                    self._officerCacheValue = true
                    self._officerCacheTime = now
                    return true
                end
                local rName = (me:getRankName() or ""):lower()
                if rName:find("oficial") or rName:find("officer") or rName:find("lider") or rName:find("líder") or rName:find("mestre") then
                    self._officerCacheValue = true
                    self._officerCacheTime = now
                    return true
                end
                -- Se já encontrou o jogador no MemberService e não é oficial, evita varrer GetGuildRosterInfo
                if self._activeMemberList then
                    self._officerCacheValue = false
                    self._officerCacheTime = now
                    return false
                end
            end
        end

        local numMembers = GetNumGuildMembers and GetNumGuildMembers() or 0
        for i = 1, numMembers do
            local name, rankName, rankIndex, _, _, _, _, _, _, _, _, _, _, _, _, _, gGuid = GetGuildRosterInfo(i)
            local matched = false
            if myGUID and myGUID ~= "" and gGuid and gGuid ~= "" then
                matched = (gGuid == myGUID)
            elseif name and myLower ~= "" then
                local cName = (name:match("^[^-]+") or name):match("^%s*(.-)%s*$") or name
                matched = (cName:lower() == myLower)
            end
            if matched then
                if rankIndex and rankIndex <= 1 then
                    self._officerCacheValue = true
                    self._officerCacheTime = now
                    return true
                end
                local rLower = (rankName or ""):lower()
                if rLower:find("oficial") or rLower:find("officer") or rLower:find("lider") or rLower:find("líder") or rLower:find("mestre") then
                    self._officerCacheValue = true
                    self._officerCacheTime = now
                    return true
                end
                break
            end
        end
    end

    self._officerCacheValue = false
    self._officerCacheTime = now
    return false
end

--- Verifica se um membro está atualmente presente no roster ativo da guilda.
--- Consulta o cache da última varredura e, se necessário, a API nativa da Blizzard.
---@param name string
---@param guid string|nil
---@return boolean
function GuildRosterService:isMemberInRoster(name, guid)
    if not name or name == "" then return false end

    -- 1. Verifica no cache ativo do roster em O(1); quando o cache já está populado, evita fallback O(N) em GetGuildRosterInfo
    local hasActiveCache = (type(self._activeRosterNames) == "table" and next(self._activeRosterNames) ~= nil)
    if hasActiveCache then
        if self._activeRosterNames[name] or self._activeRosterNames[name:lower()] then
            return true
        end
        local base = (name:match("^[^-]+") or name):match("^%s*(.-)%s*$") or name
        if self._activeRosterNames[base] or self._activeRosterNames[base:lower()] then
            return true
        end
        if not (name:find("%s")) then
            local first = name:match("^(%S+)") or name
            if self._activeRosterNames[first] or self._activeRosterNames[first:lower()] then
                return true
            end
        end
        if guid and guid ~= "" and self._activeRosterGuids and self._activeRosterGuids[guid] then
            return true
        end
        return false
    end
    if guid and guid ~= "" and self._activeRosterGuids and self._activeRosterGuids[guid] then
        return true
    end

    -- 2. Fallback: varre diretamente o GetGuildRosterInfo apenas quando o cache ativo ainda não foi populado
    if GetNumGuildMembers and GetGuildRosterInfo then
        local count = GetNumGuildMembers() or 0
        local lowerName = name:lower()
        local lowerFirst = (name:match("^(%S+)") or name):lower()
        for i = 1, count do
            local gName, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, gGuid = GetGuildRosterInfo(i)
            if gGuid and guid and guid ~= "" and gGuid == guid then
                return true
            end
            if gName then
                local gClean = (gName:match("^[^-]+") or gName):match("^%s*(.-)%s*$") or gName
                local gLower = gClean:lower()
                if gLower == lowerName or (not name:find("%s") and not gClean:find("%s") and gLower == lowerFirst) then
                    return true
                end
            end
        end
    end

    return false
end

local function isSecretVal(v)
    if _G.GM and _G.GM.isSecretValue then
        return _G.GM.isSecretValue(v)
    end
    if _G.issecretvalue then
        return _G.issecretvalue(v) == true
    end
    return false
end

local function cleanUnitFullName(raw)
    if raw == nil or isSecretVal(raw) or type(raw) ~= "string" or raw == "" then
        return ""
    end
    local s = raw:gsub("%s*%-.+$", "")
    return s:match("^%s*(.-)%s*$") or ""
end

--- Valida rigorosamente se uma unidade do grupo (player/partyN/raidN) pertence à guilda do jogador local,
--- SEMPRE exigindo correspondência por GUID no roster ativo ou por Nome e Sobrenome completos (jamais primeiro nome isolado).
---@param unit string
---@return boolean isGuildMate, string canonicalFullName, Member|nil memberObj
function GuildRosterService:validateGroupUnitInGuild(unit)
    if not unit or unit == "" or not (UnitExists and UnitExists(unit)) then
        return false, "", nil
    end
    if not (IsInGuild and IsInGuild()) then
        return false, "", nil
    end

    local myGuild = ""
    if GetGuildInfo then
        local okMyG, g = pcall(GetGuildInfo, "player")
        if okMyG and type(g) == "string" and not isSecretVal(g) then
            myGuild = g
        end
    end
    if myGuild == "" then
        return false, "", nil
    end
    local myGuildLower = myGuild:lower()

    local rawName = UnitName and UnitName(unit) or ""
    local clean = cleanUnitFullName(rawName)
    local rawGuid = UnitGUID and UnitGUID(unit) or ""
    local guid = (type(rawGuid) == "string" and not isSecretVal(rawGuid)) and rawGuid or ""

    -- Caso especial: o próprio jogador local
    local isLocalUnit = (unit == "player")
    if not isLocalUnit and UnitIsUnit then
        local okSelf, resSelf = pcall(UnitIsUnit, unit, "player")
        if okSelf and not isSecretVal(resSelf) and resSelf == true then
            isLocalUnit = true
        end
    end
    if isLocalUnit then
        local myFull = (self._memberService and self._memberService.resolvePlayerFullName and cleanUnitFullName(self._memberService:resolvePlayerFullName(true))) or clean
        if myFull == "" then myFull = clean end
        local selfObj = nil
        if self._memberService then
            if guid ~= "" and self._memberService.getMemberByGuid then
                selfObj = self._memberService:getMemberByGuid(guid)
            end
            if not selfObj and myFull ~= "" and self._memberService.getMemberExact then
                selfObj = self._memberService:getMemberExact(myFull)
            end
        end
        if selfObj and selfObj.getName then
            local mName = cleanUnitFullName(selfObj:getName())
            if mName ~= "" then myFull = mName end
        end
        return true, myFull, selfObj
    end

    -- 1. Rejeição imediata se a API da Blizzard já informou que a unidade pertence a OUTRA guilda
    local blizzConfirmedSameGuild = false
    if GetGuildInfo then
        local okUG, uGuild = pcall(GetGuildInfo, unit)
        if okUG and type(uGuild) == "string" and not isSecretVal(uGuild) and uGuild ~= "" then
            if uGuild:lower() ~= myGuildLower then
                return false, "", nil
            end
            blizzConfirmedSameGuild = true
        end
    end
    if not blizzConfirmedSameGuild and UnitIsInMyGuild then
        local okSame, same = pcall(UnitIsInMyGuild, unit)
        if okSame and not isSecretVal(same) and same == true then
            blizzConfirmedSameGuild = true
        end
    end

    -- 2. Match definitivo por GUID no roster ativo da guilda (O(1), 100% imune a homônimos e fornece Nome + Sobrenome)
    if guid ~= "" and self._memberService then
        local byGuid = self._memberService.getMemberByGuid and self._memberService:getMemberByGuid(guid) or nil
        local inActiveRoster = (type(self._activeRosterGuids) == "table" and self._activeRosterGuids[guid] == true)
        if byGuid and (inActiveRoster or not byGuid.isInGuild or byGuid:isInGuild() == true) then
            local canonical = (byGuid.getName and cleanUnitFullName(byGuid:getName())) or clean
            if canonical == "" then canonical = clean end
            return true, canonical, byGuid
        elseif inActiveRoster then
            return true, clean, nil
        end
    end

    -- 3. Match estrito por Nome e Sobrenome completo (jamais consulta _firstNameCache!)
    if clean ~= "" and self._memberService then
        local exactMember = self._memberService.getMemberExact and self._memberService:getMemberExact(clean) or nil
        if exactMember and (not exactMember.isInGuild or exactMember:isInGuild() == true) then
            -- Proteção contra colisão de GUID: se ambos têm GUID e divergem, são personagens diferentes!
            local memGuid = exactMember.getGuid and exactMember:getGuid() or ""
            if guid ~= "" and memGuid ~= "" and memGuid ~= guid then
                return false, "", nil
            end
            -- Aceita se o nome já possui sobrenome completo OU se a Blizzard confirmou a mesma guilda para este personagem exato
            if clean:find("%s") or blizzConfirmedSameGuild then
                local canonical = (exactMember.getName and cleanUnitFullName(exactMember:getName())) or clean
                if canonical == "" then canonical = clean end
                return true, canonical, exactMember
            end
        end
    end

    -- 4. Se a Blizzard confirmou mesma guilda (ex.: membro recém-recrutado ainda fora do DB),
    -- aceita preservando o nome completo recebido sem associar a nenhum homônimo errado.
    if blizzConfirmedSameGuild and clean ~= "" then
        return true, clean, nil
    end

    -- Sem confirmação de GUID, sem match exato de Nome+Sobrenome e sem confirmação da Blizzard -> NÃO é da guilda
    return false, "", nil
end
