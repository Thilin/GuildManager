---@class SyncService
--- Serviço de sincronização peer-to-peer em tempo real para os dados customizados de cada membro da guilda
--- (Entrada, Aniversário, Alts Vinculados e Recrutador).
--- Transmite via canal de guilda (GUILD) e canais do Addon usando o protocolo de confirmação (ACK).
--- O emissor retransmite os dados até que todos os pares online com o Addon confirmem o recebimento.
--- Sincroniza automaticamente quando um membro da guilda que usa o Addon é identificado ao logar,
--- e permite forçar a sincronização manualmente a qualquer momento.
SyncService = {}
SyncService.__index = SyncService

local _nativeIsSecretValue = _G.issecretvalue or issecretvalue

local function compareEmpty(v)
    return v == ""
end

--- Verifica com segurança se um valor é um "Secret Value" (WoW 11.0+ / 12.0+ / Classic Beta)
---@param val any
---@return boolean
local function isSecretValue(val)
    if val == nil then
        return false
    end
    local isSecret = _nativeIsSecretValue or _G.issecretvalue
    if isSecret then
        _nativeIsSecretValue = isSecret
        return isSecret(val) == true
    end
    local ok = pcall(compareEmpty, val)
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

--- Sanitiza texto removendo quebras de linha, tabs, pipes e separadores (~) para envio seguro no canal Addon.
local function sanitizeAddonText(str)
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
local QUEUE_BACKPRESSURE_LIMIT = 30   -- Limite de backpressure: pausa bulk sync e retransmissão até a fila esvaziar abaixo deste patamar
local BULK_SYNC_BATCH_SIZE = 4        -- Quantidade de membros processados por tick durante sync completo (zero travamento de frame)
local LFG_SYNC_INTERVAL = 3 * 60      -- Transmissão periódica de cards de LFG ativos (3 minutos = 180s)
local GROUPS_SYNC_INTERVAL = 3 * 60   -- Sincronização periódica P2P de grupos criados (3 minutos = 180s)

local function canSendAddonMessageNow()
    if InCombatLockdown and InCombatLockdown() then return false end
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
        return false
    end
    return true
end

local deferredRawAddonSends = {}
local deferredRawHead = 1
local deferredRawTail = 0
local deferredRawFlushScheduled = false

local function flushDeferredRawAddonSends()
    if deferredRawHead > deferredRawTail then
        deferredRawHead = 1
        deferredRawTail = 0
        return
    end
    if not canSendAddonMessageNow() then
        if not deferredRawFlushScheduled and C_Timer and C_Timer.After then
            deferredRawFlushScheduled = true
            C_Timer.After(2.0, function()
                deferredRawFlushScheduled = false
                flushDeferredRawAddonSends()
            end)
        end
        return
    end
    local sent = 0
    while deferredRawHead <= deferredRawTail and sent < 8 do
        if not canSendAddonMessageNow() then break end
        local item = deferredRawAddonSends[deferredRawHead]
        deferredRawAddonSends[deferredRawHead] = nil
        deferredRawHead = deferredRawHead + 1
        if item then
            if _G.ChatThrottleLib and _G.ChatThrottleLib.SendAddonMessage then
                pcall(_G.ChatThrottleLib.SendAddonMessage, _G.ChatThrottleLib, item[5], item[1], item[2], item[3], item[4])
            else
                local Send = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or _G.SendAddonMessage
                if Send then
                    if item[4] then
                        pcall(Send, item[1], item[2], item[3], item[4])
                    else
                        pcall(Send, item[1], item[2], item[3])
                    end
                end
            end
            sent = sent + 1
        end
    end
    if deferredRawHead > deferredRawTail then
        deferredRawAddonSends = {}
        deferredRawHead = 1
        deferredRawTail = 0
    elseif not deferredRawFlushScheduled and C_Timer and C_Timer.After then
        deferredRawFlushScheduled = true
        C_Timer.After(0.4, function()
            deferredRawFlushScheduled = false
            flushDeferredRawAddonSends()
        end)
    end
end

--- Envia mensagem de addon com suporte a ChatThrottleLib e blindagem total contra InCombatLockdown / InChatMessagingLockdown
local function safeSendAddonMessage(prefix, text, channel, target, prio)
    if not prefix or not text or not channel then return end
    prio = prio or "NORMAL"
    if not canSendAddonMessageNow() then
        local count = deferredRawTail - deferredRawHead + 1
        if count >= 60 then
            deferredRawAddonSends[deferredRawHead] = nil
            deferredRawHead = deferredRawHead + 1
        end
        deferredRawTail = deferredRawTail + 1
        deferredRawAddonSends[deferredRawTail] = { prefix, text, channel, target, prio }
        if not deferredRawFlushScheduled and C_Timer and C_Timer.After then
            deferredRawFlushScheduled = true
            C_Timer.After(2.0, function()
                deferredRawFlushScheduled = false
                flushDeferredRawAddonSends()
            end)
        end
        return
    end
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
    instance._deferredLeaderConflicts = {}
    instance._combatDeferredAddonMsgs = {}
    instance._combatDeferredHead = 1
    instance._combatDeferredTail = 0
    instance._combatFlushScheduled = false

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

    -- Controle P2P e remontagem de chunks de Grupos
    instance._recentGroupSeen = {}
    instance._lastGroupReqSent = 0
    instance._groupP2PResponseScheduled = false
    instance._incomingGroupChunks = {}
    instance._partyGroupAddPrompted = {}
    instance._syncChatFrame = nil
    instance._previousGroupMembers = nil

    return instance
end

--- Limpa todo o estado de sessão específico da guilda (fila de envio, outbox, peers, assinaturas e jobs)
--- ao trocar de guilda ou sair da guilda, impedindo que pacotes da Guilda A sejam transmitidos na Guilda B.
function SyncService:resetGuildState()
    self._peers = {}
    self._lastLoginDetected = {}
    self._pendingOutbox = {}
    self._outboxByCustomMember = {}
    self._outboxByProfKey = {}
    self._outboxCount = 0
    self._lastCounterBroadcast = {}
    self._cachedGuildLeaderLower = nil
    self._cachedGuildLeaderTime = 0
    self._bulkSyncJob = nil
    self._sendQueue = {}
    self._queueHead = 1
    self._queueTail = 0
    self._processedUpdateIds = {}
    self._lastMemberSignatures = {}
    self._lastProfSignatures = {}
    self._resolvedLeaderRoleConflicts = {}
    self._deferredLeaderConflicts = {}
    self._combatDeferredAddonMsgs = {}
    self._combatDeferredHead = 1
    self._combatDeferredTail = 0
    self._combatFlushScheduled = false
    self._deferredPeerSyncs = {}
    self._lastFullSyncWithPeer = {}
    self._notifiedGroupIds = {}
    self._notifiedLFGIds = {}
    self._recentLFGSeen = {}
    self._recentGroupSeen = {}
    self._incomingGroupChunks = {}
    self._recentRewardSeen = {}
    self._incomingRewardChunks = {}
    self._incomingProfTimestamps = {}
    self._lastOrderSeenBroadcastAt = {}
    self._lastOrderSeenCount = 0
    self._orderReqResponseScheduled = false
    self._lastOrderReqAnsweredAt = 0
    self._lastUserPingSent = {}
    self._partyGroupAddPrompted = {}
    self._lfgP2PResponseScheduled = false
    self._groupP2PResponseScheduled = false
    self._rewardP2PResponseScheduled = false
    self._dungeonP2PResponseScheduled = false
    self._gbP2PResponseScheduled = false
    self._gqP2PResponseScheduled = false
    self._gbStreamToken = (self._gbStreamToken or 0) + 1
    self._lastSeenGbHdrTs = 0
    self._lastSeenGbHdrMono = 0
    self._incomingGbSlots = {}
    self._incomingGbItemLogs = {}
    self._incomingGbMoneyLogs = {}
    self._recentDungeonSeen = {}
    self._recentGuildQuestSeen = {}
    self._backfilledGuildKey = nil
    deferredRawAddonSends = {}
    deferredRawHead = 1
    deferredRawTail = 0
    deferredRawFlushScheduled = false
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
    self:flushDeferredLeaderConflicts()
end

--- Enfileira um conflito para decisão do Líder: exibe imediatamente fora de combate ou
--- guarda em memória para exibição após PLAYER_REGEN_ENABLED (nunca concatena campos em combate).
---@param conflict table
function SyncService:enqueueLeaderConflict(conflict)
    if type(conflict) ~= "table" then return end
    local inCombat = (InCombatLockdown and InCombatLockdown()) or false
    if not inCombat and self._syncConflictView and self._syncConflictView.enqueueConflict then
        self._syncConflictView:enqueueConflict(conflict)
        return
    end

    self._deferredLeaderConflicts = self._deferredLeaderConflicts or {}
    local mLower = tostring(conflict.memberName or ""):lower()
    local fKey = tostring(conflict.fieldKey or "")
    for _, queued in ipairs(self._deferredLeaderConflicts) do
        if tostring(queued.memberName or ""):lower() == mLower and tostring(queued.fieldKey or "") == fKey then
            queued.oldValue = conflict.oldValue
            queued.newValue = conflict.newValue
            queued.rawNewValue = conflict.rawNewValue
            queued.sender = conflict.sender
            queued.timestamp = conflict.timestamp
            queued.member = conflict.member
            return
        end
    end
    if #self._deferredLeaderConflicts < 50 then
        table.insert(self._deferredLeaderConflicts, conflict)
    end
end

--- Entrega ao SyncConflictView quaisquer conflitos acumulados enquanto o Líder estava em combate.
function SyncService:flushDeferredLeaderConflicts()
    if InCombatLockdown and InCombatLockdown() then return end
    if not self._syncConflictView or not self._syncConflictView.enqueueConflict then return end
    if not self._deferredLeaderConflicts or #self._deferredLeaderConflicts == 0 then return end

    local pending = self._deferredLeaderConflicts
    self._deferredLeaderConflicts = {}
    for _, conflict in ipairs(pending) do
        self._syncConflictView:enqueueConflict(conflict)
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
            self._memberService:saveMember(member, false)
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
            self._memberService:saveMember(member, false)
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
            self._memberService:saveMember(member, false)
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

    if InCombatLockdown and InCombatLockdown() then
        return (self._cachedGuildLeaderLower ~= nil and self._cachedGuildLeaderLower == sClean)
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



--- Verifica com precisão se o nome informado pertence ao próprio jogador local,
--- validando obrigatoriamente nome e sobrenome para evitar colisão com homônimos.
---@param sender string|nil
---@param rawFullName string|nil
---@return boolean
function SyncService:isSelf(sender, rawFullName)
    if not sender or sender == "" then return true end
    if self._locationService and self._locationService.isSelf then
        return self._locationService:isSelf(sender, rawFullName)
    end
    if UnitIsUnit and UnitIsUnit(sender, "player") then return true end

    local myName = self._myPlayerName
    if not myName and UnitName then
        myName = UnitName("player")
        self._myPlayerName = myName
    end
    local myFullName = (self._memberService and self._memberService.resolvePlayerFullName and self._memberService:resolvePlayerFullName(true))
        or self._myFullName or myName or ""

    local sClean = cleanName(sender):lower()
    local mClean = cleanName(myName or ""):lower()
    local mfClean = cleanName(myFullName):lower()

    if rawFullName and rawFullName ~= "" then
        local rClean = cleanName(rawFullName):lower()
        if rClean ~= "" and mfClean ~= "" then
            if rClean:find("%s") and mfClean:find("%s") then
                return rClean == mfClean
            elseif rClean == mfClean then
                return true
            end
        end
    end

    if mfClean ~= "" and mfClean:find("%s") and sClean:find("%s") then
        return sClean == mfClean
    end
    if mfClean ~= "" and sClean == mfClean then
        return true
    end
    if mClean ~= "" and not sClean:find("%s") and not mfClean:find("%s") and sClean == mClean then
        return true
    end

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
---@param skipLocationTouch boolean|nil
function SyncService:touchPeer(peerName, skipLocationTouch)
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

    -- Notifica o LocationService imediatamente para registrar que este membro é usuário ativo do AddOn
    -- (pula quando já veio de listener do próprio LocationService para eliminar eco circular)
    if not skipLocationTouch and self._locationService and self._locationService.touchPeer then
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
    if self:getSendQueueSize() >= QUEUE_BACKPRESSURE_LIMIT then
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
                        if job.force then
                            existingUpdate.acknowledgedPeers = {}
                        else
                            for pLow in pairs(job.peers) do
                                existingUpdate.acknowledgedPeers[pLow] = nil
                            end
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
                                if job.force then
                                    existingProfUpdate.acknowledgedPeers = {}
                                else
                                    for pLow in pairs(job.peers) do
                                        existingProfUpdate.acknowledgedPeers[pLow] = nil
                                    end
                                end
                                self:sendUpdatePacket(existingProfUpdate, false)
                            else
                                self:broadcastMemberProfessions(m, profKey, true, true)
                            end
                        end
                    end
                end
                -- 3. Rewards (Ganhos e Despesas) do membro (apenas Mains; receptores propagam para toda a família de Alts)
                if m.getRewards and m.getRewardsTimestamp and (not m.isMain or m:isMain() ~= false) then
                    local rTs = m:getRewardsTimestamp() or 0
                    local rMap = m:getRewards()
                    if rTs > 0 or (type(rMap) == "table" and next(rMap) ~= nil) then
                        self:broadcastMemberRewards(m, false)
                    end
                end
            end
        end

        job.index = endIdx + 1
        if job.index > total then
            job.phase = "META"
            job.metaStep = 1
        end
    elseif job.phase == "META" then
        -- Executa a fase META em etapas escalonadas respeitando QUEUE_BACKPRESSURE_LIMIT
        -- para jamais estourar MAX_QUEUE_SIZE (250) durante /gmsync
        if self:getSendQueueSize() >= QUEUE_BACKPRESSURE_LIMIT then
            return
        end
        local suppressSec = job.force and 0 or 45
        local step = job.metaStep or 1

        if step == 1 then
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
            job.metaStep = 2
            return
        elseif step == 2 then
            pcall(function()
                self:broadcastKnownRewardsP2P(true, suppressSec)
            end)
            job.metaStep = 3
            return
        elseif step == 3 then
            pcall(function()
                self:broadcastKnownGroupsP2P(true, suppressSec)
            end)
            job.metaStep = 4
            return
        elseif step == 4 then
            pcall(function()
                if job.force and self.broadcastAllLFGCards then
                    self:broadcastAllLFGCards()
                else
                    self:broadcastKnownLFGCardsP2P(true, suppressSec)
                end
            end)
            if job.force then
                job.metaStep = 5
                return
            end
        elseif step == 5 then
            pcall(function()
                self:broadcastKnownDungeonRunsP2P(true, 0)
            end)
            job.metaStep = 6
            return
        elseif step == 6 then
            pcall(function()
                if _G.GM and _G.GM.guildBankService and _G.GM.guildBankService.getSnapshot then
                    local gbSnap = _G.GM.guildBankService:getSnapshot()
                    if gbSnap and (tonumber(gbSnap.updatedAt) or 0) > 0 then
                        self:broadcastGuildBankSnapshot(gbSnap)
                    end
                end
            end)
            job.metaStep = 7
            return
        elseif step == 7 then
            pcall(function()
                self:broadcastKnownGuildQuestsP2P(true, 0)
            end)
        end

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

