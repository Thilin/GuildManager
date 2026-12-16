---@class GMSettings
--- Entidade de domínio para configurações e personalizações do GuildManager.
GMSettings = {}
GMSettings.__index = GMSettings

local DEFAULTS = {
    language = "enUS",           -- Idioma da interface: "enUS" (Inglês, padrão) ou "ptBR" (Português)
    guildTagline = "",           -- Mensagem ou lema customizado da guilda
    defaultTab = "audit",        -- Aba inicial padrão: "audit", "logs", "groups", "settings"
    timeFormat24 = true,         -- true = 24 Horas (ex: 20:30), false = 12 Horas AM/PM
    enableChatMentions = true,   -- Autocomplete e realce de menções com @ no chat
    enableMentionSound = true,   -- Tocar alerta sonoro ao ser mencionado
    enableMentionFlash = true,   -- Piscar a aba de chat ao receber menção
    mentionSoundChoice = "whisper", -- "whisper", "raid", "ready", "coin"
    disableChatFading = true,    -- Desativar desvanecimento do chat (mantém histórico sempre visível)
    showMinimapButton = true,    -- Exibir ícone do GuildManager no minimapa
    minimapPos = 215,            -- Ângulo de posição no minimapa
    showMinimapPins = true,      -- Exibir marcadores dos colegas no minimapa
    clampMinimapPins = false,    -- Fixar membros distantes na borda do minimapa (desativado por padrão: somem fora de alcance)
    autoScanRoster = true,       -- Varredura automática do roster ao conectar e em eventos
    showOfflineMembers = true,   -- Exibir membros desconectados na auditoria
    notifyNewRecruit = true,     -- Notificar no chat local ao identificar novo membro
    logLevelUp = true,           -- Registrar logs de aumento de nível
    logPromoteDemote = true,     -- Registrar logs de promoção e rebaixamento
    logNotes = true,             -- Registrar logs de alteração de notas públicas e de oficial
    logJoinLeave = true,         -- Registrar logs de entrada, saída e expulsão
    logRetentionDays = 60,       -- Dias de retenção de histórico (0 = ilimitado, 30, 60, 90, 180)
    confirmGroupDelete = true,   -- Solicitar confirmação ao excluir grupos

    -- Agenda & Eventos
    notifyBirthdaysOnLogin = true,    -- Notificar no chat local sobre aniversários de hoje ao conectar
    notifyUpcomingEvents = true,      -- Notificar no chat local sobre eventos agendados para hoje
    confirmEventDelete = true,        -- Solicitar confirmação ao excluir eventos da agenda
    calendarOnlyAddonUsers = false,   -- Exibir no calendário informações apenas de membros que possuem o addon (padrão false)
    birthdayLookaheadDays = 30,       -- Dias de antecedência para listar próximos aniversariantes (7, 14, 30, 60)
    defaultEventTime = "20:00",       -- Horário padrão sugerido ao criar eventos
    enableJoinDatePromotions = false, -- Flag para promoção por Data de Entrada na guilda
    rankPromotionDays = {},           -- Tabela com dias necessários por cargo { [rankName] = dias }

    -- Rewards
    rewardsOnlyAddonUsers = false,    -- Exibir na tela de Rewards apenas membros que possuem o addon (padrão false)

    -- Mapa Mundial & Rastreamento
    showWorldMapButton = true,        -- Exibir botão do GuildManager no Mapa Mundial
    autoScanWorldMap = true,          -- Escanear membros da guilda automaticamente ao abrir o mapa
    showMapPins = true,               -- Exibir marcadores dos colegas no mapa
    highlightSelfOnMap = true,        -- Destacar localização do próprio jogador no mapa
    disableWorldMapMemberPins = false, -- Desativar completamente os pins de membros no Mapa do Jogo (requer /reload)

    -- Grupos
    autoAssignGroupRole = true,       -- Sugerir função automaticamente baseado na classe do jogador

    -- Auditoria & Alertas
    notifyMemberLevelUp = false,      -- Avisar no chat local quando um membro subir de nível (desativado por padrão)
    logRejoin = true,                 -- Registrar logs de retorno à guilda (membros que já saíram)
    enableSyncChatLog = false,        -- Exibir mensagens de sincronização P2P no chat (desativado por padrão)
}

local function shallowCopyTable(tbl)
    local out = {}
    if type(tbl) == "table" then
        for k, v in pairs(tbl) do
            out[k] = v
        end
    end
    return out
end

--- Construtor da entidade GMSettings.
---@param data table|nil
---@return GMSettings
function GMSettings:new(data)
    local instance = setmetatable({}, self)
    data = data or {}

    for k, defaultVal in pairs(DEFAULTS) do
        local raw = data[k]
        if raw ~= nil then
            if type(defaultVal) == "table" then
                instance["_" .. k] = (type(raw) == "table") and shallowCopyTable(raw) or shallowCopyTable(defaultVal)
            else
                instance["_" .. k] = raw
            end
        else
            if type(defaultVal) == "table" then
                instance["_" .. k] = shallowCopyTable(defaultVal)
            else
                instance["_" .. k] = defaultVal
            end
        end
    end

    return instance
