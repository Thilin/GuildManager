---@class LogRepository
---@field private _db table @Referência à tabela raiz do banco de dados persistente (GM_DB)
LogRepository = {}
LogRepository.__index = LogRepository

LogRepository.DEFAULT_MAX_LOGS = 4000
LogRepository.CAP_HYSTERESIS = 200

--- Construtor do repositório de logs.
---@param db table @Tabela raiz do banco de dados persistente (GM_DB)
---@param maxLogs number|nil @Teto máximo opcional de logs mantidos (padrão: DEFAULT_MAX_LOGS)
---@return LogRepository
function LogRepository:new(db, maxLogs)
    local instance = setmetatable({}, self)

    instance._db = db or {}
    instance._maxLogs = (tonumber(maxLogs) and tonumber(maxLogs) > 0) and tonumber(maxLogs) or LogRepository.DEFAULT_MAX_LOGS
    instance._revision = 0
    instance._dirtySinceLastClean = true
    if type(instance._db.logs) ~= "table" then
        instance._db.logs = {}
    end

    return instance
end

function LogRepository:getRevision()
    return self._revision or 0
end

function LogRepository:isDirtySinceLastClean()
    return self._dirtySinceLastClean ~= false
end

function LogRepository:markCleaned()
    self._dirtySinceLastClean = false
end

--- Atualiza a referência de banco de dados do repositório (ex: na troca de guilda).
---@param db table
function LogRepository:setDatabase(db)
    self._db = db or {}
    if type(self._db.logs) ~= "table" then
        self._db.logs = {}
    end
    self._revision = (self._revision or 0) + 1
    self._dirtySinceLastClean = true
end