--- Retorna a quantidade atual de pacotes aguardando na fila compassada de envio.
---@return number
function SyncService:getSendQueueSize()
    local head = self._queueHead or 1
    local tail = self._queueTail or 0
    if head > tail then
        return 0
    end
    return tail - head + 1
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
            self._memberService:saveMember(member, false)
        end
    end

    local randomSuffix = math.random(1000, 9999)
    local safeIdName = truncateUtf8Bytes(sanitizeAddonText(memberName), 28)
    local updateId = string.format("%s_%d_%d", safeIdName, memberTimestamp, randomSuffix)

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

    local safeId = truncateUtf8Bytes(sanitizeAddonText(tostring(updateData.updateId or "")), 48)
    local safeMember = truncateUtf8Bytes(sanitizeAddonText(tostring(updateData.memberName or "")), 40)
    local safeDateJoin = truncateUtf8Bytes(sanitizeAddonText(tostring(updateData.dateJoin or "")), 16)
    local safeBirthday = truncateUtf8Bytes(sanitizeAddonText(tostring(updateData.birthday or "")), 16)
    local safeRecruiter = truncateUtf8Bytes(sanitizeAddonText(tostring(updateData.recruiter or "")), 36)
    local safeIsMain = updateData.isMain and "1" or "0"
    local safeTs = tostring(tonumber(updateData.timestamp) or 0)
    local safeRole = truncateUtf8Bytes(sanitizeAddonText(tostring(updateData.role or "")), 12)

    local rawAlts = sanitizeAddonText(tostring(updateData.altsCsv or ""))
    local baseNoAlts = string.format("DATA~%s~%s~%s~%s~%s~~%s~%s~%s",
        safeId, safeMember, safeDateJoin, safeBirthday, safeRecruiter, safeIsMain, safeTs, safeRole)
    local maxAltsBytes = math.max(0, 250 - #baseNoAlts)
    local safeAlts = rawAlts
    if #safeAlts > maxAltsBytes then
        if maxAltsBytes <= 0 then
            safeAlts = ""
        else
            local kept = {}
            local used = 0
            for alt in rawAlts:gmatch("[^,]+") do
                local trimmedAlt = alt:match("^%s*(.-)%s*$") or ""
                if trimmedAlt ~= "" then
                    local addLen = (#kept > 0 and 1 or 0) + #trimmedAlt
                    if used + addLen <= maxAltsBytes then
                        kept[#kept + 1] = trimmedAlt
                        used = used + addLen
                    else
                        break
                    end
                end
            end
            safeAlts = (#kept > 0) and table.concat(kept, ",") or truncateUtf8Bytes(rawAlts, maxAltsBytes)
        end
    end

    local payload = string.format("DATA~%s~%s~%s~%s~%s~%s~%s~%s~%s",
        safeId, safeMember, safeDateJoin, safeBirthday, safeRecruiter, safeAlts, safeIsMain, safeTs, safeRole)
    if #payload > 250 then
        payload = truncateUtf8Bytes(payload, 250)
    end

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
--- Processa em pequenos lotes pós-combate os pacotes GM_SYNC recebidos enquanto o jogador estava em combate.
---@param priorityOnly boolean|nil @Se true (dentro de instância), drena apenas DG_KILL e GQ_DONE
function SyncService:flushCombatDeferredAddonMessages(priorityOnly)
    if self._combatFlushScheduled then return end
    if not self._combatDeferredAddonMsgs or (self._combatDeferredHead or 1) > (self._combatDeferredTail or 0) then
        return
    end
    if InCombatLockdown and InCombatLockdown() then return end
    if not priorityOnly and IsInInstance and IsInInstance() then return end

    local function processBatch()
        self._combatFlushScheduled = false
        if InCombatLockdown and InCombatLockdown() then return end
        local inInst = (IsInInstance and IsInInstance()) or false
        if not priorityOnly and inInst then return end
        local q = self._combatDeferredAddonMsgs
        if not q then return end

        local processed = 0
        while (self._combatDeferredHead or 1) <= (self._combatDeferredTail or 0) and processed < 6 do
            local idx = self._combatDeferredHead
            local item = q[idx]
            q[idx] = nil
            self._combatDeferredHead = idx + 1
            if item then
                local msg = item[2]
                local isPrio = (type(msg) == "string") and ((msg:find("^DG_KILL~") ~= nil) or (msg:find("^GQ_DONE~") ~= nil))
                if (not priorityOnly and not inInst) or isPrio then
                    pcall(self.onAddonMessage, self, item[1], item[2], item[3], item[4], true)
                    processed = processed + 1
                end
            end
        end

        if (self._combatDeferredHead or 1) > (self._combatDeferredTail or 0) then
            self._combatDeferredAddonMsgs = {}
            self._combatDeferredHead = 1
            self._combatDeferredTail = 0
        elseif C_Timer and C_Timer.After then
            self._combatFlushScheduled = true
            C_Timer.After(0.20, processBatch)
        end
    end

    if C_Timer and C_Timer.After then
        self._combatFlushScheduled = true
        C_Timer.After(priorityOnly and 1.0 or 3.0, processBatch)
    else
        processBatch()
    end
end

---@param channel string
---@param sender string
---@param isFlushed boolean|nil
function SyncService:onAddonMessage(prefix, message, channel, sender, isFlushed)
    if not prefix or isSecretValue(prefix) then
        return
    end
    if prefix ~= SYNC_PREFIX and prefix ~= "GM_POS" and prefix ~= "AJ_POS" then
        return
    end
    if not isFlushed then
        local inCombat = (InCombatLockdown and InCombatLockdown()) or false
        local inInstance = (IsInInstance and IsInInstance()) or false
        if inCombat or inInstance then
            if prefix ~= SYNC_PREFIX then
                return
            end
            if not message or isSecretValue(message) or (sender and isSecretValue(sender)) then
                return
            end
            if type(message) ~= "string" or not sender or sender == "" then return end

            -- Dentro de masmorras/raides: processa em tempo real APENAS DG_KILL e GQ_DONE (quando fora de combate)
            -- e hiberna o restante do tráfego GM_SYNC da guilda (sem acumular fila nem disparar SYNC_REQ ao sair).
            local isDungeonPriority = (message:find("^DG_KILL~") ~= nil) or (message:find("^GQ_DONE~") ~= nil)
            if inInstance and not inCombat and isDungeonPriority then
                -- Segue para processamento imediato
            elseif inInstance and not isDungeonPriority then
                return
            else
                -- Em combate (mundo aberto ou DG_KILL/GQ_DONE recebido durante combate): enfileira para drenar suavemente depois
                local q = self._combatDeferredAddonMsgs
                if not q then
                    q = {}
                    self._combatDeferredAddonMsgs = q
                    self._combatDeferredHead = 1
                    self._combatDeferredTail = 0
                end
                local count = (self._combatDeferredTail or 0) - (self._combatDeferredHead or 1) + 1
                if count < 250 then
                    self._combatDeferredTail = (self._combatDeferredTail or 0) + 1
                    q[self._combatDeferredTail] = { prefix, message, channel, sender }
                end
                return
            end
        end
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
    if _G.GM and _G.GM.activityService and _G.GM.activityService.recordAddonActive then
        _G.GM.activityService:recordAddonActive(senderClean)
    end

    local tag, arg1, arg2, arg3, arg4, arg5, arg6, arg7, arg8, arg9, arg10, arg11 = strsplit("~", message)

    -- =========================================================================
    -- RECEBIMENTO DE ANÚNCIO DE LOGIN / HELLO
    -- =========================================================================
    if tag == "LOGIN" or tag == "HELLO" then
        if _G.GM and _G.GM.activityService and _G.GM.activityService.recordAddonActive then
            local loginName = (arg1 and arg1 ~= "" and cleanName(arg1)) or senderClean
            _G.GM.activityService:recordAddonActive(loginName, arg2)
        end
        return

    -- =========================================================================
    -- VERIFICAÇÃO DIRECIONADA DE USO DO ADDON (PING_USER / PONG_USER)
    -- =========================================================================
    elseif tag == "PING_USER" then
        local targetLower = (arg1 or ""):lower():match("^%s*(.-)%s*$") or ""
        if targetLower == "" then return end

        local myBase = cleanName(self._myPlayerName or (UnitName and UnitName("player")) or ""):lower()
        local myFull = ""
        if self._memberService and self._memberService.resolvePlayerFullName then
            myFull = cleanName(self._memberService:resolvePlayerFullName() or ""):lower()
        end
        local isTargetMe = (myFull ~= "" and targetLower == myFull)
            or (myBase ~= "" and targetLower == myBase)
            or (myFull ~= "" and not targetLower:find("%s") and (myFull:match("^(%S+)") or "") == targetLower)

        if isTargetMe and IsInGuild and IsInGuild() then
            local myDisplay = (self._memberService and self._memberService.resolvePlayerFullName and self._memberService:resolvePlayerFullName())
                or self._myPlayerName or (UnitName and UnitName("player")) or ""
            local myVer = (_G.GM and _G.GM.locationService and _G.GM.locationService.getLocalAddonVersion and _G.GM.locationService:getLocalAddonVersion()) or ""
            local safeDisp = tostring(myDisplay):gsub("[\r\n\t~|]+", " ")
            local safeVer = tostring(myVer):gsub("[\r\n\t~|%s]+", "")
            local pong = string.format("PONG_USER~%s~%s", safeDisp, safeVer)
            safeSendAddonMessage(SYNC_PREFIX, pong, "GUILD", nil, "NORMAL")
        end
        return

    elseif tag == "PONG_USER" then
        local respName = (arg1 and arg1 ~= "" and cleanName(arg1)) or senderClean
        local respVer = (arg2 and arg2 ~= "") and arg2 or nil
        if _G.GM and _G.GM.activityService and _G.GM.activityService.recordAddonActive then
            _G.GM.activityService:recordAddonActive(respName, respVer)
        end
        if _G.GM and _G.GM.locationService and _G.GM.locationService.touchPeer then
            _G.GM.locationService:touchPeer(senderClean, respVer and { addonVersion = respVer } or nil)
        end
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

        -- Verifica se o pacote traz um conflito de Role contra um valor já definido no banco do Líder
        local currentLocalRole = (member and member.getRole and member:getRole()) or ""
        local roleUpper = tostring(role or ""):upper()
        local currentLocalRoleUpper = tostring(currentLocalRole or ""):upper()
        local hasIncomingRoleChangeForLeader = false
        if isLocalLeader and roleUpper ~= "" and currentLocalRoleUpper ~= "" and roleUpper ~= currentLocalRoleUpper then
            local conflictKey = mClean:lower() .. "~" .. roleUpper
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
        local hasPendingLeaderConflict = false

        -- Regra 4: Proteção do Banco de Dados do Líder da Guilda
        -- Em nenhuma hipótese as informações sincronizadas devem substituir diretamente as informações
        -- registradas no banco de dados do líder da guilda. Se conflitarem, exibe diálogo para decisão
        -- (ou enfileira em memória para exibição após PLAYER_REGEN_ENABLED caso esteja em combate).
        if isLocalLeader and member then
            local curL = (_G.GM and _G.GM.L) or _G.L or L

            -- Verificação de Conflito em Função (Role)
            local currentRole = (member.getRole and member:getRole()) or ""
            local curRoleUpper = tostring(currentRole):upper()
            local incRoleUpper = tostring(role or ""):upper()
            if curRoleUpper ~= "" and incRoleUpper ~= "" and incRoleUpper ~= curRoleUpper then
                local conflictKey = mClean:lower() .. "~" .. incRoleUpper
                local lastResolvedTs = self._resolvedLeaderRoleConflicts and self._resolvedLeaderRoleConflicts[conflictKey]
                if not lastResolvedTs or appliedTimestamp > lastResolvedTs then
                    hasPendingLeaderConflict = true
                    local function formatRoleDisp(rTok)
                        if rTok == "TANK" then return curL["ROLE_TANK"] or "Tank" end
                        if rTok == "HEALER" then return curL["ROLE_HEALER"] or "Healer" end
                        if rTok == "DPS" then return curL["ROLE_DPS"] or "DPS" end
                        return rTok
                    end
                    self:enqueueLeaderConflict({
                        memberName = mClean,
                        sender = senderClean,
                        fieldKey = "role",
                        fieldName = curL["SYNC_CONFLICT_FIELD_ROLE"] or "Função (Role)",
                        oldValue = formatRoleDisp(curRoleUpper),
                        newValue = formatRoleDisp(incRoleUpper),
                        rawNewValue = incRoleUpper,
                        timestamp = appliedTimestamp,
                        member = member,
                    })
                end
                -- Mantém o valor local do Líder inalterado até decisão (e protege contra reenvios antigos)
                role = currentRole
            end

            -- Verificação de Conflito em Aniversário
            local currentBday = member:getBirthday() or ""
            if currentBday ~= "" and birthday ~= "" and birthday ~= currentBday then
                hasPendingLeaderConflict = true
                self:enqueueLeaderConflict({
                    memberName = mClean,
                    sender = senderClean,
                    fieldKey = "birthday",
                    fieldName = curL["SYNC_CONFLICT_FIELD_BDAY"] or "Data de Aniversário",
                    oldValue = currentBday,
                    newValue = birthday,
                    timestamp = appliedTimestamp,
                    member = member,
                })
                -- Mantém o valor atual inalterado até a decisão do Líder (nunca concatena em combate)
                birthday = currentBday
            end

            -- Verificação de Conflito em Recrutador
            local currentRec = member:getRecruiter() or ""
            if currentRec ~= "" and recruiter ~= "" and recruiter ~= currentRec then
                hasPendingLeaderConflict = true
                self:enqueueLeaderConflict({
                    memberName = mClean,
                    sender = senderClean,
                    fieldKey = "recruiter",
                    fieldName = curL["SYNC_CONFLICT_FIELD_REC"] or "Recrutador",
                    oldValue = currentRec,
                    newValue = recruiter,
                    timestamp = appliedTimestamp,
                    member = member,
                })
                -- Mantém o valor atual inalterado até a decisão do Líder (nunca concatena em combate)
                recruiter = currentRec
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

        local newDateJoin = member:getDateJoin() or ""
        local newBday = member:getBirthday() or ""
        local newRec = member:getRecruiter() or ""
        local newAltsCsv = table.concat(member:getAlts() or {}, ",")
        local newIsMain = (member:isMain() ~= false)
        local effectiveRole = (member.getRole and member:getRole()) or ""
        local dataChanged = wasNewMember
            or (newDateJoin ~= prevDateJoin)
            or (newBday ~= prevBday)
            or (newRec ~= prevRec)
            or (effectiveRole ~= prevRole)
            or (newAltsCsv ~= prevAltsCsv)
            or (newIsMain ~= prevIsMain)
        local agendaDataChanged = wasNewMember or (newDateJoin ~= prevDateJoin) or (newBday ~= prevBday)

        if not hasPendingLeaderConflict and member.setCustomDataTimestamp then
            member:setCustomDataTimestamp(appliedTimestamp)
        end

        -- Atualiza a assinatura local com os valores efetivos do membro (evita zerar dateJoin/altsCsv de não-líder)
        if not hasPendingLeaderConflict then
            self._lastMemberSignatures[mClean:lower()] = makeDataSignature(newDateJoin, newBday, newRec, newAltsCsv, newIsMain, effectiveRole)
        end

        if dataChanged then
            -- Persiste no banco de dados local com normalização e sem retransmissão circular
            if self._memberService then
                self._memberService:saveMember(member, false)

                -- Mantém a reciprocidade da família de alts se houver lista (skipSync = true evita flood)
                if senderIsLeader and #altsList > 0 and self._memberService.syncAltFamily then
                    local familyNames = { mClean }
                    for _, aName in ipairs(altsList) do
                        table.insert(familyNames, aName)
                    end
                    local mainName = newIsMain and mClean or altsList[1]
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
        if arg1 and (arg1:find("^PROF_") or arg1:find("^P_")) then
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

        if not pName or pName == "" or not profKey or pName:find("^P_.-_%d+_%d+$") then return end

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
        if totalChunks > 0 and updateId and updateId ~= "" then
            self._incomingProfTimestamps = self._incomingProfTimestamps or {}
            self._incomingProfTimestamps[updateId] = {
                ts = appliedTs,
                createdAt = (GetTime and GetTime()) or 0,
            }
        end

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
            self._memberService:saveMember(member, false)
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
        if arg1 and (arg1:find("^PROF_") or arg1:find("^P_")) then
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

        if not pName or pName == "" or not profKey or idsCsv == "" or pName:find("^P_.-_%d+_%d+$") then return end

        local mClean = cleanName(pName)
        local member = self._memberService and self._memberService:getMember(mClean)
        if not member then
            member = Member:new({ name = mClean, isInGuild = true })
        end

        local existingProf = member.getProfession and member:getProfession(profKey)
        local preservedTs = (self._incomingProfTimestamps and self._incomingProfTimestamps[updateId] and self._incomingProfTimestamps[updateId].ts)
            or (existingProf and existingProf.updatedAt)
            or 0

        for rId in string.gmatch(idsCsv, "([^,]+)") do
            local num = tonumber(rId)
            member:addRecipe(profKey, num or rId, true)
        end

        -- Garante que o updatedAt original vindo do PROF_SUM seja preservado intacto (sem ping-pong LWW)
        if preservedTs and preservedTs > 0 then
            local pNow = member.getProfession and member:getProfession(profKey)
            if pNow and (not pNow.updatedAt or pNow.updatedAt == 0) then
                pNow.updatedAt = preservedTs
            end
        end

        -- Quando o último chunk chega (ou único), salva, atualiza views e envia ACK
        if chunkIdx >= totalChunks then
            if self._incomingProfTimestamps then
                self._incomingProfTimestamps[updateId] = nil
            end
            if self._memberService then
                self._memberService:saveMember(member, false)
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

        -- Registra recebimento de ORDER para supressão anti-duplicata durante janela de jitter de ORDER_REQ
        self._lastOrderSeenBroadcastAt = self._lastOrderSeenBroadcastAt or {}
        self._lastOrderSeenCount = (self._lastOrderSeenCount or 0) + 1
        if self._lastOrderSeenCount > 200 then
            self._lastOrderSeenBroadcastAt = {}
            self._lastOrderSeenCount = 1
        end
        self._lastOrderSeenBroadcastAt[orderId] = {
            seenAt = (GetTime and GetTime()) or 0,
            updatedAt = updatedAt,
        }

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
                    local soundId = (SOUNDKIT and SOUNDKIT.UI_GUILD_BANK_DEPOSIT_MONEY) or 8959
                    pcall(PlaySound, soundId)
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
        local now = (GetTime and GetTime()) or 0
        if self._orderReqResponseScheduled or (self._lastOrderReqAnsweredAt and (now - self._lastOrderReqAnsweredAt) < 10.0) then
            return
        end
        self._orderReqResponseScheduled = true
        local reqReceivedAt = now
        local jitter = 0.6 + (math.random(0, 30) / 10.0)
        local function dispatchOrdersReply()
            self._orderReqResponseScheduled = false
            if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                return
            end
            self._lastOrderReqAnsweredAt = (GetTime and GetTime()) or 0
            if _G.GM and _G.GM.craftOrderRepository and _G.GM.craftOrderRepository.findAll then
                local orders = _G.GM.craftOrderRepository:findAll()
                local seenMap = self._lastOrderSeenBroadcastAt
                for _, ord in ipairs(orders) do
                    if ord:getStatus() ~= "CANCELLED" then
                        local oid = ord:getId()
                        local seenInfo = seenMap and seenMap[oid]
                        local alreadyAnswered = seenInfo
                            and (seenInfo.seenAt or 0) >= reqReceivedAt
                            and (seenInfo.updatedAt or 0) >= (ord:getUpdatedAt() or 0)
                        if not alreadyAnswered then
                            self:broadcastCraftOrder(ord, "UPDATE", false)
                        end
                    end
                end
            end
        end
        if C_Timer and C_Timer.After then
            C_Timer.After(jitter, dispatchOrdersReply)
        else
            dispatchOrdersReply()
        end

    -- =========================================================================
    -- SOLICITAÇÃO E SINCRONIZAÇÃO P2P DE REWARDS (REW_REQ / REW_ITEM / REW_DEL / REW_MEM)
    -- =========================================================================
    elseif tag == "REW_REQ" then
        if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
            return
        end
        if not self._rewardP2PResponseScheduled then
            self._rewardP2PResponseScheduled = true
            local jitter = 0.5 + (math.random(0, 30) / 10.0)
            if C_Timer and C_Timer.After then
                C_Timer.After(jitter, function()
                    self._rewardP2PResponseScheduled = false
                    if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                        return
                    end
                    pcall(function() self:broadcastKnownRewardsP2P(true, 45) end)
                end)
            else
                self._rewardP2PResponseScheduled = false
                pcall(function() self:broadcastKnownRewardsP2P(true, 45) end)
            end
        end

    elseif tag == "REW_ITEM" then
        local rId = arg1
        local rType = arg2
        local rVal = tonumber(arg3) or 0
        local rUpdatedAt = tonumber(arg4) or getCurrentTimestamp()
        local rName = arg5 or ""
        local rDesc = arg6 or ""
        if not rId or rId == "" or rName == "" then return end

        local nowMono = (GetTime and GetTime()) or 0
        self._recentRewardSeen = self._recentRewardSeen or {}
        self._recentRewardSeen[rId] = nowMono

        if _G.GM and _G.GM.rewardService and _G.GM.rewardService.applySyncedItem then
            _G.GM.rewardService:applySyncedItem({
                id = rId,
                type = rType,
                value = rVal,
                updatedAt = rUpdatedAt,
                name = rName,
                description = rDesc,
            })
        end

    elseif tag == "REW_DEL" then
        local rId = arg1
        local delTs = tonumber(arg2) or getCurrentTimestamp()
        if not rId or rId == "" then return end

        local nowMono = (GetTime and GetTime()) or 0
        self._recentRewardSeen = self._recentRewardSeen or {}
        self._recentRewardSeen["DEL:" .. rId] = nowMono

        if _G.GM and _G.GM.rewardService and _G.GM.rewardService.applySyncedDelete then
            _G.GM.rewardService:applySyncedDelete(rId, delTs)
        end

    elseif tag == "REW_MEM" then
        local updateId = arg1
        local memberName = arg2
        local rTs = tonumber(arg3) or 0
        local chunkIdx = tonumber(arg4) or 1
        local totalChunks = tonumber(arg5) or 1
        local pairsCsv = arg6 or ""
        if not updateId or updateId == "" or not memberName or memberName == "" then return end

        local function parsePairsInto(targetMap, csv)
            if type(csv) ~= "string" or csv == "" then return end
            for entry in csv:gmatch("[^,]+") do
                local k, v = entry:match("^([^=]+)=(.+)$")
                if k and v then
                    local num = tonumber(v)
                    if num and num > 0 then
                        targetMap[k] = num
                    end
                end
            end
        end

        if totalChunks <= 1 then
            local rewardsMap = {}
            parsePairsInto(rewardsMap, pairsCsv)
            if _G.GM and _G.GM.rewardService and _G.GM.rewardService.applySyncedMemberRewards then
                _G.GM.rewardService:applySyncedMemberRewards(memberName, rewardsMap, rTs)
            end
        else
            self._incomingRewardChunks = self._incomingRewardChunks or {}
            local buf = self._incomingRewardChunks[updateId]
            if not buf then
                buf = {
                    memberName = memberName,
                    timestamp = rTs,
                    total = totalChunks,
                    received = {},
                    receivedCount = 0,
                    rewardsMap = {},
                    createdAt = (GetTime and GetTime()) or 0,
                }
                self._incomingRewardChunks[updateId] = buf
            end
            if not buf.received[chunkIdx] then
                buf.received[chunkIdx] = true
                buf.receivedCount = buf.receivedCount + 1
                parsePairsInto(buf.rewardsMap, pairsCsv)
            end
            if buf.receivedCount >= buf.total then
                self._incomingRewardChunks[updateId] = nil
                if _G.GM and _G.GM.rewardService and _G.GM.rewardService.applySyncedMemberRewards then
                    _G.GM.rewardService:applySyncedMemberRewards(buf.memberName, buf.rewardsMap, buf.timestamp)
                end
            end
        end

    elseif tag == "REW_HIST" then
        local hId = arg1
        local hTs = tonumber(arg2) or getCurrentTimestamp()
        local hActor = arg3 or ""
        local hActorCls = arg4 or ""
        local hTarget = arg5 or ""
        local hTargetCls = arg6 or ""
        local hType = arg7 or "GAIN"
        local hUnit = tonumber(arg8) or 0
        local hOldM = tonumber(arg9) or 0
        local hNewM = tonumber(arg10) or 0
        local hRewardName = arg11 or ""
        if not hId or hId == "" or hTarget == "" or hRewardName == "" then return end

        local nowMono = (GetTime and GetTime()) or 0
        self._recentRewardSeen = self._recentRewardSeen or {}
        self._recentRewardSeen["HIST:" .. hId] = nowMono

        if _G.GM and _G.GM.rewardService and _G.GM.rewardService.applySyncedHistoryEntry then
            _G.GM.rewardService:applySyncedHistoryEntry({
                id = hId,
                timestamp = hTs,
                actor = hActor,
                actorClass = hActorCls,
                target = hTarget,
                targetClass = hTargetCls,
                rewardType = hType,
                unitValue = hUnit,
                oldMult = hOldM,
                newMult = hNewM,
                oldTotal = math.floor(((hUnit * hOldM) * 100) + 0.5) / 100,
                newTotal = math.floor(((hUnit * hNewM) * 100) + 0.5) / 100,
                rewardName = hRewardName,
            })
        end

    -- =========================================================================
    -- SINCRONIZAÇÃO P2P DE MASMORRAS EM GRUPO DA GUILDA (DG_REQ / DG_KILL)
    -- =========================================================================
    elseif tag == "DG_REQ" then
        if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
            return
        end
        if not self._dungeonP2PResponseScheduled then
            self._dungeonP2PResponseScheduled = true
            local jitter = 1.2 + (math.random(0, 32) / 10.0)
            if C_Timer and C_Timer.After then
                C_Timer.After(jitter, function()
                    self._dungeonP2PResponseScheduled = false
                    if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                        return
                    end
                    pcall(function() self:broadcastKnownDungeonRunsP2P(true, 45) end)
                end)
            else
                self._dungeonP2PResponseScheduled = false
                pcall(function() self:broadcastKnownDungeonRunsP2P(true, 45) end)
            end
        end

    elseif tag == "DG_KILL" then
        local dId = arg1 or ""
        local dTs = tonumber(arg2) or getCurrentTimestamp()
        local dKey = arg3 or ""
        local dMembersCsv = arg4 or ""
        if dId == "" or dKey == "" or dMembersCsv == "" then return end

        local nowMono = (GetTime and GetTime()) or 0
        self._recentDungeonSeen = self._recentDungeonSeen or {}
        -- Limpeza leve para evitar crescimento ilimitado em sessões longas
        if not self._lastDungeonSeenPrune or (nowMono - self._lastDungeonSeenPrune) > 300 then
            self._lastDungeonSeenPrune = nowMono
            for k, seenAt in pairs(self._recentDungeonSeen) do
                if (nowMono - (seenAt or 0)) > 300 then
                    self._recentDungeonSeen[k] = nil
                end
            end
        end
        self._recentDungeonSeen[dId] = nowMono

        local membersList = {}
        for nm in string.gmatch(dMembersCsv, "[^,]+") do
            local trimmed = nm:match("^%s*(.-)%s*$")
            if trimmed and trimmed ~= "" then
                membersList[#membersList + 1] = trimmed
            end
        end
        if #membersList < 3 then return end

        if _G.GM and _G.GM.dungeonService and _G.GM.dungeonService.recordDungeonKill then
            _G.GM.dungeonService:recordDungeonKill({
                id = dId,
                timestamp = dTs,
                dungeonKey = dKey,
                members = membersList,
                recordedBy = senderClean,
            }, true)
        end

    -- =========================================================================
    -- SINCRONIZAÇÃO P2P DO BANCO DA GUILDA (GB_REQ / GB_HDR / GB_TAB / GB_SLOTS / GB_ILOG / GB_MLOG)
    -- =========================================================================
    elseif tag == "GB_REQ" then
        if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
            return
        end
        local reqTs = tonumber(arg1) or 0
        if not (_G.GM and _G.GM.guildBankService and _G.GM.guildBankService.getSnapshot) then return end
        local localGb = _G.GM.guildBankService:getSnapshot()
        if not localGb or (tonumber(localGb.updatedAt) or 0) <= 0 or (tonumber(localGb.updatedAt) or 0) <= reqTs then
            return
        end

        if not self._gbP2PResponseScheduled then
            self._gbP2PResponseScheduled = true
            local jitter = 1.2 + (math.random(0, 32) / 10.0)
            if C_Timer and C_Timer.After then
                C_Timer.After(jitter, function()
                    self._gbP2PResponseScheduled = false
                    if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                        return
                    end
                    local nowM = (GetTime and GetTime()) or 0
                    local snap = _G.GM and _G.GM.guildBankService and _G.GM.guildBankService:getSnapshot()
                    if not snap or (tonumber(snap.updatedAt) or 0) <= reqTs then return end
                    -- Suprime se outro membro já iniciou broadcast dessa mesma foto (ou mais nova) nos últimos 45s
                    if (self._lastSeenGbHdrMono or 0) > 0 and (nowM - self._lastSeenGbHdrMono) < 45.0
                        and (self._lastSeenGbHdrTs or 0) >= (tonumber(snap.updatedAt) or 0) then
                        return
                    end
                    pcall(function() self:broadcastGuildBankSnapshot(snap) end)
                end)
            else
                self._gbP2PResponseScheduled = false
                pcall(function() self:broadcastGuildBankSnapshot(localGb) end)
            end
        end

    elseif tag == "GB_HDR" then
        local snapTs = tonumber(arg1) or 0
        local money = tonumber(arg2) or 0
        local numTabs = tonumber(arg3) or 0
        local takenBy = arg4 or senderClean
        local takenByClass = arg5 or ""
        if snapTs <= 0 then return end

        local nowMono = (GetTime and GetTime()) or 0
        if snapTs >= (self._lastSeenGbHdrTs or 0) then
            self._lastSeenGbHdrTs = snapTs
            self._lastSeenGbHdrMono = nowMono
        end

        if _G.GM and _G.GM.guildBankService and _G.GM.guildBankService.applySyncedHeader then
            _G.GM.guildBankService:applySyncedHeader(snapTs, money, numTabs, takenBy, takenByClass)
        end

    elseif tag == "GB_TAB" then
        local tabIdx = tonumber(arg1) or 0
        local tabTs = tonumber(arg2) or 0
        local icon = arg3 or ""
        local tabName = arg4 or ""
        local takenBy = arg5 or senderClean
        if tabIdx < 1 or tabIdx > 8 then return end

        if _G.GM and _G.GM.guildBankService and _G.GM.guildBankService.applySyncedTabMeta then
            _G.GM.guildBankService:applySyncedTabMeta(tabIdx, tabTs, icon, tabName, takenBy)
        end

    elseif tag == "GB_SLOTS" then
        local tabIdx = tonumber(arg1) or 0
        local tabTs = tonumber(arg2) or 0
        local chunkIdx = tonumber(arg3) or 0
        local totalChunks = tonumber(arg4) or 0
        local data = arg5 or ""
        if tabIdx < 1 or tabIdx > 8 or tabTs <= 0 or chunkIdx < 1 or totalChunks < 1 or totalChunks > 30 then return end

        local nowMono = (GetTime and GetTime()) or 0
        self._incomingGbSlots = self._incomingGbSlots or {}
        if not self._lastGbChunkPrune or (nowMono - self._lastGbChunkPrune) > 60 then
            self._lastGbChunkPrune = nowMono
            for k, buf in pairs(self._incomingGbSlots) do
                if (nowMono - (buf.createdAt or 0)) > 60 then self._incomingGbSlots[k] = nil end
            end
            if self._incomingGbItemLogs then
                for k, buf in pairs(self._incomingGbItemLogs) do
                    if (nowMono - (buf.createdAt or 0)) > 60 then self._incomingGbItemLogs[k] = nil end
                end
            end
            if self._incomingGbMoneyLogs then
                for k, buf in pairs(self._incomingGbMoneyLogs) do
                    if (nowMono - (buf.createdAt or 0)) > 60 then self._incomingGbMoneyLogs[k] = nil end
                end
            end
        end

        local bufKey = senderClean .. ":" .. tostring(tabIdx) .. ":" .. tostring(tabTs)
        local buf = self._incomingGbSlots[bufKey]
        if not buf then
            buf = { chunks = {}, received = 0, total = totalChunks, createdAt = nowMono }
            self._incomingGbSlots[bufKey] = buf
        end
        if not buf.chunks[chunkIdx] then
            buf.chunks[chunkIdx] = data
            buf.received = buf.received + 1
        end

        if buf.received >= buf.total then
            self._incomingGbSlots[bufKey] = nil
            local slots = {}
            local buildStr = _G.GuildBankService and _G.GuildBankService.buildItemString
            for c = 1, buf.total do
                local chunkStr = buf.chunks[c]
                if chunkStr and chunkStr ~= "" and chunkStr ~= "EMPTY" then
                    for token in string.gmatch(chunkStr, "[^,]+") do
                        local sStr, idStr, cntStr, enchStr, sufStr = strsplit(":", token)
                        local sNum = tonumber(sStr)
                        local idNum = tonumber(idStr)
                        local cntNum = tonumber(cntStr) or 1
                        local enchNum = tonumber(enchStr) or 0
                        local sufNum = tonumber(sufStr) or 0
                        if sNum and sNum >= 1 and sNum <= 98 and idNum and idNum > 0 and cntNum > 0 then
                            local itemStr = buildStr and buildStr(idNum, enchNum, sufNum) or ("item:" .. tostring(idNum))
                            slots[sNum] = {
                                itemId = idNum,
                                count = cntNum,
                                enchant = enchNum,
                                suffix = sufNum,
                                link = itemStr,
                            }
                        end
                    end
                end
            end
            if _G.GM and _G.GM.guildBankService and _G.GM.guildBankService.applySyncedTabSlots then
                _G.GM.guildBankService:applySyncedTabSlots(tabIdx, tabTs, slots, senderClean)
            end
        end

    elseif tag == "GB_ILOG" then
        local tabIdx = tonumber(arg1) or 0
        local logTs = tonumber(arg2) or 0
        local chunkIdx = tonumber(arg3) or 0
        local totalChunks = tonumber(arg4) or 0
        local data = arg5 or ""
        if tabIdx < 1 or tabIdx > 8 or logTs <= 0 or chunkIdx < 1 or totalChunks < 1 or totalChunks > 30 then return end

        local nowMono = (GetTime and GetTime()) or 0
        self._incomingGbItemLogs = self._incomingGbItemLogs or {}
        local bufKey = senderClean .. ":" .. tostring(tabIdx) .. ":" .. tostring(logTs)
        local buf = self._incomingGbItemLogs[bufKey]
        if not buf then
            buf = { chunks = {}, received = 0, total = totalChunks, createdAt = nowMono }
            self._incomingGbItemLogs[bufKey] = buf
        end
        if not buf.chunks[chunkIdx] then
            buf.chunks[chunkIdx] = data
            buf.received = buf.received + 1
        end

        if buf.received >= buf.total then
            self._incomingGbItemLogs[bufKey] = nil
            local entries = {}
            local buildStr = _G.GuildBankService and _G.GuildBankService.buildItemString
            for c = 1, buf.total do
                local chunkStr = buf.chunks[c]
                if chunkStr and chunkStr ~= "" and chunkStr ~= "EMPTY" then
                    for rowStr in string.gmatch(chunkStr, "[^|]+") do
                        local tType, pName, idStr, cntStr, t1, t2, yr, mo, dy, hr, enchStr, sufStr = strsplit(";", rowStr)
                        if tType and tType ~= "" then
                            local idNum = tonumber(idStr) or 0
                            local enchNum = tonumber(enchStr) or 0
                            local sufNum = tonumber(sufStr) or 0
                            entries[#entries + 1] = {
                                type = tType,
                                name = pName or "",
                                itemId = idNum,
                                enchant = enchNum,
                                suffix = sufNum,
                                link = (idNum > 0 and buildStr) and buildStr(idNum, enchNum, sufNum) or "",
                                count = tonumber(cntStr) or 1,
                                tab1 = tonumber(t1) or 0,
                                tab2 = tonumber(t2) or 0,
                                year = tonumber(yr) or 0,
                                month = tonumber(mo) or 0,
                                day = tonumber(dy) or 0,
                                hour = tonumber(hr) or 0,
                            }
                        end
                    end
                end
            end
            if _G.GM and _G.GM.guildBankService and _G.GM.guildBankService.applySyncedTabItemLog then
                _G.GM.guildBankService:applySyncedTabItemLog(tabIdx, logTs, entries)
            end
        end

    elseif tag == "GB_MLOG" then
        local logTs = tonumber(arg1) or 0
        local chunkIdx = tonumber(arg2) or 0
        local totalChunks = tonumber(arg3) or 0
        local data = arg4 or ""
        if logTs <= 0 or chunkIdx < 1 or totalChunks < 1 or totalChunks > 30 then return end

        local nowMono = (GetTime and GetTime()) or 0
        self._incomingGbMoneyLogs = self._incomingGbMoneyLogs or {}
        local bufKey = senderClean .. ":" .. tostring(logTs)
        local buf = self._incomingGbMoneyLogs[bufKey]
        if not buf then
            buf = { chunks = {}, received = 0, total = totalChunks, createdAt = nowMono }
            self._incomingGbMoneyLogs[bufKey] = buf
        end
        if not buf.chunks[chunkIdx] then
            buf.chunks[chunkIdx] = data
            buf.received = buf.received + 1
        end

        if buf.received >= buf.total then
            self._incomingGbMoneyLogs[bufKey] = nil
            local entries = {}
            for c = 1, buf.total do
                local chunkStr = buf.chunks[c]
                if chunkStr and chunkStr ~= "" and chunkStr ~= "EMPTY" then
                    for rowStr in string.gmatch(chunkStr, "[^|]+") do
                        local tType, pName, amtStr, yr, mo, dy, hr = strsplit(";", rowStr)
                        if tType and tType ~= "" then
                            entries[#entries + 1] = {
                                type = tType,
                                name = pName or "",
                                amount = tonumber(amtStr) or 0,
                                year = tonumber(yr) or 0,
                                month = tonumber(mo) or 0,
                                day = tonumber(dy) or 0,
                                hour = tonumber(hr) or 0,
                            }
                        end
                    end
                end
            end
            if _G.GM and _G.GM.guildBankService and _G.GM.guildBankService.applySyncedMoneyLog then
                _G.GM.guildBankService:applySyncedMoneyLog(logTs, entries)
            end
        end

    -- =========================================================================
    -- SINCRONIZAÇÃO P2P DE QUESTS EM GRUPO DA GUILDA (GQ_REQ / GQ_DONE)
    -- =========================================================================
    elseif tag == "GQ_REQ" then
        if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
            return
        end
        if not self._gqP2PResponseScheduled then
            self._gqP2PResponseScheduled = true
            local jitter = 1.4 + (math.random(0, 32) / 10.0)
            if C_Timer and C_Timer.After then
                C_Timer.After(jitter, function()
                    self._gqP2PResponseScheduled = false
                    if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                        return
                    end
                    pcall(function() self:broadcastKnownGuildQuestsP2P(true, 45) end)
                end)
            else
                self._gqP2PResponseScheduled = false
                pcall(function() self:broadcastKnownGuildQuestsP2P(true, 45) end)
            end
        end

    elseif tag == "GQ_DONE" then
        local qEntryId = arg1 or ""
        local qTs = tonumber(arg2) or getCurrentTimestamp()
        local qId = tonumber(arg3) or 0
        local qCompletedBy = arg4 or senderClean
        local qCreditedCsv = arg5 or ""
        local qTitle = arg6 or ""
        if qEntryId == "" or qCreditedCsv == "" then return end

        local nowMono = (GetTime and GetTime()) or 0
        self._recentGuildQuestSeen = self._recentGuildQuestSeen or {}
        if not self._lastGqSeenPrune or (nowMono - self._lastGqSeenPrune) > 300 then
            self._lastGqSeenPrune = nowMono
            for k, seenAt in pairs(self._recentGuildQuestSeen) do
                if (nowMono - (seenAt or 0)) > 300 then
                    self._recentGuildQuestSeen[k] = nil
                end
            end
        end
        self._recentGuildQuestSeen[qEntryId] = nowMono

        local credited = {}
        for nm in string.gmatch(qCreditedCsv, "[^,]+") do
            local trimmed = nm:match("^%s*(.-)%s*$")
            if trimmed and trimmed ~= "" then
                credited[#credited + 1] = trimmed
            end
        end
        if #credited == 0 then return end

        if _G.GM and _G.GM.guildQuestService and _G.GM.guildQuestService.recordGuildQuest then
            _G.GM.guildQuestService:recordGuildQuest({
                id = qEntryId,
                timestamp = qTs,
                questId = qId,
                completedBy = qCompletedBy,
                creditedMembers = credited,
                questTitle = qTitle,
            }, true)
        end

    -- =========================================================================
    -- SOLICITAÇÃO LEVE DE GRUPOS (GRP_REQ: qualquer membro online pode responder P2P com jitter + supressão)
    -- =========================================================================
    elseif tag == "GRP_REQ" then
        if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
            return
        end
        if not self._groupP2PResponseScheduled then
            self._groupP2PResponseScheduled = true
            local jitter = 0.5 + (math.random(0, 30) / 10.0) -- 0.5s a 3.5s
            if C_Timer and C_Timer.After then
                C_Timer.After(jitter, function()
                    self._groupP2PResponseScheduled = false
                    if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                        return
                    end
                    pcall(function() self:broadcastKnownGroupsP2P(true, 45) end)
                end)
            else
                self._groupP2PResponseScheduled = false
                pcall(function() self:broadcastKnownGroupsP2P(true, 45) end)
            end
        end

    -- =========================================================================
    -- PROTOCOLO FRAGMENTADO DE GRUPO (GRP_HDR / GRP_DESC / GRP_MEM — suporta até 40 membros)
    -- =========================================================================
    elseif tag == "GRP_HDR" then
        local action = arg1 or "UPDATE"
        local groupId = arg2
        if not groupId or groupId == "" then return end

        local nowMono = (GetTime and GetTime()) or 0
        self._recentGroupSeen = self._recentGroupSeen or {}
        self._incomingGroupChunks = self._incomingGroupChunks or {}

        -- Se o grupo possui tombstone local de exclusão, rejeita e avisa com counter-DELETE
        if _G.GM and _G.GM.groupRepository and _G.GM.groupRepository.isDeleted and _G.GM.groupRepository:isDeleted(groupId) then
            local delMap = _G.GM.groupRepository.getDeletedMap and _G.GM.groupRepository:getDeletedMap() or {}
            local delTs = delMap[groupId] or getCurrentTimestamp()
            local cbKey = "GRP_DEL:" .. groupId
            if not self._lastCounterBroadcast[cbKey] or (nowMono - self._lastCounterBroadcast[cbKey]) >= COUNTER_BROADCAST_COOLDOWN then
                self._lastCounterBroadcast[cbKey] = nowMono
                self:syncGroupDelete(groupId, delTs, true)
            end
            return
        end

        local gType = arg3 or "DUNGEON"
        local gTime = arg4 or ""
        local gLeader = arg5 or ""
        local gCreator = arg6 or ""
        local gCreatedAt = tonumber(arg7) or getCurrentTimestamp()
        local gUpdatedAt = tonumber(arg8) or gCreatedAt
        local totalChunks = tonumber(arg9) or 0
        local hasDesc = (arg10 == "1")
        local gName = arg11 or "Novo Grupo"

        local buf = self._incomingGroupChunks[groupId]
        if not buf or gUpdatedAt > (buf.updatedAt or 0) then
            buf = {
                updatedAt = gUpdatedAt,
                receivedAt = nowMono,
                chunks = {},
                receivedChunkCount = 0,
                desc = "",
                descReceived = false,
            }
            self._incomingGroupChunks[groupId] = buf
        elseif gUpdatedAt < (buf.updatedAt or 0) then
            return
        end

        buf.header = {
            action = action,
            id = groupId,
            type = gType,
            time = gTime,
            leader = gLeader,
            creator = gCreator,
            createdAt = gCreatedAt,
            updatedAt = gUpdatedAt,
            name = gName,
        }
        buf.totalChunks = totalChunks
        buf.hasDesc = hasDesc
        buf.receivedAt = nowMono
        buf.senderClean = senderClean

        self:_tryAssembleIncomingGroup(groupId)

    elseif tag == "GRP_DESC" then
        local groupId = arg1
        local gUpdatedAt = tonumber(arg2) or 0
        local gDesc = arg3 or ""
        if not groupId or groupId == "" then return end
        if _G.GM and _G.GM.groupRepository and _G.GM.groupRepository.isDeleted and _G.GM.groupRepository:isDeleted(groupId) then
            return
        end

        local nowMono = (GetTime and GetTime()) or 0
        self._incomingGroupChunks = self._incomingGroupChunks or {}
        local buf = self._incomingGroupChunks[groupId]
        if not buf or gUpdatedAt > (buf.updatedAt or 0) then
            buf = {
                updatedAt = gUpdatedAt,
                receivedAt = nowMono,
                chunks = {},
                receivedChunkCount = 0,
                desc = "",
                descReceived = false,
                senderClean = senderClean,
            }
            self._incomingGroupChunks[groupId] = buf
        elseif gUpdatedAt < (buf.updatedAt or 0) then
            return
        end

        buf.desc = gDesc
        buf.descReceived = true
        buf.receivedAt = nowMono
        self:_tryAssembleIncomingGroup(groupId)

    elseif tag == "GRP_MEM" then
        local groupId = arg1
        local gUpdatedAt = tonumber(arg2) or 0
        local chunkIdx = tonumber(arg3) or 0
        local totalChunks = tonumber(arg4) or 0
        local membersCsv = arg5 or ""
        if not groupId or groupId == "" or chunkIdx < 1 then return end
        if _G.GM and _G.GM.groupRepository and _G.GM.groupRepository.isDeleted and _G.GM.groupRepository:isDeleted(groupId) then
            return
        end

        local nowMono = (GetTime and GetTime()) or 0
        self._incomingGroupChunks = self._incomingGroupChunks or {}
        local buf = self._incomingGroupChunks[groupId]
        if not buf or gUpdatedAt > (buf.updatedAt or 0) then
            buf = {
                updatedAt = gUpdatedAt,
                receivedAt = nowMono,
                chunks = {},
                receivedChunkCount = 0,
                desc = "",
                descReceived = false,
                totalChunks = totalChunks,
                senderClean = senderClean,
            }
            self._incomingGroupChunks[groupId] = buf
        elseif gUpdatedAt < (buf.updatedAt or 0) then
            return
        end

        if not buf.chunks[chunkIdx] then
            buf.receivedChunkCount = (buf.receivedChunkCount or 0) + 1
        end
        buf.chunks[chunkIdx] = membersCsv
        if totalChunks > 0 and not buf.totalChunks then
            buf.totalChunks = totalChunks
        end
        buf.receivedAt = nowMono
        self:_tryAssembleIncomingGroup(groupId)

    -- =========================================================================
    -- EXCLUSÃO E COMPATIBILIDADE LEGADA DE GRUPO (GRP_PROP / GRP_DATA)
    -- =========================================================================
    elseif tag == "GRP_PROP" or tag == "GRP_DATA" then
        local action = arg1 or "UPDATE"
        local groupId = arg2
        if not groupId or groupId == "" then return end

        local nowMono = (GetTime and GetTime()) or 0
        self._recentGroupSeen = self._recentGroupSeen or {}

        if action == "DELETE" then
            local deletedAt = tonumber(arg3) or getCurrentTimestamp()
            self._recentGroupSeen["DEL:" .. groupId] = nowMono
            if self._incomingGroupChunks then
                self._incomingGroupChunks[groupId] = nil
            end
            if _G.GM and _G.GM.groupRepository then
                if _G.GM.groupRepository.markDeleted then
                    _G.GM.groupRepository:markDeleted(groupId, deletedAt)
                else
                    _G.GM.groupRepository:delete(groupId, deletedAt)
                end
            end
            self:refreshActiveViews()
            return
        end

        -- Se já existe tombstone local, rejeita e devolve counter-DELETE
        if _G.GM and _G.GM.groupRepository and _G.GM.groupRepository.isDeleted and _G.GM.groupRepository:isDeleted(groupId) then
            local delMap = _G.GM.groupRepository.getDeletedMap and _G.GM.groupRepository:getDeletedMap() or {}
            local delTs = delMap[groupId] or getCurrentTimestamp()
            local cbKey = "GRP_DEL:" .. groupId
            if not self._lastCounterBroadcast[cbKey] or (nowMono - self._lastCounterBroadcast[cbKey]) >= COUNTER_BROADCAST_COOLDOWN then
                self._lastCounterBroadcast[cbKey] = nowMono
                self:syncGroupDelete(groupId, delTs, true)
            end
            return
        end

        local gType = arg3 or "DUNGEON"
        local gTime = arg4 or ""
        local gLeader = arg5 or ""
        local gCreator = arg6 or ""
        local gUpdatedAt = tonumber(arg7) or getCurrentTimestamp()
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
                        addedAt = getCurrentTimestamp(),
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

        local prevSeen = self._recentGroupSeen[groupId]
        if type(prevSeen) ~= "table" or gUpdatedAt >= (prevSeen.updatedAt or 0) then
            self._recentGroupSeen[groupId] = { time = nowMono, updatedAt = gUpdatedAt }
        end

        local saved = false
        if _G.GM and _G.GM.groupRepository then
            saved = _G.GM.groupRepository:save(group)
        end

        if saved and action == "CREATE" and not self:isSelf(senderClean) and not self._notifiedGroupIds[groupId] then
            self._notifiedGroupIds[groupId] = (GetTime and GetTime()) or 1
            local author = (gCreator ~= "" and gCreator) or (gLeader ~= "" and gLeader) or senderClean
            self:dispatchGroupOrLFGNotification("GROUP", gName, author, {
                groupType = gType,
                timeStr = gTime,
                description = gDesc,
            })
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
            self._notifiedLFGIds[cardId] = (GetTime and GetTime()) or 1
            local author = (cCreator ~= "" and cCreator) or senderClean
            self:dispatchGroupOrLFGNotification("LFG", nil, author, {
                groupType = cType,
                timeStr = cTime,
                description = cDesc,
                creatorClass = cClass,
                creatorLevel = cLevel,
            })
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
    if not member and self._memberService then
        local myGuid = UnitGUID and UnitGUID("player")
        if myGuid and myGuid ~= "" and self._memberService.getMemberByGuid then
            member = self._memberService:getMemberByGuid(myGuid)
        end
        if not member then
            local myFull = (self._memberService.resolvePlayerFullName and self._memberService:resolvePlayerFullName(true))
                or self._myFullName or self._myPlayerName or (UnitName and UnitName("player"))
            if myFull and myFull ~= "" then
                if self._memberService.getMemberExact then
                    member = self._memberService:getMemberExact(myFull)
                else
                    member = self._memberService:getMember(myFull)
                end
            end
        end
    end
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
                self._memberService:saveMember(member, false)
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
                        self._memberService:saveMember(member, false)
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

                    local safeMember = truncateUtf8Bytes(sanitizeAddonText(memberName), 36)
                    local safeProfKey = truncateUtf8Bytes(sanitizeAddonText(tostring(profKey or "")), 18)
                    local randomSuffix = math.random(1000, 9999)
                    local updateId = string.format("P_%s_%s_%d_%d",
                        truncateUtf8Bytes(safeMember, 20), safeProfKey:sub(1, 6), profTimestamp, randomSuffix)

                    -- Empacota os IDs de receitas respeitando o orçamento real de <= 245 bytes por chunk PROF_REC
                    local MAX_PROF_REC_BYTES = 245
                    local maxChunkHeader = #string.format("PROF_REC~%s~%s~%s~999~999~", updateId, safeMember, safeProfKey)
                    local maxIdsBytes = math.max(16, MAX_PROF_REC_BYTES - maxChunkHeader)
                    local chunksList = {}
                    if #recipeIds > 0 then
                        local curChunk = {}
                        local curBytes = 0
                        for i = 1, #recipeIds do
                            local idStr = sanitizeAddonText(tostring(recipeIds[i]))
                            if idStr ~= "" then
                                local addLen = (#curChunk > 0 and 1 or 0) + #idStr
                                if #curChunk > 0 and (curBytes + addLen > maxIdsBytes or #curChunk >= 20) then
                                    chunksList[#chunksList + 1] = table.concat(curChunk, ",")
                                    curChunk = { idStr }
                                    curBytes = #idStr
                                else
                                    curChunk[#curChunk + 1] = idStr
                                    curBytes = curBytes + addLen
                                end
                            end
                        end
                        if #curChunk > 0 then
                            chunksList[#chunksList + 1] = table.concat(curChunk, ",")
                        end
                    end

                    local totalChunks = #chunksList
                    local packetsList = {}

                    -- 1. Pacote de Resumo da Profissão:
                    -- PROF_SUM~updateId~memberName~profKey~rank~maxRank~timestamp~totalChunks
                    local sumPayload = string.format("PROF_SUM~%s~%s~%s~%d~%d~%d~%d",
                        updateId, safeMember, safeProfKey, rank, maxRank, profTimestamp, totalChunks)
                    if #sumPayload > 250 then
                        sumPayload = truncateUtf8Bytes(sumPayload, 250)
                    end
                    table.insert(packetsList, sumPayload)

                    -- 2. Pacotes de Receitas Conhecidas (garantidamente <= 245 bytes cada):
                    -- PROF_REC~updateId~memberName~profKey~chunk~total~csvIds
                    for c = 1, totalChunks do
                        local recPayload = string.format("PROF_REC~%s~%s~%s~%d~%d~%s",
                            updateId, safeMember, safeProfKey, c, totalChunks, chunksList[c])
                        table.insert(packetsList, recPayload)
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

    local safeAction = truncateUtf8Bytes(sanitizeAddonText(tostring(action)), 12)
    local safeId = truncateUtf8Bytes(sanitizeAddonText(tostring(order:getId() or "")), 36)
    local safeReq = truncateUtf8Bytes(sanitizeAddonText(cleanName(requester)), 36)
    local safeCrafter = truncateUtf8Bytes(sanitizeAddonText(cleanName(crafter)), 36)
    local safeProf = truncateUtf8Bytes(sanitizeAddonText(tostring(order:getProfessionKey() or "ALCHEMY")), 18)
    local safeRecipeId = sanitizeAddonText(tostring(order:getRecipeId() or 0))
    local safeCount = tonumber(order:getItemCount()) or 1
    local safeTip = tonumber(order:getTipCopper()) or 0
    local safeStatus = truncateUtf8Bytes(sanitizeAddonText(tostring(order:getStatus() or "PENDING")), 16)
    local safeAccepted = truncateUtf8Bytes(sanitizeAddonText(cleanName(acceptedBy)), 36)
    local safeUpdated = tonumber(order:getUpdatedAt()) or 0

    local baseNoRecipe = string.format("ORDER~%s~%s~%s~%s~%s~%s~~%d~%d~%s~%s~%d",
        safeAction, safeId, safeReq, safeCrafter, safeProf, safeRecipeId,
        safeCount, safeTip, safeStatus, safeAccepted, safeUpdated)
    local maxRecipeBytes = math.max(0, 250 - #baseNoRecipe)
    local safeRecipeName = truncateUtf8Bytes(sanitizeAddonText(tostring(order:getRecipeName() or "")), maxRecipeBytes)

    local payload = string.format("ORDER~%s~%s~%s~%s~%s~%s~%s~%d~%d~%s~%s~%d",
        safeAction,
        safeId,
        safeReq,
        safeCrafter,
        safeProf,
        safeRecipeId,
        safeRecipeName,
        safeCount,
        safeTip,
        safeStatus,
        safeAccepted,
        safeUpdated
    )
    if #payload > 250 then
        payload = truncateUtf8Bytes(payload, 250)
    end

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
    local payload = string.format("ORDER_REQ~%s", sanitizeAddonText(myName))
    self:enqueuePacket(payload, "GUILD")
end

--- Envia um ping leve direcionado para verificar se um membro específico está com o addon ativo.
---@param targetName string
function SyncService:sendAddonPingToUser(targetName)
    if not targetName or targetName == "" or not (IsInGuild and IsInGuild()) then return end
    local cleanTarget = cleanName(targetName)
    if cleanTarget == "" then return end
    local key = cleanTarget:lower()
    local now = (GetTime and GetTime()) or 0
    self._lastUserPingSent = self._lastUserPingSent or {}
    if self._lastUserPingSent[key] and (now - self._lastUserPingSent[key]) < 10.0 then
        return
    end
    self._lastUserPingSent[key] = now
    local payload = string.format("PING_USER~%s", sanitizeAddonText(cleanTarget))
    self:enqueuePacket(payload, "GUILD")
end

--- Solicita à guilda o catálogo de Rewards (Ganhos/Despesas e exclusões).
---@param queued boolean|nil
function SyncService:requestRewardsSync(queued)
    if not (IsInGuild and IsInGuild()) then return end
    local myName = self._myPlayerName or (UnitName and UnitName("player")) or "Desconhecido"
    local payload = string.format("REW_REQ~%s", myName)
    if queued then
        self:enqueuePacket(payload, "GUILD")
    else
        safeSendAddonMessage(SYNC_PREFIX, payload, "GUILD", nil, "NORMAL")
    end
end

--- Transmite um item de Reward (Ganho ou Despesa) respeitando o limite de 255 bytes.
---@param item RewardItem
---@param immediate boolean|nil
function SyncService:broadcastRewardItem(item, immediate)
    if not item or not (IsInGuild and IsInGuild()) then return end
    local id = truncateUtf8Bytes(sanitizeAddonText(item:getId() or ""), 32)
    if id == "" then return end
    local rType = item:isExpense() and "EXPENSE" or "GAIN"
    local valStr = tostring(item:getValue() or 0)
    local ts = tonumber(item:getUpdatedAt()) or getCurrentTimestamp()
    local name = truncateUtf8Bytes(sanitizeAddonText(item:getName() or ""), 48)
    local prefixStr = string.format("REW_ITEM~%s~%s~%s~%d~%s~", id, rType, valStr, ts, name)
    local maxDescBytes = math.max(0, 248 - #prefixStr)
    local desc = truncateUtf8Bytes(sanitizeAddonText(item:getDescription() or ""), maxDescBytes)
    local payload = prefixStr .. desc

    if immediate then
        safeSendAddonMessage(SYNC_PREFIX, payload, "GUILD", nil, "NORMAL")
    else
        self:enqueuePacket(payload, "GUILD")
    end
end

--- Transmite uma exclusão (tombstone) de item de Reward.
---@param id string
---@param deletedAt number|nil
---@param immediate boolean|nil
function SyncService:broadcastRewardDelete(id, deletedAt, immediate)
    if not id or id == "" or not (IsInGuild and IsInGuild()) then return end
    local cleanId = truncateUtf8Bytes(sanitizeAddonText(id), 32)
    local ts = tonumber(deletedAt) or getCurrentTimestamp()
    local payload = string.format("REW_DEL~%s~%d", cleanId, ts)
    if immediate then
        safeSendAddonMessage(SYNC_PREFIX, payload, "GUILD", nil, "NORMAL")
    else
        self:enqueuePacket(payload, "GUILD")
    end
end

--- Transmite uma entrada do histórico de alterações de pontos de Rewards (<= 250 bytes).
---@param entry table
---@param immediate boolean|nil
function SyncService:broadcastRewardHistoryEntry(entry, immediate)
    if type(entry) ~= "table" or not (IsInGuild and IsInGuild()) then return end
    local id = truncateUtf8Bytes(sanitizeAddonText(tostring(entry.id or "")), 24)
    if id == "" then return end
    local ts = tonumber(entry.timestamp) or getCurrentTimestamp()
    local actor = truncateUtf8Bytes(sanitizeAddonText(entry.actor or ""), 36)
    local actorCls = truncateUtf8Bytes(sanitizeAddonText(entry.actorClass or ""), 14)
    local target = truncateUtf8Bytes(sanitizeAddonText(entry.target or ""), 36)
    local targetCls = truncateUtf8Bytes(sanitizeAddonText(entry.targetClass or ""), 14)
    local rType = (tostring(entry.rewardType or ""):upper() == "EXPENSE") and "EXPENSE" or "GAIN"
    local unitVal = tostring(tonumber(entry.unitValue) or 0)
    local oldM = tostring(tonumber(entry.oldMult) or 0)
    local newM = tostring(tonumber(entry.newMult) or 0)

    local prefixStr = string.format("REW_HIST~%s~%d~%s~%s~%s~%s~%s~%s~%s~%s~",
        id, ts, actor, actorCls, target, targetCls, rType, unitVal, oldM, newM)
    local maxNameBytes = math.max(12, 248 - #prefixStr)
    local rewardName = truncateUtf8Bytes(sanitizeAddonText(entry.rewardName or ""), maxNameBytes)
    local payload = prefixStr .. rewardName

    if immediate then
        safeSendAddonMessage(SYNC_PREFIX, payload, "GUILD", nil, "NORMAL")
    else
        self:enqueuePacket(payload, "GUILD")
    end
end

--- Solicita aos membros online da guilda o histórico recente de conclusões de masmorras em grupo (P2P).
---@param queued boolean|nil
function SyncService:requestDungeonRunsSync(queued)
    if not (IsInGuild and IsInGuild()) then return end
    local myName = sanitizeAddonText(self._myPlayerName or (UnitName and UnitName("player")) or "Unknown")
    local payload = string.format("DG_REQ~%s", myName)
    if queued then
        self:enqueuePacket(payload, "GUILD")
    else
        safeSendAddonMessage(SYNC_PREFIX, payload, "GUILD", nil, "NORMAL")
    end
end

--- Transmite uma conclusão de masmorra em grupo da guilda (<= 248 bytes).
---@param runEntry table
---@param immediate boolean|nil
function SyncService:broadcastDungeonKill(runEntry, immediate)
    if type(runEntry) ~= "table" or not (IsInGuild and IsInGuild()) then return end
    local id = truncateUtf8Bytes(sanitizeAddonText(tostring(runEntry.id or "")), 24)
    local dKey = truncateUtf8Bytes(sanitizeAddonText(tostring(runEntry.dungeonKey or "")), 22)
    if id == "" or dKey == "" then return end

    local ts = tonumber(runEntry.timestamp) or getCurrentTimestamp()
    local prefixStr = string.format("DG_KILL~%s~%d~%s~", id, ts, dKey)
    local maxMembersBytes = math.max(24, 248 - #prefixStr)

    local parts = {}
    local curLen = 0
    for _, m in ipairs(runEntry.members or {}) do
        local clean = sanitizeAddonText(tostring(m or "")):gsub(",", " ")
        clean = clean:match("^%s*(.-)%s*$") or ""
        if clean ~= "" then
            local addLen = #clean + (curLen > 0 and 1 or 0)
            if (curLen + addLen) <= maxMembersBytes then
                parts[#parts + 1] = clean
                curLen = curLen + addLen
            else
                break
            end
        end
    end
    if #parts < 3 then return end

    local payload = prefixStr .. table.concat(parts, ",")
    local nowMono = (GetTime and GetTime()) or 0
    self._recentDungeonSeen = self._recentDungeonSeen or {}
    self._recentDungeonSeen[id] = nowMono

    if immediate then
        safeSendAddonMessage(SYNC_PREFIX, payload, "GUILD", nil, "NORMAL")
    else
        self:enqueuePacket(payload, "GUILD")
    end
end

--- Transmite o histórico recente de masmorras em grupo da guilda com supressão anti-duplicata.
---@param queued boolean|nil
---@param suppressWindow number|nil
function SyncService:broadcastKnownDungeonRunsP2P(queued, suppressWindow)
    if not (IsInGuild and IsInGuild()) then return end
    if not (_G.GM and _G.GM.dungeonService and _G.GM.dungeonService.getAllDungeonRuns) then return end

    local runs = _G.GM.dungeonService:getAllDungeonRuns() or {}
    if #runs == 0 then return end

    local nowMono = (GetTime and GetTime()) or 0
    local window = suppressWindow or 0
    self._recentDungeonSeen = self._recentDungeonSeen or {}

    local maxShare = math.min(#runs, 60)
    for i = 1, maxShare do
        local run = runs[i]
        if type(run) == "table" and run.id and run.id ~= "" then
            local lastSeen = self._recentDungeonSeen[run.id] or 0
            if window <= 0 or (nowMono - lastSeen) >= window then
                self:broadcastDungeonKill(run, not queued)
                self._recentDungeonSeen[run.id] = nowMono
            end
        end
    end
end

--- Solicita aos membros online a foto mais recente do Banco da Guilda (P2P).
---@param queued boolean|nil
function SyncService:requestGuildBankSync(queued)
    if not (IsInGuild and IsInGuild()) then return end
    local myTs = 0
    if _G.GM and _G.GM.guildBankService and _G.GM.guildBankService.getSnapshot then
        local snap = _G.GM.guildBankService:getSnapshot()
        myTs = tonumber(snap and snap.updatedAt) or 0
    end
    local payload = string.format("GB_REQ~%d", myTs)
    if queued then
        self:enqueuePacket(payload, "GUILD")
    else
        safeSendAddonMessage(SYNC_PREFIX, payload, "GUILD", nil, "NORMAL")
    end
end

--- Transmite a foto completa do Banco da Guilda (saldo, abas, itens exatos, histórico de itens e de dinheiro)
--- em chunks compactos (<= 245 bytes) usando streaming compassado via ChatThrottleLib BULK (zero perda de pacotes).
---@param snapshot table
---@param onlyTabIndices table|nil
function SyncService:broadcastGuildBankSnapshot(snapshot, onlyTabIndices)
    if type(snapshot) ~= "table" or not (IsInGuild and IsInGuild()) then return end
    local snapTs = tonumber(snapshot.updatedAt) or 0
    if snapTs <= 0 then return end

    local packets = {}
    local safeTakenBy = truncateUtf8Bytes(sanitizeAddonText(snapshot.takenBy or ""), 36)
    local safeTakenCls = truncateUtf8Bytes(sanitizeAddonText(snapshot.takenByClass or ""), 16)
    local numTabs = math.min(8, math.max(0, tonumber(snapshot.numTabs) or 0))
    local money = math.max(0, math.floor(tonumber(snapshot.money) or 0))

    -- 1. Cabeçalho + saldo
    packets[#packets + 1] = string.format("GB_HDR~%d~%d~%d~%s~%s", snapTs, money, numTabs, safeTakenBy, safeTakenCls)

    -- Define quais abas transmitir
    local tabList = {}
    if type(onlyTabIndices) == "table" and #onlyTabIndices > 0 then
        for _, idx in ipairs(onlyTabIndices) do
            tabList[#tabList + 1] = idx
        end
    else
        for idx = 1, numTabs do
            tabList[#tabList + 1] = idx
        end
    end

    local function packDelimitedChunks(items, delim, maxBytes)
        if #items == 0 then
            return { "EMPTY" }
        end
        local chunks = {}
        local cur = {}
        local curLen = 0
        for i = 1, #items do
            local token = items[i]
            local addLen = #token + (curLen > 0 and #delim or 0)
            if curLen > 0 and (curLen + addLen) > maxBytes then
                chunks[#chunks + 1] = table.concat(cur, delim)
                cur = { token }
                curLen = #token
            else
                cur[#cur + 1] = token
                curLen = curLen + addLen
            end
        end
        if #cur > 0 then
            chunks[#chunks + 1] = table.concat(cur, delim)
        end
        return chunks
    end

    -- 2. Abas (metadados + slots exatos + histórico de itens por aba)
    for _, tabIdx in ipairs(tabList) do
        local tabData = type(snapshot.tabs) == "table" and snapshot.tabs[tabIdx] or nil
        if type(tabData) == "table" and (tonumber(tabData.updatedAt) or 0) > 0 then
            local tabTs = tonumber(tabData.updatedAt) or snapTs
            local iconStr = truncateUtf8Bytes(sanitizeAddonText(tostring(tabData.icon or 134400)), 52)
            local tabName = truncateUtf8Bytes(sanitizeAddonText(tabData.name or ("Tab " .. tostring(tabIdx))), 36)
            local tabBy = truncateUtf8Bytes(sanitizeAddonText(tabData.takenBy or safeTakenBy), 36)
            packets[#packets + 1] = string.format("GB_TAB~%d~%d~%s~%s~%s", tabIdx, tabTs, iconStr, tabName, tabBy)

            -- 2.1 Slots exatos ordenados de 1 a 98
            local slotTokens = {}
            local slots = type(tabData.slots) == "table" and tabData.slots or {}
            for s = 1, 98 do
                local st = slots[s]
                if type(st) == "table" and (tonumber(st.itemId) or 0) > 0 and (tonumber(st.count) or 0) > 0 then
                    local ench = tonumber(st.enchant) or 0
                    local suf = tonumber(st.suffix) or 0
                    if ench ~= 0 or suf ~= 0 then
                        slotTokens[#slotTokens + 1] = string.format("%d:%d:%d:%d:%d", s, st.itemId, st.count, ench, suf)
                    else
                        slotTokens[#slotTokens + 1] = string.format("%d:%d:%d", s, st.itemId, st.count)
                    end
                end
            end

            local slotPrefixBudget = 32
            local slotChunks = packDelimitedChunks(slotTokens, ",", 244 - slotPrefixBudget)
            for cIdx = 1, #slotChunks do
                packets[#packets + 1] = string.format("GB_SLOTS~%d~%d~%d~%d~%s", tabIdx, tabTs, cIdx, #slotChunks, slotChunks[cIdx])
            end

            -- 2.2 Histórico de itens da aba (até 25 registros)
            local iLogTs = tonumber(tabData.itemLogUpdatedAt) or 0
            if iLogTs > 0 and type(tabData.itemLog) == "table" then
                local logTokens = {}
                local maxLog = math.min(#tabData.itemLog, 25)
                for i = 1, maxLog do
                    local lg = tabData.itemLog[i]
                    if type(lg) == "table" and lg.type and lg.type ~= "" then
                        local tType = sanitizeAddonText(lg.type):gsub("[;|]", "")
                        local pName = truncateUtf8Bytes(sanitizeAddonText(lg.name or ""):gsub("[;|]", " "), 30)
                        local ench = tonumber(lg.enchant) or 0
                        local suf = tonumber(lg.suffix) or 0
                        if ench ~= 0 or suf ~= 0 then
                            logTokens[#logTokens + 1] = string.format("%s;%s;%d;%d;%d;%d;%d;%d;%d;%d;%d;%d",
                                tType, pName, tonumber(lg.itemId) or 0, tonumber(lg.count) or 1,
                                tonumber(lg.tab1) or 0, tonumber(lg.tab2) or 0,
                                tonumber(lg.year) or 0, tonumber(lg.month) or 0, tonumber(lg.day) or 0, tonumber(lg.hour) or 0,
                                ench, suf)
                        else
                            logTokens[#logTokens + 1] = string.format("%s;%s;%d;%d;%d;%d;%d;%d;%d;%d",
                                tType, pName, tonumber(lg.itemId) or 0, tonumber(lg.count) or 1,
                                tonumber(lg.tab1) or 0, tonumber(lg.tab2) or 0,
                                tonumber(lg.year) or 0, tonumber(lg.month) or 0, tonumber(lg.day) or 0, tonumber(lg.hour) or 0)
                        end
                    end
                end
                local logChunks = packDelimitedChunks(logTokens, "|", 210)
                for cIdx = 1, #logChunks do
                    packets[#packets + 1] = string.format("GB_ILOG~%d~%d~%d~%d~%s", tabIdx, iLogTs, cIdx, #logChunks, logChunks[cIdx])
                end
            end
        end
    end

    -- 3. Histórico de dinheiro (até 25 registros)
    local mLogTs = tonumber(snapshot.moneyLogUpdatedAt) or 0
    if mLogTs > 0 and type(snapshot.moneyLog) == "table" then
        local mTokens = {}
        local maxM = math.min(#snapshot.moneyLog, 25)
        for i = 1, maxM do
            local lg = snapshot.moneyLog[i]
            if type(lg) == "table" and lg.type and lg.type ~= "" then
                local tType = sanitizeAddonText(lg.type):gsub("[;|]", "")
                local pName = truncateUtf8Bytes(sanitizeAddonText(lg.name or ""):gsub("[;|]", " "), 30)
                mTokens[#mTokens + 1] = string.format("%s;%s;%d;%d;%d;%d;%d",
                    tType, pName, tonumber(lg.amount) or 0,
                    tonumber(lg.year) or 0, tonumber(lg.month) or 0, tonumber(lg.day) or 0, tonumber(lg.hour) or 0)
            end
        end
        local mChunks = packDelimitedChunks(mTokens, "|", 214)
        for cIdx = 1, #mChunks do
            packets[#packets + 1] = string.format("GB_MLOG~%d~%d~%d~%s", mLogTs, cIdx, #mChunks, mChunks[cIdx])
        end
    end

    -- Atualiza supressão local para evitar ecos redundantes
    local nowMono = (GetTime and GetTime()) or 0
    if snapTs >= (self._lastSeenGbHdrTs or 0) then
        self._lastSeenGbHdrTs = snapTs
        self._lastSeenGbHdrMono = nowMono
    end

    -- Streaming compassado dedicado (0.35s por pacote via ChatThrottleLib BULK, cancela stream anterior se houver)
    self._gbStreamToken = (self._gbStreamToken or 0) + 1
    local streamTok = self._gbStreamToken
    local pIdx = 1

    local function sendNextPacket()
        if self._gbStreamToken ~= streamTok then return end
        if not (IsInGuild and IsInGuild()) then return end
        local pkt = packets[pIdx]
        if not pkt then return end

        -- Em combate ou chat lockdown, pausa o stream sem avançar pIdx (evita estourar deferredRawAddonSends e perder chunks)
        if not canSendAddonMessageNow() then
            if C_Timer and C_Timer.After then
                C_Timer.After(2.0, sendNextPacket)
            end
            return
        end

        local prio = (pIdx == 1) and "NORMAL" or "BULK"
        pIdx = pIdx + 1
        safeSendAddonMessage(SYNC_PREFIX, pkt, "GUILD", nil, prio)

        if packets[pIdx] then
            if C_Timer and C_Timer.After then
                C_Timer.After(0.35, sendNextPacket)
            else
                sendNextPacket()
            end
        end
    end

    sendNextPacket()
end

--- Solicita aos membros online o histórico recente de Quests em Grupo da Guilda (P2P).
---@param queued boolean|nil
function SyncService:requestGuildQuestsSync(queued)
    if not (IsInGuild and IsInGuild()) then return end
    local myName = sanitizeAddonText(self._myPlayerName or (UnitName and UnitName("player")) or "Unknown")
    local payload = string.format("GQ_REQ~%s", myName)
    if queued then
        self:enqueuePacket(payload, "GUILD")
    else
        safeSendAddonMessage(SYNC_PREFIX, payload, "GUILD", nil, "NORMAL")
    end
end

--- Transmite uma conclusão de quest em grupo da guilda (<= 248 bytes).
---@param entry table
---@param immediate boolean|nil
function SyncService:broadcastGuildQuest(entry, immediate)
    if type(entry) ~= "table" or not (IsInGuild and IsInGuild()) then return end
    local id = truncateUtf8Bytes(sanitizeAddonText(tostring(entry.id or "")), 24)
    if id == "" then return end

    local ts = tonumber(entry.timestamp) or getCurrentTimestamp()
    local qid = tonumber(entry.questId) or 0
    local completedBy = truncateUtf8Bytes(sanitizeAddonText(tostring(entry.completedBy or "")), 34)
    local prefixBase = string.format("GQ_DONE~%s~%d~%d~%s~", id, ts, qid, completedBy)

    local safeTitleFull = truncateUtf8Bytes(sanitizeAddonText(tostring(entry.questTitle or "")), 48)
    local maxMembersBytes = math.max(60, 246 - #prefixBase - 1 - #safeTitleFull)

    -- Fatia creditedMembers em 1 ou mais pacotes GQ_DONE com o mesmo entry.id (sem truncar participantes em grupos/raides)
    local memberChunks = {}
    local curParts = {}
    local curLen = 0
    for _, nm in ipairs(entry.creditedMembers or {}) do
        local clean = sanitizeAddonText(tostring(nm or "")):gsub(",", " ")
        clean = clean:match("^%s*(.-)%s*$") or ""
        if clean ~= "" then
            local addLen = #clean + (curLen > 0 and 1 or 0)
            if curLen > 0 and (curLen + addLen) > maxMembersBytes then
                memberChunks[#memberChunks + 1] = table.concat(curParts, ",")
                curParts = { clean }
                curLen = #clean
            else
                curParts[#curParts + 1] = clean
                curLen = curLen + addLen
            end
        end
    end
    if #curParts > 0 then
        memberChunks[#memberChunks + 1] = table.concat(curParts, ",")
    end
    if #memberChunks == 0 then return end

    local nowMono = (GetTime and GetTime()) or 0
    self._recentGuildQuestSeen = self._recentGuildQuestSeen or {}
    self._recentGuildQuestSeen[id] = nowMono

    for cIdx = 1, #memberChunks do
        local preWithMembers = prefixBase .. memberChunks[cIdx] .. "~"
        local maxTitleBytes = math.max(12, 248 - #preWithMembers)
        local safeTitle = truncateUtf8Bytes(safeTitleFull, maxTitleBytes)
        local payload = preWithMembers .. safeTitle
        if immediate then
            safeSendAddonMessage(SYNC_PREFIX, payload, "GUILD", nil, "NORMAL")
        else
            self:enqueuePacket(payload, "GUILD")
        end
    end
end

--- Transmite o histórico recente de Quests em Grupo da Guilda com supressão anti-duplicata.
---@param queued boolean|nil
---@param suppressWindow number|nil
function SyncService:broadcastKnownGuildQuestsP2P(queued, suppressWindow)
    if not (IsInGuild and IsInGuild()) then return end
    if not (_G.GM and _G.GM.guildQuestService and _G.GM.guildQuestService.getAllGuildQuests) then return end

    local list = _G.GM.guildQuestService:getAllGuildQuests() or {}
    if #list == 0 then return end

    local nowMono = (GetTime and GetTime()) or 0
    local window = suppressWindow or 0
    self._recentGuildQuestSeen = self._recentGuildQuestSeen or {}

    local maxShare = math.min(#list, 80)
    for i = 1, maxShare do
        local entry = list[i]
        if type(entry) == "table" and entry.id and entry.id ~= "" then
            local lastSeen = self._recentGuildQuestSeen[entry.id] or 0
            if window <= 0 or (nowMono - lastSeen) >= window then
                self:broadcastGuildQuest(entry, not queued)
                self._recentGuildQuestSeen[entry.id] = nowMono
            end
        end
    end
end

--- Transmite o catálogo conhecido de Rewards (itens ativos, tombstones e histórico recente) com supressão anti-duplicata.
---@param queued boolean|nil
---@param suppressWindow number|nil
function SyncService:broadcastKnownRewardsP2P(queued, suppressWindow)
    if not (IsInGuild and IsInGuild()) then return end
    if not (_G.GM and _G.GM.rewardRepository) then return end

    local nowMono = (GetTime and GetTime()) or 0
    local window = suppressWindow or 0
    self._recentRewardSeen = self._recentRewardSeen or {}

    local items = _G.GM.rewardRepository:findAll()
    for _, item in ipairs(items) do
        local id = item:getId()
        -- Não transmite seeds padrão não editados (updatedAt == 0), economizando banda P2P
        local isUntouchedDefault = item.isDefault and item:isDefault() and (item:getUpdatedAt() or 0) <= 0
        if not isUntouchedDefault then
            local lastSeen = self._recentRewardSeen[id] or 0
            if window <= 0 or (nowMono - lastSeen) >= window then
                self:broadcastRewardItem(item, not queued)
                self._recentRewardSeen[id] = nowMono
            end
        end
    end

    local delMap = _G.GM.rewardRepository:getDeletedMap()
    for id, delTs in pairs(delMap) do
        local lastSeen = self._recentRewardSeen["DEL:" .. id] or 0
        if window <= 0 or (nowMono - lastSeen) >= window then
            self:broadcastRewardDelete(id, delTs, not queued)
            self._recentRewardSeen["DEL:" .. id] = nowMono
        end
    end

    if _G.GM.rewardRepository.getHistory then
        local hist = _G.GM.rewardRepository:getHistory()
        local maxShare = math.min(#hist, 40)
        for i = 1, maxShare do
            local entry = hist[i]
            if entry and entry.id then
                local hKey = "HIST:" .. entry.id
                local lastSeen = self._recentRewardSeen[hKey] or 0
                if window <= 0 or (nowMono - lastSeen) >= window then
                    self:broadcastRewardHistoryEntry(entry, not queued)
                    self._recentRewardSeen[hKey] = nowMono
                end
            end
        end
    end
end

--- Transmite os multiplicadores de Rewards de um membro em chunks seguros (<= 245 bytes cada).
---@param member Member
---@param immediate boolean|nil
---@return boolean
function SyncService:broadcastMemberRewards(member, immediate)
    if not member or not (IsInGuild and IsInGuild()) then return false end
    local mName = cleanName(member:getName())
    if mName == "" then return false end

    local rewardsMap = (member.getRewards and member:getRewards()) or {}
    local ts = (member.getRewardsTimestamp and member:getRewardsTimestamp()) or 0
    if ts == 0 then
        ts = getCurrentTimestamp()
        if member.setRewardsTimestamp then
            member:setRewardsTimestamp(ts)
        end
    end

    local safeMember = truncateUtf8Bytes(sanitizeAddonText(mName), 40)
    self._rewMemSeq = ((self._rewMemSeq or 0) % 9999) + 1
    local mTag = safeMember:gsub("[^%w]", ""):sub(1, 5)
    local updateId = string.format("RM%s_%d_%d", mTag, ts % 10000, self._rewMemSeq)

    local rewardRepo = _G.GM and _G.GM.rewardRepository
    local entries = {}
    for rId, mult in pairs(rewardsMap) do
        local n = tonumber(mult)
        if rId and n and n > 0 and not (rewardRepo and rewardRepo.isDeleted and rewardRepo:isDeleted(tostring(rId))) then
            local cleanId = sanitizeAddonText(tostring(rId)):gsub("[,=]", "")
            if cleanId ~= "" then
                table.insert(entries, cleanId .. "=" .. tostring(n))
            end
        end
    end
    table.sort(entries)

    -- Fatiamento por tamanho real em bytes garantindo limite de 255 bytes do WoW
    local headerReserve = #string.format("REW_MEM~%s~%s~%d~99~99~", updateId, safeMember, ts)
    local maxBodyBytes = math.max(60, 245 - headerReserve)
    local chunks = {}

    if #entries == 0 then
        table.insert(chunks, "")
    else
        local current = ""
        for _, entry in ipairs(entries) do
            if current == "" then
                current = entry
            elseif (#current + 1 + #entry) <= maxBodyBytes then
                current = current .. "," .. entry
            else
                table.insert(chunks, current)
                current = entry
            end
        end
        if current ~= "" then
            table.insert(chunks, current)
        end
    end

    local totalChunks = #chunks
    for idx, body in ipairs(chunks) do
        local payload = string.format("REW_MEM~%s~%s~%d~%d~%d~%s", updateId, safeMember, ts, idx, totalChunks, body)
        if immediate and totalChunks == 1 then
            safeSendAddonMessage(SYNC_PREFIX, payload, "GUILD", nil, "NORMAL")
        else
            self:enqueuePacket(payload, "GUILD")
        end
    end
    return true
end

--- Fragmenta a lista de membros de um grupo em chunks seguros (<= maxChunkBytes cada) para suportar até 40 membros.
---@param members table[]
---@param maxChunkBytes number|nil
---@return string[]
local function buildGroupMemberChunks(members, maxChunkBytes)
    if type(members) ~= "table" or #members == 0 then return {} end
    local limit = maxChunkBytes or 180
    local chunks = {}
    local currentParts = {}
    local currentLen = 0

    for _, m in ipairs(members) do
        local mName = truncateUtf8Bytes(sanitizeAddonText(m.name or ""):gsub("[/;]", "-"), 36)
        local mRole = sanitizeAddonText(m.role or "NONE"):gsub("[/;]", "-")
        local mClass = sanitizeAddonText(m.class or ""):gsub("[/;]", "-")
        local mLvl = tostring(tonumber(m.level) or 1)
        local item = string.format("%s/%s/%s/%s", mName, mRole, mClass, mLvl)
        local addedLen = (currentLen > 0 and (#item + 1) or #item)
        if currentLen > 0 and (currentLen + addedLen) > limit then
            table.insert(chunks, table.concat(currentParts, ";"))
            currentParts = { item }
            currentLen = #item
        else
            table.insert(currentParts, item)
            currentLen = currentLen + addedLen
        end
    end

    if #currentParts > 0 then
        table.insert(chunks, table.concat(currentParts, ";"))
    end
    return chunks
end

--- Tenta remontar um grupo recebido via protocolo fragmentado (GRP_HDR + GRP_DESC + GRP_MEM).
---@param groupId string
function SyncService:_tryAssembleIncomingGroup(groupId)
    if not self._incomingGroupChunks then return end
    local buf = self._incomingGroupChunks[groupId]
    if not buf or not buf.header then return end

    local totalChunks = buf.totalChunks or 0
    if buf.hasDesc and not buf.descReceived then return end
    if (buf.receivedChunkCount or 0) < totalChunks then return end

    local membersList = {}
    local nowServer = getCurrentTimestamp()
    for i = 1, totalChunks do
        local csv = buf.chunks[i]
        if csv and csv ~= "" then
            for item in csv:gmatch("[^;]+") do
                local n, r, c, l = item:match("^(.-)/(.-)/(.-)/(.-)$")
                if n and n ~= "" then
                    table.insert(membersList, {
                        name = n,
                        role = r or "NONE",
                        class = c or "",
                        level = tonumber(l) or 1,
                        addedAt = nowServer,
                    })
                end
            end
        end
    end

    local h = buf.header
    local group = Group:new({
        id = h.id,
        name = h.name,
        type = h.type,
        time = h.time,
        leader = h.leader,
        creator = h.creator,
        description = buf.desc or "",
        note = h.time,
        createdAt = h.createdAt,
        updatedAt = h.updatedAt,
        members = membersList,
    })

    local nowMono = (GetTime and GetTime()) or 0
    self._recentGroupSeen = self._recentGroupSeen or {}
    local prevSeen = self._recentGroupSeen[groupId]
    if type(prevSeen) ~= "table" or h.updatedAt >= (prevSeen.updatedAt or 0) then
        self._recentGroupSeen[groupId] = { time = nowMono, updatedAt = h.updatedAt }
    end

    local saved = false
    if _G.GM and _G.GM.groupRepository then
        saved = _G.GM.groupRepository:save(group)
    end

    local senderClean = buf.senderClean or ""
    self._incomingGroupChunks[groupId] = nil

    if saved and h.action == "CREATE" and not self:isSelf(senderClean) and not self._notifiedGroupIds[groupId] then
        self._notifiedGroupIds[groupId] = (GetTime and GetTime()) or 1
        local author = (h.creator ~= "" and h.creator) or (h.leader ~= "" and h.leader) or senderClean
        self:dispatchGroupOrLFGNotification("GROUP", h.name, author, {
            groupType = h.type,
            timeStr = h.time,
            description = buf.desc,
        })
    end

    self:refreshActiveViews()
end

--- Centraliza o disparo de notificação para todos os membros com o Addon ao criar um novo Grupo ou Card de LFG.
---@param kind string @"GROUP"|"LFG"
---@param title string|nil
---@param author string
---@param extraInfo table|nil
function SyncService:dispatchGroupOrLFGNotification(kind, title, author, extraInfo)
    if _G.GM and _G.GM.minimapButton and _G.GM.minimapButton.notifyGroupOrLFG then
        _G.GM.minimapButton:notifyGroupOrLFG(kind, title, author, extraInfo)
        return
    end
    local msg
    if kind == "LFG" then
        msg = string.format("|cffffd200[GuildManager]|r |cff33ccffNovo Card de LFG:|r %s — Use |cff00ccff/gmgrupos|r para ver.", author or "?")
    else
        msg = string.format("|cffffd200[GuildManager]|r |cff2ecc71Novo Grupo criado:|r |cffffd200%s|r por %s — Use |cff00ccff/gmgrupos|r para ver.", title or "Grupo", author or "?")
    end
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage(msg)
    elseif print then
        print(msg)
    end
end

--- Sincroniza criação ou alteração de um grupo via protocolo P2P fragmentado (suporta até 40 membros dentro do limite de 255 bytes).
---@param group Group
---@param action string|nil @"CREATE", "UPDATE"
---@param queuedOnly boolean|nil
function SyncService:syncGroup(group, action, queuedOnly)
    if not group or not group.getId then return end
    action = action or "UPDATE"
    local gId = sanitizeAddonText(group:getId())
    local gType = sanitizeAddonText(group:getType() or "DUNGEON")
    local gTime = truncateUtf8Bytes(sanitizeAddonText(group:getTime() or ""), 35)
    local gLeader = truncateUtf8Bytes(sanitizeAddonText(group:getLeader() or ""), 32)
    local gCreator = truncateUtf8Bytes(sanitizeAddonText(group:getCreator() or ""), 32)
    local gCreatedAt = tonumber(group.getCreatedAt and group:getCreatedAt()) or getCurrentTimestamp()
    local gUpdatedAt = tonumber(group.getUpdatedAt and group:getUpdatedAt()) or gCreatedAt
    local gName = sanitizeAddonText(group:getName() or "Novo Grupo")
    local gDesc = sanitizeAddonText(group:getDescription() or "")

    local memberChunks = buildGroupMemberChunks(group:getMembers(), 180)
    local totalChunks = #memberChunks
    local hasDesc = (gDesc ~= "") and "1" or "0"

    local hdrPrefix = string.format("GRP_HDR~%s~%s~%s~%s~%s~%s~%d~%d~%d~%s~",
        action, gId, gType, gTime, gLeader, gCreator, gCreatedAt, gUpdatedAt, totalChunks, hasDesc)
    local maxNameBytes = 250 - #hdrPrefix
    if maxNameBytes < 1 then maxNameBytes = 1 end
    gName = truncateUtf8Bytes(gName, maxNameBytes)
    local hdrPayload = hdrPrefix .. gName

    local packets = { hdrPayload }

    if hasDesc == "1" then
        local descPrefix = string.format("GRP_DESC~%s~%d~", gId, gUpdatedAt)
        local maxDescBytes = 250 - #descPrefix
        if maxDescBytes < 0 then maxDescBytes = 0 end
        table.insert(packets, descPrefix .. truncateUtf8Bytes(gDesc, maxDescBytes))
    end

    for idx, chunkCsv in ipairs(memberChunks) do
        local memPrefix = string.format("GRP_MEM~%s~%d~%d~%d~", gId, gUpdatedAt, idx, totalChunks)
        local maxCsvBytes = 250 - #memPrefix
        if maxCsvBytes < 0 then maxCsvBytes = 0 end
        table.insert(packets, memPrefix .. truncateUtf8Bytes(chunkCsv, maxCsvBytes))
    end

    self._recentGroupSeen = self._recentGroupSeen or {}
    self._recentGroupSeen[gId] = { time = (GetTime and GetTime()) or 0, updatedAt = gUpdatedAt }

    if IsInGuild and IsInGuild() then
        for _, pkt in ipairs(packets) do
            if queuedOnly then
                self:enqueuePacket(pkt, "GUILD")
            else
                safeSendAddonMessage(SYNC_PREFIX, pkt, "GUILD", nil, "NORMAL")
            end
        end
    end
end

--- Sincroniza a exclusão de um grupo (com timestamp de tombstone).
---@param groupId string
---@param deletedAt number|nil
---@param queuedOnly boolean|nil
function SyncService:syncGroupDelete(groupId, deletedAt, queuedOnly)
    if not groupId or groupId == "" then return end
    local delTs = tonumber(deletedAt) or getCurrentTimestamp()
    local payload = string.format("GRP_DATA~DELETE~%s~%d", sanitizeAddonText(groupId), delTs)

    self._recentGroupSeen = self._recentGroupSeen or {}
    self._recentGroupSeen["DEL:" .. groupId] = (GetTime and GetTime()) or 0

    if IsInGuild and IsInGuild() then
        if queuedOnly then
            self:enqueuePacket(payload, "GUILD")
        else
            safeSendAddonMessage(SYNC_PREFIX, payload, "GUILD", nil, "NORMAL")
        end
    end
end

--- Solicita aos colegas online da guilda os grupos ativos e exclusões recentes (pedido leve GRP_REQ).
---@param force boolean|nil
function SyncService:requestGroupsSync(force)
    if not IsInGuild or not IsInGuild() then return end
    local now = (GetTime and GetTime()) or 0
    if not force and self._lastGroupReqSent and (now - self._lastGroupReqSent) < 60 then
        return
    end
    self._lastGroupReqSent = now
    local myName = self._myPlayerName or (UnitName and UnitName("player")) or "Player"
    self:enqueuePacket(string.format("GRP_REQ~%s", sanitizeAddonText(myName)), "GUILD")
end

--- Retransmite P2P todos os grupos ativos e tombstones conhecidos por este membro (não depende do criador ou do Líder).
--- Aplica janela de supressão (suppressWindow) para evitar flood caso outro colega já tenha transmitido o mesmo grupo recentemente.
---@param queuedOnly boolean|nil
---@param suppressWindow number|nil @Segundos de supressão (padrão 45s)
function SyncService:broadcastKnownGroupsP2P(queuedOnly, suppressWindow)
    if not IsInGuild or not IsInGuild() then return end
    if not (_G.GM and _G.GM.groupRepository and _G.GM.groupRepository.findAll) then return end

    local window = suppressWindow
    if window == nil then window = 45 end
    local nowMono = (GetTime and GetTime()) or 0
    self._recentGroupSeen = self._recentGroupSeen or {}

    local groups = _G.GM.groupRepository:findAll() or {}
    for _, g in ipairs(groups) do
        if g and g.getId then
            local gId = g:getId()
            local gUpd = (g.getUpdatedAt and g:getUpdatedAt()) or (g.getCreatedAt and g:getCreatedAt()) or 0
            local seen = self._recentGroupSeen[gId]
            local suppressed = (window > 0 and type(seen) == "table"
                and (nowMono - (seen.time or 0)) < window
                and (seen.updatedAt or 0) >= gUpd)
            if not suppressed then
                self:syncGroup(g, "UPDATE", queuedOnly ~= false)
            end
        end
    end

    if _G.GM.groupRepository.getDeletedMap then
        local delMap = _G.GM.groupRepository:getDeletedMap() or {}
        local delList = {}
        for id, ts in pairs(delMap) do
            table.insert(delList, { id = id, ts = tonumber(ts) or 0 })
        end
        table.sort(delList, function(a, b) return a.ts > b.ts end)
        local limit = math.min(#delList, 20)
        for i = 1, limit do
            local entry = delList[i]
            local seenDel = self._recentGroupSeen["DEL:" .. entry.id]
            local suppressed = (window > 0 and type(seenDel) == "number" and (nowMono - seenDel) < window)
            if not suppressed then
                self:syncGroupDelete(entry.id, entry.ts, queuedOnly ~= false)
            end
        end
    end
end

local function sanitizeLFGText(str)
    return sanitizeAddonText(str)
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

--- Transmite grupos ativos conhecidos para a guilda via P2P (ciclo periódico de 3 min com supressão anti-flood de 150s).
---@param queuedOnly boolean|nil
---@param suppressWindow number|nil
function SyncService:broadcastAllGroups(queuedOnly, suppressWindow)
    self:broadcastKnownGroupsP2P(queuedOnly, suppressWindow ~= nil and suppressWindow or 150)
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
    if (InCombatLockdown and InCombatLockdown()) or not StaticPopupDialogs or not StaticPopup_Show then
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

--- Exibe popup perguntando ao criador/líder se deseja adicionar um colega da party ao grupo do addon.
---@param groupId string
---@param groupName string
---@param memberName string
---@param role string
---@param requesterName string
function SyncService:promptAddPartyMemberToAddonGroup(groupId, groupName, memberName, role, requesterName)
    if (InCombatLockdown and InCombatLockdown()) or not StaticPopupDialogs or not StaticPopup_Show then
        return
    end
    local textFmt = L("GROUP_PARTY_ADD_POPUP_TEXT", memberName, groupName)
    if textFmt == "GROUP_PARTY_ADD_POPUP_TEXT" then
        textFmt = string.format("|cffffd200%s|r entrou na sua party/raide.\nDeseja adicioná-lo(a) ao seu grupo |cff00bfff%s|r?", memberName, groupName)
    end
    local yesText = L("GROUP_PARTY_ADD_POPUP_YES")
    if yesText == "GROUP_PARTY_ADD_POPUP_YES" then yesText = "Sim, adicionar" end
    local noText = L("GROUP_PARTY_ADD_POPUP_NO")
    if noText == "GROUP_PARTY_ADD_POPUP_NO" then noText = "Não, ignorar" end

    StaticPopupDialogs["GM_CONFIRM_ADD_PARTY_MEMBER_TO_GROUP"] = {
        text = textFmt,
        button1 = yesText,
        button2 = noText,
        OnAccept = function()
            if _G.GM and _G.GM.groupService and _G.GM.groupService.addMemberToGroup then
                _G.GM.groupService:addMemberToGroup(groupId, memberName, role, requesterName)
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
    pcall(StaticPopup_Show, "GM_CONFIRM_ADD_PARTY_MEMBER_TO_GROUP")
end

--- Chamado quando a composição do grupo in-game muda (GROUP_ROSTER_UPDATE).
--- Pergunta via popup ao jogador local sobre remoção de cards LFG e adição de colegas de party ao grupo do addon.
function SyncService:onGroupRosterUpdate()
    if (InCombatLockdown and InCombatLockdown()) or not IsInGuild or not IsInGuild() then return end
    if UnitInBattleground and UnitInBattleground("player") then return end
    if IsInInstance then
        local inInst, instType = IsInInstance()
        if inInst and (instType == "pvp" or instType == "arena") then
            return
        end
    end

    -- Coleta membros atuais do grupo e mapeia unitToken por nome em passada única O(P)
    local currentMembers = {}
    local unitByLower = {}
    local myName = self._myPlayerName or (UnitName and UnitName("player")) or ""
    if myName ~= "" then
        currentMembers[myName:lower()] = myName
        unitByLower[myName:lower()] = "player"
    end

    local numGroup = (GetNumGroupMembers and GetNumGroupMembers()) or 0
    if numGroup > 0 then
        local isRaid = IsInRaid and IsInRaid()
        local prefix = isRaid and "raid" or "party"
        local count = isRaid and numGroup or (numGroup - 1)
        for i = 1, count do
            local u = prefix .. i
            local uName = UnitName and UnitName(u)
            if uName and uName ~= "" and uName ~= "Unknown" then
                local low = uName:lower()
                currentMembers[low] = uName
                unitByLower[low] = u
            end
        end
    else
        local numRaid = (GetNumRaidMembers and GetNumRaidMembers()) or 0
        if numRaid > 0 then
            for i = 1, numRaid do
                local u = "raid" .. i
                local uName = UnitName and UnitName(u)
                if uName and uName ~= "" and uName ~= "Unknown" then
                    local low = uName:lower()
                    currentMembers[low] = uName
                    unitByLower[low] = u
                end
            end
        else
            local numParty = (GetNumPartyMembers and GetNumPartyMembers()) or 0
            if numParty > 0 then
                for i = 1, numParty do
                    local u = "party" .. i
                    local uName = UnitName and UnitName(u)
                    if uName and uName ~= "" and uName ~= "Unknown" then
                        local low = uName:lower()
                        currentMembers[low] = uName
                        unitByLower[low] = u
                    end
                end
            end
        end
    end

    local groupCount = 0
    for _ in pairs(currentMembers) do groupCount = groupCount + 1 end

    -- Ao sair do grupo (voltar a ficar solo), reabilita os popups para a próxima party/raid
    if groupCount <= 1 then
        self._lfgPartyPopupPrompted = false
        self._partyGroupAddPrompted = {}
    end

    if not self._previousGroupMembers then
        self._previousGroupMembers = currentMembers
        return
    end

    local newlyJoined = {}
    for lowerName, originalName in pairs(currentMembers) do
        if not self._previousGroupMembers[lowerName] then
            newlyJoined[#newlyJoined + 1] = { name = originalName, unit = unitByLower[lowerName] }
        end
    end

    self._previousGroupMembers = currentMembers

    if #newlyJoined == 0 or groupCount <= 1 then
        return
    end

    local myFullName = (self._memberService and self._memberService.resolvePlayerFullName and self._memberService:resolvePlayerFullName(true)) or self._myFullName or ""
    local myDisplayName = (myFullName ~= "") and myFullName or myName
    local myGuid = (UnitGUID and UnitGUID("player")) or ""

    -- 1. Se o jogador local entrou em um grupo e possui cards de LFG ativos, pergunta via popup se deseja removê-los
    if not self._lfgPartyPopupPrompted and _G.GM and _G.GM.groupService and _G.GM.groupService.getMyActiveLFGCards then
        local myCards = _G.GM.groupService:getMyActiveLFGCards(myDisplayName, myGuid)
        if myCards and #myCards > 0 then
            self._lfgPartyPopupPrompted = true
            self:promptRemoveLFGCardsOnPartyJoin(#myCards, myDisplayName, myGuid)
        end
    end

    -- 2. Pré-filtra os grupos gerenciados pelo jogador local uma única vez (O(1) quando não lidera nenhum grupo)
    local manageableGroups = nil
    if _G.GM and _G.GM.groupRepository and _G.GM.groupRepository.findAll then
        for _, g in ipairs(_G.GM.groupRepository:findAll()) do
            local canManageGroup = (g.canEdit and g:canEdit(myDisplayName, false, myGuid)) or false
            if canManageGroup then
                manageableGroups = manageableGroups or {}
                manageableGroups[#manageableGroups + 1] = g
            end
        end
    end

    if manageableGroups and #manageableGroups > 0 then
        self._partyGroupAddPrompted = self._partyGroupAddPrompted or {}
        local promptedThisUpdate = false
        for i = 1, #newlyJoined do
            if promptedThisUpdate then break end
            local entry = newlyJoined[i]
            local newMemberName = entry.name
            local unit = entry.unit

            -- Valida rigorosamente via GuildRosterService:validateGroupUnitInGuild (GUID ou Nome + Sobrenome completo)
            local isGuildMember = false
            local resolvedMember = newMemberName
            local rosterSvc = self._guildRosterService or (_G.GM and _G.GM.guildRosterService)
            if unit and rosterSvc and rosterSvc.validateGroupUnitInGuild then
                local validated, canonicalName = rosterSvc:validateGroupUnitInGuild(unit)
                isGuildMember = (validated == true)
                if canonicalName and canonicalName ~= "" then
                    resolvedMember = canonicalName
                end
            elseif unit and UnitIsInMyGuild and UnitIsInMyGuild(unit) == true then
                isGuildMember = true
            end

            if isGuildMember then
                for gi = 1, #manageableGroups do
                    local g = manageableGroups[gi]
                    if not g:hasMember(newMemberName) and not g:hasMember(resolvedMember) then
                        local promptKey = g:getId() .. ":" .. resolvedMember:lower()
                        if not self._partyGroupAddPrompted[promptKey] then
                            self._partyGroupAddPrompted[promptKey] = true
                            local role = "DPS"
                            if UnitGroupRolesAssigned then
                                local r = UnitGroupRolesAssigned(unit or newMemberName)
                                if r and r ~= "NONE" then role = r end
                            end
                            self:promptAddPartyMemberToAddonGroup(g:getId(), g:getName(), resolvedMember, role, myDisplayName)
                            promptedThisUpdate = true
                            break
                        end
                    end
                end
            end
        end
    end

    self:refreshActiveViews()
end

--- Força manualmente a sincronização de todos os dados da guilda de forma incremental.
--- Limpa assinaturas em cache e agenda _bulkSyncJob reaproveitando processBulkSyncStep() e o backpressure de 30,
--- evitando congelamento de frame e descarte na outbox/fila em guildas grandes.
---@return number @Quantidade de membros agendados no job incremental
function SyncService:forceSyncAll()
    if not self._memberService then return 0 end

    -- Limpa assinaturas em cache para permitir reenvio completo dos dados
    self._lastMemberSignatures = {}
    self._lastProfSignatures = {}

    local members = self._memberService:getAllMembers() or {}
    local snapshot = {}
    for i = 1, #members do
        local m = members[i]
        if m then
            local dateJoin = m:getDateJoin() or ""
            local bday = m:getBirthday() or ""
            local rec = m:getRecruiter() or ""
            local alts = m:getAlts() or {}
            local role = (m.getRole and m:getRole()) or ""
            local hasProfs = false
            local profs = m.getProfessions and m:getProfessions()
            if type(profs) == "table" then
                for _, pData in pairs(profs) do
                    if (pData.rank or 0) > 0 or (pData.recipes and next(pData.recipes) ~= nil) then
                        hasProfs = true
                        break
                    end
                end
            end
            local hasRewards = false
            if m.getRewards and m.getRewardsTimestamp and (not m.isMain or m:isMain() ~= false) then
                local rTs = m:getRewardsTimestamp() or 0
                local rMap = m:getRewards()
                if rTs > 0 or (type(rMap) == "table" and next(rMap) ~= nil) then
                    hasRewards = true
                end
            end

            if dateJoin ~= "" or bday ~= "" or rec ~= "" or #alts > 0 or role ~= "" or hasProfs or hasRewards then
                snapshot[#snapshot + 1] = m
            end
        end
    end

    local count = #snapshot

    -- Agenda o job incremental reaproveitando processBulkSyncStep() e QUEUE_BACKPRESSURE_LIMIT (30)
    self._bulkSyncJob = {
        peers = {},
        force = true,
        members = snapshot,
        index = 1,
        phase = (count > 0) and "MEMBERS" or "META",
        done = false,
    }

    -- Envia uma solicitação para os colegas também transmitirem o que eles possuem
    local myName = self._myPlayerName or (UnitName and UnitName("player")) or "Desconhecido"
    self:enqueuePacket(string.format("SYNC_REQ~%s", sanitizeAddonText(myName)), "GUILD")

    -- Executa o primeiro lote imediatamente se fora de combate/instância e abaixo do limite de backpressure
    self:processBulkSyncStep()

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
    local toRemove = {}
    for id, update in pairs(self._pendingOutbox) do
        update.acknowledgedPeers[testPeer:lower()] = true
        count = count + 1
        if self:isUpdateFullyAcknowledged(update) then
            toRemove[#toRemove + 1] = id
        end
    end
    for i = 1, #toRemove do
        self:_removeOutboxEntry(toRemove[i])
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
    local queueCount = self:getSendQueueSize()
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
    frame:RegisterEvent("PLAYER_REGEN_DISABLED")
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")

    local function runGuildDbBackfill()
        if not self._memberService then return end
        local curKey = (_G.GM and _G.GM.database and _G.GM.database.getCurrentGuildKey and _G.GM.database:getCurrentGuildKey()) or nil
        if not curKey or curKey == "" or self._backfilledGuildKey == curKey then return end
        self._backfilledGuildKey = curKey

        local all = self._memberService:getAllMembers()
        local nowTs = getCurrentTimestamp()
        local isLeader = (IsGuildLeader and IsGuildLeader() == true) or false
        local phantomNames = nil
        for _, m in ipairs(all) do
            local mName = m and m.getName and m:getName() or ""
            -- Limpa membros fantasmas eventualmente gravados pelo antigo mismatch "P_" vs "^PROF_"
            if mName:find("^P_.-_%d+_%d+$") and (not m.getGuid or (m:getGuid() or "") == "") then
                phantomNames = phantomNames or {}
                phantomNames[#phantomNames + 1] = mName
            else
                local d = m:getDateJoin() or ""
                local b = m:getBirthday() or ""
                local r = m:getRecruiter() or ""
                local a = m:getAlts() or {}
                local rl = (m.getRole and m:getRole()) or ""
                local ts = m:getCustomDataTimestamp()
                if isLeader and rl ~= "" and m.isRolePendingLeaderConfirm and m:isRolePendingLeaderConfirm() then
                    m:setRolePendingLeaderConfirm(false)
                    self._memberService:saveMember(m, false)
                end
                if (d ~= "" or b ~= "" or r ~= "" or #a > 0 or rl ~= "") and (not ts or ts == 0) then
                    m:setCustomDataTimestamp(nowTs)
                    self._memberService:saveMember(m, false)
                end
            end
        end
        if phantomNames and _G.GM and _G.GM.memberRepository and _G.GM.memberRepository.delete then
            for _, pName in ipairs(phantomNames) do
                _G.GM.memberRepository:delete(pName)
            end
        end
    end

    local function setupSession()
        if self._sessionInitialized then
            runGuildDbBackfill()
            return
        end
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
        runGuildDbBackfill()

        -- Garante que todos os prefixos estejam registrados na conexão do chat
        local Register = (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) or _G.RegisterAddonMessagePrefix
        if Register then
            pcall(Register, SYNC_PREFIX)
            pcall(Register, "GM_POS")
            pcall(Register, "GuildManager")
        end

        -- Sincronização automática compassada após estabilização da conexão (12 a 16s pós-login)
        -- Protegida contra combate e instâncias: se der /reload em raide/masmorra, adia até sair para o mundo aberto
        local function executeSessionWarmup()
            if not IsInGuild or not IsInGuild() then return end
            if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                self._pendingSessionWarmup = true
                return
            end
            self._pendingSessionWarmup = false
            local myName = self._myPlayerName or (UnitName and UnitName("player")) or "Desconhecido"

            -- 1. Anuncia aos outros membros que este jogador com o Addon conectou (inclui versão local)
            local localVer = ""
            if _G.GM and _G.GM.locationService and _G.GM.locationService.getLocalAddonVersion then
                localVer = _G.GM.locationService:getLocalAddonVersion() or ""
            end
            if localVer ~= "" then
                self:enqueuePacket(string.format("LOGIN~%s~%s", myName, localVer), "GUILD")
            else
                self:enqueuePacket(string.format("LOGIN~%s", myName), "GUILD")
            end

            -- 2. Solicita os dados mais recentes aos outros membros
            self:enqueuePacket(string.format("SYNC_REQ~%s", myName), "GUILD")

            -- 3. Solicita pedidos de fabricação ativos, grupos, cards de LFG e catálogo de Rewards da guilda
            pcall(function() self:requestOrdersSync() end)
            pcall(function() self:requestGroupsSync(true) end)
            pcall(function() self:requestLFGSync(true) end)
            pcall(function() self:requestRewardsSync(true) end)
            pcall(function() self:requestDungeonRunsSync(true) end)
            pcall(function() self:requestGuildBankSync(true) end)
            pcall(function() self:requestGuildQuestsSync(true) end)

            -- 4. Transmite profissões, cards de LFG e grupos conhecidos (P2P) com espaçamento suave adicional
            if C_Timer and C_Timer.After then
                C_Timer.After(4.0, function()
                    if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                        return
                    end
                    if IsInGuild and IsInGuild() then
                        pcall(function() self:broadcastMemberProfessions(nil, nil, false, true) end)
                        pcall(function() self:syncActiveLFGCards(true, 30) end)
                        pcall(function() self:broadcastAllGroups(true, 30) end)
                    end
                end)
            end
        end

        self._executeSessionWarmup = executeSessionWarmup

        if C_Timer and C_Timer.After then
            local warmup = 12.0 + math.random(1, 4)
            C_Timer.After(warmup, executeSessionWarmup)
        end
    end

    local syncBackgroundTickerState = nil

    frame:SetScript("OnEvent", function(_, event, ...)
        if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
            setupSession()
            if syncBackgroundTickerState then
                syncBackgroundTickerState(false)
            end
            if not (IsInInstance and IsInInstance()) then
                self:flushCombatDeferredAddonMessages(false)
                flushDeferredRawAddonSends()
                if self._pendingSessionWarmup and not (InCombatLockdown and InCombatLockdown()) and self._executeSessionWarmup then
                    self._pendingSessionWarmup = false
                    if C_Timer and C_Timer.After then
                        C_Timer.After(15.0, self._executeSessionWarmup)
                    else
                        self._executeSessionWarmup()
                    end
                end
            end
        elseif event == "PLAYER_GUILD_UPDATE" then
            local unitArg = ...
            if (not unitArg or unitArg == "player") and not (InCombatLockdown and InCombatLockdown()) then
                runGuildDbBackfill()
            end
        elseif event == "CHAT_MSG_ADDON" then
            local prefix, msg, ch, sender = ...
            self:onAddonMessage(prefix, msg, ch, sender)
        elseif event == "GROUP_ROSTER_UPDATE" then
            self:onGroupRosterUpdate()
        elseif event == "PLAYER_REGEN_DISABLED" then
            if syncBackgroundTickerState then
                syncBackgroundTickerState(false)
            end
        elseif event == "PLAYER_REGEN_ENABLED" then
            if syncBackgroundTickerState then
                syncBackgroundTickerState(true)
            end
            self:flushDeferredLeaderConflicts()
            if IsInInstance and IsInInstance() then
                -- Dentro de instância, drena apenas DG_KILL / GQ_DONE pendentes (sem disparar SYNC_REQ nem bulk sync)
                self:flushCombatDeferredAddonMessages(true)
            else
                self:flushCombatDeferredAddonMessages(false)
                if self._pendingSessionWarmup and self._executeSessionWarmup then
                    self._pendingSessionWarmup = false
                    if C_Timer and C_Timer.After then
                        C_Timer.After(6.0, self._executeSessionWarmup)
                    else
                        self._executeSessionWarmup()
                    end
                end
            end
            if C_Timer and C_Timer.After then
                C_Timer.After(1.5, flushDeferredRawAddonSends)
            else
                flushDeferredRawAddonSends()
            end
        end
    end)

    if (IsLoggedIn and IsLoggedIn()) or (UnitName and UnitName("player")) then
        setupSession()
    end

    -- Conecta-se ao LocationService para detectar imediatamente a presença de pares online
    if self._locationService and self._locationService.registerListener then
        self._locationService:registerListener(function(event, peerName, peerData)
            if event == "PEER_UPDATE" and peerName and not self:isSelf(peerName) then
                self:touchPeer(peerName, true)
            end
        end)
    end

    -- Loop em segundo plano com zero OnUpdate a 60 FPS: usa C_Timer.NewTicker pausado em combate/instâncias
    local sendQueueTicker = 0
    local retransmitTicker = 0
    local deferredSyncTicker = 0
    local bulkSyncTicker = 0
    local lfgSyncTicker = 0
    local groupsSyncTicker = 0

    local function runBackgroundStep(elapsed)
        if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
            return
        end

        sendQueueTicker = sendQueueTicker + elapsed
        if sendQueueTicker >= SEND_QUEUE_INTERVAL then
            sendQueueTicker = 0
            self:processSendQueue()
        end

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

        -- Sincronização periódica P2P de Grupos Criados (A cada 3 minutos com supressão de duplicatas)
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

    local function runMemoryCleanup()
        if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
            return
        end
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
        if self._recentGroupSeen then
            for k, v in pairs(self._recentGroupSeen) do
                local ts = type(v) == "table" and (v.time or 0) or (tonumber(v) or 0)
                if (now - ts) > 1800.0 then
                    self._recentGroupSeen[k] = nil
                end
            end
        end
        if self._incomingGroupChunks then
            for gId, buf in pairs(self._incomingGroupChunks) do
                if (now - (buf.receivedAt or 0)) > 60.0 then
                    self._incomingGroupChunks[gId] = nil
                end
            end
        end
        if self._recentRewardSeen then
            for k, v in pairs(self._recentRewardSeen) do
                local ts = type(v) == "table" and (v.time or 0) or (tonumber(v) or 0)
                if (now - ts) > 600.0 then
                    self._recentRewardSeen[k] = nil
                end
            end
        end
        if self._incomingRewardChunks then
            for uId, buf in pairs(self._incomingRewardChunks) do
                if (now - (buf.createdAt or 0)) > 60.0 then
                    self._incomingRewardChunks[uId] = nil
                end
            end
        end
        if self._incomingProfTimestamps then
            for uId, entry in pairs(self._incomingProfTimestamps) do
                if (now - (entry.createdAt or 0)) > 60.0 then
                    self._incomingProfTimestamps[uId] = nil
                end
            end
        end
        -- Poda por TTL de peers offline há mais de 15 min, detecções de login e cooldowns de full sync
        if self._peers then
            for pLow, pInfo in pairs(self._peers) do
                if (now - (pInfo and pInfo.lastSeen or 0)) > 900.0 then
                    self._peers[pLow] = nil
                end
            end
        end
        if self._lastLoginDetected then
            for pLow, ts in pairs(self._lastLoginDetected) do
                if (now - (tonumber(ts) or 0)) > 3600.0 then
                    self._lastLoginDetected[pLow] = nil
                end
            end
        end
        if self._lastFullSyncWithPeer then
            for pLow, ts in pairs(self._lastFullSyncWithPeer) do
                if (now - (tonumber(ts) or 0)) > (PEER_SYNC_COOLDOWN * 2) then
                    self._lastFullSyncWithPeer[pLow] = nil
                end
            end
        end
        -- Poda por TTL/cap de notificações de grupos/LFG (2h) e conflitos de role resolvidos (24h)
        if self._notifiedGroupIds then
            local gCount = 0
            for gId, ts in pairs(self._notifiedGroupIds) do
                if type(ts) == "number" and (now - ts) > 7200.0 then
                    self._notifiedGroupIds[gId] = nil
                else
                    gCount = gCount + 1
                end
            end
            if gCount > 500 then self._notifiedGroupIds = {} end
        end
        if self._notifiedLFGIds then
            local lCount = 0
            for cId, ts in pairs(self._notifiedLFGIds) do
                if type(ts) == "number" and (now - ts) > 7200.0 then
                    self._notifiedLFGIds[cId] = nil
                else
                    lCount = lCount + 1
                end
            end
            if lCount > 500 then self._notifiedLFGIds = {} end
        end
        if self._resolvedLeaderRoleConflicts then
            local serverNow = getCurrentTimestamp()
            local cCount = 0
            for cKey, ts in pairs(self._resolvedLeaderRoleConflicts) do
                if serverNow > 0 and (serverNow - (tonumber(ts) or 0)) > 86400 then
                    self._resolvedLeaderRoleConflicts[cKey] = nil
                else
                    cCount = cCount + 1
                end
            end
            if cCount > 500 then self._resolvedLeaderRoleConflicts = {} end
        end
        -- Cap de segurança nas assinaturas de membros e profissões (evita crescimento ilimitado em sessões longas)
        if self._lastMemberSignatures then
            local mSigCount = 0
            for _ in pairs(self._lastMemberSignatures) do
                mSigCount = mSigCount + 1
                if mSigCount > 1500 then
                    self._lastMemberSignatures = {}
                    break
                end
            end
        end
        if self._lastProfSignatures then
            local pSigCount = 0
            for _ in pairs(self._lastProfSignatures) do
                pSigCount = pSigCount + 1
                if pSigCount > 2000 then
                    self._lastProfSignatures = {}
                    break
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

    if C_Timer and C_Timer.NewTicker then
        local TICK_STEP = 0.4
        local resumeToken = 0

        local function startTickerNow()
            if self._bgTicker then return end
            if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                return
            end
            self._bgTicker = C_Timer.NewTicker(TICK_STEP, function()
                runBackgroundStep(TICK_STEP)
            end)
        end

        syncBackgroundTickerState = function(withPostCombatGrace)
            local shouldPause = (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance())
            if shouldPause then
                resumeToken = resumeToken + 1
                if self._bgTicker then
                    self._bgTicker:Cancel()
                    self._bgTicker = nil
                end
                return
            end
            if self._bgTicker then return end
            if withPostCombatGrace and C_Timer.After then
                resumeToken = resumeToken + 1
                local tok = resumeToken
                C_Timer.After(3.0, function()
                    if resumeToken == tok then
                        startTickerNow()
                    end
                end)
            else
                startTickerNow()
            end
        end

        self._cleanupTicker = C_Timer.NewTicker(60.0, runMemoryCleanup)
        syncBackgroundTickerState(false)
    else
        local cleanupTicker = 0
        frame:SetScript("OnUpdate", function(_, elapsed)
            runBackgroundStep(elapsed)
            cleanupTicker = cleanupTicker + elapsed
            if cleanupTicker >= 60.0 then
                cleanupTicker = 0
                runMemoryCleanup()
            end
        end)
        syncBackgroundTickerState = function()
            if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                frame:Hide()
            else
                frame:Show()
            end
        end
        syncBackgroundTickerState(false)
    end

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
            -- Retransmite se passou tempo suficiente desde o último envio e há folga na fila compassada
            if (now - (update.lastSent or 0)) >= RETRANSMIT_INTERVAL then
                if (update.sendCount or 0) < MAX_RETRANSMIT_ATTEMPTS then
                    if sentThisPass < MAX_RETRANSMITS_PER_PASS and self:getSendQueueSize() < QUEUE_BACKPRESSURE_LIMIT then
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