end

function GMSettings:getDefaults()
    local copy = {}
    for k, v in pairs(DEFAULTS) do
        copy[k] = (type(v) == "table") and shallowCopyTable(v) or v
    end
    return copy
end

-- Getters
function GMSettings:getLanguage() return self._language or "enUS" end
function GMSettings:getGuildTagline() return self._guildTagline or "" end
function GMSettings:getDefaultTab()
    local t = self._defaultTab or "audit"
    if t == "professions" then return "audit" end
    return t
end
function GMSettings:isTimeFormat24() return self._timeFormat24 == true end
function GMSettings:isChatMentionsEnabled() return self._enableChatMentions ~= false end
function GMSettings:isMentionSoundEnabled() return self._enableMentionSound ~= false end
function GMSettings:isMentionFlashEnabled() return self._enableMentionFlash ~= false end
function GMSettings:getMentionSoundChoice() return self._mentionSoundChoice or "whisper" end
function GMSettings:isDisableChatFading() return self._disableChatFading ~= false end
function GMSettings:isShowMinimapButton() return self._showMinimapButton ~= false end
function GMSettings:getMinimapPos() return tonumber(self._minimapPos) or 215 end
function GMSettings:isAutoScanRoster() return self._autoScanRoster ~= false end
function GMSettings:isShowOfflineMembers() return self._showOfflineMembers ~= false end
function GMSettings:isNotifyNewRecruit() return self._notifyNewRecruit ~= false end
function GMSettings:isLogLevelUp() return self._logLevelUp ~= false end
function GMSettings:isLogPromoteDemote() return self._logPromoteDemote ~= false end
function GMSettings:isLogNotes() return self._logNotes ~= false end
function GMSettings:isLogJoinLeave() return self._logJoinLeave ~= false end
function GMSettings:getLogRetentionDays() return tonumber(self._logRetentionDays) or 60 end
function GMSettings:isConfirmGroupDelete() return self._confirmGroupDelete ~= false end

function GMSettings:isNotifyBirthdaysOnLogin() return self._notifyBirthdaysOnLogin ~= false end
function GMSettings:isNotifyUpcomingEvents() return self._notifyUpcomingEvents ~= false end
function GMSettings:isConfirmEventDelete() return self._confirmEventDelete ~= false end
function GMSettings:isCalendarOnlyAddonUsers() return self._calendarOnlyAddonUsers == true end
function GMSettings:isRewardsOnlyAddonUsers() return self._rewardsOnlyAddonUsers == true end
function GMSettings:getBirthdayLookaheadDays() return tonumber(self._birthdayLookaheadDays) or 30 end
function GMSettings:getDefaultEventTime() return self._defaultEventTime or "20:00" end
function GMSettings:isJoinDatePromotionsEnabled() return self._enableJoinDatePromotions == true end
function GMSettings:getRankPromotionDays() return self._rankPromotionDays or {} end

function GMSettings:isShowMinimapPins() return self._showMinimapPins ~= false end
function GMSettings:isClampMinimapPins() return self._clampMinimapPins == true end

function GMSettings:isShowWorldMapButton() return self._showWorldMapButton ~= false end
function GMSettings:isAutoScanWorldMap() return self._autoScanWorldMap ~= false end
function GMSettings:isShowMapPins() return self._showMapPins ~= false end
function GMSettings:isHighlightSelfOnMap() return self._highlightSelfOnMap ~= false end
function GMSettings:isDisableWorldMapMemberPins() return self._disableWorldMapMemberPins == true end

function GMSettings:isAutoAssignGroupRole() return self._autoAssignGroupRole ~= false end
function GMSettings:isNotifyMemberLevelUp() return self._notifyMemberLevelUp == true end
function GMSettings:isLogRejoin() return self._logRejoin ~= false end
function GMSettings:isSyncChatLogEnabled() return self._enableSyncChatLog == true end

-- Setters
function GMSettings:setLanguage(val)
    if val == "ptBR" or val == "enUS" then
        self._language = val
    else
        self._language = "enUS"
    end
end
function GMSettings:setGuildTagline(val) self._guildTagline = tostring(val or "") end
function GMSettings:setDefaultTab(val)
    local t = tostring(val or "audit")
    if t == "professions" then t = "audit" end
    self._defaultTab = t
