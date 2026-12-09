---@class SyncService
--- Serviço de sincronização peer-to-peer em tempo real para os dados customizados de cada membro da guilda
--- (Entrada, Aniversário, Alts Vinculados e Recrutador).
--- Transmite via canal de guilda (GUILD) e canais do Addon usando o protocolo de confirmação (ACK).
--- O emissor retransmite os dados até que todos os pares online com o Addon confirmem o recebimento.
--- Sincroniza automaticamente quando um membro da guilda que usa o Addon é identificado ao logar,
--- e permite forçar a sincronização manualmente a qualquer momento.
SyncService = {}
SyncService.__index = SyncService

--- Verifica com segurança se um valor é um "Secret Value" (WoW 11.0+ / 12.0+ / Classic Beta)
---@param val any
---@return boolean
local function isSecretValue(val)
    if not val then
        return false
    end
    local isSecret = _G.issecretvalue or issecretvalue
    if isSecret and isSecret(val) then
        return true
    end
    local ok = pcall(function() return val == "" end)
    if not ok then
        return true
    end
    return false
end

--- Obtém o timestamp sincronizado do servidor (ou relógio local como fallback)
---@return number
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

--- Normaliza o nome do remetente removendo o sufixo de reino e espaços.
---@param name string|nil
---@return string
local function cleanName(name)
    if not name or name == "" then return "" end
    local clean = name:match("^[^-]+") or name
    return clean:match("^%s*(.-)%s*$") or clean
end

--- Helper de localização seguro para mensagens do SyncService.
---@param key string
---@param ... any
---@return string
local function L(key, ...)
    local str = nil
    if _G.GM and _G.GM.L and type(_G.GM.L) == "table" then
        str = _G.GM.L[key]
    elseif _G.L and type(_G.L) == "table" then
        str = _G.L[key]
    end
    if not str and Locales and Locales.get then
        str = Locales.get(key)
    end
    if not str then
        str = key
    end
    if select("#", ...) > 0 then
        local ok, formatted = pcall(string.format, str, ...)
        if ok then return formatted end
    end
    return str
end

local SYNC_PREFIX = "GM_SYNC"
local RETRANSMIT_INTERVAL = 4.0       -- Intervalo entre retransmissões de pacotes pendentes (4.0s)
local SEND_QUEUE_INTERVAL = 0.8       -- Intervalo compassado de envio de pacotes (1.25 pkt/s, tráfego super suave e zero throttle)
local PEER_LIVENESS_WINDOW = 180.0    -- Tempo em segundos sem sinal para considerar peer offline (3 min - evita falsos logins em masmorras/parado)
local PEER_SYNC_COOLDOWN = 600.0      -- Intervalo mínimo (10 min) entre sincronizações completas automáticas com o mesmo peer
local COUNTER_BROADCAST_COOLDOWN = 60.0 -- Cooldown por membro/profissão contra ping-pong de retransmissão LWW
local MAX_RETRANSMIT_ATTEMPTS = 25    -- Limite máximo de tentativas por atualização (evita retenção excessiva de memória)
local MAX_OUTBOX_SIZE = 150           -- Limite máximo de itens simultâneos na outbox para controle estrito de RAM
local MAX_QUEUE_SIZE = 250            -- Capacidade máxima da fila compassada para proteção contra vazamento de memória
local BULK_SYNC_BATCH_SIZE = 4        -- Quantidade de membros processados por tick durante sync completo (zero travamento de frame)
local LFG_SYNC_INTERVAL = 3 * 60      -- Transmissão periódica de cards de LFG ativos (3 minutos = 180s)
local GROUPS_SYNC_INTERVAL = 60 * 60  -- Sincronização periódica de grupos criados (1 hora = 3600s)

--- Envia mensagem de addon com suporte a ChatThrottleLib para proteção total contra limite de mensagens
local function safeSendAddonMessage(prefix, text, channel, target, prio)
    if not prefix or not text or not channel then return end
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

-- Registra o prefixo de mensagem imediatamente no carregamento do arquivo
local RegisterPrefix = (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) or _G.RegisterAddonMessagePrefix
if RegisterPrefix then
    pcall(RegisterPrefix, SYNC_PREFIX)
end

--- Construtor do SyncService.
---@param memberService MemberService
---@param locationService LocationService|nil
---@param settingsService SettingsService|nil
---@param guildRosterService GuildRosterService|nil
---@return SyncService
function SyncService:new(memberService, locationService, settingsService, guildRosterService)
    local instance = setmetatable({}, self)
    instance._memberService = memberService
    instance._locationService = locationService
    instance._settingsService = settingsService
    instance._guildRosterService = guildRosterService
    instance._syncConflictView = nil
    instance._refreshDebounceTimer = nil

    -- Tabela de pares conhecidos com o Addon ativo: [peerNameLower] = { name = peerName, lastSeen = GetTime(), isActive = true }
    instance._peers = {}

    -- Registro do último anúncio de login detectado para evitar spam: [peerNameLower] = timestamp
    instance._lastLoginDetected = {}

    -- Fila de envio pendente de confirmações (retransmissão): [updateId] = updateData
    instance._pendingOutbox = {}
    -- Índices O(1) para evitar varreduras O(N^2) na outbox durante sync em lote
    instance._outboxByCustomMember = {}
    instance._outboxByProfKey = {}
    instance._outboxCount = 0

    -- Cooldown contra ping-pong de counter-broadcasts e cache O(1) do líder da guilda
    instance._lastCounterBroadcast = {}
    instance._cachedGuildLeaderLower = nil
    instance._cachedGuildLeaderTime = 0
    instance._bulkSyncJob = nil

    -- Fila sequencial compassada de pacotes para envio (desenfileiramento O(1) com ponteiros de índice)
    instance._sendQueue = {}
    instance._queueHead = 1
    instance._queueTail = 0

    -- Histórico de IDs de atualizações já processadas localmente para evitar loops: [updateId] = timestamp
    instance._processedUpdateIds = {}

    -- Assinaturas recentes das informações de cada membro para evitar envios redundantes: [memberNameLower] = signature
    instance._lastMemberSignatures = {}

    -- Assinaturas recentes das profissões de cada membro: [memberNameLower_profKey] = signature
    instance._lastProfSignatures = {}

    -- Registro de conflitos de Role já decididos pelo Líder para evitar reabrir pacotes em trânsito: [key] = timestamp
    instance._resolvedLeaderRoleConflicts = {}

    instance._myPlayerName = nil
    instance._myFullName = nil
    instance._channelNumber = nil
    instance._eventFrame = nil
    instance._lastRetransmitTick = 0
    instance._deferredPeerSyncs = {}
    instance._lastFullSyncWithPeer = {}
    instance._notifiedGroupIds = {}
    -- Controle de notificações de LFG/Grupos e supressão P2P de duplicatas
    instance._notifiedLFGIds = {}
    instance._recentLFGSeen = {}
    instance._lastLFGReqSent = 0
    instance._lfgP2PResponseScheduled = false
    instance._lfgPartyPopupPrompted = false
    instance._syncChatFrame = nil
    instance._previousGroupMembers = nil

    return instance
end

--- Vincula a view de conflito de sincronização para decisões do Líder da Guilda.
---@param view SyncConflictView
function SyncService:setSyncConflictView(view)
    self._syncConflictView = view
    if view and view.setOnActionCallback then
        view:setOnActionCallback(function(conflict, action)
            self:onLeaderResolveConflict(conflict, action)
        end)
    end
end

--- Trata a decisão do Líder da Guilda sobre um conflito de sincronização.
---@param conflict table
---@param action string @"REPLACE", "CONCAT", "KEEP"
function SyncService:onLeaderResolveConflict(conflict, action)
    if not conflict or not conflict.member then return end
    local member = conflict.member
    local curL = (_G.GM and _G.GM.L) or _G.L or L
    local fName = conflict.fieldName or conflict.fieldKey or "Dado"
    local mName = conflict.memberName or member:getName()

    if conflict.fieldKey == "role" then
        local roleVal = tostring(conflict.rawNewValue or conflict.newValue or ""):upper()
        local conflictKey = cleanName(mName):lower() .. "~" .. roleVal
        self._resolvedLeaderRoleConflicts = self._resolvedLeaderRoleConflicts or {}
        self._resolvedLeaderRoleConflicts[conflictKey] = math.max(conflict.timestamp or 0, getCurrentTimestamp())

        if action == "CONCAT" then
            action = "KEEP"
        end
    end

    local nowTs = math.max(getCurrentTimestamp(), (member:getCustomDataTimestamp() or 0) + 1, (conflict.timestamp or 0) + 1)

    if action == "REPLACE" then
        if conflict.fieldKey == "birthday" then
            member:setBirthday(conflict.newValue or "")
        elseif conflict.fieldKey == "recruiter" then
            member:setRecruiter(conflict.newValue or "")
        elseif conflict.fieldKey == "role" then
            member:setRole(conflict.rawNewValue or conflict.newValue or "")
            if member.setRolePendingLeaderConfirm then
                member:setRolePendingLeaderConfirm(false)
            end
        end
        if member.setCustomDataTimestamp then
            member:setCustomDataTimestamp(nowTs)
        end
        if self._memberService then
            self._memberService:saveMember(member, true)
        end
        self:broadcastMemberCustomData(member, true)
        self:refreshActiveViews(mName)
        print(string.format(curL["SYNC_CONFLICT_CHAT_REPLACED"] or "|cff00ff00[GuildManager]|r %s de %s foi substituído no banco do líder.", fName, mName))
    elseif action == "CONCAT" then
        local combined = tostring(conflict.oldValue or "")
        local newVal = tostring(conflict.newValue or "")
        if combined ~= "" and newVal ~= "" then
            combined = combined .. " | " .. newVal
        elseif newVal ~= "" then
            combined = newVal
        end
        if conflict.fieldKey == "birthday" then
            member:setBirthday(combined)
        elseif conflict.fieldKey == "recruiter" then
            member:setRecruiter(combined)
        end
        if member.setCustomDataTimestamp then
            member:setCustomDataTimestamp(nowTs)
        end
        if self._memberService then
            self._memberService:saveMember(member, true)
        end
        self:broadcastMemberCustomData(member, true)
        self:refreshActiveViews(mName)
        print(string.format(curL["SYNC_CONFLICT_CHAT_CONCAT"] or "|cff00ff00[GuildManager]|r %s de %s foi concatenado no banco do líder.", fName, mName))
    elseif action == "KEEP" then
        if conflict.fieldKey == "role" and member.setRolePendingLeaderConfirm then
            member:setRolePendingLeaderConfirm(false)
        end
        if member.setCustomDataTimestamp then
            member:setCustomDataTimestamp(nowTs)
        end
        if self._memberService then
            self._memberService:saveMember(member, true)
        end
        self:broadcastMemberCustomData(member, true)
        self:refreshActiveViews(mName)
        print(string.format(curL["SYNC_CONFLICT_CHAT_KEPT"] or "|cffff9900[GuildManager]|r %s de %s mantido inalterado no banco do líder.", fName, mName))
    end
end

--- Verifica se o remetente é comprovadamente o Líder da Guilda (Guild Master, rankIndex 0) em O(1) com cache.
---@param sender string|nil
---@return boolean
function SyncService:isSenderGuildLeader(sender)
    if not sender or sender == "" then return false end
    local sClean = cleanName(sender):lower()

    if self:isSelf(sender) then
        return (IsGuildLeader and IsGuildLeader() == true) or false
    end

    if self._guildRosterService and self._guildRosterService.getGuildLeaderName then
        local leaderName = self._guildRosterService:getGuildLeaderName()
        if leaderName and leaderName ~= "" then
            local leaderLower = cleanName(leaderName):lower()
            self._cachedGuildLeaderLower = leaderLower
            self._cachedGuildLeaderTime = GetTime and GetTime() or 0
            return leaderLower == sClean
        end
    end

    local now = GetTime and GetTime() or 0
    if self._cachedGuildLeaderLower and (now - (self._cachedGuildLeaderTime or 0)) < 30.0 then
        return self._cachedGuildLeaderLower == sClean
    end

    local resolvedLeader = nil
    local numMembers = GetNumGuildMembers and GetNumGuildMembers() or 0
    for i = 1, numMembers do
        local name, _, rankIndex = GetGuildRosterInfo(i)
        if name and rankIndex == 0 then
            resolvedLeader = cleanName(name):lower()
            break
        end
    end

    if not resolvedLeader and self._memberService and self._memberService.getAllMembers then
        local members = self._memberService:getAllMembers()
        for _, m in ipairs(members) do
            if m:getRankIndex() == 0 then
                resolvedLeader = cleanName(m:getName()):lower()
                break
            end
        end
    end

    self._cachedGuildLeaderLower = resolvedLeader or ""
    self._cachedGuildLeaderTime = now
    return (resolvedLeader ~= nil and resolvedLeader == sClean)
end

--- Verifica se a exibição de logs de sincronização no chat está ativada nas configurações.
---@return boolean
function SyncService:isChatLogEnabled()
    if self._settingsService and self._settingsService.getSettings then
        local settings = self._settingsService:getSettings()
        if settings and settings.isSyncChatLogEnabled then
            return settings:isSyncChatLogEnabled()
        end
    end
    if _G.GM and _G.GM.settingsService and _G.GM.settingsService.getSettings then
        local settings = _G.GM.settingsService:getSettings()
        if settings and settings.isSyncChatLogEnabled then
            return settings:isSyncChatLogEnabled()
        end
    end
    return false
end



--- Verifica com precisão se o nome informado pertence ao próprio jogador local.
---@param sender string|nil
---@return boolean
function SyncService:isSelf(sender)
    if not sender or sender == "" then return true end
    if UnitIsUnit and UnitIsUnit(sender, "player") then return true end

    local myName = self._myPlayerName
    if not myName and UnitName then
        myName = UnitName("player")
        self._myPlayerName = myName
    end
    if not myName or myName == "" then return false end

    local sClean = cleanName(sender):lower()
    local mClean = cleanName(myName):lower()
    if sClean == mClean then return true end

    return false
end

--- Retorna a lista de outros jogadores atualmente conectados com o Addon ativo.
--- Combina os pares detectados pelo LocationService com as mensagens do SyncService.
---@return table[]
function SyncService:getActivePeers()
    local peers = {}
    local seen = {}
    local now = GetTime and GetTime() or 0

    -- 1. Pares monitorados pelo LocationService (atualizados a cada heartbeat/movimento)
    if self._locationService and self._locationService.getPeers then
        local locPeers = self._locationService:getPeers() or {}
        for name, p in pairs(locPeers) do
            if not self:isSelf(name) and not p.isTest then
                local lastSeen = p.lastSeen or 0
                if (now - lastSeen) <= PEER_LIVENESS_WINDOW then
                    local cName = cleanName(name)
                    local cLower = cName:lower()
                    if cName ~= "" and not seen[cLower] then
                        seen[cLower] = true
                        table.insert(peers, { name = cName, fullName = name, lastSeen = lastSeen })
                    end
                end
            end
        end
    end

    -- 2. Pares descobertos diretamente pelo SyncService
    for lowerName, p in pairs(self._peers) do
        if not seen[lowerName] and not self:isSelf(p.name) and not p.isTest then
            local lastSeen = p.lastSeen or 0
            if (now - lastSeen) <= PEER_LIVENESS_WINDOW then
                seen[lowerName] = true
                table.insert(peers, { name = p.name, fullName = p.name, lastSeen = lastSeen })
            end
        end
    end

    return peers
end

