---@class GuildQuestService
---@field private _db table
---@field private _memberService MemberService|nil
---@field private _guildRosterService GuildRosterService|nil
---@field private _syncService SyncService|nil
---@field private _listeners table
GuildQuestService = {}
GuildQuestService.__index = GuildQuestService

local MAX_GUILD_QUESTS = 3000
local SAME_GROUP_TURNIN_DEDUPE_SECS = 90 -- Evita +2 se 2 membros do MESMO grupo entregam a MESMA quest juntos no mesmo NPC

local function getCurL()
    return (_G.GM and _G.GM.L) or _G.L or {}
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

--- Construtor do serviço de contabilização de Quests em Grupo da Guilda.
---@param db table
---@param memberService MemberService|nil
---@param guildRosterService GuildRosterService|nil
---@param syncService SyncService|nil
---@return GuildQuestService
function GuildQuestService:new(db, memberService, guildRosterService, syncService)
    local instance = setmetatable({}, self)
    instance._memberService = memberService
    instance._guildRosterService = guildRosterService
    instance._syncService = syncService
    instance._listeners = {}
    instance._hooksInitialized = false
    instance._questTitleCache = {}
    instance._lastQuestCompleteTitle = nil
    instance:setDatabase(db)
    return instance
end

---@param db table
function GuildQuestService:setDatabase(db)
    self._db = db or {}
    if type(self._db.guildQuests) ~= "table" then
        self._db.guildQuests = {}
    end
    self:notifyListeners("GUILD_QUESTS_DATABASE_CHANGED")
end