end
function GMSettings:setTimeFormat24(val) self._timeFormat24 = (val == true) end
function GMSettings:setChatMentionsEnabled(val) self._enableChatMentions = (val == true) end
function GMSettings:setMentionSoundEnabled(val) self._enableMentionSound = (val == true) end
function GMSettings:setMentionFlashEnabled(val) self._enableMentionFlash = (val == true) end
function GMSettings:setMentionSoundChoice(val) self._mentionSoundChoice = tostring(val or "whisper") end
function GMSettings:setDisableChatFading(val) self._disableChatFading = (val == true) end
function GMSettings:setShowMinimapButton(val) self._showMinimapButton = (val == true) end
function GMSettings:setMinimapPos(val) self._minimapPos = tonumber(val) or 215 end
function GMSettings:setShowMinimapPins(val) self._showMinimapPins = (val == true) end
function GMSettings:setClampMinimapPins(val) self._clampMinimapPins = (val == true) end
function GMSettings:setAutoScanRoster(val) self._autoScanRoster = (val == true) end
function GMSettings:setShowOfflineMembers(val) self._showOfflineMembers = (val == true) end
function GMSettings:setNotifyNewRecruit(val) self._notifyNewRecruit = (val == true) end
function GMSettings:setLogLevelUp(val) self._logLevelUp = (val == true) end
function GMSettings:setLogPromoteDemote(val) self._logPromoteDemote = (val == true) end
function GMSettings:setLogNotes(val) self._logNotes = (val == true) end
function GMSettings:setLogJoinLeave(val) self._logJoinLeave = (val == true) end
function GMSettings:setLogRetentionDays(val) self._logRetentionDays = tonumber(val) or 60 end
function GMSettings:setConfirmGroupDelete(val) self._confirmGroupDelete = (val == true) end

function GMSettings:setNotifyBirthdaysOnLogin(val) self._notifyBirthdaysOnLogin = (val == true) end
function GMSettings:setNotifyUpcomingEvents(val) self._notifyUpcomingEvents = (val == true) end
function GMSettings:setConfirmEventDelete(val) self._confirmEventDelete = (val == true) end
function GMSettings:setCalendarOnlyAddonUsers(val) self._calendarOnlyAddonUsers = (val == true) end
function GMSettings:setRewardsOnlyAddonUsers(val) self._rewardsOnlyAddonUsers = (val == true) end
function GMSettings:setBirthdayLookaheadDays(val) self._birthdayLookaheadDays = tonumber(val) or 30 end
function GMSettings:setDefaultEventTime(val) self._defaultEventTime = tostring(val or "20:00") end
function GMSettings:setJoinDatePromotionsEnabled(val) self._enableJoinDatePromotions = (val == true) end
function GMSettings:setRankPromotionDays(val)
    if type(val) == "table" then
        self._rankPromotionDays = val
    else
        self._rankPromotionDays = {}
    end
end

function GMSettings:setShowWorldMapButton(val) self._showWorldMapButton = (val == true) end
function GMSettings:setAutoScanWorldMap(val) self._autoScanWorldMap = (val == true) end
function GMSettings:setShowMapPins(val) self._showMapPins = (val == true) end
function GMSettings:setHighlightSelfOnMap(val) self._highlightSelfOnMap = (val == true) end
function GMSettings:setDisableWorldMapMemberPins(val) self._disableWorldMapMemberPins = (val == true) end

function GMSettings:setAutoAssignGroupRole(val) self._autoAssignGroupRole = (val == true) end
function GMSettings:setNotifyMemberLevelUp(val) self._notifyMemberLevelUp = (val == true) end
function GMSettings:setLogRejoin(val) self._logRejoin = (val == true) end
function GMSettings:setSyncChatLogEnabled(val) self._enableSyncChatLog = (val == true) end

-- Aliases com os nomes exatos das chaves de DEFAULTS para SettingsService:get/set sempre invocarem os métodos validados
GMSettings.isEnableChatMentions = GMSettings.isChatMentionsEnabled
GMSettings.setEnableChatMentions = GMSettings.setChatMentionsEnabled
GMSettings.isEnableMentionSound = GMSettings.isMentionSoundEnabled
GMSettings.setEnableMentionSound = GMSettings.setMentionSoundEnabled
GMSettings.isEnableMentionFlash = GMSettings.isMentionFlashEnabled
GMSettings.setEnableMentionFlash = GMSettings.setMentionFlashEnabled
GMSettings.isEnableJoinDatePromotions = GMSettings.isJoinDatePromotionsEnabled
GMSettings.setEnableJoinDatePromotions = GMSettings.setJoinDatePromotionsEnabled
GMSettings.isEnableSyncChatLog = GMSettings.isSyncChatLogEnabled
GMSettings.setEnableSyncChatLog = GMSettings.setSyncChatLogEnabled

--- Serializa as configurações para uma tabela limpa (com cópia isolada de subtabelas).
---@return table
function GMSettings:serialize()
    local result = {}
    for k, defaultVal in pairs(DEFAULTS) do
        local val = self["_" .. k]
        if type(defaultVal) == "table" then
            result[k] = shallowCopyTable(val)
        else
            result[k] = val
        end
    end
    return result
end

_G.GMSettings = GMSettings
if _G.GM then
    _G.GM.Settings = GMSettings
end