--- Salva ou atualiza uma entidade Log no banco de dados.
---@param log Log @Instância da entidade Log a ser persistida
---@return boolean @Retorna true se salvo com sucesso
function LogRepository:save(log)
    if not log or type(log.serialize) ~= "function" then
        return false
    end

    if type(self._db.logs) ~= "table" then
        self._db.logs = {}
    end

    local logId = log:getId()
    if logId and self._db.logs[logId] then
        -- Atualiza log existente
        local serialized = log:serialize()
        serialized.id = logId
        self._db.logs[logId] = serialized
        self._revision = (self._revision or 0) + 1
        self._dirtySinceLastClean = true
        return true
    end

    -- Cria um novo registro
    local serialized = log:serialize()
    table.insert(self._db.logs, serialized)
    local newId = #self._db.logs
    serialized.id = newId
    log:setId(newId)
    self._revision = (self._revision or 0) + 1
    self._dirtySinceLastClean = true

    local maxLogs = self._maxLogs or LogRepository.DEFAULT_MAX_LOGS
    if maxLogs and maxLogs > 0 and newId > (maxLogs + LogRepository.CAP_HYSTERESIS) then
        self:enforceCap(maxLogs)
        log:setId(#self._db.logs)
    end

    return true
end

--- Retorna todas as entidades Log salvas no banco de dados.
---@return Log[]
function LogRepository:findAll()
    local result = {}
    if type(self._db.logs) ~= "table" then
        return result
    end

    for idx, rawData in ipairs(self._db.logs) do
        rawData.id = rawData.id or idx
        if (rawData.event == "LEVELED" or rawData.event == LogEvent.LEVELED) and rawData.message then
            rawData.message = rawData.message:gsub("^%s*[Mm]embro%s+", "")
        end
        table.insert(result, Log:new(rawData))
    end

    return result
end

--- Busca todos os logs associados a um determinado personagem.
---@param name string @Nome do personagem
---@return Log[]
function LogRepository:findByName(name)
    local result = {}
    if not name or name == "" or type(self._db.logs) ~= "table" then
        return result
    end

    local lowerName = name:lower()
    for idx, rawData in ipairs(self._db.logs) do
        if rawData.name and rawData.name:lower() == lowerName then
            rawData.id = rawData.id or idx
            if (rawData.event == "LEVELED" or rawData.event == LogEvent.LEVELED) and rawData.message then
                rawData.message = rawData.message:gsub("^%s*[Mm]embro%s+", "")
            end
            table.insert(result, Log:new(rawData))
        end
    end

    return result
end

--- Busca o registro de evento JOINED de um determinado personagem (por nome ou GUID).
---@param name string @Nome do personagem
---@param guid string|nil @GUID do personagem (opcional)
---@return Log|nil, number|nil @Retorna a entidade Log (se encontrada) e o índice no banco
function LogRepository:findJoinedLog(name, guid)
    if type(self._db.logs) ~= "table" then
        return nil, nil
    end

    local lowerName = (name and name ~= "") and name:lower() or nil
    for idx, rawData in ipairs(self._db.logs) do
        if rawData.event == LogEvent.JOINED then
            local matchName = lowerName and rawData.name and rawData.name:lower() == lowerName
            local matchGuid = guid and guid ~= "" and rawData.guid and rawData.guid == guid
            if matchName or matchGuid then
                rawData.id = rawData.id or idx
                return Log:new(rawData), idx
            end
        end
    end

    return nil, nil
end

--- Busca um log recente de saída (LEFT) para evitar registros duplicados.
---@param name string
---@param withinSeconds number|nil
---@return Log|nil
function LogRepository:findRecentLeaveLog(name, withinSeconds)
    if not name or name == "" or type(self._db.logs) ~= "table" then
        return nil
    end

    local lowerName = name:lower()
    local now = (GetServerTime and GetServerTime()) or (time and time()) or (os and os.time and os.time()) or 0
    local threshold = withinSeconds or 15
    local logs = self._db.logs

    local minIdx = math.max(1, #logs - 80)
    for i = #logs, minIdx, -1 do
        local rawData = logs[i]
        if rawData then
            local logTime = tonumber(rawData.timestamp) or 0
            if (rawData.event == "LEAVED" or rawData.event == "LEFT") then
                if rawData.name and rawData.name:lower() == lowerName then
                    if logTime > 0 and now > 0 and (now - logTime) >= 0 and (now - logTime) <= threshold then
                        rawData.id = rawData.id or i
                        return Log:new(rawData)
                    end
                end
            end
        end
    end

    return nil
end

--- Busca um log recente de expulsão (KICK) para evitar registros duplicados imediatos.
---@param name string
---@param withinSeconds number|nil
---@return Log|nil, number|nil
function LogRepository:findRecentKickLog(name, withinSeconds)
    if not name or name == "" or type(self._db.logs) ~= "table" then
        return nil, nil
    end

    local lowerName = name:lower()
    local now = (GetServerTime and GetServerTime()) or (time and time()) or (os and os.time and os.time()) or 0
    local threshold = withinSeconds or 15
    local logs = self._db.logs

    local minIdx = math.max(1, #logs - 80)
    for i = #logs, minIdx, -1 do
        local rawData = logs[i]
        if rawData then
            local logTime = tonumber(rawData.timestamp) or 0
            if rawData.event == "KICK" then
                if rawData.name and rawData.name:lower() == lowerName then
                    if logTime > 0 and now > 0 and (now - logTime) >= 0 and (now - logTime) <= threshold then
                        rawData.id = rawData.id or i
                        return Log:new(rawData), i
                    end
                end
            end
        end
    end

    return nil, nil
end

--- Verifica se existe algum log de saída (LEFT) registrado para o personagem no mesmo momento.
---@param name string
---@param eventTimestamp number|nil
---@return boolean
function LogRepository:hasLeaveLog(name, eventTimestamp)
    if not name or name == "" or type(self._db.logs) ~= "table" then
        return false
    end

    if not eventTimestamp or eventTimestamp <= 0 then
        return false
    end

    local lowerName = name:lower()
    for i = #self._db.logs, 1, -1 do
        local rawData = self._db.logs[i]
        if rawData and (rawData.event == "LEFT" or rawData.event == "LEAVED") then
            if rawData.name and rawData.name:lower() == lowerName then
                local logTime = rawData.timestamp or 0
                if logTime > 0 and math.abs(logTime - eventTimestamp) <= 15 then
                    return true
                end
            end
        end
    end

    return false
end

--- Verifica se existe algum log de expulsão (KICK) registrado para o personagem no mesmo momento.
---@param name string
---@param eventTimestamp number|nil
---@return boolean
function LogRepository:hasKickLog(name, eventTimestamp)
    if not name or name == "" or type(self._db.logs) ~= "table" then
        return false
    end

    local lowerName = name:lower()
    if eventTimestamp and eventTimestamp > 0 then
        for i = #self._db.logs, 1, -1 do
            local rawData = self._db.logs[i]
            if rawData and rawData.event == "KICK" then
                if rawData.name and rawData.name:lower() == lowerName then
                    local logTime = rawData.timestamp or 0
                    if logTime > 0 and math.abs(logTime - eventTimestamp) <= 15 then
                        return true
                    end
                end
            end
        end
    else
        return self:findRecentKickLog(name, 15) ~= nil
    end

    return false
end

--- Busca um log recente de retorno (REJOINED) para evitar registros duplicados imediatos.
---@param name string
---@param withinSeconds number|nil
---@return Log|nil, number|nil
function LogRepository:findRecentRejoinLog(name, withinSeconds)
    if not name or name == "" or type(self._db.logs) ~= "table" then
        return nil, nil
    end

    local lowerName = name:lower()
    local now = (GetServerTime and GetServerTime()) or (time and time()) or (os and os.time and os.time()) or 0
    local threshold = withinSeconds or 15
    local logs = self._db.logs

    local minIdx = math.max(1, #logs - 80)
    for i = #logs, minIdx, -1 do
        local rawData = logs[i]
        if rawData then
            local logTime = tonumber(rawData.timestamp) or 0
            if (rawData.event == "REJOINED" or rawData.event == (LogEvent and LogEvent.REJOINED)) then
                if rawData.name and rawData.name:lower() == lowerName then
                    if logTime > 0 and now > 0 and (now - logTime) >= 0 and (now - logTime) <= threshold then
                        rawData.id = rawData.id or i
                        return Log:new(rawData), i
                    end
                end
            end
        end
    end

    return nil, nil
end

--- Verifica se existe algum log de retorno (REJOINED) registrado para o personagem no mesmo momento.
---@param name string
---@param eventTimestamp number|nil
---@return boolean
function LogRepository:hasRejoinLog(name, eventTimestamp)
    if not name or name == "" or type(self._db.logs) ~= "table" then
        return false
    end

    if not eventTimestamp or eventTimestamp <= 0 then
        return false
    end

    local lowerName = name:lower()
    for i = #self._db.logs, 1, -1 do
        local rawData = self._db.logs[i]
        if rawData and (rawData.event == "REJOINED" or rawData.event == (LogEvent and LogEvent.REJOINED)) then
            if rawData.name and rawData.name:lower() == lowerName then
                local logTime = rawData.timestamp or 0
                if logTime > 0 and math.abs(logTime - eventTimestamp) <= 15 then
                    return true
                end
            end
        end
    end

    return false
end

--- Busca o último registro de saída ou expulsão (LEFT ou KICK) de um determinado personagem.
---@param name string
---@return Log|nil
function LogRepository:findLastLeaveLog(name)
    if not name or name == "" or type(self._db.logs) ~= "table" then
        return nil
    end

    local lowerName = name:lower()
    for i = #self._db.logs, 1, -1 do
        local rawData = self._db.logs[i]
        if rawData and (rawData.event == "LEFT" or rawData.event == "LEAVED" or rawData.event == "KICK" or rawData.event == LogEvent.LEFT or rawData.event == LogEvent.KICK) then
            if rawData.name and rawData.name:lower() == lowerName then
                rawData.id = rawData.id or i
                return Log:new(rawData)
            end
        end
    end

    return nil
end

--- Busca o último cargo registrado em logs para o personagem.
---@param name string
---@return string
function LogRepository:findLastRankLog(name)
    if not name or name == "" or type(self._db.logs) ~= "table" then
        return ""
    end

    local lowerName = name:lower()
    for i = #self._db.logs, 1, -1 do
        local rawData = self._db.logs[i]
        if rawData and rawData.name and rawData.name:lower() == lowerName then
            if rawData.lastRank and rawData.lastRank ~= "" then
                return rawData.lastRank
            end
            if rawData.newRank and rawData.newRank ~= "" then
                return rawData.newRank
            end
            if rawData.oldRank and rawData.oldRank ~= "" then
                return rawData.oldRank
            end
        end
    end

    return ""
end

--- Busca um log existente de evolução de nível (LEVELED) para o personagem e nível especificados.
---@param name string @Nome do personagem
---@param level number @Nível alcançado
---@return Log|nil
function LogRepository:findLeveledLog(name, level)
    if not name or name == "" or type(self._db.logs) ~= "table" then
        return nil
    end

    local lowerName = name:lower()
    local targetLevel = tonumber(level)

    for i = #self._db.logs, 1, -1 do
        local rawData = self._db.logs[i]
        if rawData and rawData.event == "LEVELED" then
            if rawData.name and rawData.name:lower() == lowerName then
                if targetLevel then
                    local logLvl = tonumber(rawData.level)
                    if logLvl == targetLevel then
                        rawData.id = rawData.id or i
                        return Log:new(rawData)
                    end
                    if rawData.message and rawData.message:find("nível " .. targetLevel, 1, true) then
                        rawData.id = rawData.id or i
                        return Log:new(rawData)
                    end
                else
                    rawData.id = rawData.id or i
                    return Log:new(rawData)
                end
            end
        end
    end

    return nil
end

--- Busca um log recente de promoção (PROMOTION) para evitar registros duplicados.
---@param name string @Nome do membro promovido
---@param newRank string|nil @Nome do novo cargo (opcional)
---@param withinSeconds number|nil @Janela de tolerância em segundos (padrão: 600s)
---@return Log|nil, number|nil
function LogRepository:findRecentPromotionLog(name, newRank, withinSeconds)
    if not name or name == "" or type(self._db.logs) ~= "table" then
        return nil, nil
    end

    local lowerName = name:lower()
    local lowerRank = (newRank and newRank ~= "") and newRank:lower() or nil
    local now = (GetServerTime and GetServerTime()) or (time and time()) or (os and os.time and os.time()) or 0
    local threshold = withinSeconds or 15
    local logs = self._db.logs

    local minIdx = math.max(1, #logs - 80)
    for i = #logs, minIdx, -1 do
        local rawData = logs[i]
        if rawData then
            local logTime = tonumber(rawData.timestamp) or 0
            if (rawData.event == "PROMOTION" or rawData.event == LogEvent.PROMOTION) then
                if rawData.name and rawData.name:lower() == lowerName then
                    local matchRank = true
                    if lowerRank then
                        local rawRank = (rawData.newRank or ""):lower()
                        if rawRank ~= "" and rawRank ~= lowerRank then
                            matchRank = false
                        end
                    end
                    if matchRank then
                        if logTime > 0 and now > 0 and (now - logTime) >= 0 and (now - logTime) <= threshold then
                            rawData.id = rawData.id or i
                            return Log:new(rawData), i
                        end
                    end
                end
            end
        end
    end

    return nil, nil
end

--- Verifica se existe algum log de promoção (PROMOTION) registrado para o personagem no mesmo momento.
---@param name string
---@param newRank string|nil
---@param eventTimestamp number|nil
---@return boolean
function LogRepository:hasPromotionLog(name, newRank, eventTimestamp)
    if not name or name == "" or type(self._db.logs) ~= "table" then
        return false
    end

    if not eventTimestamp or eventTimestamp <= 0 then
        return false
    end

    local lowerName = name:lower()
    local lowerRank = (newRank and newRank ~= "") and newRank:lower() or nil

    for i = #self._db.logs, 1, -1 do
        local rawData = self._db.logs[i]
        if rawData and (rawData.event == "PROMOTION" or rawData.event == LogEvent.PROMOTION) then
            if rawData.name and rawData.name:lower() == lowerName then
                local matchRank = true
                if lowerRank then
                    local rawRank = (rawData.newRank or ""):lower()
                    if rawRank ~= "" and rawRank ~= lowerRank then
                        matchRank = false
                    end
                end
                if matchRank then
                    local logTime = rawData.timestamp or 0
                    if logTime > 0 and math.abs(logTime - eventTimestamp) <= 15 then
                        return true
                    end
                end
            end
        end
    end

    return false
end

--- Busca um log recente de rebaixamento (DEMOTION) para evitar registros duplicados.
---@param name string @Nome do membro rebaixado
---@param newRank string|nil @Nome do novo cargo (opcional)
---@param withinSeconds number|nil @Janela de tolerância em segundos (padrão: 600s)
---@return Log|nil, number|nil
function LogRepository:findRecentDemotionLog(name, newRank, withinSeconds)
    if not name or name == "" or type(self._db.logs) ~= "table" then
        return nil, nil
    end

    local lowerName = name:lower()
    local lowerRank = (newRank and newRank ~= "") and newRank:lower() or nil
    local now = (GetServerTime and GetServerTime()) or (time and time()) or (os and os.time and os.time()) or 0
    local threshold = withinSeconds or 15
    local logs = self._db.logs

    local minIdx = math.max(1, #logs - 80)
    for i = #logs, minIdx, -1 do
        local rawData = logs[i]
        if rawData then
            local logTime = tonumber(rawData.timestamp) or 0
            if (rawData.event == "DEMOTION" or rawData.event == LogEvent.DEMOTION) then
                if rawData.name and rawData.name:lower() == lowerName then
                    local matchRank = true
                    if lowerRank then
                        local rawRank = (rawData.newRank or ""):lower()
                        if rawRank ~= "" and rawRank ~= lowerRank then
                            matchRank = false
                        end
                    end
                    if matchRank then
                        if logTime > 0 and now > 0 and (now - logTime) >= 0 and (now - logTime) <= threshold then
                            rawData.id = rawData.id or i
                            return Log:new(rawData), i
                        end
                    end
                end
            end
        end
    end

    return nil, nil
end

--- Verifica se existe algum log de rebaixamento (DEMOTION) registrado para o personagem no mesmo momento.
---@param name string
---@param newRank string|nil
---@param eventTimestamp number|nil
---@return boolean
function LogRepository:hasDemotionLog(name, newRank, eventTimestamp)
    if not name or name == "" or type(self._db.logs) ~= "table" then
        return false
    end

    if not eventTimestamp or eventTimestamp <= 0 then
        return false
    end

    local lowerName = name:lower()
    local lowerRank = (newRank and newRank ~= "") and newRank:lower() or nil

    for i = #self._db.logs, 1, -1 do
        local rawData = self._db.logs[i]
        if rawData and (rawData.event == "DEMOTION" or rawData.event == LogEvent.DEMOTION) then
            if rawData.name and rawData.name:lower() == lowerName then
                local matchRank = true
                if lowerRank then
                    local rawRank = (rawData.newRank or ""):lower()
                    if rawRank ~= "" and rawRank ~= lowerRank then
                        matchRank = false
                    end
                end
                if matchRank then
                    local logTime = rawData.timestamp or 0
                    if logTime > 0 and math.abs(logTime - eventTimestamp) <= 15 then
                        return true
                    end
                end
            end
        end
    end

    return false
end

--- Retorna a quantidade total de logs registrados.
---@return number
function LogRepository:count()
    if type(self._db.logs) ~= "table" then
        return 0
    end
    return #self._db.logs
end

--- Retorna a referência direta à tabela bruta de logs no GM_DB.
---@return table
function LogRepository:getAllRaw()
    if type(self._db.logs) ~= "table" then
        self._db.logs = {}
    end
    return self._db.logs
end

--- Limpa todos os logs do repositório.
function LogRepository:wipe()
    if self._db and type(self._db.logs) == "table" then
        if table.wipe then
            table.wipe(self._db.logs)
        elseif wipe then
            wipe(self._db.logs)
        else
            for k in pairs(self._db.logs) do
                self._db.logs[k] = nil
            end
        end
    end
end

--- Remove logs do tipo JOINED de personagens que não existem no cadastro de membros (apenas receberam convite e nunca entraram).
---@param memberService table
---@return number @Quantidade de registros removidos
function LogRepository:removeInvalidJoinedLogs(memberService)
    if not memberService or type(self._db.logs) ~= "table" then
        return 0
    end

    local logs = self._db.logs
    local total = #logs
    local writeIdx = 0
    local removedCount = 0

    for i = 1, total do
        local rawData = logs[i]
        local remove = false
        if rawData and (rawData.event == "JOINED" or rawData.event == "join") then
            local name = rawData.name or ""
            local member = memberService:getMember(name)
            -- Se o membro nem existe no banco de membros, ele nunca esteve no roster da guilda
            if not member then
                remove = true
            end
        end

        if remove then
            removedCount = removedCount + 1
        else
            writeIdx = writeIdx + 1
            if rawData then
                rawData.id = writeIdx
            end
            logs[writeIdx] = rawData
        end
    end

    for i = writeIdx + 1, total do
        logs[i] = nil
    end

    return removedCount
end

--- Remove logs do tipo LEFT de personagens que continuam ativos na guilda e cujo log de LEFT
--- foi registrado indevidamente logo após o evento de JOINED (falso positivo por delay de roster).
---@param memberService table
---@param activeRosterNames table|nil
---@return number @Quantidade de registros removidos
function LogRepository:removeInvalidLeftLogs(memberService, activeRosterNames)
    if not memberService or type(self._db.logs) ~= "table" or #self._db.logs == 0 then
        return 0
    end

    local logs = self._db.logs
    local total = #logs

    -- Pre-indexa logs do tipo JOINED em O(N) para consultas O(1) imediatas
    local joinedByName = {}
    local joinedByGuid = {}
    for idx = 1, total do
        local rawData = logs[idx]
        if rawData and (rawData.event == "JOINED" or rawData.event == "join" or (LogEvent and rawData.event == LogEvent.JOINED)) then
            if rawData.name and rawData.name ~= "" then
                joinedByName[rawData.name:lower()] = rawData
            end
            if rawData.guid and rawData.guid ~= "" then
                joinedByGuid[rawData.guid] = rawData
            end
        end
    end

    local writeIdx = 0
    local removedCount = 0
    for i = 1, total do
        local rawData = logs[i]
        local isFalsePositive = false
        local affectedMember = nil

        if rawData and (rawData.event == "LEFT" or rawData.event == "LEAVED" or (LogEvent and rawData.event == LogEvent.LEFT)) then
            local name = rawData.name or ""
            local lowerName = name:lower()
            local member = memberService:getMember(name)
            local isInRoster = (activeRosterNames and (activeRosterNames[name] or activeRosterNames[lowerName])) or (member and member:isInGuild())

            if isInRoster then
                local mGuid = member and member:getGuid()
                local rawJoined = joinedByName[lowerName] or (mGuid and mGuid ~= "" and joinedByGuid[mGuid])

                if rawJoined then
                    local leftTime = rawData.timestamp or 0
                    local joinedTime = rawJoined.timestamp or 0
                    local leftDate = rawData.date or ""
                    local joinedDate = rawJoined.date or ""

                    if leftTime > 0 and joinedTime > 0 then
                        if math.abs(leftTime - joinedTime) <= 600 then
                            isFalsePositive = true
                        end
                    elseif leftDate ~= "" and joinedDate ~= "" then
                        local leftDay = leftDate:match("^(%d%d%d%d%-%d%d%-%d%d)") or leftDate
                        local joinedDay = joinedDate:match("^(%d%d%d%d%-%d%d%-%d%d)") or joinedDate
                        if leftDay == joinedDay then
                            isFalsePositive = true
                        end
                    else
                        -- Se ambos não têm timestamp/data detalhada, mas o membro está ativo
                        isFalsePositive = true
                    end
                end

                if isFalsePositive then
                    affectedMember = member
                end
            end
        end

        if isFalsePositive then
            removedCount = removedCount + 1
            if affectedMember then
                affectedMember:setInGuild(true)
                affectedMember:setDateLeft("")
                if (affectedMember:getTimesLeft() or 0) > 0 then
                    affectedMember:setTimesLeft(math.max(0, affectedMember:getTimesLeft() - 1))
                end
                memberService:saveMember(affectedMember)
            end
        else
            writeIdx = writeIdx + 1
            if rawData then
                rawData.id = writeIdx
            end
            logs[writeIdx] = rawData
        end
    end

    for i = writeIdx + 1, total do
        logs[i] = nil
    end

    return removedCount
end

--- Remove logs de expulsão (KICK) invertidos onde o jogador local foi registrado falsamente como expulso
--- mesmo continuando na guilda, enquanto quem ele removeu foi registrado como kicker.
---@param memberService table
---@return number @Quantidade de registros removidos
function LogRepository:cleanInvertedKickLogs(memberService)
    if not memberService or type(self._db.logs) ~= "table" then
        return 0
    end

    local myName = UnitName and UnitName("player") or ""
    if myName == "" or not IsInGuild or not IsInGuild() then
        return 0
    end
    local myLower = myName:lower()

    local logs = self._db.logs
    local total = #logs
    local writeIdx = 0
    local removedCount = 0

    local nowTs = (GetServerTime and GetServerTime()) or (time and time()) or (os and os.time and os.time()) or 0
    local myFullLower = ""
    if memberService and memberService.resolvePlayerFullName then
        local mf = memberService:resolvePlayerFullName() or ""
        myFullLower = ((mf:match("^[^-]+") or mf):match("^%s*(.-)%s*$") or mf):lower()
    end

    for i = 1, total do
        local rawData = logs[i]
        local remove = false
        if rawData and rawData.event == "KICK" then
            local nameLow = (rawData.name or ""):lower()
            local isMe = (nameLow == myLower) or (myFullLower ~= "" and nameLow == myFullLower)
            if isMe then
                -- Só remove se for um erro recente (<= 600s, sem ter saído/retornado) ou auto-kick invertido;
                -- preserva kicks históricos legítimos de quando o jogador saiu e voltou depois.
                local ts = tonumber(rawData.timestamp) or 0
                local isRecentFalsePositive = (ts > 0 and nowTs > 0 and math.abs(nowTs - ts) <= 600)
                local isSelfKick = rawData.kicker and tostring(rawData.kicker):lower() == nameLow
                if isRecentFalsePositive or isSelfKick then
                    remove = true
                end
            end
        end

        if remove then
            removedCount = removedCount + 1
            local myMember = memberService:getMember(myName)
            if myMember and not myMember:isInGuild() then
                myMember:setInGuild(true)
                myMember:setDateLeft("")
                if (myMember:getTimesLeft() or 0) > 0 then
                    myMember:setTimesLeft(math.max(0, myMember:getTimesLeft() - 1))
                end
                memberService:saveMember(myMember)
            end
        else
            writeIdx = writeIdx + 1
            if rawData then
                rawData.id = writeIdx
            end
            logs[writeIdx] = rawData
        end
    end

    for i = writeIdx + 1, total do
        logs[i] = nil
    end

    return removedCount
end

--- Remove logs duplicados de KICK ou LEFT gerados repetidamente em sequência sem interrupção de entrada.
--- Corrige também o contador timesLeft dos membros afetados pelas duplicatas.
---@param memberService table|nil
---@return number @Quantidade de registros duplicados removidos
function LogRepository:cleanDuplicateKickAndLeaveLogs(memberService)
    if type(self._db.logs) ~= "table" or #self._db.logs <= 1 then
        return 0
    end

    local removedCount = 0
    local toRemove = {}
    local affectedMembers = {}
    local lastExit = {}

    for i = 1, #self._db.logs do
        local rawData = self._db.logs[i]
        if rawData then
            local evt = rawData.event or ""
            local name = (rawData.name or ""):lower()
            if name ~= "" then
                if evt == "JOINED" or evt == "REJOINED" or evt == "join" then
                    lastExit[name] = nil
                elseif evt == "KICK" or evt == "LEFT" or evt == "LEAVED" then
                    local prev = lastExit[name]
                    if prev then
                        local curTime = rawData.timestamp or 0
                        local prevTime = prev.timestamp or 0
                        local isDuplicate = false

                        if curTime > 0 and prevTime > 0 then
                            if math.abs(curTime - prevTime) <= 120 then
                                isDuplicate = true
                            end
                        elseif (rawData.message or "") == (prev.message or "") then
                            if curTime == 0 and prevTime == 0 and (rawData.date or "") == (prev.date or "") then
                                isDuplicate = true
                            end
                        end

                        if isDuplicate then
                            toRemove[i] = true
                            removedCount = removedCount + 1
                            affectedMembers[name] = (affectedMembers[name] or 0) + 1
                        else
                            lastExit[name] = { idx = i, timestamp = curTime, date = rawData.date, message = rawData.message }
                        end
                    else
                        lastExit[name] = { idx = i, timestamp = rawData.timestamp or 0, date = rawData.date, message = rawData.message }
                    end
                end
            end
        end
    end

    if removedCount > 0 then
        local logs = self._db.logs
        local total = #logs
        local writeIdx = 0
        for i = 1, total do
            if not toRemove[i] then
                writeIdx = writeIdx + 1
                local rawData = logs[i]
                if rawData then
                    rawData.id = writeIdx
                end
                logs[writeIdx] = rawData
            end
        end
        for i = writeIdx + 1, total do
            logs[i] = nil
        end

        -- Ajusta o timesLeft dos membros caso tenham sido inflacionados pelas duplicatas removidas
        if memberService then
            for cleanLower, excessCount in pairs(affectedMembers) do
                local m = memberService:getMember(cleanLower)
                if m then
                    local curTimes = m:getTimesLeft() or 0
                    if curTimes > 0 then
                        m:setTimesLeft(math.max(1, curTimes - excessCount))
                        memberService:saveMember(m)
                    end
                end
            end
        end
    end

    return removedCount
end

--- Busca um log recente de alteração de nota (OFFICERNOTE ou PUBLICNOTE) para evitar duplicatas.
---@param name string @Nome do personagem
---@param event string|LogEventType @LogEvent.OFFICERNOTE ou LogEvent.PUBLICNOTE
---@param newNote string|nil @Novo valor da nota
---@param withinSeconds number|nil @Janela de tolerância em segundos (padrão: 15s)
---@return Log|nil, number|nil
function LogRepository:findRecentNoteLog(name, event, newNote, withinSeconds)
    if not name or name == "" or type(self._db.logs) ~= "table" then
        return nil, nil
    end

    local lowerName = name:lower()
    local targetNote = tostring(newNote or "")
    local now = (GetServerTime and GetServerTime()) or (time and time()) or (os and os.time and os.time()) or 0
    local threshold = withinSeconds or 15
    local evtStr = tostring(event or "")
    local logs = self._db.logs

    local minIdx = math.max(1, #logs - 80)
    for i = #logs, minIdx, -1 do
        local rawData = logs[i]
        if rawData then
            local logTime = tonumber(rawData.timestamp) or 0
            if (rawData.event == evtStr or (LogEvent and rawData.event == LogEvent[evtStr])) then
                if rawData.name and rawData.name:lower() == lowerName then
                    local rawNewNote = tostring(rawData.newNote or "")
                    if rawNewNote == targetNote then
                        if logTime > 0 and now > 0 and (now - logTime) >= 0 and (now - logTime) <= threshold then
                            rawData.id = rawData.id or i
                            return Log:new(rawData), i
                        end
                    end
                end
            end
        end
    end

    return nil, nil
end

--- Verifica se existe algum log de alteração de nota registrado para o personagem no mesmo momento.
---@param name string
---@param event string|LogEventType
---@param newNote string|nil
---@param eventTimestamp number|nil
---@return boolean
function LogRepository:hasNoteLog(name, event, newNote, eventTimestamp)
    if not name or name == "" or type(self._db.logs) ~= "table" then
        return false
    end

    if not eventTimestamp or eventTimestamp <= 0 then
        return false
    end

    local lowerName = name:lower()
    local targetNote = tostring(newNote or "")
    local evtStr = tostring(event or "")

    for i = #self._db.logs, 1, -1 do
        local rawData = self._db.logs[i]
        if rawData and (rawData.event == evtStr or (LogEvent and rawData.event == LogEvent[evtStr])) then
            if rawData.name and rawData.name:lower() == lowerName then
                local rawNewNote = tostring(rawData.newNote or "")
                if rawNewNote == targetNote then
                    local logTime = rawData.timestamp or 0
                    if logTime > 0 and math.abs(logTime - eventTimestamp) <= 15 then
                        return true
                    end
                end
            end
        end
    end

    return false
end

--- Remove registros de logs mais antigos que o timestamp fornecido, compactando in-place em O(N) e renumerando raw.id.
---@param cutoffTimestamp number
---@return number @Quantidade de registros removidos
function LogRepository:purgeOlderThan(cutoffTimestamp)
    if not cutoffTimestamp or cutoffTimestamp <= 0 or type(self._db.logs) ~= "table" then
        return 0
    end

    local logs = self._db.logs
    local total = #logs
    local writeIdx = 0
    local purged = 0

    for i = 1, total do
        local raw = logs[i]
        local ts = raw and (tonumber(raw.timestamp) or 0) or 0
        if raw and ts >= cutoffTimestamp then
            writeIdx = writeIdx + 1
            raw.id = writeIdx
            logs[writeIdx] = raw
        else
            purged = purged + 1
        end
    end

    for i = writeIdx + 1, total do
        logs[i] = nil
    end

    return purged
end

--- Garante o teto máximo de logs mantidos em memória/SavedVariables, removendo os mais antigos em O(N) e renumerando raw.id.
---@param maxLogs number|nil
---@return number @Quantidade de registros removidos
function LogRepository:enforceCap(maxLogs)
    if type(self._db.logs) ~= "table" then
        return 0
    end

    local limit = tonumber(maxLogs) or self._maxLogs or LogRepository.DEFAULT_MAX_LOGS
    if not limit or limit <= 0 then
        return 0
    end

    local logs = self._db.logs
    local total = #logs
    local excess = total - limit
    if excess <= 0 then
        return 0
    end

    for i = 1, limit do
        local raw = logs[i + excess]
        if raw then
            raw.id = i
        end
        logs[i] = raw
    end

    for i = limit + 1, total do
        logs[i] = nil
    end

    return excess
end

--- Verifica se o personagem já possui qualquer log de JOINED ou REJOINED no banco de dados.
---@param name string
---@param guid string|nil
---@return boolean
function LogRepository:hasAnyJoinOrRejoinLog(name, guid)
    if not name or name == "" or type(self._db.logs) ~= "table" then
        return false
    end
    local lowerName = name:lower()
    local hasSurname = (name:find("%s") ~= nil)
    local firstName = (name:match("^(%S+)") or name):lower()
    for idx = #self._db.logs, 1, -1 do
        local rawData = self._db.logs[idx]
        if rawData and (rawData.event == "JOINED" or rawData.event == "REJOINED" or (LogEvent and (rawData.event == LogEvent.JOINED or rawData.event == LogEvent.REJOINED))) then
            local lName = (rawData.name or ""):lower()
            if lName == lowerName or (not hasSurname and not lName:find("%s") and lName == firstName) then
                return true
            end
            if guid and guid ~= "" and rawData.guid and rawData.guid == guid then
                return true
            end
        end
    end
    return false
end

--- Verifica se o personagem já possui algum log de REJOINED referenciando a mesma data de saída anterior.
---@param name string
---@param dateLeft string|nil
---@return boolean
function LogRepository:hasRejoinLogForExitDate(name, dateLeft)
    if not name or name == "" or type(self._db.logs) ~= "table" then
        return false
    end
    local lowerName = name:lower()
    local hasSurname = (name:find("%s") ~= nil)
    local firstName = (name:match("^(%S+)") or name):lower()
    local targetExit = (dateLeft and dateLeft ~= "") and dateLeft or nil
    for idx = #self._db.logs, 1, -1 do
        local rawData = self._db.logs[idx]
        if rawData and (rawData.event == "REJOINED" or rawData.event == (LogEvent and LogEvent.REJOINED)) then
            local lName = (rawData.name or ""):lower()
            if lName == lowerName or (not hasSurname and not lName:find("%s") and lName == firstName) then
                if targetExit then
                    local logDateLeft = rawData.dateLeft
                    if (not logDateLeft or logDateLeft == "") and rawData.message then
                        logDateLeft = rawData.message:match("Saiu em:%s*|c%x+(.-)|r")
                    end
                    if logDateLeft and logDateLeft ~= "" and logDateLeft == targetExit then
                        return true
                    end
                else
                    return true
                end
            end
        end
    end
    return false
end

--- Remove registros duplicados espúrios de REJOINED e LEFT causados pelo loop de verificação do log da Blizzard.
--- Corrige os contadores timesLeft inflacionados dos membros afetados.
---@param memberService table|nil
---@return number @Quantidade de registros removidos
function LogRepository:cleanDuplicateAndSpuriousLogs(memberService)
    if type(self._db.logs) ~= "table" or #self._db.logs <= 1 then
        return 0
    end

    local logs = self._db.logs
    local toRemove = {}
    local excessTimesLeftByMember = {}

    -- 1. Deduplicação de REJOINED com a mesma data de saída anterior
    local seenRejoinByExit = {}
    for i = 1, #logs do
        local l = logs[i]
        if l and (l.event == "REJOINED" or l.event == (LogEvent and LogEvent.REJOINED)) then
            local name = (l.name or ""):lower()
            local dateLeft = l.dateLeft or ""
            if dateLeft == "" and l.message then
                dateLeft = l.message:match("Saiu em:%s*|c%x+(.-)|r") or ""
            end
            if dateLeft ~= "" then
                local key = name .. ":" .. dateLeft
                if seenRejoinByExit[key] then
                    toRemove[i] = true
                else
                    seenRejoinByExit[key] = i
                end
            end
        end
    end

    -- 2. Limpeza genérica: logs idênticos próximos (mesmo evento, nome e mensagem, em até 10 linhas e 5 min de diferença)
    local DUPLICATE_TIME_WINDOW = 300
    local lastSeen = {}
    for i = 1, #logs do
        if not toRemove[i] then
            local l = logs[i]
            if l then
                local k = string.format("%s:%s:%s", tostring(l.event), tostring(l.name):lower(), tostring(l.message))
                local ts = tonumber(l.timestamp) or 0
                local prev = lastSeen[k]
                if prev and (i - prev.index) <= 10 and ts > 0 and prev.timestamp > 0 and math.abs(ts - prev.timestamp) <= DUPLICATE_TIME_WINDOW then
                    toRemove[i] = true
                    local evt = l.event or ""
                    if evt == "LEFT" or evt == "LEAVED" then
                        local nameLower = (l.name or ""):lower()
                        if nameLower ~= "" then
                            excessTimesLeftByMember[nameLower] = (excessTimesLeftByMember[nameLower] or 0) + 1
                        end
                    end
                else
                    lastSeen[k] = { index = i, timestamp = ts }
                end
            end
        end
    end

    -- Executa a remoção in-place em O(N) e renumera IDs em uma única passada
    local total = #logs
    local writeIdx = 0
    local removedCount = 0
    for i = 1, total do
        if toRemove[i] then
            removedCount = removedCount + 1
        else
            writeIdx = writeIdx + 1
            local rawData = logs[i]
            if rawData then
                rawData.id = writeIdx
            end
            logs[writeIdx] = rawData
        end
    end

    for i = writeIdx + 1, total do
        logs[i] = nil
    end

    -- Corrige o timesLeft apenas na proporção de eventos LEFT duplicados efetivamente removidos
    if memberService then
        for nameLower, excessCount in pairs(excessTimesLeftByMember) do
            local m = memberService:getMember(nameLower)
            if m then
                local cur = m:getTimesLeft() or 0
                if cur > 1 and excessCount > 0 then
                    m:setTimesLeft(math.max(1, cur - excessCount))
                    memberService:saveMember(m)
                end
            end
        end
    end

    return removedCount
end