--- Retorna a quantidade de pares online ativos com o Addon.
---@return number
function SyncService:getPeerCount()
    local active = self:getActivePeers()
    return #active
end

--- Registra a atividade recente de um peer. Se for um membro recém-conectado com o Addon,
--- dispara a rotina de detecção de login e sincronização automática.
---@param peerName string
function SyncService:touchPeer(peerName)
    if not peerName or peerName == "" or self:isSelf(peerName) then return end
    local cName = cleanName(peerName)
    local lower = cName:lower()
    local now = GetTime and GetTime() or 0
    local existing = self._peers[lower]

    local isNewlyOnline = false
    if not existing or not existing.isActive or (now - (existing.lastSeen or 0)) > PEER_SYNC_COOLDOWN then
        isNewlyOnline = true
    end

    if existing then
        existing.name = cName
        existing.lastSeen = now
        existing.isActive = true
    else
        self._peers[lower] = {
            name = cName,
            lastSeen = now,
            isActive = true,
        }
    end

    -- Notifica o LocationService imediatamente para registrar que este membro é usuário ativo do AddOn!
    if self._locationService and self._locationService.touchPeer then
        self._locationService:touchPeer(cName)
    end

    if isNewlyOnline then
        -- Dentro de masmorras/raides não inicia sync completo pesado (evita picos de CPU ao fim de chefes)
        local inInstance = (IsInInstance and IsInInstance()) or false
        local lastNotice = self._lastLoginDetected[lower] or 0
        if (now - lastNotice) > PEER_SYNC_COOLDOWN then
            self._lastLoginDetected[lower] = now
            if (InCombatLockdown and InCombatLockdown()) or inInstance then
                self._deferredPeerSyncs[lower] = cName
            else
                self:onPeerLoggedIn(cName)
            end
        end
    end
end

--- Retorna o chat frame padrão se a flag de exibição de sincronização no chat estiver ativa.
---@return table|nil
function SyncService:getSyncChatFrame()
    if not self:isChatLogEnabled() then
        return nil
    end
    return DEFAULT_CHAT_FRAME or _G.ChatFrame1
end

--- Imprime a mensagem de sincronização diretamente no chat principal caso a flag esteja ativada nas configurações.
--- Se a flag estiver desativada (padrão), nenhuma mensagem de sincronização é emitida no chat.
---@param msg string
function SyncService:printSyncNotification(msg)
    if not self:isChatLogEnabled() then
        return
    end
    if not msg or msg == "" then return end

    local targetFrame = self:getSyncChatFrame()
    local timeStr = date and date("%H:%M:%S")
    local timePrefix = timeStr and string.format("|cff888888[%s]|r ", timeStr) or ""
    local fullMsg = timePrefix .. msg

    if targetFrame and targetFrame.AddMessage then
        targetFrame:AddMessage(fullMsg)
    elseif print then
        print(fullMsg)
    end
end

--- Disparado quando é identificado que um membro da guilda que usa o Addon acabou de logar / conectar.
--- Notifica o usuário na aba de sync e inicia imediatamente a sincronização dos dados customizados com ele.
---@param peerName string
function SyncService:onPeerLoggedIn(peerName)
    if not peerName or peerName == "" or self:isSelf(peerName) then return end
    local cName = cleanName(peerName)

    self:printSyncNotification(L("SYNC_LOG_PEER_ONLINE", cName))

    -- Dispara a sincronização de todos os membros que possuem dados customizados com o novo colega
    self:syncWithPeer(cName)
end

--- Remove uma entrada da outbox mantendo os índices O(1) sincronizados.
---@param updateId string
function SyncService:_removeOutboxEntry(updateId)
    local u = self._pendingOutbox[updateId]
    if not u then return end
    self._pendingOutbox[updateId] = nil
    if self._outboxCount and self._outboxCount > 0 then
        self._outboxCount = self._outboxCount - 1
    end
    if u.memberName then
        local mLow = u.memberName:lower()
        if u.type == "PROFESSION" and u.profKey then
            local pk = mLow .. ":" .. u.profKey
            if self._outboxByProfKey and self._outboxByProfKey[pk] == updateId then
                self._outboxByProfKey[pk] = nil
            end
        elseif not u.type or u.type == "CUSTOM" then
            if self._outboxByCustomMember and self._outboxByCustomMember[mLow] == updateId then
                self._outboxByCustomMember[mLow] = nil
            end
        end
    end
end

--- Registra uma entrada na outbox respeitando o limite MAX_OUTBOX_SIZE e atualizando os índices O(1).
---@param updateData table
function SyncService:_putOutboxEntry(updateData)
    if not updateData or not updateData.updateId then return end
    local updateId = updateData.updateId

    if updateData.memberName then
        local mLow = updateData.memberName:lower()
        if updateData.type == "PROFESSION" and updateData.profKey then
            local pk = mLow .. ":" .. updateData.profKey
            local prevId = self._outboxByProfKey and self._outboxByProfKey[pk]
            if prevId and prevId ~= updateId then
                self:_removeOutboxEntry(prevId)
            end
            self._outboxByProfKey = self._outboxByProfKey or {}
            self._outboxByProfKey[pk] = updateId
        elseif not updateData.type or updateData.type == "CUSTOM" then
            local prevId = self._outboxByCustomMember and self._outboxByCustomMember[mLow]
            if prevId and prevId ~= updateId then
                self:_removeOutboxEntry(prevId)
            end
            self._outboxByCustomMember = self._outboxByCustomMember or {}
            self._outboxByCustomMember[mLow] = updateId
        end
    end

    if not self._pendingOutbox[updateId] then
        -- Limita o tamanho máximo da outbox descartando a entrada mais antiga se necessário
        if (self._outboxCount or 0) >= MAX_OUTBOX_SIZE then
            local oldestId, oldestTime = nil, math.huge
            for id, entry in pairs(self._pendingOutbox) do
                local t = entry.createdAt or 0
                if t < oldestTime then
                    oldestTime = t
                    oldestId = id
                end
            end
            if oldestId then
                self:_removeOutboxEntry(oldestId)
            end
        end
        self._outboxCount = (self._outboxCount or 0) + 1
    end
    self._pendingOutbox[updateId] = updateData
end

--- Sincroniza todos os dados customizados com um peer específico de forma incremental (em lotes pequenos),
--- eliminando congelamentos de frame e picos de CPU após combates ou em masmorras.
---@param peerName string
---@return number @Quantidade de itens agendados
function SyncService:syncWithPeer(peerName)
    if not self._memberService or not peerName or peerName == "" then return 0 end
    local cName = cleanName(peerName)
    local peerLower = cName:lower()

    -- Nunca dispara sincronização pesada em combate ou dentro de instâncias (masmorras/raides)
    if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
        self._deferredPeerSyncs[peerLower] = cName
        return 0
    end

    local now = GetTime and GetTime() or 0
    local lastSync = self._lastFullSyncWithPeer and self._lastFullSyncWithPeer[peerLower] or 0
    if lastSync > 0 and (now - lastSync) < PEER_SYNC_COOLDOWN then
        return 0
    end
    self._lastFullSyncWithPeer = self._lastFullSyncWithPeer or {}
    self._lastFullSyncWithPeer[peerLower] = now

    -- Se já existe um job incremental em andamento, apenas adiciona o novo peer para limpeza de ACKs
    if self._bulkSyncJob and not self._bulkSyncJob.done then
        self._bulkSyncJob.peers[peerLower] = true
        return 0
    end

    local members = self._memberService:getAllMembers() or {}
    local snapshot = {}
    for i = 1, #members do
        snapshot[i] = members[i]
    end

    self._bulkSyncJob = {
        peers = { [peerLower] = true },
        members = snapshot,
        index = 1,
        phase = "MEMBERS",
        done = false,
    }
    return #snapshot
end

--- Processa um pequeno lote do job de sincronização em segundo plano (máx. BULK_SYNC_BATCH_SIZE membros por tick).
function SyncService:processBulkSyncStep()
    local job = self._bulkSyncJob
    if not job or job.done then
        self._bulkSyncJob = nil
        return
    end
    if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
        return
    end

    if job.phase == "MEMBERS" then
        local members = job.members
        local total = #members
        local startIdx = job.index
        local endIdx = math.min(startIdx + BULK_SYNC_BATCH_SIZE - 1, total)

        for i = startIdx, endIdx do
            local m = members[i]
            if m then
                local mName = cleanName(m:getName())
                local memberLower = mName:lower()

                -- 1. Dados customizados do membro (enfileirados via _sendQueue, sem bypass imediato)
                local dateJoin = m:getDateJoin() or ""
                local bday = m:getBirthday() or ""
                local rec = m:getRecruiter() or ""
                local alts = m:getAlts() or {}
                local role = (m.getRole and m:getRole()) or ""
                if dateJoin ~= "" or bday ~= "" or rec ~= "" or #alts > 0 or role ~= "" then
                    local existingId = self._outboxByCustomMember and self._outboxByCustomMember[memberLower]
                    local existingUpdate = existingId and self._pendingOutbox[existingId]
                    if existingUpdate then
                        for pLow in pairs(job.peers) do
                            existingUpdate.acknowledgedPeers[pLow] = nil
                        end
                        self:sendUpdatePacket(existingUpdate, false)
                    else
                        self:broadcastMemberCustomData(m, true, true)
                    end
                end

                -- 2. Profissões e receitas do membro (enfileirados via _sendQueue)
                local profs = m.getProfessions and m:getProfessions()
                if type(profs) == "table" then
                    for profKey, pData in pairs(profs) do
                        if (pData.rank or 0) > 0 or (pData.recipes and next(pData.recipes) ~= nil) then
                            local pk = memberLower .. ":" .. profKey
                            local existingProfId = self._outboxByProfKey and self._outboxByProfKey[pk]
                            local existingProfUpdate = existingProfId and self._pendingOutbox[existingProfId]
                            if existingProfUpdate then
                                for pLow in pairs(job.peers) do
                                    existingProfUpdate.acknowledgedPeers[pLow] = nil
                                end
                                self:sendUpdatePacket(existingProfUpdate, false)
                            else
                                self:broadcastMemberProfessions(m, profKey, true, true)
                            end
                        end
                    end
                end
            end
        end

        job.index = endIdx + 1
        if job.index > total then
            job.phase = "META"
        end
    elseif job.phase == "META" then
        if _G.GM and _G.GM.craftOrderRepository and _G.GM.craftOrderRepository.findAll then
            pcall(function()
                local orders = _G.GM.craftOrderRepository:findAll()
                for _, ord in ipairs(orders) do
                    if ord:getStatus() ~= "CANCELLED" then
                        self:broadcastCraftOrder(ord, "UPDATE", false)
                    end
                end
            end)
        end

        local isLeader = (IsGuildLeader and IsGuildLeader() == true) or false
        if isLeader then
            pcall(function()
                self:broadcastAllGroups(true)
            end)
        else
            pcall(function()
                local myName = self._myPlayerName or (UnitName and UnitName("player")) or ""
                if _G.GM and _G.GM.groupRepository and _G.GM.groupRepository.findAll then
                    for _, g in ipairs(_G.GM.groupRepository:findAll()) do
                        if g:isCreator(myName) then
                            self:syncGroup(g, "UPDATE", true)
                        end
                    end
                end
            end)
        end

        -- Retransmissão P2P de LFG: qualquer membro online compartilha os cards ativos e tombstones conhecidos (com supressão de duplicatas)
        pcall(function()
            self:broadcastKnownLFGCardsP2P(true, 45)
        end)

        job.done = true
        self._bulkSyncJob = nil
    end
end

--- Gera uma assinatura dos dados customizados do membro para detectar alterações reais.
---@param dateJoin string|nil
---@param birthday string|nil
---@param recruiter string|nil
---@param altsCsv string|nil
---@param isMain boolean|nil
---@return string
local function makeDataSignature(dateJoin, birthday, recruiter, altsCsv, isMain, role)
    return string.format("%s~%s~%s~%s~%s~%s",
        dateJoin or "",
        birthday or "",
        recruiter or "",
        altsCsv or "",
        isMain and "1" or "0",
        role or ""
    )
end

--- Adiciona um pacote à fila compassada de envio para evitar throttling do chat da Blizzard.
--- Limita o tamanho máximo a MAX_QUEUE_SIZE para prevenir crescimento descontrolado de memória.
---@param payload string
---@param targetChannel string|nil @"GUILD", "CHANNEL", "RAID", "PARTY", "WHISPER"
---@param channelNumber number|nil
---@param targetPlayer string|nil
function SyncService:enqueuePacket(payload, targetChannel, channelNumber, targetPlayer)
    if not payload or payload == "" then return end

    local currentSize = (self._queueTail or 0) - (self._queueHead or 1) + 1
    if currentSize >= MAX_QUEUE_SIZE then
        -- Fila no limite: descarta o pacote mais antigo avançando a cabeça para evitar leak de memória
        if self._sendQueue and self._queueHead then
            self._sendQueue[self._queueHead] = nil
        end
        self._queueHead = (self._queueHead or 1) + 1
    end

    self._queueTail = (self._queueTail or 0) + 1
    self._sendQueue[self._queueTail] = {
        payload = payload,
        target = targetChannel or "GUILD",
        channelNumber = channelNumber,
        targetPlayer = targetPlayer,
    }
end

--- Processa a fila compassada de envio a uma taxa segura (~0.12s por pacote = ~8 pacotes/s),
--- garantindo que mensagens de Addon nunca sejam descartadas pelo limite da Blizzard.
--- Utiliza desenfileiramento O(1) via ponteiros sem operações de deslocamento de array.
function SyncService:processSendQueue()
    local head = self._queueHead or 1
    local tail = self._queueTail or 0

    if head > tail then
        if head ~= 1 or tail ~= 0 then
            self._queueHead = 1
            self._queueTail = 0
        end
        return
    end

    local item = self._sendQueue[head]
    self._sendQueue[head] = nil
    self._queueHead = head + 1

    if self._queueHead > tail then
        self._queueHead = 1
        self._queueTail = 0
    end

    if not item or not item.payload then return end

    if item.target == "GUILD" then
        if IsInGuild and IsInGuild() then
            safeSendAddonMessage(SYNC_PREFIX, item.payload, "GUILD", nil, "BULK")
        end
    elseif item.target == "RAID" and IsInRaid and IsInRaid() then
        safeSendAddonMessage(SYNC_PREFIX, item.payload, "RAID", nil, "BULK")
    elseif item.target == "PARTY" and IsInGroup and IsInGroup() then
        safeSendAddonMessage(SYNC_PREFIX, item.payload, "PARTY", nil, "BULK")
    end
end