---@param cb function
function GuildQuestService:addListener(cb)
    if type(cb) ~= "function" then return end
    for i = 1, #self._listeners do
        if self._listeners[i] == cb then return end
    end
    self._listeners[#self._listeners + 1] = cb
end

function GuildQuestService:notifyListeners(eventName, payload)
    for i = 1, #self._listeners do
        pcall(self._listeners[i], eventName, payload)
    end
end

--- Retorna todos os registros de quests concluídas em grupo da guilda (mais recente primeiro).
---@return table
function GuildQuestService:getAllGuildQuests()
    if type(self._db.guildQuests) ~= "table" then
        self._db.guildQuests = {}
    end
    return self._db.guildQuests
end

--- Atualiza o cache local leve de títulos das quests presentes no Quest Log do jogador.
function GuildQuestService:_refreshQuestTitleCache()
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
        local okN, num = pcall(C_QuestLog.GetNumQuestLogEntries)
        if okN and type(num) == "number" then
            for i = 1, num do
                local okI, info = pcall(C_QuestLog.GetInfo, i)
                if okI and type(info) == "table" and not info.isHeader and info.questID and info.questID > 0 and info.title and info.title ~= "" then
                    self._questTitleCache[info.questID] = info.title
                end
            end
        end
    elseif GetNumQuestLogEntries and GetQuestLogTitle then
        local okN, num = pcall(GetNumQuestLogEntries)
        if okN and type(num) == "number" then
            for i = 1, num do
                local okT, title, _, _, isHeader, _, _, _, questID = pcall(GetQuestLogTitle, i)
                if okT and not isHeader and questID and questID > 0 and type(title) == "string" and title ~= "" then
                    self._questTitleCache[questID] = title
                end
            end
        end
    end
end

--- Resolve o título da quest usando API moderna, cache do quest log e último diálogo QUEST_COMPLETE.
---@param questID number
---@return string
function GuildQuestService:_resolveQuestTitle(questID)
    local qid = tonumber(questID) or 0
    if qid > 0 then
        if C_QuestLog and C_QuestLog.GetTitleForQuestID then
            local ok, t = pcall(C_QuestLog.GetTitleForQuestID, qid)
            if ok and type(t) == "string" and t ~= "" then
                self._questTitleCache[qid] = t
                return t
            end
        end
        if self._questTitleCache[qid] and self._questTitleCache[qid] ~= "" then
            return self._questTitleCache[qid]
        end
    end
    if self._lastQuestCompleteTitle and self._lastQuestCompleteTitle ~= "" then
        return self._lastQuestCompleteTitle
    end
    if qid > 0 then
        return "Quest #" .. tostring(qid)
    end
    return "Quest"
end

--- Inspeciona uma unidade do grupo usando validação estrita por GUID ou Nome + Sobrenome completo (sem colisão de homônimos).
---@param unit string
---@param myGuildLower string
---@return string canonicalName, boolean isGuildMate, Member|nil memberObj
function GuildQuestService:_inspectGroupUnit(unit, myGuildLower)
    if not UnitExists or not UnitExists(unit) then
        return "", false, nil
    end

    local rosterSvc = self._guildRosterService or (_G.GM and _G.GM.guildRosterService)
    if rosterSvc and rosterSvc.validateGroupUnitInGuild then
        local isMate, canonicalName, memberObj = rosterSvc:validateGroupUnitInGuild(unit)
        return canonicalName or "", isMate == true, memberObj
    end

    local rawName = UnitName and UnitName(unit) or ""
    local clean = cleanCharName(rawName)
    local guid = UnitGUID and UnitGUID(unit) or ""

    if unit == "player" then
        local myFull = (self._memberService and self._memberService.resolvePlayerFullName and cleanCharName(self._memberService:resolvePlayerFullName(true) or "")) or clean
        local selfObj = (self._memberService and guid ~= "" and self._memberService.getMemberByGuid and self._memberService:getMemberByGuid(guid))
            or (self._memberService and myFull ~= "" and self._memberService.getMemberExact and self._memberService:getMemberExact(myFull))
        return (myFull ~= "" and myFull or clean), (myGuildLower ~= ""), selfObj
    end

    local blizzSameGuild = false
    if GetGuildInfo and myGuildLower ~= "" then
        local ok, uGuild = pcall(GetGuildInfo, unit)
        if ok and type(uGuild) == "string" and uGuild ~= "" then
            if uGuild:lower() ~= myGuildLower then
                return "", false, nil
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
            return "", false, nil
        end
        if guid ~= "" or clean:find("%s") or blizzSameGuild then
            local mName = memberObj.getName and cleanCharName(memberObj:getName()) or clean
            return (mName ~= "" and mName or clean), true, memberObj
        end
    end

    if blizzSameGuild and clean ~= "" then
        return clean, true, nil
    end

    return "", false, nil
end

--- Escaneia o grupo atual e retorna:
--- - `myName`: nome canônico do jogador local
--- - `creditedMembers`: jogador local + todos os colegas da guilda no grupo que também usam o addon
--- - `otherGuildCount`: quantidade de outros membros da guilda no grupo (precisa ser >= 1)
---@return string myName, table creditedMembers, number otherGuildCount
function GuildQuestService:_scanGuildQuestParticipants()
    if not (IsInGuild and IsInGuild()) then
        return "", {}, 0
    end
    local myGuild = GetGuildInfo and GetGuildInfo("player") or ""
    if type(myGuild) ~= "string" or myGuild == "" then
        return "", {}, 0
    end
    local myGuildLower = myGuild:lower()

    local numGroup = GetNumGroupMembers and GetNumGroupMembers() or 0
    if numGroup <= 1 then
        return "", {}, 0
    end

    local myName = self:_inspectGroupUnit("player", myGuildLower)
    if myName == "" then return "", {}, 0 end

    local credited = { myName }
    local seenCredited = { [myName:lower()] = true }
    local seenGuild = { [myName:lower()] = true }
    local otherGuildCount = 0

    local actSvc = _G.GM and _G.GM.activityService
    local hasAddonFn = actSvc and actSvc.memberHasAddon

    local function checkUnit(unit)
        if not UnitExists or not UnitExists(unit) then return end
        if UnitIsUnit and UnitIsUnit(unit, "player") then return end

        local cName, isMate, memObj = self:_inspectGroupUnit(unit, myGuildLower)
        if isMate and cName ~= "" then
            local low = cName:lower()
            if not seenGuild[low] then
                seenGuild[low] = true
                otherGuildCount = otherGuildCount + 1
            end

            -- Contabiliza também para o colega da guilda que ajudou SE ele possui o addon,
            -- independentemente de já ter feito a quest antes ou já ter ajudado outro membro.
            if not seenCredited[low] and hasAddonFn and actSvc:memberHasAddon(memObj or cName, true) then
                seenCredited[low] = true
                credited[#credited + 1] = cName
            end
        end
    end

    local inRaid = IsInRaid and IsInRaid() or false
    if inRaid then
        local limit = math.min(numGroup, 40)
        for i = 1, limit do
            checkUnit("raid" .. i)
        end
    else
        for i = 1, 4 do
            checkUnit("party" .. i)
        end
    end

    table.sort(credited, function(a, b) return a:lower() < b:lower() end)
    return myName, credited, otherGuildCount
end

--- Verifica se já existe registro idêntico (mesmo ID ou dois membros do mesmo grupo entregando a mesma quest juntos em <= 90s).
---@param id string
---@param questId number
---@param timestamp number
---@param completedBy string
---@param creditedMembers table
---@return table|nil existing
function GuildQuestService:_findDuplicateEntry(id, questId, timestamp, completedBy, creditedMembers)
    local list = self._db and self._db.guildQuests
    if type(list) ~= "table" then return nil end

    local compLower = (completedBy or ""):lower()
    local incomingSet = {}
    for _, nm in ipairs(creditedMembers or {}) do
        if type(nm) == "string" and nm ~= "" then
            incomingSet[nm:lower()] = true
        end
    end

    for i = 1, #list do
        local e = list[i]
        if type(e) == "table" then
            if id and id ~= "" and e.id == id then
                return e
            end
            -- Deduplica SOMENTE se for a MESMA questID dentro de 90s E quem entregou agora já foi creditado junto com o autor anterior
            -- (evita contar +2 para ambos quando A e B entregam a mesma quest no mesmo NPC no mesmo grupo).
            -- Se B ajudar outro jogador C ou em outra ocasião, NÃO deduplica e contabiliza normalmente!
            if questId and questId > 0 and tonumber(e.questId) == questId
                and math.abs((tonumber(e.timestamp) or 0) - timestamp) <= SAME_GROUP_TURNIN_DEDUPE_SECS then
                local existingCompLower = tostring(e.completedBy or ""):lower()
                local compAlreadyInExisting = false
                for _, em in ipairs(e.creditedMembers or {}) do
                    if type(em) == "string" and em:lower() == compLower then
                        compAlreadyInExisting = true
                        break
                    end
                end
                if compAlreadyInExisting and (existingCompLower == compLower or incomingSet[existingCompLower]) then
                    return e
                end
            end
        end
    end
    return nil
end

--- Mescla membros creditados e autores de entrega adicionais em um registro já existente
--- (garante pontuação determinística de Quests Feitas vs Ajudadas quando A e B entregam juntos).
local function mergeCreditedMembers(existing, incomingList, incomingCompletedBy)
    if type(existing.creditedMembers) ~= "table" then existing.creditedMembers = {} end
    local seen = {}
    for _, nm in ipairs(existing.creditedMembers) do
        if type(nm) == "string" and nm ~= "" then seen[nm:lower()] = true end
    end
    local changed = false
    for _, nm in ipairs(incomingList or {}) do
        local c = cleanCharName(tostring(nm or ""))
        if c ~= "" and not seen[c:lower()] then
            seen[c:lower()] = true
            existing.creditedMembers[#existing.creditedMembers + 1] = c
            changed = true
        end
    end
    if changed then
        table.sort(existing.creditedMembers, function(a, b) return a:lower() < b:lower() end)
    end

    if incomingCompletedBy and incomingCompletedBy ~= "" then
        local incLow = incomingCompletedBy:lower()
        local baseComp = cleanCharName(existing.completedBy or "")
        if type(existing.completedByList) ~= "table" then
            existing.completedByList = {}
            if baseComp ~= "" then
                existing.completedByList[1] = baseComp
            end
        end
        local hasAuthor = false
        for _, au in ipairs(existing.completedByList) do
            if type(au) == "string" and au:lower() == incLow then
                hasAuthor = true
                break
            end
        end
        if not hasAuthor then
            existing.completedByList[#existing.completedByList + 1] = incomingCompletedBy
            table.sort(existing.completedByList, function(a, b) return a:lower() < b:lower() end)
            changed = true
        end
    end

    return changed
end

--- Registra uma conclusão de quest em grupo da guilda (local ou recebida via P2P).
---@param data table
---@param isFromSync boolean|nil
---@return table|nil entry, boolean isNew
function GuildQuestService:recordGuildQuest(data, isFromSync)
    if type(data) ~= "table" then return nil, false end
    local qid = tonumber(data.questId) or 0
    local ts = tonumber(data.timestamp) or getCurrentTimestamp()
    if ts <= 0 then ts = getCurrentTimestamp() end

    local completedBy = cleanCharName(tostring(data.completedBy or ""))
    local cleanCredited = {}
    local seen = {}
    for _, nm in ipairs(data.creditedMembers or {}) do
        local c = cleanCharName(tostring(nm or ""))
        if c ~= "" and not seen[c:lower()] then
            seen[c:lower()] = true
            cleanCredited[#cleanCredited + 1] = c
        end
    end
    if #cleanCredited == 0 then
        return nil, false
    end
    table.sort(cleanCredited, function(a, b) return a:lower() < b:lower() end)

    if completedBy == "" then
        completedBy = cleanCredited[1]
    end

    if type(self._db.guildQuests) ~= "table" then
        self._db.guildQuests = {}
    end

    local entryId = tostring(data.id or "")
    if entryId == "" then
        local compTag = (completedBy:lower():gsub("[^a-z0-9]", "")):sub(1, 6)
        entryId = string.format("q%d_%d_%s", qid, ts, compTag)
    end

    local existing = self:_findDuplicateEntry(entryId, qid, ts, completedBy, cleanCredited)
    if existing then
        local merged = mergeCreditedMembers(existing, cleanCredited, completedBy)
        if merged then
            self._revision = (self._revision or 0) + 1
            if _G.GM and _G.GM.rewardService and _G.GM.rewardService.invalidateAutoCountsCache then
                _G.GM.rewardService:invalidateAutoCountsCache()
            end
            self:notifyListeners("GUILD_QUEST_UPDATED", existing)
        end
        return existing, false
    end

    local title = tostring(data.questTitle or "")
    if title == "" then
        title = (qid > 0) and ("Quest #" .. tostring(qid)) or "Quest"
    end

    local entry = {
        id = entryId,
        questId = qid,
        questTitle = title,
        timestamp = ts,
        date = (data.date and data.date ~= "") and data.date or formatIsoDate(ts),
        completedBy = completedBy,
        completedByList = (completedBy ~= "") and { completedBy } or {},
        creditedMembers = cleanCredited,
    }

    local list = self._db.guildQuests
    if #list == 0 or (tonumber(list[1].timestamp) or 0) <= ts then
        table.insert(list, 1, entry)
    else
        local inserted = false
        for i = 1, #list do
            if (tonumber(list[i].timestamp) or 0) <= ts then
                table.insert(list, i, entry)
                inserted = true
                break
            end
        end
        if not inserted then
            list[#list + 1] = entry
        end
    end

    while #list > MAX_GUILD_QUESTS do
        table.remove(list)
    end

    self._revision = (self._revision or 0) + 1
    if _G.GM and _G.GM.rewardService and _G.GM.rewardService.invalidateAutoCountsCache then
        _G.GM.rewardService:invalidateAutoCountsCache()
    end
    self:notifyListeners("GUILD_QUEST_RECORDED", entry)

    if not isFromSync then
        local curL = getCurL()
        local chatFmt = curL["REWARDS_GQ_CHAT_RECORDED_FMT"] or "|cff2ecc71[GuildManager]|r Quest em grupo da guilda contabilizada: |cffffd100%s|r (+1 para: |cff00ccff%s|r)"
        if print then
            print(string.format(chatFmt, title, table.concat(cleanCredited, ", ")))
        end

        if self._syncService and self._syncService.broadcastGuildQuest then
            self._syncService:broadcastGuildQuest(entry, true)
        end
    end

    return entry, true
end

--- Consolida o ranking de Quests em Grupo da Guilda para exibição na aba da janela de Rewards.
---@param periodDays number|nil @0 ou nil = todos; > 0 = últimos N dias
---@return table
function GuildQuestService:getDashboardData(periodDays)
    local allMembers = (self._memberService and self._memberService.getAllMembers and self._memberService:getAllMembers()) or {}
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

    local nowTs = getCurrentTimestamp()
    local cutoffTs = (periodDays and periodDays > 0 and nowTs > 0) and (nowTs - (periodDays * 86400)) or 0
    local list = self:getAllGuildQuests()

    local statsByLower = {}
    local totalGroupQuests = 0
    local totalCredits = 0

    for i = 1, #list do
        local q = list[i]
        if type(q) == "table" and type(q.creditedMembers) == "table" and #q.creditedMembers > 0 then
            local ts = tonumber(q.timestamp) or 0
            if cutoffTs <= 0 or ts <= 0 or ts >= cutoffTs then
                totalGroupQuests = totalGroupQuests + 1
                local qDate = (q.date and q.date ~= "") and q.date or formatIsoDate(ts)
                local qTitle = (q.questTitle and q.questTitle ~= "") and q.questTitle or ("Quest #" .. tostring(q.questId or 0))
                local compLower = cleanCharName(q.completedBy or ""):lower()
                local compSet = nil
                if type(q.completedByList) == "table" and #q.completedByList > 0 then
                    compSet = {}
                    for _, au in ipairs(q.completedByList) do
                        local ca = cleanCharName(tostring(au or "")):lower()
                        if ca ~= "" then compSet[ca] = true end
                    end
                end

                local seenInEntry = {}
                for _, rawName in ipairs(q.creditedMembers) do
                    local cName = cleanCharName(tostring(rawName or ""))
                    if cName ~= "" then
                        local low = cName:lower()
                        local mem = activeByLower[low]
                        if not mem and not cName:find("%s") then
                            local resLow = activeByFirst[low]
                            if type(resLow) == "string" and activeByLower[resLow] then
                                low = resLow
                                mem = activeByLower[resLow]
                            end
                        end

                        if not seenInEntry[low] then
                            seenInEntry[low] = true
                            totalCredits = totalCredits + 1

                            local st = statsByLower[low]
                            if not st then
                                local dispName = (mem and mem.getName and cleanCharName(mem:getName())) or cName
                                st = {
                                    member = mem,
                                    name = dispName,
                                    nameLower = dispName:lower(),
                                    class = (mem and mem.getClass and mem:getClass()) or "",
                                    rankName = (mem and mem.getRankName and mem:getRankName()) or "",
                                    rankIndex = (mem and mem.getRankIndex and mem:getRankIndex()) or 99,
                                    isOnline = (mem and mem.isOnline and mem:isOnline()) or false,
                                    totalQuests = 0,
                                    turnedInCount = 0,
                                    helpedCount = 0,
                                    lastQuestAt = 0,
                                    lastQuestDate = "",
                                    lastQuestTitle = "",
                                    recentQuests = {},
                                }
                                statsByLower[low] = st
                            end

                            st.totalQuests = st.totalQuests + 1
                            local isTurnInAuthor = (low == compLower) or (cName:lower() == compLower)
                                or (compSet ~= nil and (compSet[low] == true or compSet[cName:lower()] == true))
                            if isTurnInAuthor then
                                st.turnedInCount = st.turnedInCount + 1
                            else
                                st.helpedCount = st.helpedCount + 1
                            end

                            if ts >= st.lastQuestAt then
                                st.lastQuestAt = ts
                                st.lastQuestDate = qDate
                                st.lastQuestTitle = qTitle
                            end

                            if #st.recentQuests < 10 then
                                st.recentQuests[#st.recentQuests + 1] = {
                                    date = qDate,
                                    timestamp = ts,
                                    title = qTitle,
                                    completedBy = q.completedBy or "",
                                    isHelper = not isTurnInAuthor,
                                }
                            end
                        end
                    end
                end
            end
        end
    end

    local rows = {}
    local maxQuests = 0
    for _, st in pairs(statsByLower) do
        if st.totalQuests > 0 then
            table.sort(st.recentQuests, function(a, b)
                return (a.timestamp or 0) > (b.timestamp or 0)
            end)
            if st.totalQuests > maxQuests then
                maxQuests = st.totalQuests
            end
            rows[#rows + 1] = st
        end
    end

    table.sort(rows, function(a, b)
        if a.totalQuests ~= b.totalQuests then return a.totalQuests > b.totalQuests end
        if a.lastQuestAt ~= b.lastQuestAt then return a.lastQuestAt > b.lastQuestAt end
        return a.nameLower < b.nameLower
    end)

    for idx = 1, #rows do
        rows[idx].rankPosition = idx
    end

    return {
        rows = rows,
        totalGroupQuests = totalGroupQuests,
        totalCredits = totalCredits,
        activePlayersCount = #rows,
        maxQuests = maxQuests,
        topPlayer = rows[1],
        periodDays = periodDays or 0,
    }
end

--- Inicializa os hooks de eventos de quests do WoW.
function GuildQuestService:initHooks()
    if self._hooksInitialized then return end
    self._hooksInitialized = true

    local frame = CreateFrame("Frame")
    local events = {
        "PLAYER_ENTERING_WORLD",
        "PLAYER_REGEN_ENABLED",
        "QUEST_ACCEPTED",
        "QUEST_LOG_UPDATE",
        "QUEST_COMPLETE",
        "QUEST_FINISHED",
        "QUEST_TURNED_IN",
    }
    for _, ev in ipairs(events) do
        pcall(frame.RegisterEvent, frame, ev)
    end

    local function scheduleQuestCacheRefresh(delay)
        if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
            self._pendingQuestCacheRefresh = true
            return
        end
        if C_Timer and C_Timer.After then
            if self._questCacheTimerPending then return end
            self._questCacheTimerPending = true
            C_Timer.After(delay or 0.40, function()
                self._questCacheTimerPending = false
                if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                    self._pendingQuestCacheRefresh = true
                    return
                end
                self._pendingQuestCacheRefresh = false
                self:_refreshQuestTitleCache()
            end)
        else
            self._pendingQuestCacheRefresh = false
            self:_refreshQuestTitleCache()
        end
    end

    frame:SetScript("OnEvent", function(_, event, arg1)
        if event == "PLAYER_ENTERING_WORLD" then
            if IsInInstance and IsInInstance() then
                self._wasInInstance = true
            elseif self._wasInInstance then
                self._wasInInstance = false
                -- Folga ampla pós-instância: t = 18s (somente se houve alteração pendente)
                if self._pendingQuestCacheRefresh then
                    scheduleQuestCacheRefresh(18.0)
                end
            else
                scheduleQuestCacheRefresh(1.5)
            end
        elseif event == "QUEST_ACCEPTED" or event == "QUEST_LOG_UPDATE" then
            scheduleQuestCacheRefresh(0.40)
        elseif event == "PLAYER_REGEN_ENABLED" then
            if IsInInstance and IsInInstance() then return end
            if self._pendingQuestCacheRefresh then
                self._pendingQuestCacheRefresh = false
                scheduleQuestCacheRefresh(4.0)
            end
        elseif event == "QUEST_COMPLETE" then
            if GetTitleText then
                local ok, t = pcall(GetTitleText)
                if ok and type(t) == "string" and t ~= "" then
                    self._lastQuestCompleteTitle = t
                    self._lastQuestCompleteClosedAt = nil
                end
            end
        elseif event == "QUEST_FINISHED" then
            -- Limpa título após pequena janela (QUEST_FINISHED pode disparar 1 frame antes de QUEST_TURNED_IN)
            self._lastQuestCompleteClosedAt = (GetTime and GetTime()) or 0
        elseif event == "QUEST_TURNED_IN" then
            if arg1 ~= nil and _G.GM and _G.GM.isSecretValue and _G.GM.isSecretValue(arg1) then
                self._lastQuestCompleteTitle = nil
                self._lastQuestCompleteClosedAt = nil
                return
            end
            if self._lastQuestCompleteClosedAt and GetTime and (GetTime() - self._lastQuestCompleteClosedAt) > 1.5 then
                self._lastQuestCompleteTitle = nil
            end
            local questID = tonumber(arg1) or 0
            local myName, creditedMembers, otherGuildCount = self:_scanGuildQuestParticipants()
            if otherGuildCount >= 1 and myName ~= "" and #creditedMembers >= 1 then
                local title = self:_resolveQuestTitle(questID)
                local ts = getCurrentTimestamp()
                self:recordGuildQuest({
                    questId = questID,
                    questTitle = title,
                    timestamp = ts,
                    date = formatIsoDate(ts),
                    completedBy = myName,
                    creditedMembers = creditedMembers,
                }, false)
            end
            self._lastQuestCompleteTitle = nil
            self._lastQuestCompleteClosedAt = nil
        end
    end)

    self._eventFrame = frame
    scheduleQuestCacheRefresh(0.5)
end

_G.GuildQuestService = GuildQuestService