--- Transmite os dados customizados de um membro da guilda para todos os outros usuários do Addon.
--- Se os dados foram alterados, transmite na hora e mantém na fila até que todos confirmem (ACK).
---@param member Member
---@param force boolean|nil
---@param queuedOnly boolean|nil @Se true, enfileira na fila compassada em vez de disparar imediatamente
---@return boolean @Retorna true se o envio foi enfileirado
function SyncService:broadcastMemberCustomData(member, force, queuedOnly)
    if not member or type(member.getName) ~= "function" then
        return false
    end

    local memberName = cleanName(member:getName())
    if memberName == "" then
        return false
    end

    local isLeader = (IsGuildLeader and IsGuildLeader() == true) or false

    local dateJoin = ""
    local altsCsv = ""
    local isMain = false
    local role = ""

    -- Regra 1: Data de entrada e Lista de Alts só sincronizam a partir do Líder da guilda!
    -- A Função (Role) é compartilhada diretamente por todos os membros e também redirecionada ao Líder.
    role = (member.getRole and member:getRole()) or ""
    if isLeader then
        dateJoin = member:getDateJoin() or ""
        local alts = member:getAlts() or {}
        altsCsv = table.concat(alts, ",")
        isMain = member:isMain()
    end

    -- Regra 2: Aniversário e Recrutador continuam sendo syncados entre todos os membros
    local birthday = member:getBirthday() or ""
    local recruiter = member:getRecruiter() or ""

    -- Regra 3: Nota interna NUNCA recebe sync (nunca é transmitida)
    -- Se não é o líder e não possui aniversário, recrutador nem função pendente, descarta o envio
    if not isLeader and birthday == "" and recruiter == "" and role == "" then
        return false
    end

    local signature = makeDataSignature(dateJoin, birthday, recruiter, altsCsv, isMain, role)
    local memberLower = memberName:lower()

    -- Evita transmissões redundantes se nada mudou
    if not force and self._lastMemberSignatures[memberLower] == signature then
        return false
    end
    self._lastMemberSignatures[memberLower] = signature

    local memberTimestamp = (member.getCustomDataTimestamp and member:getCustomDataTimestamp()) or 0
    if memberTimestamp == 0 then
        memberTimestamp = getCurrentTimestamp()
        if member.setCustomDataTimestamp then
            member:setCustomDataTimestamp(memberTimestamp)
        end
        if self._memberService then
            self._memberService:saveMember(member, true)
        end
    end

    local randomSuffix = math.random(1000, 9999)
    local updateId = string.format("%s_%d_%d", memberName, memberTimestamp, randomSuffix)

    local updateData = {
        updateId = updateId,
        type = "CUSTOM",
        memberName = memberName,
        dateJoin = dateJoin,
        birthday = birthday,
        recruiter = recruiter,
        altsCsv = altsCsv,
        isMain = isMain,
        role = role,
        timestamp = memberTimestamp,
        acknowledgedPeers = {},
        sendCount = 0,
        lastSent = 0,
        createdAt = GetTime and GetTime() or 0,
    }

    -- Substitui envio anterior do mesmo membro em O(1) respeitando MAX_OUTBOX_SIZE
    self:_putOutboxEntry(updateData)

    -- Envia na hora apenas para edições individuais; syncs em lote usam a fila compassada
    self:sendUpdatePacket(updateData, not queuedOnly)

    if not force then
        local myName = self._myPlayerName or (UnitName and UnitName("player")) or "Você"
        local fieldsList = {}
        if birthday and birthday ~= "" then
            table.insert(fieldsList, L("SYNC_LOG_FIELD_BIRTHDAY", birthday))
        end
        if dateJoin and dateJoin ~= "" then
            table.insert(fieldsList, L("SYNC_LOG_FIELD_JOIN_DATE", dateJoin))
        end
        if recruiter and recruiter ~= "" then
            table.insert(fieldsList, L("SYNC_LOG_FIELD_RECRUITER", recruiter))
        end
        if role and role ~= "" then
            table.insert(fieldsList, L("SYNC_LOG_FIELD_ROLE", role))
        end
        if altsCsv and altsCsv ~= "" then
            table.insert(fieldsList, L("SYNC_LOG_FIELD_ALTS"))
        end

        local infoY = L("SYNC_LOG_DATA_OF", memberName)
        if #fieldsList > 0 then
            infoY = L("SYNC_LOG_FIELD_OF", table.concat(fieldsList, ", "), memberName)
        end

        self:printSyncNotification(L("SYNC_LOG_DATA_SYNCED", myName, infoY))
    end

    return true
end

--- Enfileira o pacote de dados formatado para transmissão segura através dos canais suportados.
--- Se immediate for true, envia imediatamente através da API nativa da Blizzard.
--- Formato do payload: DATA~updateId~memberName~dateJoin~birthday~recruiter~altsCsv~isMain~timestamp
---@param updateData table
---@param immediate boolean|nil
function SyncService:sendUpdatePacket(updateData, immediate)
    if not updateData then return end

    -- Suporte a retransmissão de atualizações de pedidos de fabricação
    if updateData.type == "ORDER" then
        local payload = updateData.payload

        if immediate then
            if IsInGuild and IsInGuild() then
                safeSendAddonMessage(SYNC_PREFIX, payload, "GUILD", nil, "NORMAL")
            elseif IsInRaid and IsInRaid() then
                safeSendAddonMessage(SYNC_PREFIX, payload, "RAID", nil, "NORMAL")
            elseif IsInGroup and IsInGroup() then
                safeSendAddonMessage(SYNC_PREFIX, payload, "PARTY", nil, "NORMAL")
            end
        elseif payload then
            if IsInGuild and IsInGuild() then
                self:enqueuePacket(payload, "GUILD")
            elseif IsInRaid and IsInRaid() then
                self:enqueuePacket(payload, "RAID")
            elseif IsInGroup and IsInGroup() then
                self:enqueuePacket(payload, "PARTY")
            else
                self:enqueuePacket(payload, "GUILD")
            end
        end

        updateData.sendCount = (updateData.sendCount or 0) + 1
        updateData.lastSent = GetTime and GetTime() or 0
        return
    end

    -- Suporte a retransmissão de atualizações de profissões e receitas
    if updateData.type == "PROFESSION" then
        local packets = updateData.packets or {}

        for idx, payload in ipairs(packets) do
            if immediate and idx == 1 then
                if IsInGuild and IsInGuild() then
                    safeSendAddonMessage(SYNC_PREFIX, payload, "GUILD", nil, "NORMAL")
                elseif IsInRaid and IsInRaid() then
                    safeSendAddonMessage(SYNC_PREFIX, payload, "RAID", nil, "NORMAL")
                elseif IsInGroup and IsInGroup() then
                    safeSendAddonMessage(SYNC_PREFIX, payload, "PARTY", nil, "NORMAL")
                end
            else
                if IsInGuild and IsInGuild() then
                    self:enqueuePacket(payload, "GUILD")
                elseif IsInRaid and IsInRaid() then
                    self:enqueuePacket(payload, "RAID")
                elseif IsInGroup and IsInGroup() then
                    self:enqueuePacket(payload, "PARTY")
                else
                    self:enqueuePacket(payload, "GUILD")
                end
            end
        end

        updateData.sendCount = (updateData.sendCount or 0) + 1
        updateData.lastSent = GetTime and GetTime() or 0
        return
    end

    local payload = string.format("DATA~%s~%s~%s~%s~%s~%s~%s~%d~%s",
        updateData.updateId,
        updateData.memberName,
        updateData.dateJoin or "",
        updateData.birthday or "",
        updateData.recruiter or "",
        updateData.altsCsv or "",
        updateData.isMain and "1" or "0",
        updateData.timestamp or 0,
        updateData.role or ""
    )

    if immediate then
        if IsInGuild and IsInGuild() then
            safeSendAddonMessage(SYNC_PREFIX, payload, "GUILD", nil, "NORMAL")
        elseif IsInRaid and IsInRaid() then
            safeSendAddonMessage(SYNC_PREFIX, payload, "RAID", nil, "NORMAL")
        elseif IsInGroup and IsInGroup() then
            safeSendAddonMessage(SYNC_PREFIX, payload, "PARTY", nil, "NORMAL")
        end
    else
        if IsInGuild and IsInGuild() then
            self:enqueuePacket(payload, "GUILD")
        elseif IsInRaid and IsInRaid() then
            self:enqueuePacket(payload, "RAID")
        elseif IsInGroup and IsInGroup() then
            self:enqueuePacket(payload, "PARTY")
        else
            self:enqueuePacket(payload, "GUILD")
        end
    end

    updateData.sendCount = (updateData.sendCount or 0) + 1
    updateData.lastSent = GetTime and GetTime() or 0
end

--- Envia confirmação (ACK) informando ao emissor que os dados foram recebidos com sucesso.
--- Formato do payload: ACK~updateId~senderName~memberName
---@param updateId string
---@param memberName string
function SyncService:sendAckPacket(updateId, memberName)
    if not updateId or updateId == "" then return end

    local myName = self._myPlayerName or (UnitName and UnitName("player")) or "Desconhecido"
    local payload = string.format("ACK~%s~%s~%s", updateId, myName, memberName or "")

    if IsInGuild and IsInGuild() then
        safeSendAddonMessage(SYNC_PREFIX, payload, "GUILD", nil, "NORMAL")
    elseif IsInRaid and IsInRaid() then
        safeSendAddonMessage(SYNC_PREFIX, payload, "RAID", nil, "NORMAL")
    elseif IsInGroup and IsInGroup() then
        safeSendAddonMessage(SYNC_PREFIX, payload, "PARTY", nil, "NORMAL")
    end
end

--- Verifica se todos os outros usuários atualmente online com o Addon já confirmaram o recebimento do update.
---@param updateData table
---@param activePeers table[]|nil
---@return boolean
function SyncService:isUpdateFullyAcknowledged(updateData, activePeers)
    if not updateData then return true end

    -- Para atualizações de pedidos de fabricação, se confirmado ou atingiu 4 tentativas, encerra
    if updateData.type == "ORDER" then
        if updateData.confirmed then return true end
        if (updateData.sendCount or 0) >= (updateData.maxAttempts or 4) then return true end
        return false
    end

    activePeers = activePeers or self:getActivePeers()

    -- Se não há nenhum outro peer ativo no momento, pausamos a retransmissão
    -- até que algum peer apareça online e confirme.
    if #activePeers == 0 then
        return false
    end

    local ackMap = updateData.acknowledgedPeers or {}
    for _, peer in ipairs(activePeers) do
        local peerLower = peer.name:lower()
        if not ackMap[peerLower] then
            return false
        end
    end

    return true
end

--- Processa mensagens recebidas pelo Addon no canal GM_SYNC.
---@param prefix string
---@param message string
---@param channel string
---@param sender string
function SyncService:onAddonMessage(prefix, message, channel, sender)
    if not prefix or isSecretValue(prefix) then
        return
    end
    if prefix ~= SYNC_PREFIX and prefix ~= "GM_POS" and prefix ~= "AJ_POS" then
        return
    end
    if not message or isSecretValue(message) or (sender and isSecretValue(sender)) then
        return
    end
    if type(message) ~= "string" or not sender or sender == "" then return end

    -- Ignora rigorosamente as mensagens enviadas pelo próprio jogador antes de qualquer processamento
    if self:isSelf(sender) then
        return
    end

    if prefix ~= SYNC_PREFIX then
        -- Se recebeu sinal de presença do LocationService de outro jogador, aproveita para registrar liveness do peer
        self:touchPeer(sender)
        return
    end

    local senderClean = cleanName(sender)
    self:touchPeer(senderClean)

    local parts = { strsplit("~", message) }
    local tag = parts[1]
    local arg1, arg2, arg3, arg4, arg5, arg6, arg7, arg8, arg9, arg10, arg11 = parts[2], parts[3], parts[4], parts[5], parts[6], parts[7], parts[8], parts[9], parts[10], parts[11], parts[12]

    -- =========================================================================
    -- RECEBIMENTO DE ANÚNCIO DE LOGIN / HELLO
    -- =========================================================================
    if tag == "LOGIN" or tag == "HELLO" then
        -- O peer já foi registrado em touchPeer() e onPeerLoggedIn foi disparado automaticamente
        return

    -- =========================================================================
    -- RECEBIMENTO DE DADOS CUSTOMIZADOS (DATA)
    -- =========================================================================
    elseif tag == "DATA" then
        local updateId = arg1
        local memberName = arg2
        local dateJoin = arg3 or ""
        local birthday = arg4 or ""
        local recruiter = arg5 or ""
        local altsCsv = arg6 or ""
        local isMainStr = arg7 or "1"
        local timestamp = tonumber(arg8) or 0
        local role = arg9 or ""

        if not updateId or updateId == "" or not memberName or memberName == "" then
            return
        end

        local mClean = cleanName(memberName)
        local member = self._memberService and self._memberService:getMember(mClean)
        local localTimestamp = (member and member.getCustomDataTimestamp and member:getCustomDataTimestamp()) or 0

        local isLocalLeader = (IsGuildLeader and IsGuildLeader() == true) or false
        local senderIsLeader = self:isSenderGuildLeader(senderClean)

        -- Verifica se o pacote traz uma atualização de Role para o Líder da Guilda confirmar
        local currentLocalRole = (member and member.getRole and member:getRole()) or ""
        local hasIncomingRoleChangeForLeader = false
        if isLocalLeader and role ~= "" and role ~= currentLocalRole then
            local conflictKey = mClean:lower() .. "~" .. role:upper()
            local lastResolvedTs = self._resolvedLeaderRoleConflicts and self._resolvedLeaderRoleConflicts[conflictKey]
            if not lastResolvedTs or timestamp > lastResolvedTs then
                hasIncomingRoleChangeForLeader = true
            end
        end

        -- Last-Write-Wins: Se o membro já possui dados localmente e a versão local é MAIS RECENTE que o pacote recebido,
        -- rejeita o pacote antigo para proteger as informações novas contra sobrescrita indevida!
        -- Exceções:
        -- 1. Se o remetente for o Líder da Guilda (senderIsLeader), os dados do Líder são a fonte oficial da guilda.
        -- 2. Se o receptor for o Líder da Guilda e houver uma alteração de Role pendente de confirmação.
        if member and localTimestamp > 0 and timestamp > 0 and localTimestamp > timestamp and not senderIsLeader and not hasIncomingRoleChangeForLeader then
            -- Confirma o recebimento para o peer parar de retransmitir o pacote antigo
            self:sendAckPacket(updateId, mClean)
            -- Transmite a versão mais recente com cooldown por membro e via fila (previne tempestade ping-pong)
            local now = GetTime and GetTime() or 0
            local cbKey = "DATA:" .. mClean:lower()
            if not self._lastCounterBroadcast[cbKey] or (now - self._lastCounterBroadcast[cbKey]) >= COUNTER_BROADCAST_COOLDOWN then
                self._lastCounterBroadcast[cbKey] = now
                self:broadcastMemberCustomData(member, true, true)
            end
            return
        end

        local wasNewMember = (member == nil)
        local prevDateJoin = (member and member:getDateJoin()) or ""
        local prevBday = (member and member:getBirthday()) or ""
        local prevRec = (member and member:getRecruiter()) or ""
        local prevRole = (member and member.getRole and member:getRole()) or ""
        local prevAltsCsv = (member and table.concat(member:getAlts() or {}, ",")) or ""
        local prevIsMain = (member and member:isMain() ~= false) or true

        if not member then
            member = Member:new({ name = mClean, isInGuild = true })
        end

        -- Regra 1: Data de entrada e Lista de Alts só sincronizam a partir do Líder da guilda!
        -- Se o remetente NÃO for o Líder da guilda, ignora dateJoin e lista de alts.
        if not senderIsLeader then
            dateJoin = ""
            altsCsv = ""
            isMainStr = "1"
        end

        local appliedTimestamp = (timestamp > 0) and timestamp or getCurrentTimestamp()

        -- Regra 4: Proteção do Banco de Dados do Líder da Guilda
        -- Em nenhuma hipótese as informações Syncada devem substituir diretamente as informações
        -- registradas no banco de dados do líder da guilda. Se conflitarem, exibe diálogo para decisão.
        -- No caso de Role/Função: toda vez que for atualizada e tiver alguma alteração, o Guild Líder precisa confirmar!
        if isLocalLeader and member then
            -- Verificação de Conflito em Aniversário
            local currentBday = member:getBirthday() or ""
            if currentBday ~= "" and birthday ~= "" and birthday ~= currentBday then
                local inCombat = (InCombatLockdown and InCombatLockdown()) or false
                if not inCombat and self._syncConflictView then
                    local curL = (_G.GM and _G.GM.L) or _G.L or L
                    self._syncConflictView:enqueueConflict({
                        memberName = mClean,
                        sender = senderClean,
                        fieldKey = "birthday",
                        fieldName = curL["SYNC_CONFLICT_FIELD_BDAY"] or "Data de Aniversário",
                        oldValue = currentBday,
                        newValue = birthday,
                        timestamp = appliedTimestamp,
                        member = member,
                    })
                    -- Mantém o valor atual inalterado até a decisão do Líder
                    birthday = currentBday
                else
                    -- Não foi possível perguntar: apenas concatena a informação
                    birthday = currentBday .. " | " .. birthday
                end
            end

            -- Verificação de Conflito em Recrutador
            local currentRec = member:getRecruiter() or ""
            if currentRec ~= "" and recruiter ~= "" and recruiter ~= currentRec then
                local inCombat = (InCombatLockdown and InCombatLockdown()) or false
                if not inCombat and self._syncConflictView then
                    local curL = (_G.GM and _G.GM.L) or _G.L or L
                    self._syncConflictView:enqueueConflict({
                        memberName = mClean,
                        sender = senderClean,
                        fieldKey = "recruiter",
                        fieldName = curL["SYNC_CONFLICT_FIELD_REC"] or "Recrutador",
                        oldValue = currentRec,
                        newValue = recruiter,
                        timestamp = appliedTimestamp,
                        member = member,
                    })
                    -- Mantém o valor atual inalterado até a decisão do Líder
                    recruiter = currentRec
                else
                    -- Não foi possível perguntar: apenas concatena a informação
                    recruiter = currentRec .. " | " .. recruiter
                end
            end
        end

        -- Aplica os dados permitidos:
        -- 1. Data de Entrada (somente se remetente for o Líder)
        if senderIsLeader and dateJoin and dateJoin ~= "" then
            member:setDateJoin(dateJoin)
        end

        -- 2. Função / Role (retransmitida para todos os membros e também redirecionada para o Líder da Guilda)
        if role and role ~= "" then
            member:setRole(role)
            if member.setRolePendingLeaderConfirm then
                member:setRolePendingLeaderConfirm(false)
            end
        elseif senderIsLeader then
            member:setRole("")
            if member.setRolePendingLeaderConfirm then
                member:setRolePendingLeaderConfirm(false)
            end
        end

        -- 3. Aniversário
        if birthday and birthday ~= "" then
            member:setBirthday(birthday)
        end

        -- 4. Recrutador
        if recruiter and recruiter ~= "" then
            member:setRecruiter(recruiter)
        end

        -- 5. Alts Vinculados e Main/Alt (somente se remetente for o Líder)
        local altsList = {}
        if senderIsLeader and altsCsv and altsCsv ~= "" then
            for altName in string.gmatch(altsCsv, "([^,]+)") do
                local cAlt = cleanName(altName)
                if cAlt ~= "" and cAlt:lower() ~= mClean:lower() then
                    table.insert(altsList, cAlt)
                end
            end
            member:setAlts(altsList)
            member:setMain(isMainStr == "1")
        end

        if member.setCustomDataTimestamp then
            member:setCustomDataTimestamp(appliedTimestamp)
        end

        -- Atualiza a assinatura local para não retransmitir de volta o que acabou de receber
        local isMainBool = (isMainStr == "1")
        local effectiveRole = (member.getRole and member:getRole()) or ""
        self._lastMemberSignatures[mClean:lower()] = makeDataSignature(dateJoin, birthday, recruiter, altsCsv, isMainBool, effectiveRole)

        local newDateJoin = member:getDateJoin() or ""
        local newBday = member:getBirthday() or ""
        local newRec = member:getRecruiter() or ""
        local newAltsCsv = table.concat(member:getAlts() or {}, ",")
        local newIsMain = (member:isMain() ~= false)
        local dataChanged = wasNewMember
            or (newDateJoin ~= prevDateJoin)
            or (newBday ~= prevBday)
            or (newRec ~= prevRec)
            or (effectiveRole ~= prevRole)
            or (newAltsCsv ~= prevAltsCsv)
            or (newIsMain ~= prevIsMain)
        local agendaDataChanged = wasNewMember or (newDateJoin ~= prevDateJoin) or (newBday ~= prevBday)

        if dataChanged then
            -- Persiste no banco de dados local com normalização e sem retransmissão circular
            if self._memberService then
                self._memberService:saveMember(member, true)

                -- Mantém a reciprocidade da família de alts se houver lista (skipSync = true evita flood)
                if senderIsLeader and #altsList > 0 and self._memberService.syncAltFamily then
                    local familyNames = { mClean }
                    for _, aName in ipairs(altsList) do
                        table.insert(familyNames, aName)
                    end
                    local mainName = isMainBool and mClean or altsList[1]
                    self._memberService:syncAltFamily(familyNames, mainName, true)
                end
            end

            -- Atualiza telas da interface em tempo real se estiverem visíveis
            self:refreshActiveViews(mClean, agendaDataChanged)
        end

        -- Exibe no chat local a notificação requerida quando alguém envia informação pra sincronizar
        local isNewUpdate = not self._processedUpdateIds[updateId]
        self._processedUpdateIds[updateId] = GetTime and GetTime() or 0

        if isNewUpdate then
            local fieldsList = {}
            if birthday and birthday ~= "" then
                table.insert(fieldsList, L("SYNC_LOG_FIELD_BIRTHDAY", birthday))
            end
            if dateJoin and dateJoin ~= "" then
                table.insert(fieldsList, L("SYNC_LOG_FIELD_JOIN_DATE", dateJoin))
            end
            if recruiter and recruiter ~= "" then
                table.insert(fieldsList, L("SYNC_LOG_FIELD_RECRUITER", recruiter))
            end
            if (senderIsLeader or isLocalLeader) and role and role ~= "" then
                table.insert(fieldsList, L("SYNC_LOG_FIELD_ROLE", role))
            end
            if altsCsv and altsCsv ~= "" then
                table.insert(fieldsList, L("SYNC_LOG_FIELD_ALTS"))
            end

            local infoY = L("SYNC_LOG_DATA_OF", mClean)
            if #fieldsList > 0 then
                infoY = L("SYNC_LOG_FIELD_OF", table.concat(fieldsList, ", "), mClean)
            end

            self:printSyncNotification(L("SYNC_LOG_DATA_SYNCED", senderClean, infoY))
        end

        -- SEMPRE responde com ACK ao emissor informando que o receptor recebeu
        self:sendAckPacket(updateId, mClean)

    -- =========================================================================
    -- RECEBIMENTO DE CONFIRMAÇÃO (ACK)
    -- =========================================================================
    elseif tag == "ACK" then
        local updateId = arg1
        local ackSender = arg2 or senderClean
        local memberName = arg3 or ""

        if not updateId or updateId == "" then return end

        local pending = self._pendingOutbox[updateId]
        if pending then
            local peerLower = cleanName(ackSender):lower()
            pending.acknowledgedPeers[peerLower] = true

            -- Verifica se todos os que têm o Addon já receberam todas as atualizações
            if self:isUpdateFullyAcknowledged(pending) then
                self:_removeOutboxEntry(updateId)
            end
        end

    -- =========================================================================
    -- SOLICITAÇÃO DE SINCRONIZAÇÃO GERAL (SYNC_REQ)
    -- =========================================================================
    elseif tag == "SYNC_REQ" then
        -- Em combate ou dentro de masmorra/raide, deixa outros colegas fora de instância responderem
        if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
            return
        end
        self:syncWithPeer(senderClean)

    -- =========================================================================
    -- RECEBIMENTO DE RESUMO DE PROFISSÃO (PROF_SUM)
    -- =========================================================================
    elseif tag == "PROF_SUM" then
        local updateId, pName, profKey, rank, maxRank, timestamp, totalChunks
        if arg1 and arg1:find("^PROF_") then
            updateId = arg1
            pName = arg2
            profKey = arg3
            rank = tonumber(arg4) or 0
            maxRank = tonumber(arg5) or 300
            timestamp = tonumber(arg6) or 0
            totalChunks = tonumber(arg7) or 0
        else
            pName = arg1
            profKey = arg2
            rank = tonumber(arg3) or 0
            maxRank = tonumber(arg4) or 300
            timestamp = tonumber(arg5) or 0
            totalChunks = 0
            updateId = string.format("PROF_%s_%s_%d", pName or "", profKey or "", timestamp)
        end

        if not pName or pName == "" or not profKey then return end

        local mClean = cleanName(pName)
        local member = self._memberService and self._memberService:getMember(mClean)
        local existingProf = member and member.getProfession and member:getProfession(profKey)
        local localProfTimestamp = (existingProf and existingProf.updatedAt) or (member and member.getProfessionsTimestamp and member:getProfessionsTimestamp()) or 0

        -- Last-Write-Wins: Se o membro já possui dados localmente e a versão local é MAIS RECENTE que o pacote recebido,
        -- rejeita o pacote antigo, confirma o recebimento para o peer parar de retransmitir,
        -- e transmite imediatamente a nossa versão mais recente para atualizar o colega!
        if member and localProfTimestamp > 0 and timestamp > 0 and localProfTimestamp > timestamp then
            self:sendAckPacket(updateId, mClean)
            local now = GetTime and GetTime() or 0
            local cbKey = "PROF:" .. mClean:lower() .. ":" .. tostring(profKey)
            if not self._lastCounterBroadcast[cbKey] or (now - self._lastCounterBroadcast[cbKey]) >= COUNTER_BROADCAST_COOLDOWN then
                self._lastCounterBroadcast[cbKey] = now
                self:broadcastMemberProfessions(member, profKey, true, true)
            end
            return
        end

        if member and existingProf and localProfTimestamp == timestamp and existingProf.rank == rank and existingProf.maxRank == maxRank and totalChunks == 0 then
            self:sendAckPacket(updateId, mClean)
            return
        end

        if not member then
            member = Member:new({ name = mClean, isInGuild = true })
        end

        local currentRecipes = {}
        if existingProf and existingProf.recipes then
            currentRecipes = existingProf.recipes
        end

        local appliedTs = (timestamp > 0) and timestamp or getCurrentTimestamp()
        member:setProfession(profKey, rank, maxRank, currentRecipes, appliedTs)

        -- Se for uma profissão primária com rank > 0, assegura a regra de no máximo 2 primárias no WoW Classic
        local isPrimary = false
        local uProfKey = tostring(profKey):upper()
        if ProfessionData and ProfessionData.PRIMARY_KEYS then
            for _, pk in ipairs(ProfessionData.PRIMARY_KEYS) do
                if pk == uProfKey then isPrimary = true break end
            end
        end

        if isPrimary and rank > 0 and ProfessionData and ProfessionData.PRIMARY_KEYS then
            local activePrimaries = {}
            for _, pk in ipairs(ProfessionData.PRIMARY_KEYS) do
                local p = member:getProfession(pk)
                if p and (tonumber(p.rank) or 0) > 0 then
                    table.insert(activePrimaries, { key = pk, updatedAt = tonumber(p.updatedAt) or 0 })
                end
            end
            if #activePrimaries > 2 then
                -- Mais de 2 primárias ativas detectadas! Mantém as 2 mais recentes e purga as antigas
                table.sort(activePrimaries, function(a, b) return (a.updatedAt or 0) > (b.updatedAt or 0) end)
                for i = 3, #activePrimaries do
                    member:removeProfession(activePrimaries[i].key)
                end
            end
        end

        if self._memberService then
            self._memberService:saveMember(member, true)
        end
        self:refreshActiveViews(mClean, false)

        -- Se não há blocos de receitas a esperar (totalChunks == 0), finaliza e confirma com ACK
        if totalChunks == 0 then
            self:sendAckPacket(updateId, mClean)

            local isNew = not self._processedUpdateIds[updateId]
            self._processedUpdateIds[updateId] = GetTime and GetTime() or 0
            if isNew then
                local profDef = ProfessionData and ProfessionData.PROFESSIONS and ProfessionData.PROFESSIONS[profKey]
                local pDisp = profDef and profDef.name or profKey
                local infoStr = string.format("%s (%d/%d) de %s", pDisp, rank, maxRank, mClean)
                self:printSyncNotification(L("SYNC_LOG_DATA_SYNCED", senderClean, infoStr))
            end
        end

    -- =========================================================================
    -- RECEBIMENTO DE RECEITAS DE PROFISSÃO (PROF_REC)
    -- =========================================================================
    elseif tag == "PROF_REC" then
        local updateId, pName, profKey, chunkIdx, totalChunks, idsCsv
        if arg1 and arg1:find("^PROF_") then
            updateId = arg1
            pName = arg2
            profKey = arg3
            chunkIdx = tonumber(arg4) or 1
            totalChunks = tonumber(arg5) or 1
            idsCsv = arg6 or ""
        else
            pName = arg1
            profKey = arg2
            chunkIdx = tonumber(arg3) or 1
            totalChunks = tonumber(arg4) or 1
            idsCsv = arg5 or ""
            updateId = string.format("PROF_%s_%s", pName or "", profKey or "")
        end

        if not pName or pName == "" or not profKey or idsCsv == "" then return end

        local mClean = cleanName(pName)
        local member = self._memberService and self._memberService:getMember(mClean)
        if not member then
            member = Member:new({ name = mClean, isInGuild = true })
        end

        for rId in string.gmatch(idsCsv, "([^,]+)") do
            local num = tonumber(rId)
            member:addRecipe(profKey, num or rId)
        end

        -- Quando o último chunk chega (ou único), salva, atualiza views e envia ACK
        if chunkIdx >= totalChunks then
            if self._memberService then
                self._memberService:saveMember(member, true)
            end
            self:refreshActiveViews(mClean, false)
            self:sendAckPacket(updateId, mClean)

            local isNew = not self._processedUpdateIds[updateId]
            self._processedUpdateIds[updateId] = GetTime and GetTime() or 0
            if isNew then
                local profDef = ProfessionData and ProfessionData.PROFESSIONS and ProfessionData.PROFESSIONS[profKey]
                local pDisp = profDef and profDef.name or profKey
                local recCount = (member.getCanonicalRecipeIds and #member:getCanonicalRecipeIds(profKey)) or 0
                local pProf = member:getProfession(profKey)
                local pRank = pProf and pProf.rank or 0
                local pMax = pProf and pProf.maxRank or 300
                local infoStr = string.format("%s (%d/%d, %d receitas) de %s", pDisp, pRank, pMax, recCount, mClean)
                self:printSyncNotification(L("SYNC_LOG_DATA_SYNCED", senderClean, infoStr))
            end
        end

    -- =========================================================================
    -- RECEBIMENTO DE PEDIDO DE FABRICAÇÃO (ORDER)
    -- =========================================================================
    elseif tag == "ORDER" then
        local p1, p2, p3, p4, p5, p6, p7, p8, p9, p10, p11, p12, p13 = strsplit("~", message)
        local action = p2 or "UPDATE"
        local orderId = p3
        local requester = p4 or ""
        local crafter = p5 or ""
        local profKey = p6 or "ALCHEMY"
        local recipeId = p7 or 0
        local recipeName = p8 or ""
        local itemCount = tonumber(p9) or 1
        local tipCopper = tonumber(p10) or 0
        local status = p11 or "PENDING"
        local acceptedBy = p12 or ""
        local updatedAt = tonumber(p13) or 0

        if not orderId or orderId == "" then return end

        local orderRepo = (_G.GM and _G.GM.craftOrderRepository)
        local oldStatus = nil
        if orderRepo then
            if action == "DELETE" or action == "CANCEL" or status == "CANCELLED" then
                orderRepo:delete(orderId)
                if _G.GM and _G.GM.professionService and _G.GM.professionService.notifyChanged then
                    _G.GM.professionService:notifyChanged()
                end
            else
                local order = orderRepo:findById(orderId)
                if not order then
                    order = CraftOrder:new({
                        id = orderId,
                        requester = requester,
                        crafter = crafter,
                        professionKey = profKey,
                        recipeId = recipeId,
                        recipeName = recipeName,
                        itemCount = itemCount,
                        tipCopper = tipCopper,
                        status = status,
                        acceptedBy = acceptedBy,
                        updatedAt = updatedAt,
                    })
                else
                    oldStatus = order:getStatus()
                    order:setCrafter(crafter)
                    order:setItemCount(itemCount)
                    order:setTipCopper(tipCopper)
                    order:setStatus(status)
                    order:setAcceptedBy(acceptedBy)
                end
                orderRepo:save(order)
            end
        end

        -- Envia confirmação (ORDER_ACK) via canal de guilda para o remetente parar a retransmissão
        local myName = self._myPlayerName or (UnitName and UnitName("player")) or "Desconhecido"
        local ackPayload = string.format("ORDER_ACK~%s~%s~%s", orderId, status, myName)
        if IsInGuild and IsInGuild() then
            safeSendAddonMessage(SYNC_PREFIX, ackPayload, "GUILD", nil, "NORMAL")
        elseif IsInRaid and IsInRaid() then
            safeSendAddonMessage(SYNC_PREFIX, ackPayload, "RAID", nil, "NORMAL")
        elseif IsInGroup and IsInGroup() then
            safeSendAddonMessage(SYNC_PREFIX, ackPayload, "PARTY", nil, "NORMAL")
        end

        -- Se a ordem foi concluída (COMPLETED) e o jogador local for o solicitante, notifica no chat e com som
        if status == "COMPLETED" and oldStatus ~= "COMPLETED" then
            local isMyOrder = false
            if _G.GM and _G.GM.professionView and _G.GM.professionView.matchesPlayer then
                isMyOrder = _G.GM.professionView:matchesPlayer(requester)
            else
                local myName = cleanName(self._myPlayerName or (UnitName and UnitName("player"))):lower()
                isMyOrder = (cleanName(requester):lower() == myName or cleanName(requester):lower():find("^" .. myName))
            end

            if isMyOrder then
                local crafterDisplay = acceptedBy ~= "" and acceptedBy or (crafter ~= "" and crafter or senderClean)
                local L = (_G.GM and _G.GM.L) or _G.L or setmetatable({}, { __index = function(_, k) return k end })
                local fmt = L["ORDER_COMPLETED_NOTICE"] or "Seu pedido de %s foi concluído pelo artesão %s!"
                local msg = string.format("|cff00ff00[GuildManager]|r " .. fmt, recipeName ~= "" and recipeName or "Item", crafterDisplay)
                print(msg)
                if PlaySound then
                    pcall(PlaySound, SOUNDKIT.UI_GUILD_BANK_DEPOSIT_MONEY or 8959)
                end
                if RaidNotice_AddMessage and RaidWarningFrame then
                    pcall(RaidNotice_AddMessage, RaidWarningFrame, msg, { r = 0.0, g = 1.0, b = 0.0 })
                end
            end
        end

        -- Notifica os listeners do serviço
        if _G.GM and _G.GM.professionService and _G.GM.professionService.notifyChanged then
            _G.GM.professionService:notifyChanged()
        end

        -- Atualiza IMEDIATAMENTE a visualização da tela de pedidos se estiver aberta
        if _G.GM and _G.GM.professionView and _G.GM.professionView.isShown and _G.GM.professionView:isShown() then
            if _G.GM.professionView.refreshOrders then
                _G.GM.professionView:refreshOrders()
            end
        end

        self:refreshActiveViews(requester, false)

    -- =========================================================================
    -- CONFIRMAÇÃO DE RECEBIMENTO DE PEDIDO (ORDER_ACK)
    -- =========================================================================
    elseif tag == "ORDER_ACK" then
        local orderId = arg1
        if orderId and orderId ~= "" then
            local toDel = nil
            for uId, uData in pairs(self._pendingOutbox) do
                if uData.type == "ORDER" and uData.orderId == orderId then
                    uData.confirmed = true
                    toDel = toDel or {}
                    table.insert(toDel, uId)
                end
            end
            if toDel then
                for _, id in ipairs(toDel) do
                    self:_removeOutboxEntry(id)
                end
            end
        end

    -- =========================================================================
    -- SOLICITAÇÃO DE ESTADO DOS PEDIDOS (ORDER_REQ)
    -- =========================================================================
    elseif tag == "ORDER_REQ" then
        if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
            return
        end
        if _G.GM and _G.GM.craftOrderRepository and _G.GM.craftOrderRepository.findAll then
            local orders = _G.GM.craftOrderRepository:findAll()
            for _, ord in ipairs(orders) do
                if ord:getStatus() ~= "CANCELLED" then
                    self:broadcastCraftOrder(ord, "UPDATE", false)
                end
            end
        end

    -- =========================================================================
    -- PROPOSTA DE GRUPO (GRP_PROP: Criador -> Todos os membros + Líder da Guilda)
    -- =========================================================================
    elseif tag == "GRP_PROP" then
        local isLocalLeader = (IsGuildLeader and IsGuildLeader() == true) or false

        local action = arg1 or "UPDATE"
        local groupId = arg2
        if not groupId or groupId == "" then return end

        if action == "DELETE" then
            if _G.GM and _G.GM.groupRepository then
                _G.GM.groupRepository:delete(groupId)
            end
            if isLocalLeader then
                local payload = string.format("GRP_DATA~DELETE~%s", groupId)
                safeSendAddonMessage(SYNC_PREFIX, payload, "GUILD", nil, "NORMAL")
            end
            self:refreshActiveViews()
            return
        end

        local gType = arg3 or "DUNGEON"
        local gTime = arg4 or ""
        local gLeader = arg5 or ""
        local gCreator = arg6 or ""
        local gUpdatedAt = tonumber(arg7) or time()
        local gName = arg8 or "Novo Grupo"
        local gDesc = arg9 or ""
        local membersCsv = arg10 or ""

        local membersList = {}
        if membersCsv ~= "" then
            for item in membersCsv:gmatch("[^;]+") do
                local n, r, c, l = item:match("^(.-)/(.-)/(.-)/(.-)$")
                if n and n ~= "" then
                    table.insert(membersList, {
                        name = n,
                        role = r or "NONE",
                        class = c or "",
                        level = tonumber(l) or 1,
                        addedAt = time(),
                    })
                end
            end
        end

        local group = Group:new({
            id = groupId,
            name = gName,
            type = gType,
            time = gTime,
            leader = gLeader,
            creator = gCreator,
            description = gDesc,
            note = gTime,
            updatedAt = gUpdatedAt,
            members = membersList,
        })

        if _G.GM and _G.GM.groupRepository then
            _G.GM.groupRepository:save(group)
        end

        if action == "CREATE" and not self:isSelf(senderClean) and not self._notifiedGroupIds[groupId] then
            self._notifiedGroupIds[groupId] = true
            if _G.GM and _G.GM.minimapButton and _G.GM.minimapButton.notifyGroupOrLFG then
                local author = (gCreator ~= "" and gCreator) or (gLeader ~= "" and gLeader) or senderClean
                _G.GM.minimapButton:notifyGroupOrLFG("GROUP", gName, author)
            end
        end

        -- Líder também replica como dado oficial para persistência (GRP_DATA)
        if isLocalLeader then
            local payload = string.format("GRP_DATA~%s~%s~%s~%s~%s~%s~%d~%s~%s~%s",
                action, groupId, gType, gTime, gLeader, gCreator, gUpdatedAt, gName, gDesc, membersCsv)
            safeSendAddonMessage(SYNC_PREFIX, payload, "GUILD", nil, "NORMAL")
        end
        self:refreshActiveViews()

    -- =========================================================================
    -- DADOS OFICIAIS DE GRUPO (GRP_DATA: Líder/Membros -> Todos os membros)
    -- =========================================================================
    elseif tag == "GRP_DATA" then
        local action = arg1 or "UPDATE"
        local groupId = arg2
        if not groupId or groupId == "" then return end

        if action == "DELETE" then
            if _G.GM and _G.GM.groupRepository then
                _G.GM.groupRepository:delete(groupId)
            end
            self:refreshActiveViews()
            return
        end

        local gType = arg3 or "DUNGEON"
        local gTime = arg4 or ""
        local gLeader = arg5 or ""
        local gCreator = arg6 or ""
        local gUpdatedAt = tonumber(arg7) or time()
        local gName = arg8 or "Novo Grupo"
        local gDesc = arg9 or ""
        local membersCsv = arg10 or ""

        local membersList = {}
        if membersCsv ~= "" then
            for item in membersCsv:gmatch("[^;]+") do
                local n, r, c, l = item:match("^(.-)/(.-)/(.-)/(.-)$")
                if n and n ~= "" then
                    table.insert(membersList, {
                        name = n,
                        role = r or "NONE",
                        class = c or "",
                        level = tonumber(l) or 1,
                        addedAt = time(),
                    })
                end
            end
        end

        local group = Group:new({
            id = groupId,
            name = gName,
            type = gType,
            time = gTime,
            leader = gLeader,
            creator = gCreator,
            description = gDesc,
            note = gTime,
            updatedAt = gUpdatedAt,
            members = membersList,
        })

        if _G.GM and _G.GM.groupRepository then
            _G.GM.groupRepository:save(group)
        end

        if action == "CREATE" and not self:isSelf(senderClean) and not self._notifiedGroupIds[groupId] then
            self._notifiedGroupIds[groupId] = true
            if _G.GM and _G.GM.minimapButton and _G.GM.minimapButton.notifyGroupOrLFG then
                local author = (gCreator ~= "" and gCreator) or (gLeader ~= "" and gLeader) or senderClean
                _G.GM.minimapButton:notifyGroupOrLFG("GROUP", gName, author)
            end
        end

        self:refreshActiveViews()

    -- =========================================================================
    -- SOLICITAÇÃO LEVE DE CARDS LFG (LFG_REQ: qualquer membro online pode responder P2P com jitter + supressão)
    -- =========================================================================
    elseif tag == "LFG_REQ" then
        if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
            return
        end
        if not self._lfgP2PResponseScheduled then
            self._lfgP2PResponseScheduled = true
            local jitter = 0.5 + (math.random(0, 25) / 10.0) -- 0.5s a 3.0s
            if C_Timer and C_Timer.After then
                C_Timer.After(jitter, function()
                    self._lfgP2PResponseScheduled = false
                    if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                        return
                    end
                    pcall(function() self:broadcastKnownLFGCardsP2P(true, 45) end)
                end)
            else
                self._lfgP2PResponseScheduled = false
                pcall(function() self:broadcastKnownLFGCardsP2P(true, 45) end)
            end
        end

    -- =========================================================================
    -- DADOS / PROPOSTA DE CARD LFG (LFG_PROP / LFG_DATA: P2P entre todos os membros da guilda)
    -- =========================================================================
    elseif tag == "LFG_PROP" or tag == "LFG_DATA" then
        local action = arg1 or "UPDATE"
        local cardId = arg2
        if not cardId or cardId == "" then return end

        self._recentLFGSeen = self._recentLFGSeen or {}
        local nowMono = (GetTime and GetTime()) or 0

        if action == "DELETE" then
            local deletedAt = tonumber(arg3) or getCurrentTimestamp()
            self._recentLFGSeen["DEL:" .. cardId] = nowMono
            if _G.GM and _G.GM.lfgRepository then
                if _G.GM.lfgRepository.markDeleted then
                    _G.GM.lfgRepository:markDeleted(cardId, deletedAt)
                else
                    _G.GM.lfgRepository:delete(cardId, deletedAt)
                end
            end
            self:refreshActiveViews()
            return
        end

        local cType = arg3 or "DUNGEON"
        local cTime = arg4 or ""
        local cCreator = (arg5 and arg5 ~= "" and arg5) or senderClean
        local cClass = arg6 or ""
        local cLevel = tonumber(arg7) or 1
        local cCreatedAt = tonumber(arg8) or getCurrentTimestamp()
        local cDesc = arg9 or ""
        local cUpdatedAt = tonumber(arg10) or cCreatedAt

        -- Se o card já possui tombstone local de exclusão, rejeita e avisa o remetente com counter-DELETE (com cooldown)
        if _G.GM and _G.GM.lfgRepository and _G.GM.lfgRepository.isDeleted and _G.GM.lfgRepository:isDeleted(cardId) then
            local delMap = _G.GM.lfgRepository.getDeletedMap and _G.GM.lfgRepository:getDeletedMap() or {}
            local delTs = delMap[cardId] or getCurrentTimestamp()
            local cbKey = "LFG_DEL:" .. cardId
            if not self._lastCounterBroadcast[cbKey] or (nowMono - self._lastCounterBroadcast[cbKey]) >= COUNTER_BROADCAST_COOLDOWN then
                self._lastCounterBroadcast[cbKey] = nowMono
                self:syncLFGCardDelete(cardId, delTs, true)
            end
            return
        end

        local card = LFGCard:new({
            id = cardId,
            type = cType,
            time = cTime,
            creator = cCreator,
            creatorClass = cClass,
            creatorLevel = cLevel,
            createdAt = cCreatedAt,
            updatedAt = cUpdatedAt,
            description = cDesc,
        })

        if card:isExpired() then
            return
        end

        -- Registra recebimento recente para suprimir retransmissões duplicadas de outros peers
        local prevSeen = self._recentLFGSeen[cardId]
        if type(prevSeen) ~= "table" or cUpdatedAt >= (prevSeen.updatedAt or 0) then
            self._recentLFGSeen[cardId] = { time = nowMono, updatedAt = cUpdatedAt }
        end

        local saved = false
        if _G.GM and _G.GM.lfgRepository then
            saved = _G.GM.lfgRepository:save(card)
        end

        if saved and action == "CREATE" and not self:isSelf(senderClean) and not self._notifiedLFGIds[cardId] then
            self._notifiedLFGIds[cardId] = true
            if _G.GM and _G.GM.minimapButton and _G.GM.minimapButton.notifyGroupOrLFG then
                local author = (cCreator ~= "" and cCreator) or senderClean
                _G.GM.minimapButton:notifyGroupOrLFG("LFG", nil, author)
            end
        end

        self:refreshActiveViews()
    end
end

--- Executa a atualização das janelas abertas de forma otimizada.
---@param memberName string
---@param refreshAgenda boolean|nil
function SyncService:executeRefreshViews(memberName, refreshAgenda)
    -- Atualiza tela de auditoria se aberta (sem re-escanear GetGuildRosterInfo)
    if _G.GM and _G.GM.auditController and _G.GM.auditController.refreshAudit then
        local aView = _G.GM.auditView
        if aView and aView.isShown and aView:isShown() then
            _G.GM.auditController:refreshAudit(true)
        end
    end

    -- Atualiza card do membro se aberto
    if memberName and memberName ~= "" and _G.GM and _G.GM.memberView and _G.GM.memberView.isShown and _G.GM.memberView:isShown() then
        local cur = _G.GM.memberView._currentMember
        if cur and cur:getName() and cur:getName():lower() == memberName:lower() then
            local refreshed = self._memberService and self._memberService:getMember(memberName)
            if refreshed then
                _G.GM.memberView:showMember(refreshed)
            end
        end
    end

    -- Atualiza lista de aniversariantes/promoções da agenda se aberta e se houve mudança relevante
    if refreshAgenda ~= false and _G.GM and _G.GM.agendaView and _G.GM.agendaView.isShown and _G.GM.agendaView:isShown() then
        if _G.GM.agendaController and _G.GM.agendaController.refreshAgenda then
            _G.GM.agendaController:refreshAgenda(true)
        end
    end

    -- Atualiza tela de profissões e pedidos se aberta
    if _G.GM and _G.GM.professionController and _G.GM.professionController.refreshView then
        local pView = _G.GM.professionView
        if pView and pView.isShown and pView:isShown() then
            _G.GM.professionController:refreshView()
        end
    end

    -- Atualiza tela de grupos e procurando grupo (LFG) se aberta
    if _G.GM and _G.GM.groupController and _G.GM.groupController.refreshGroups then
        local gView = _G.GM.groupView
        if gView and gView.isShown and gView:isShown() then
            _G.GM.groupController:refreshGroups()
        end
    end
end

--- Atualiza as janelas abertas para refletir os novos dados com debounce suave (600ms),
--- eliminando picos de CPU e congelamentos quando múltiplos pacotes chegam em lote.
---@param memberName string
---@param refreshAgenda boolean|nil
function SyncService:refreshActiveViews(memberName, refreshAgenda)
    if memberName and memberName ~= "" then
        self._lastRefreshMemberName = memberName
    end
    if refreshAgenda ~= false then
        self._pendingRefreshAgenda = true
    end
    if self._refreshDebouncePending then
        return
    end

    if C_Timer and C_Timer.After then
        self._refreshDebouncePending = true
        C_Timer.After(0.6, function()
            self._refreshDebouncePending = false
            local targetName = self._lastRefreshMemberName or memberName or ""
            local shouldRefreshAgenda = (self._pendingRefreshAgenda == true)
            self._lastRefreshMemberName = nil
            self._pendingRefreshAgenda = false
            self:executeRefreshViews(targetName, shouldRefreshAgenda)
        end)
    else
        local shouldRefreshAgenda = (self._pendingRefreshAgenda == true)
        self._pendingRefreshAgenda = false
        self:executeRefreshViews(memberName, shouldRefreshAgenda)
    end
end

--- Transmite as informações de profissões e receitas de um membro para os colegas da guilda.
--- Divide as receitas em blocos seguros (~20 IDs por pacote) para respeitar o limite de 255 bytes da Blizzard.
--- Mantém retransmissão contínua com confirmação ACK até que todos os pares recebam.
---@param member Member|nil
---@param specificProfKey string|nil
---@param force boolean|nil
---@param queuedOnly boolean|nil @Se true, enfileira todos os pacotes sem bypass imediato
---@return boolean @Retorna true se algum pacote foi transmitido/enfileirado
function SyncService:broadcastMemberProfessions(member, specificProfKey, force, queuedOnly)
    local myName = self._myPlayerName or (UnitName and UnitName("player"))
    member = member or (self._memberService and self._memberService:getMember(myName))
    if not member or not member.getProfessions then return false end

    local memberName = cleanName(member:getName())
    if memberName == "" then return false end

    local profs = member:getProfessions()
    if type(profs) ~= "table" then return false end

    local enqueuedAny = false
    local memberLower = memberName:lower()

    -- Garante que o membro possua no máximo 2 profissões primárias ativas (WoW Classic)
    if ProfessionData and ProfessionData.PRIMARY_KEYS then
        local activePrimaries = {}
        for _, pk in ipairs(ProfessionData.PRIMARY_KEYS) do
            local p = member:getProfession(pk)
            if p and (tonumber(p.rank) or 0) > 0 then
                table.insert(activePrimaries, { key = pk, updatedAt = tonumber(p.updatedAt) or 0 })
            end
        end
        if #activePrimaries > 2 then
            table.sort(activePrimaries, function(a, b) return (a.updatedAt or 0) > (b.updatedAt or 0) end)
            for i = 3, #activePrimaries do
                member:removeProfession(activePrimaries[i].key)
            end
            if self._memberService then
                self._memberService:saveMember(member, true)
            end
        end
    end

    for profKey, profData in pairs(profs) do
        if not specificProfKey or specificProfKey == profKey then
            local rank = tonumber(profData.rank) or 0
            local maxRank = profData.maxRank or 300
            local recipeIds = {}
            if member.getCanonicalRecipeIds then
                recipeIds = member:getCanonicalRecipeIds(profKey) or {}
            elseif type(profData.recipes) == "table" then
                local seen = {}
                for rId, v in pairs(profData.recipes) do
                    if v == true then
                        local n = tonumber(rId) or rId
                        if not seen[n] then
                            seen[n] = true
                            table.insert(recipeIds, n)
                        end
                    end
                end
            end

            if rank > 0 then
                local profTimestamp = profData.updatedAt or (member.getProfessionsTimestamp and member:getProfessionsTimestamp()) or 0
                if profTimestamp == 0 then
                    profTimestamp = getCurrentTimestamp()
                    profData.updatedAt = profTimestamp
                    if member.setProfessionsTimestamp then
                        member:setProfessionsTimestamp(profTimestamp)
                    end
                    if self._memberService then
                        self._memberService:saveMember(member, true)
                    end
                end

                -- Assinatura para evitar envios redundantes se nada mudou
                local sigKey = string.format("%s_%s", memberLower, profKey)
                local sig = string.format("%d~%d~%d~%s", rank, maxRank, profTimestamp, table.concat(recipeIds, ","))
                if not force and self._lastProfSignatures and self._lastProfSignatures[sigKey] == sig then
                    -- Nada mudou
                else
                    if self._lastProfSignatures then
                        self._lastProfSignatures[sigKey] = sig
                    end

                    local CHUNK_SIZE = 20
                    local totalChunks = math.ceil(#recipeIds / CHUNK_SIZE)
                    if #recipeIds == 0 then totalChunks = 0 end

                    local randomSuffix = math.random(1000, 9999)
                    local updateId = string.format("PROF_%s_%s_%d_%d", memberName, profKey, profTimestamp, randomSuffix)

                    local packetsList = {}

                    -- 1. Pacote de Resumo da Profissão:
                    -- PROF_SUM~updateId~memberName~profKey~rank~maxRank~timestamp~totalChunks
                    local sumPayload = string.format("PROF_SUM~%s~%s~%s~%d~%d~%d~%d",
                        updateId, memberName, profKey, rank, maxRank, profTimestamp, totalChunks)
                    table.insert(packetsList, sumPayload)

                    -- 2. Pacotes de Receitas Conhecidas:
                    -- PROF_REC~updateId~memberName~profKey~chunk~total~csvIds
                    if totalChunks > 0 then
                        for c = 1, totalChunks do
                            local startIdx = (c - 1) * CHUNK_SIZE + 1
                            local endIdx = math.min(c * CHUNK_SIZE, #recipeIds)
                            local chunkIds = {}
                            for i = startIdx, endIdx do
                                table.insert(chunkIds, tostring(recipeIds[i]))
                            end
                            local recPayload = string.format("PROF_REC~%s~%s~%s~%d~%d~%s",
                                updateId, memberName, profKey, c, totalChunks, table.concat(chunkIds, ","))
                            table.insert(packetsList, recPayload)
                        end
                    end

                    local updateData = {
                        updateId = updateId,
                        type = "PROFESSION",
                        memberName = memberName,
                        profKey = profKey,
                        rank = rank,
                        maxRank = maxRank,
                        timestamp = profTimestamp,
                        packets = packetsList,
                        acknowledgedPeers = {},
                        sendCount = 0,
                        lastSent = 0,
                        createdAt = GetTime and GetTime() or 0,
                    }

                    self:_putOutboxEntry(updateData)
                    self:sendUpdatePacket(updateData, force and not queuedOnly)
                    enqueuedAny = true

                    if not force then
                        local myPlayer = self._myPlayerName or (UnitName and UnitName("player")) or "Você"
                        local profDef = ProfessionData and ProfessionData.PROFESSIONS and ProfessionData.PROFESSIONS[profKey]
                        local pDisp = profDef and profDef.name or profKey
                        local infoStr = string.format("%s (%d/%d, %d receitas) de %s", pDisp, rank, maxRank, #recipeIds, memberName)
                        self:printSyncNotification(L("SYNC_LOG_DATA_SYNCED", myPlayer, infoStr))
                    end
                end
            end
        end
    end

    return enqueuedAny
end

--- Alias de compatibilidade
---@param member Member|nil
---@param specificProfKey string|nil
---@param force boolean|nil
---@return boolean
function SyncService:broadcastPlayerProfessions(member, specificProfKey, force)
    return self:broadcastMemberProfessions(member, specificProfKey, force)
end

--- Transmite a criação ou alteração de um pedido de fabricação para a guilda através do canal oficial.
--- Formato: ORDER~action~id~requester~crafter~profKey~recipeId~recipeName~itemCount~tipCopper~status~acceptedBy~updatedAt
---@param order CraftOrder
---@param action string @"CREATE", "UPDATE", "DELETE"
---@param immediate boolean|nil @Se verdadeiro ou omitido, envia imediatamente além de enfileirar. Passe false para sincronização em lote.
function SyncService:broadcastCraftOrder(order, action, immediate)
    if not order or not order.getId then return end
    action = action or "UPDATE"
    local requester = order:getRequester() or ""
    local crafter = order:getCrafter() or ""
    local acceptedBy = order:getAcceptedBy() or ""

    local payload = string.format("ORDER~%s~%s~%s~%s~%s~%s~%s~%d~%d~%s~%s~%d",
        action,
        order:getId(),
        cleanName(requester),
        cleanName(crafter),
        order:getProfessionKey() or "ALCHEMY",
        tostring(order:getRecipeId() or 0),
        order:getRecipeName() or "",
        order:getItemCount() or 1,
        order:getTipCopper() or 0,
        order:getStatus() or "PENDING",
        cleanName(acceptedBy),
        order:getUpdatedAt() or 0
    )

    -- Disparo seguro via safeSendAddonMessage (se imediato) ou enfileirado na fila compassada
    local shouldSendImmediate = (immediate ~= false)
    if shouldSendImmediate then
        if IsInGuild and IsInGuild() then
            safeSendAddonMessage(SYNC_PREFIX, payload, "GUILD", nil, "NORMAL")
        elseif IsInRaid and IsInRaid() then
            safeSendAddonMessage(SYNC_PREFIX, payload, "RAID", nil, "NORMAL")
        elseif IsInGroup and IsInGroup() then
            safeSendAddonMessage(SYNC_PREFIX, payload, "PARTY", nil, "NORMAL")
        end
    else
        if IsInGuild and IsInGuild() then
            self:enqueuePacket(payload, "GUILD")
        elseif IsInRaid and IsInRaid() then
            self:enqueuePacket(payload, "RAID")
        elseif IsInGroup and IsInGroup() then
            self:enqueuePacket(payload, "PARTY")
        else
            self:enqueuePacket(payload, "GUILD")
        end
    end

    -- 3. Adiciona à outbox de retransmissão para confirmação ACK (especialmente em UPDATE / COMPLETED / DELETE)
    local updateId = string.format("ORDER_%s_%s", order:getId(), order:getStatus())
    self:_putOutboxEntry({
        type = "ORDER",
        updateId = updateId,
        orderId = order:getId(),
        payload = payload,
        target = "GUILD",
        lastSent = GetTime and GetTime() or 0,
        createdAt = GetTime and GetTime() or 0,
        sendCount = 1,
        maxAttempts = 4,
        confirmed = false,
        acknowledgedPeers = {},
    })
end

--- Solicita à guilda o estado atual de todos os pedidos ativos e recentes
function SyncService:requestOrdersSync()
    local myName = self._myPlayerName or (UnitName and UnitName("player")) or "Desconhecido"
    local payload = string.format("ORDER_REQ~%s", myName)
    self:enqueuePacket(payload, "GUILD")
end

local function serializeGroupMembers(members)
    if type(members) ~= "table" then return "" end
    local parts = {}
    for _, m in ipairs(members) do
        local mName = (m.name or ""):gsub("[~/;]", "-")
        local mRole = m.role or "NONE"
        local mClass = m.class or ""
        local mLvl = tostring(m.level or 1)
        table.insert(parts, string.format("%s/%s/%s/%s", mName, mRole, mClass, mLvl))
    end
    return table.concat(parts, ";")
end

--- Sincroniza criação ou alteração de um grupo.
--- Regra: O sync acontece primeiro entre o criador e o líder da guilda,
--- e então do líder da guilda para os outros membros da guilda.
---@param group Group
---@param action string|nil @"CREATE", "UPDATE"
---@param queuedOnly boolean|nil
function SyncService:syncGroup(group, action, queuedOnly)
    if not group or not group.getId then return end
    action = action or "UPDATE"
    local gId = group:getId()
    local gType = group:getType() or "DUNGEON"
    local gTime = (group:getTime() or ""):gsub("[~]", "-")
    local gLeader = (group:getLeader() or ""):gsub("[~]", "-")
    local gCreator = (group:getCreator() or ""):gsub("[~]", "-")
    local gUpdatedAt = tonumber(group:getUpdatedAt()) or time()
    local gName = (group:getName() or ""):gsub("[~]", "-")
    local gDesc = (group:getDescription() or ""):gsub("[~]", "-")
    local membersCsv = serializeGroupMembers(group:getMembers())

    local isLocalLeader = (IsGuildLeader and IsGuildLeader() == true) or false
    local tag = isLocalLeader and "GRP_DATA" or "GRP_PROP"

    local payload = string.format("%s~%s~%s~%s~%s~%s~%s~%d~%s~%s~%s",
        tag, action, gId, gType, gTime, gLeader, gCreator, gUpdatedAt, gName, gDesc, membersCsv)

    if IsInGuild and IsInGuild() then
        if queuedOnly then
            self:enqueuePacket(payload, "GUILD")
        else
            safeSendAddonMessage(SYNC_PREFIX, payload, "GUILD", nil, "NORMAL")
        end
    end
end

--- Sincroniza a exclusão de um grupo.
---@param groupId string
function SyncService:syncGroupDelete(groupId)
    if not groupId or groupId == "" then return end
    local isLocalLeader = (IsGuildLeader and IsGuildLeader() == true) or false
    local tag = isLocalLeader and "GRP_DATA" or "GRP_PROP"
    local payload = string.format("%s~DELETE~%s", tag, groupId)

    if IsInGuild and IsInGuild() then
        safeSendAddonMessage(SYNC_PREFIX, payload, "GUILD", nil, "NORMAL")
    end
end

--- Sanitiza texto de LFG removendo quebras de linha, tabs, pipes e separadores (~) para envio seguro no canal Addon.
local function sanitizeLFGText(str)
    if type(str) ~= "string" then return "" end
    local s = str:gsub("[\r\n\t]+", " "):gsub("~", "-"):gsub("|", "/")
    return s:gsub("%s+", " "):match("^%s*(.-)%s*$") or ""
end

--- Trunca string UTF-8 garantindo que não exceda maxBytes e não corte no meio de um caractere multibyte.
local function truncateUtf8Bytes(str, maxBytes)
    if type(str) ~= "string" or maxBytes <= 0 then return "" end
    if #str <= maxBytes then return str end
    local cut = maxBytes
    while cut > 0 do
        local b = string.byte(str, cut + 1)
        if not b or b < 128 or b >= 192 then
            break
        end
        cut = cut - 1
    end
    return str:sub(1, cut)
end

--- Sincroniza criação ou alteração de um card de Procurando Grupo (LFG) via P2P para toda a guilda.
--- Garante payload dentro do limite de 255 bytes do SendAddonMessage (UTF-8 safe).
---@param card LFGCard
---@param action string|nil @"CREATE", "UPDATE"
---@param queuedOnly boolean|nil
function SyncService:syncLFGCard(card, action, queuedOnly)
    if not card or not card.getId then return end
    if card.isExpired and card:isExpired() then return end

    action = action or "UPDATE"
    local cId = sanitizeLFGText(card:getId())
    local cType = sanitizeLFGText(card:getType() or "DUNGEON")
    local cTime = truncateUtf8Bytes(sanitizeLFGText(card:getTime() or ""), 45)
    local cCreator = truncateUtf8Bytes(sanitizeLFGText(card:getCreator() or ""), 40)
    local cClass = sanitizeLFGText(card:getCreatorClass() or "")
    local cLevel = tonumber(card:getCreatorLevel()) or 1
    local cCreated = tonumber(card:getCreatedAt()) or getCurrentTimestamp()
    local cUpdated = tonumber((card.getUpdatedAt and card:getUpdatedAt()) or cCreated) or cCreated
    local cDesc = sanitizeLFGText(card:getDescription() or "")

    -- Usa LFG_DATA diretamente para evitar eco duplicado caso o Líder esteja online (100% compatível com versões antigas)
    local header = string.format("LFG_DATA~%s~%s~%s~%s~%s~%s~%d~%d~",
        action, cId, cType, cTime, cCreator, cClass, cLevel, cCreated)
    local suffix = string.format("~%d", cUpdated)
    local maxDescBytes = 250 - #header - #suffix
    if maxDescBytes < 0 then maxDescBytes = 0 end
    cDesc = truncateUtf8Bytes(cDesc, maxDescBytes)

    local payload = header .. cDesc .. suffix

    self._recentLFGSeen = self._recentLFGSeen or {}
    self._recentLFGSeen[cId] = { time = (GetTime and GetTime()) or 0, updatedAt = cUpdated }

    if IsInGuild and IsInGuild() then
        if queuedOnly then
            self:enqueuePacket(payload, "GUILD")
        else
            safeSendAddonMessage(SYNC_PREFIX, payload, "GUILD", nil, "NORMAL")
        end
    end
end

--- Sincroniza a exclusão de um card de Procurando Grupo (com timestamp de tombstone).
---@param cardId string
---@param deletedAt number|nil
---@param queuedOnly boolean|nil
function SyncService:syncLFGCardDelete(cardId, deletedAt, queuedOnly)
    if not cardId or cardId == "" then return end
    local delTs = tonumber(deletedAt) or getCurrentTimestamp()
    local payload = string.format("LFG_DATA~DELETE~%s~%d", sanitizeLFGText(cardId), delTs)

    self._recentLFGSeen = self._recentLFGSeen or {}
    self._recentLFGSeen["DEL:" .. cardId] = (GetTime and GetTime()) or 0

    if IsInGuild and IsInGuild() then
        if queuedOnly then
            self:enqueuePacket(payload, "GUILD")
        else
            safeSendAddonMessage(SYNC_PREFIX, payload, "GUILD", nil, "NORMAL")
        end
    end
end

--- Solicita aos colegas online da guilda os cards de LFG ativos e exclusões recentes (pedido leve LFG_REQ).
---@param force boolean|nil
function SyncService:requestLFGSync(force)
    if not IsInGuild or not IsInGuild() then return end
    local now = (GetTime and GetTime()) or 0
    if not force and self._lastLFGReqSent and (now - self._lastLFGReqSent) < 60 then
        return
    end
    self._lastLFGReqSent = now
    local myName = self._myPlayerName or (UnitName and UnitName("player")) or "Player"
    self:enqueuePacket(string.format("LFG_REQ~%s", sanitizeLFGText(myName)), "GUILD")
end

--- Retransmite P2P todos os cards de LFG ativos e tombstones conhecidos por este membro (não depende do dono ou do Líder).
--- Aplica janela de supressão (suppressWindow) para evitar flood caso outro colega já tenha transmitido o mesmo card recentemente.
---@param queuedOnly boolean|nil
---@param suppressWindow number|nil @Segundos de supressão para cards já transmitidos recentemente por outro peer (padrão 45s)
function SyncService:broadcastKnownLFGCardsP2P(queuedOnly, suppressWindow)
    if not IsInGuild or not IsInGuild() then return end
    if not (_G.GM and _G.GM.lfgRepository and _G.GM.lfgRepository.findAll) then return end

    local window = suppressWindow
    if window == nil then window = 45 end
    local nowMono = (GetTime and GetTime()) or 0
    self._recentLFGSeen = self._recentLFGSeen or {}

    local cards = _G.GM.lfgRepository:findAll() or {}
    for _, c in ipairs(cards) do
        if c and not (c.isExpired and c:isExpired()) then
            local cId = c:getId()
            local cUpd = (c.getUpdatedAt and c:getUpdatedAt()) or c:getCreatedAt() or 0
            local seen = self._recentLFGSeen[cId]
            local suppressed = (window > 0 and type(seen) == "table"
                and (nowMono - (seen.time or 0)) < window
                and (seen.updatedAt or 0) >= cUpd)
            if not suppressed then
                self:syncLFGCard(c, "UPDATE", queuedOnly ~= false)
            end
        end
    end

    -- Também propaga tombstones de exclusão ativos (até 20 mais recentes) para evitar ressurreição em peers que estavam offline
    if _G.GM.lfgRepository.getDeletedMap then
        local delMap = _G.GM.lfgRepository:getDeletedMap() or {}
        local delList = {}
        for id, ts in pairs(delMap) do
            table.insert(delList, { id = id, ts = tonumber(ts) or 0 })
        end
        table.sort(delList, function(a, b) return a.ts > b.ts end)
        local limit = math.min(#delList, 20)
        for i = 1, limit do
            local entry = delList[i]
            local seenDel = self._recentLFGSeen["DEL:" .. entry.id]
            local suppressed = (window > 0 and type(seenDel) == "number" and (nowMono - seenDel) < window)
            if not suppressed then
                self:syncLFGCardDelete(entry.id, entry.ts, queuedOnly ~= false)
            end
        end
    end
end

--- Transmite todos os grupos criados para a guilda (sincronização periódica a cada 1 hora).
---@param queuedOnly boolean|nil
function SyncService:broadcastAllGroups(queuedOnly)
    if not IsInGuild or not IsInGuild() then return end
    if not (_G.GM and _G.GM.groupRepository and _G.GM.groupRepository.findAll) then return end

    local myFullName = self._myFullName or (self._memberService and self._memberService.resolvePlayerFullName and self._memberService:resolvePlayerFullName()) or ""
    local myName = self._myPlayerName or (UnitName and UnitName("player")) or ""
    local isLeader = (IsGuildLeader and IsGuildLeader() == true) or false

    local groups = _G.GM.groupRepository:findAll()
    for _, g in ipairs(groups or {}) do
        local canBroadcast = isLeader or (g.canEdit and (g:canEdit(myFullName) or g:canEdit(myName)))
        if canBroadcast then
            self:syncGroup(g, "UPDATE", queuedOnly ~= false)
        end
    end
end

--- Transmite cards de LFG ativos para a guilda de forma P2P (qualquer membro retransmite cards conhecidos com supressão anti-flood).
---@param queuedOnly boolean|nil
---@param suppressWindow number|nil
function SyncService:syncActiveLFGCards(queuedOnly, suppressWindow)
    self:broadcastKnownLFGCardsP2P(queuedOnly, suppressWindow ~= nil and suppressWindow or 150)
end

--- Transmite todos os cards de LFG conhecidos sem supressão (usado em sincronização manual).
---@param queuedOnly boolean|nil
function SyncService:broadcastAllLFGCards(queuedOnly)
    self:broadcastKnownLFGCardsP2P(queuedOnly, 0)
end

--- Obtém a lista de membros atuais do grupo (party ou raid) do jogador.
---@return table<string, string> @Tabela [nomeMinusculo] = nomeOriginal
function SyncService:getCurrentPartyOrRaidMembers()
    local members = {}
    local myName = self._myPlayerName or (UnitName and UnitName("player"))
    if myName and myName ~= "" then
        members[myName:lower()] = myName
    end

    local numGroup = (GetNumGroupMembers and GetNumGroupMembers()) or 0
    if numGroup > 0 then
        local isRaid = IsInRaid and IsInRaid()
        local prefix = isRaid and "raid" or "party"
        local count = isRaid and numGroup or (numGroup - 1)
        for i = 1, count do
            local unit = prefix .. i
            local name = UnitName(unit)
            if name and name ~= "" and name ~= "Unknown" then
                members[name:lower()] = name
            end
        end
    else
        local numRaid = (GetNumRaidMembers and GetNumRaidMembers()) or 0
        if numRaid > 0 then
            for i = 1, numRaid do
                local name = UnitName("raid" .. i)
                if name and name ~= "" and name ~= "Unknown" then
                    members[name:lower()] = name
                end
            end
        else
            local numParty = (GetNumPartyMembers and GetNumPartyMembers()) or 0
            if numParty > 0 then
                for i = 1, numParty do
                    local name = UnitName("party" .. i)
                    if name and name ~= "" and name ~= "Unknown" then
                        members[name:lower()] = name
                    end
                end
            end
        end
    end

    return members
end

--- Exibe popup perguntando ao jogador se deseja remover seus cards de LFG ativos ao entrar em uma party/raid.
---@param cardCount number
---@param playerName string
---@param playerGuid string|nil
function SyncService:promptRemoveLFGCardsOnPartyJoin(cardCount, playerName, playerGuid)
    if not StaticPopupDialogs or not StaticPopup_Show then
        return
    end
    local count = tonumber(cardCount) or 1
    local textFmt = L("LFG_PARTY_POPUP_TEXT", count)
    if textFmt == "LFG_PARTY_POPUP_TEXT" then
        textFmt = string.format("Você entrou em um grupo.\nDeseja remover seu(s) %d card(s) ativo(s) de Procurando Grupo (LFG)?", count)
    end
    local yesText = L("LFG_PARTY_POPUP_YES")
    if yesText == "LFG_PARTY_POPUP_YES" then yesText = "Sim, remover" end
    local noText = L("LFG_PARTY_POPUP_NO")
    if noText == "LFG_PARTY_POPUP_NO" then noText = "Não, manter" end

    StaticPopupDialogs["GM_CONFIRM_REMOVE_LFG_ON_PARTY"] = {
        text = textFmt,
        button1 = yesText,
        button2 = noText,
        OnAccept = function()
            if _G.GM and _G.GM.groupService and _G.GM.groupService.getMyActiveLFGCards then
                local cards = _G.GM.groupService:getMyActiveLFGCards(playerName, playerGuid) or {}
                for _, c in ipairs(cards) do
                    if c and c.getId then
                        _G.GM.groupService:deleteLFGCard(c:getId(), playerName)
                    end
                end
                if _G.GM.groupController and _G.GM.groupController.refreshGroups then
                    pcall(function() _G.GM.groupController:refreshGroups() end)
                end
            end
        end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }
    pcall(StaticPopup_Show, "GM_CONFIRM_REMOVE_LFG_ON_PARTY")
end

--- Chamado quando a composição do grupo in-game muda (GROUP_ROSTER_UPDATE).
--- Pergunta via popup ao jogador local se deseja remover seus cards LFG ao entrar em grupo.
function SyncService:onGroupRosterUpdate()
    if not IsInGuild or not IsInGuild() then return end

    local currentMembers = self:getCurrentPartyOrRaidMembers()
    local groupCount = 0
    for _ in pairs(currentMembers) do groupCount = groupCount + 1 end

    -- Ao sair do grupo (voltar a ficar solo), reabilita o popup para a próxima party/raid
    if groupCount <= 1 then
        self._lfgPartyPopupPrompted = false
    end

    if not self._previousGroupMembers then
        self._previousGroupMembers = currentMembers
        return
    end

    local newlyJoined = {}
    for lowerName, originalName in pairs(currentMembers) do
        if not self._previousGroupMembers[lowerName] then
            table.insert(newlyJoined, originalName)
        end
    end

    self._previousGroupMembers = currentMembers

    if #newlyJoined == 0 or groupCount <= 1 then
        return
    end

    local myFullName = (self._memberService and self._memberService.resolvePlayerFullName and self._memberService:resolvePlayerFullName()) or self._myFullName or ""
    local myName = self._myPlayerName or (UnitName and UnitName("player")) or ""
    local myGuid = (UnitGUID and UnitGUID("player")) or ""

    -- Se o jogador local entrou em um grupo e possui cards de LFG ativos, pergunta via popup se deseja removê-los
    if not self._lfgPartyPopupPrompted and _G.GM and _G.GM.groupService and _G.GM.groupService.getMyActiveLFGCards then
        local myCards = _G.GM.groupService:getMyActiveLFGCards(myFullName ~= "" and myFullName or myName, myGuid)
        if myCards and #myCards > 0 then
            self._lfgPartyPopupPrompted = true
            self:promptRemoveLFGCardsOnPartyJoin(#myCards, myFullName ~= "" and myFullName or myName, myGuid)
        end
    end

    for _, newMemberName in ipairs(newlyJoined) do
        -- Se o jogador local for líder/criador de um grupo do addon, adiciona o novo membro na hora
        if _G.GM and _G.GM.groupRepository and _G.GM.groupRepository.findAll then
            for _, g in ipairs(_G.GM.groupRepository:findAll()) do
                local isLeaderOfGroup = (g.getLeader and (g:getLeader():lower() == myName:lower() or g:getLeader():lower() == myFullName:lower()))
                local isCreatorOfGroup = (g.getCreator and (g:getCreator():lower() == myName:lower() or g:getCreator():lower() == myFullName:lower()))
                if isLeaderOfGroup or isCreatorOfGroup then
                    if not g:hasMember(newMemberName) then
                        local isGuildMember = false
                        if self._memberService and self._memberService.getMember then
                            isGuildMember = (self._memberService:getMember(newMemberName) ~= nil)
                        end
                        if not isGuildMember and UnitIsInMyGuild then
                            for i = 1, 40 do
                                local u = (IsInRaid and IsInRaid() and ("raid" .. i)) or ("party" .. i)
                                if UnitName(u) == newMemberName then
                                    isGuildMember = UnitIsInMyGuild(u)
                                    break
                                end
                            end
                        end
                        if isGuildMember and _G.GM.groupService and _G.GM.groupService.addMemberToGroup then
                            local role = "DPS"
                            if UnitGroupRolesAssigned then
                                local r = UnitGroupRolesAssigned(newMemberName)
                                if r and r ~= "NONE" then role = r end
                            end
                            _G.GM.groupService:addMemberToGroup(g:getId(), newMemberName, role, myFullName)
                        end
                    end
                end
            end
        end
    end

    -- Dispara sincronização imediata dos grupos e atualização de telas na hora!
    self:broadcastAllGroups()
    self:refreshActiveViews()
end

--- Força manualmente a sincronização de todos os dados customizados de todos os membros da guilda.
--- Enfileira todos os pacotes, reinicia as confirmações esperadas dos pares online e transmite na hora.
--- Também envia um SYNC_REQ solicitando aos outros colegas que transmitam suas informações.
---@return number @Quantidade de membros com dados customizados enfileirados
function SyncService:forceSyncAll()
    if not self._memberService then return 0 end

    local members = self._memberService:getAllMembers()
    local count = 0
    local isLeader = (IsGuildLeader and IsGuildLeader() == true) or false

    -- 1. Sincroniza dados customizados (Entrada, Aniversário, Recrutador, Alts, Função)
    for _, m in ipairs(members) do
        local dateJoin = m:getDateJoin() or ""
        local bday = m:getBirthday() or ""
        local rec = m:getRecruiter() or ""
        local alts = m:getAlts() or {}
        local role = (m.getRole and m:getRole()) or ""
        local roleShouldSync = (role ~= "")
        if dateJoin ~= "" or bday ~= "" or rec ~= "" or #alts > 0 or (role ~= "" and roleShouldSync) then
            -- Limpa assinatura em cache para permitir reenvio forçado
            local mLower = cleanName(m:getName()):lower()
            self._lastMemberSignatures[mLower] = nil

            if self:broadcastMemberCustomData(m, true, true) then
                count = count + 1
            end
        end
    end

    -- 2. Sincroniza profissões e receitas de todos os membros cadastrados (via fila compassada)
    for _, m in ipairs(members) do
        local profs = m.getProfessions and m:getProfessions()
        if type(profs) == "table" then
            local mLower = cleanName(m:getName()):lower()
            for profKey, pData in pairs(profs) do
                if (pData.rank or 0) > 0 or (pData.recipes and next(pData.recipes) ~= nil) then
                    if self._lastProfSignatures then
                        self._lastProfSignatures[mLower .. "_" .. profKey] = nil
                    end
                    if self:broadcastMemberProfessions(m, profKey, true, true) then
                        count = count + 1
                    end
                end
            end
        end
    end

    -- 3. Sincroniza pedidos de fabricação ativos
    if _G.GM and _G.GM.craftOrderRepository and _G.GM.craftOrderRepository.findAll then
        pcall(function()
            local orders = _G.GM.craftOrderRepository:findAll()
            for _, ord in ipairs(orders) do
                if ord:getStatus() ~= "CANCELLED" then
                    self:broadcastCraftOrder(ord, "UPDATE", false)
                end
            end
        end)
    end

    -- 4. Sincroniza grupos (se Líder) e cards de Procurando Grupo (P2P por qualquer membro)
    if isLeader then
        pcall(function()
            self:broadcastAllGroups()
        end)
    end
    pcall(function()
        self:broadcastAllLFGCards()
    end)

    -- Envia uma solicitação para os colegas também transmitirem o que eles possuem
    local myName = self._myPlayerName or (UnitName and UnitName("player")) or "Desconhecido"
    self:enqueuePacket(string.format("SYNC_REQ~%s", myName), "GUILD")

    local activePeers = self:getActivePeers()
    if #activePeers > 0 then
        local peerNames = {}
        for _, p in ipairs(activePeers) do
            table.insert(peerNames, p.name)
        end
        self:printSyncNotification(L("SYNC_LOG_MANUAL_STARTED", count, #activePeers, table.concat(peerNames, ", ")))
    else
        self:printSyncNotification(L("SYNC_LOG_MANUAL_NO_PEERS", count))
    end

    return count
end

--- Alias de compatibilidade para forceSyncAll
---@return number
function SyncService:sendAllCustomDataToPeers()
    return self:forceSyncAll()
end

--- Simula um peer de teste confirmando updates (útil para testes com /gmsync test).
---@return boolean
function SyncService:simulateTestPeerAck()
    local testPeer = "AventureiroTeste"
    self:touchPeer(testPeer)

    local count = 0
    for id, update in pairs(self._pendingOutbox) do
        update.acknowledgedPeers[testPeer:lower()] = true
        count = count + 1
        if self:isUpdateFullyAcknowledged(update) then
            self._pendingOutbox[id] = nil
        end
    end

    self:printSyncNotification(L("SYNC_LOG_TEST_ACK", testPeer, count))
    return true
end

--- Retorna o status atual da fila de sincronização.
---@return table
function SyncService:getStatus()
    local pendingCount = 0
    for _ in pairs(self._pendingOutbox) do
        pendingCount = pendingCount + 1
    end
    local queueCount = #self._sendQueue
    local activePeers = self:getActivePeers()
    return {
        pendingCount = pendingCount,
        queueCount = queueCount,
        activePeerCount = #activePeers,
        activePeers = activePeers,
    }
end

--- Inicializa os ganchos de eventos, a fila compassada e o loop de retransmissão em segundo plano.
function SyncService:initHooks()
    if self._eventFrame then return end

    if RegisterPrefix then
        pcall(RegisterPrefix, SYNC_PREFIX)
    end

    local frame = CreateFrame("Frame")
    frame:RegisterEvent("PLAYER_LOGIN")
    frame:RegisterEvent("PLAYER_ENTERING_WORLD")
    frame:RegisterEvent("CHAT_MSG_ADDON")
    frame:RegisterEvent("PLAYER_GUILD_UPDATE")
    frame:RegisterEvent("GROUP_ROSTER_UPDATE")

    local function setupSession()
        if self._sessionInitialized then return end
        self._sessionInitialized = true

        if UnitName then
            self._myPlayerName = UnitName("player")
        end
        if UnitFullName then
            local ok, n, r = pcall(UnitFullName, "player")
            if ok and n then
                self._myFullName = (r and r ~= "") and (n .. "-" .. r) or n
            end
        end

        -- Notifica o início de sessão no chat caso a flag esteja ativada
        if self:isChatLogEnabled() and not self._sessionLogged then
            self._sessionLogged = true
            local myName = self._myPlayerName or (UnitName and UnitName("player")) or "Player"
            self:printSyncNotification(L("SYNC_LOG_INIT", myName))
        end

        -- Garante que membros existentes com dados customizados possuam timestamp inicial de segurança
        if self._memberService then
            local all = self._memberService:getAllMembers()
            local nowTs = getCurrentTimestamp()
            local isLeader = (IsGuildLeader and IsGuildLeader() == true) or false
            for _, m in ipairs(all) do
                local d = m:getDateJoin() or ""
                local b = m:getBirthday() or ""
                local r = m:getRecruiter() or ""
                local a = m:getAlts() or {}
                local rl = (m.getRole and m:getRole()) or ""
                local ts = m:getCustomDataTimestamp()
                if isLeader and rl ~= "" and m.isRolePendingLeaderConfirm and m:isRolePendingLeaderConfirm() then
                    m:setRolePendingLeaderConfirm(false)
                    self._memberService:saveMember(m, true)
                end
                if (d ~= "" or b ~= "" or r ~= "" or #a > 0 or rl ~= "") and (not ts or ts == 0) then
                    m:setCustomDataTimestamp(nowTs)
                    self._memberService:saveMember(m, true)
                end
            end
        end

        -- Garante que todos os prefixos estejam registrados na conexão do chat
        local Register = (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) or _G.RegisterAddonMessagePrefix
        if Register then
            pcall(Register, SYNC_PREFIX)
            pcall(Register, "GM_POS")
            pcall(Register, "GuildManager")
        end

        -- Sincronização automática compassada após estabilização da conexão (12 a 16s pós-login)
        -- O atraso de warmup garante que os canais estejam ativos e o limite de tráfego inicial da Blizzard liberado
        if C_Timer and C_Timer.After then
            local warmup = 12.0 + math.random(1, 4)
            C_Timer.After(warmup, function()
                if not IsInGuild or not IsInGuild() then return end
                local myName = self._myPlayerName or (UnitName and UnitName("player")) or "Desconhecido"

                -- 1. Anuncia aos outros membros que este jogador com o Addon conectou
                self:enqueuePacket(string.format("LOGIN~%s", myName), "GUILD")

                -- 2. Solicita os dados mais recentes aos outros membros
                self:enqueuePacket(string.format("SYNC_REQ~%s", myName), "GUILD")

                -- 3. Solicita pedidos de fabricação ativos e cards de LFG da guilda
                pcall(function() self:requestOrdersSync() end)
                pcall(function() self:requestLFGSync(true) end)

                -- 4. Transmite profissões, cards de LFG conhecidos (P2P) e grupos com espaçamento suave adicional
                C_Timer.After(4.0, function()
                    if IsInGuild and IsInGuild() then
                        pcall(function() self:broadcastMemberProfessions() end)
                        pcall(function() self:syncActiveLFGCards(true, 30) end)
                        pcall(function() self:broadcastAllGroups() end)
                    end
                end)
            end)
        end
    end

    frame:SetScript("OnEvent", function(_, event, ...)
        if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
            setupSession()
        elseif event == "CHAT_MSG_ADDON" then
            local prefix, msg, ch, sender = ...
            self:onAddonMessage(prefix, msg, ch, sender)
        elseif event == "GROUP_ROSTER_UPDATE" then
            self:onGroupRosterUpdate()
        end
    end)

    if (IsLoggedIn and IsLoggedIn()) or (UnitName and UnitName("player")) then
        setupSession()
    end

    -- Conecta-se ao LocationService para detectar imediatamente a presença de pares online
    if self._locationService and self._locationService.registerListener then
        self._locationService:registerListener(function(event, peerName, peerData)
            if event == "PEER_UPDATE" and peerName and not self:isSelf(peerName) then
                self:touchPeer(peerName)
            end
        end)
    end

    -- Loop em segundo plano para envio compassado da fila e retransmissão periódica
    local sendQueueTicker = 0
    local retransmitTicker = 0
    local cleanupTicker = 0
    local deferredSyncTicker = 0
    local bulkSyncTicker = 0
    local lfgSyncTicker = 0
    local groupsSyncTicker = 0
    local wasInCombat = false
    local postCombatGrace = 0

    frame:SetScript("OnUpdate", function(_, elapsed)
        -- Regra de Performance: Pausa total de processamento em combate para zero stuttering e FPS máximo!
        if InCombatLockdown and InCombatLockdown() then
            wasInCombat = true
            return
        end

        if wasInCombat then
            wasInCombat = false
            postCombatGrace = 3.0
            return
        end

        if postCombatGrace > 0 then
            postCombatGrace = postCombatGrace - elapsed
            return
        end

        local inInstance = (IsInInstance and IsInInstance()) or false

        sendQueueTicker = sendQueueTicker + elapsed
        if sendQueueTicker >= SEND_QUEUE_INTERVAL then
            sendQueueTicker = 0
            self:processSendQueue()
        end

        -- Dentro de masmorras/raides, pausa rotinas pesadas em lote (retransmissão, sync completo, grupos/LFG)
        if not inInstance then
            if self._bulkSyncJob and not self._bulkSyncJob.done then
                bulkSyncTicker = bulkSyncTicker + elapsed
                if bulkSyncTicker >= 0.4 then
                    bulkSyncTicker = 0
                    self:processBulkSyncStep()
                end
            end

            retransmitTicker = retransmitTicker + elapsed
            if retransmitTicker >= RETRANSMIT_INTERVAL then
                retransmitTicker = 0
                self:processRetransmission()
            end

            -- Sincronização periódica de LFG (A cada 3 minutos via P2P com supressão de duplicatas)
            lfgSyncTicker = lfgSyncTicker + elapsed
            if lfgSyncTicker >= LFG_SYNC_INTERVAL then
                lfgSyncTicker = 0
                pcall(function() self:syncActiveLFGCards(true) end)
            end

            -- Sincronização periódica de Grupos Criados (A cada 1 hora)
            groupsSyncTicker = groupsSyncTicker + elapsed
            if groupsSyncTicker >= GROUPS_SYNC_INTERVAL then
                groupsSyncTicker = 0
                pcall(function() self:broadcastAllGroups(true) end)
            end

            if self._deferredPeerSyncs and next(self._deferredPeerSyncs) ~= nil then
                deferredSyncTicker = deferredSyncTicker + elapsed
                if deferredSyncTicker >= 2.0 then
                    deferredSyncTicker = 0
                    local k, peerName = next(self._deferredPeerSyncs)
                    if k then
                        self._deferredPeerSyncs[k] = nil
                        self:onPeerLoggedIn(peerName)
                    end
                end
            end
        end

        cleanupTicker = cleanupTicker + elapsed
        if cleanupTicker >= 60.0 then
            cleanupTicker = 0
            -- Limpeza periódica de memória para economizar RAM em sessões longas e masmorras
            local now = GetTime and GetTime() or 0
            for id, t in pairs(self._processedUpdateIds) do
                if (now - t) > 120.0 then
                    self._processedUpdateIds[id] = nil
                end
            end
            if self._lastCounterBroadcast then
                for k, t in pairs(self._lastCounterBroadcast) do
                    if (now - t) > 120.0 then
                        self._lastCounterBroadcast[k] = nil
                    end
                end
            end
            if self._recentLFGSeen then
                for k, v in pairs(self._recentLFGSeen) do
                    local ts = type(v) == "table" and (v.time or 0) or (tonumber(v) or 0)
                    if (now - ts) > 1800.0 then
                        self._recentLFGSeen[k] = nil
                    end
                end
            end
            local staleOutbox = nil
            for id, u in pairs(self._pendingOutbox) do
                if u.createdAt and u.createdAt > 0 and (now - u.createdAt) > 180.0 then
                    staleOutbox = staleOutbox or {}
                    table.insert(staleOutbox, id)
                end
            end
            if staleOutbox then
                for _, id in ipairs(staleOutbox) do
                    self:_removeOutboxEntry(id)
                end
            end
        end
    end)

    self._eventFrame = frame
end

--- Processa a fila de retransmissão em segundo plano.
--- O emissor sempre continua enviando até que todos os pares recebam.
--- Quando todos tiverem recebido, o item é removido e não é mais transmitido.
function SyncService:processRetransmission()
    -- Se a outbox estiver vazia, retorna imediatamente sem alocar tabelas
    if next(self._pendingOutbox) == nil then
        return
    end

    local activePeers = self:getActivePeers()
    local hasActivePeers = (#activePeers > 0)
    if not hasActivePeers then
        -- Sem pares ativos online: aguarda conexão de algum colega para retransmitir
        return
    end

    local now = GetTime and GetTime() or 0
    local toRemove = nil
    local sentThisPass = 0
    local MAX_RETRANSMITS_PER_PASS = 10

    for updateId, update in pairs(self._pendingOutbox) do
        -- Verifica se todos os pares ativos já confirmaram (reutilizando a lista de peers)
        if self:isUpdateFullyAcknowledged(update, activePeers) then
            toRemove = toRemove or {}
            table.insert(toRemove, updateId)
        else
            -- Retransmite se passou tempo suficiente desde o último envio
            if (now - (update.lastSent or 0)) >= RETRANSMIT_INTERVAL then
                if (update.sendCount or 0) < MAX_RETRANSMIT_ATTEMPTS then
                    if sentThisPass < MAX_RETRANSMITS_PER_PASS then
                        self:sendUpdatePacket(update, false)
                        sentThisPass = sentThisPass + 1
                    end
                else
                    -- Proteção após limite máximo de tentativas
                    toRemove = toRemove or {}
                    table.insert(toRemove, updateId)
                end
            end
        end
    end

    if toRemove then
        for _, id in ipairs(toRemove) do
            self:_removeOutboxEntry(id)
        end
    end
end
