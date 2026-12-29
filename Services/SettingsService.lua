---@class SettingsService
---@field private _db table @Tabela raiz persistente (_G.GM_DB)
---@field private _guildDb table|nil @Tabela da partição da guilda ativa (para configs por guilda e estatísticas)
---@field private _settings GMSettings
---@field private _logRepository LogRepository|nil
---@field private _memberService MemberService|nil
---@field private _guildRosterService GuildRosterService|nil
---@field private _listeners function[]
SettingsService = {}
SettingsService.__index = SettingsService

-- Chaves específicas por guilda (também espelhadas em _G.GM_DB.settings para retrocompatibilidade)
local GUILD_SCOPED_KEYS = {
    guildTagline = true,
    enableJoinDatePromotions = true,
    rankPromotionDays = true,
}

local function copyShallow(tbl)
    local out = {}
    if type(tbl) == "table" then
        for k, v in pairs(tbl) do
            out[k] = v
        end
    end
    return out
end

--- Migra configurações salvas em partições antigas (_G.GM_DB.guilds[k].settings) para a tabela raiz _G.GM_DB.settings
--- uma única vez, recuperando preferências que ficaram presas por guilda em versões anteriores.
---@param rootDb table
---@param activeGuildDb table|nil
local function migrateLegacyGuildSettingsToRoot(rootDb, activeGuildDb)
    if type(rootDb) ~= "table" then return end
    if type(rootDb.settings) ~= "table" then rootDb.settings = {} end
    if rootDb.settings._settingsMigratedV2 == true then return end

    local defaults = GMSettings:getDefaults()
    local candidates = {}

    if type(activeGuildDb) == "table" and type(activeGuildDb.settings) == "table" then
        table.insert(candidates, activeGuildDb.settings)
    end
    if type(rootDb.guilds) == "table" then
        -- Ordena partições pela quantidade de chaves não-padrão para priorizar a partição mais configurada
        local extra = {}
        for _, gDb in pairs(rootDb.guilds) do
            if type(gDb) == "table" and type(gDb.settings) == "table" and gDb ~= activeGuildDb then
                local score = 0
                for k, v in pairs(gDb.settings) do
                    if defaults[k] ~= nil and v ~= defaults[k] then
                        score = score + 1
                    end
                end
                if score > 0 then
                    table.insert(extra, { tbl = gDb.settings, score = score })
                end
            end
        end
        table.sort(extra, function(a, b) return a.score > b.score end)
        for _, item in ipairs(extra) do
            table.insert(candidates, item.tbl)
        end
    end

    for _, src in ipairs(candidates) do
        for k, v in pairs(src) do
            if defaults[k] ~= nil then
                local cur = rootDb.settings[k]
                local isRootUnset = (cur == nil) or (type(cur) == "table" and next(cur) == nil)
                if isRootUnset then
                    if type(v) == "table" then
                        if next(v) ~= nil then
                            rootDb.settings[k] = copyShallow(v)
                        end
                    else
                        rootDb.settings[k] = v
                    end
                end
            end
        end
    end

    rootDb.settings._settingsMigratedV2 = true
end

--- Construtor do serviço de configurações.
--- Ancora sempre na tabela raiz persistente (_G.GM_DB) para que configurações JAMAIS sejam salvas em tabelas temporárias.
---@param db table @Tabela raiz GM_DB (ou partição ativa como fallback)
---@param logRepository LogRepository|nil
---@param memberService MemberService|nil
---@param guildRosterService GuildRosterService|nil
---@param guildDb table|nil @Tabela da guilda ativa (opcional)
---@return SettingsService
function SettingsService:new(db, logRepository, memberService, guildRosterService, guildDb)
    local instance = setmetatable({}, self)

    -- Garante que self._db seja SEMPRE a tabela raiz persistente _G.GM_DB quando disponível
    local rootDb = (type(_G.GM_DB) == "table" and _G.GM_DB) or db or {}
    instance._db = rootDb
    instance._guildDb = (type(guildDb) == "table" and guildDb ~= rootDb) and guildDb or nil

    if type(instance._db.settings) ~= "table" then
        instance._db.settings = {}
    end

    -- Migração única de configurações presas em partições de guilda (versões anteriores)
    migrateLegacyGuildSettingsToRoot(instance._db, instance._guildDb)

    -- Flags únicas de migração (agora preservadas em disco porque save() atualiza in-place!)
    if instance._db.settings._syncChatFlagInit ~= true then
        if instance._db.settings.enableSyncChatLog == nil then
            instance._db.settings.enableSyncChatLog = false
        end
        instance._db.settings._syncChatFlagInit = true
    end

    if instance._db.settings._clampPinsInit ~= true then
        if instance._db.settings.clampMinimapPins == nil then
            instance._db.settings.clampMinimapPins = false
        end
        instance._db.settings._clampPinsInit = true
    end

    instance._logRepository = logRepository
    instance._memberService = memberService
    instance._guildRosterService = guildRosterService
    instance._listeners = {}
    instance._autoPurgedLogTables = setmetatable({}, { __mode = "k" })

    -- Carrega entidade GMSettings mesclando com os dados persistidos na raiz
    instance._settings = GMSettings:new(instance._db.settings)
    if instance._guildDb then
        instance:_loadGuildScopedSettings(instance._guildDb)
    end

    if _G.GM and _G.GM.SetLocale then
        _G.GM.SetLocale(instance._settings:getLanguage(), true)
    end
    -- Garante sincronismo inicial dos dados preservando metadados
    instance:save()

    -- Aplica purge automático por retenção e teto máximo no startup
    instance:runStartupLogPurge()

    return instance
end

--- Carrega chaves específicas da guilda (tagline, promoção por data) da partição da guilda ativa,
--- restaurando defaults quando a nova guilda ainda não possui valores próprios (evita vazamento da Guilda A para B).
---@param guildDb table|nil
function SettingsService:_loadGuildScopedSettings(guildDb)
    local defaults = self._settings and self._settings.getDefaults and self._settings:getDefaults() or {}
    local gs = (type(guildDb) == "table" and type(guildDb.settings) == "table") and guildDb.settings or {}

    if gs.guildTagline ~= nil then
        self._settings:setGuildTagline(gs.guildTagline)
    else
        self._settings:setGuildTagline(defaults.guildTagline or "")
    end

    if gs.enableJoinDatePromotions ~= nil then
        self._settings:setJoinDatePromotionsEnabled(gs.enableJoinDatePromotions == true)
    else
        self._settings:setJoinDatePromotionsEnabled(defaults.enableJoinDatePromotions == true)
    end

    if type(gs.rankPromotionDays) == "table" then
        self._settings:setRankPromotionDays(copyShallow(gs.rankPromotionDays))
    else
        self._settings:setRankPromotionDays({})
    end
end

--- Atualiza a referência da partição de guilda ativa (chamado por GM.switchActiveGuild).
--- Nunca desconecta _db de _G.GM_DB!
---@param guildDb table|nil
function SettingsService:setGuildDatabase(guildDb)
    if type(_G.GM_DB) == "table" and self._db ~= _G.GM_DB then
        self._db = _G.GM_DB
        if type(self._db.settings) ~= "table" then
            self._db.settings = {}
        end
    end

    -- Só vincula _guildDb se for realmente uma tabela de guilda persistente (não fallback vazio)
    local isPersistedGuild = false
    if type(guildDb) == "table" and type(_G.GM_DB) == "table" and type(_G.GM_DB.guilds) == "table" then
        for _, g in pairs(_G.GM_DB.guilds) do
            if g == guildDb then
                isPersistedGuild = true
                break
            end
        end
    end

    self._guildDb = isPersistedGuild and guildDb or nil
    -- Sempre recarrega/reseta chaves guild-scoped ao trocar de guilda (ou sair de guilda)
    self:_loadGuildScopedSettings(self._guildDb)
    if self._guildDb then
        self:runStartupLogPurge()
    end
end

--- Retorna a entidade de configurações em memória.
---@return GMSettings
function SettingsService:getSettings()
    return self._settings
end

--- Obtém o valor de uma configuração pelo identificador.
---@param key string
---@param defaultVal any|nil
---@return any
function SettingsService:get(key, defaultVal)
    local getter = self._settings["get" .. key:sub(1, 1):upper() .. key:sub(2)]
    if type(getter) == "function" then
        return getter(self._settings)
    end
    local isGetter = self._settings["is" .. key:sub(1, 1):upper() .. key:sub(2)]
    if type(isGetter) == "function" then
        return isGetter(self._settings)
    end
    if self._settings["_" .. key] ~= nil then
        return self._settings["_" .. key]
    end
    return defaultVal
end

--- Define o valor de uma configuração e persiste.
---@param key string
---@param val any
function SettingsService:set(key, val)
    local setter = self._settings["set" .. key:sub(1, 1):upper() .. key:sub(2)]
    if type(setter) == "function" then
        setter(self._settings, val)
    else
        self._settings["_" .. key] = val
    end
    self:save()
    if key == "language" and _G.GM and _G.GM.SetLocale then
        _G.GM.SetLocale(val, true)
    end
    self:notifyListeners(key, val)
end

--- Salva a entidade de configurações IN-PLACE na tabela raiz GM_DB.settings (preservando metadados e flags de migração)
--- e espelha chaves específicas da guilda na partição da guilda ativa.
function SettingsService:save()
    if not self._settings then return end
    if type(_G.GM_DB) == "table" then
        self._db = _G.GM_DB
    end
    if not self._db then return end
    if type(self._db.settings) ~= "table" then
        self._db.settings = {}
    end

    local serialized = self._settings:serialize()
    for k, v in pairs(serialized) do
        -- Chaves específicas da guilda ficam estritamente na partição da guilda ativa (evita contaminar outras guildas)
        if not GUILD_SCOPED_KEYS[k] then
            self._db.settings[k] = v
        end
    end

    if type(self._guildDb) == "table" then
        if type(self._guildDb.settings) ~= "table" then
            self._guildDb.settings = {}
        end
        for k in pairs(GUILD_SCOPED_KEYS) do
            local v = serialized[k]
            self._guildDb.settings[k] = (type(v) == "table") and copyShallow(v) or v
        end
    end
end

--- Restaura todas as configurações para os valores de fábrica.
function SettingsService:resetToDefaults()
    local defaults = self._settings:getDefaults()
    self._settings = GMSettings:new(defaults)
    self:save()
    if _G.GM and _G.GM.SetLocale then
        _G.GM.SetLocale("enUS", true)
    end
    self:notifyListeners("*", nil)
end

--- Registra um listener que é acionado quando uma configuração muda.
---@param callback function(key: string, val: any)
function SettingsService:registerListener(callback)
    if type(callback) == "function" then
        table.insert(self._listeners, callback)
    end
end

--- Notifica todos os listeners registrados.
---@param key string
---@param val any
function SettingsService:notifyListeners(key, val)
    for _, cb in ipairs(self._listeners) do
        pcall(cb, key, val, self._settings)
    end
end

--- Executa purge automático de logs no startup/troca de guilda (uma vez por tabela de logs na sessão).
---@return number @Quantidade de registros removidos
function SettingsService:runStartupLogPurge()
    if not self._logRepository then
        return 0
    end
    local rawLogs = self._logRepository.getAllRaw and self._logRepository:getAllRaw()
    if type(rawLogs) ~= "table" or #rawLogs == 0 then
        return 0
    end
    if not self._autoPurgedLogTables then
        self._autoPurgedLogTables = setmetatable({}, { __mode = "k" })
    end
    if self._autoPurgedLogTables[rawLogs] then
        return 0
    end
    self._autoPurgedLogTables[rawLogs] = true
    return self:purgeOldLogs()
end

--- Executa limpeza de logs antigos com base na retenção configurada e aplica teto máximo de logs.
---@param maxLogs number|nil @Teto máximo opcional (padrão: LogRepository.DEFAULT_MAX_LOGS)
---@return number @Quantidade de registros removidos
function SettingsService:purgeOldLogs(maxLogs)
    if not self._logRepository then
        return 0
    end

    local purged = 0
    local days = self._settings and self._settings.getLogRetentionDays and self._settings:getLogRetentionDays() or 0
    if days > 0 and self._logRepository.purgeOlderThan then
        local now = (GetServerTime and GetServerTime()) or (time and time()) or 0
        if now > 0 then
            local cutoff = now - (days * 86400)
            purged = purged + self._logRepository:purgeOlderThan(cutoff)
        end
    end

    if self._logRepository.enforceCap then
        local limit = maxLogs or (LogRepository and LogRepository.DEFAULT_MAX_LOGS) or 4000
        purged = purged + self._logRepository:enforceCap(limit)
    end

    return purged
end

--- Retorna estatísticas gerais da guilda e do Addon para exibição informativa.
---@return table @{ guildName, totalMembers, totalGroups, totalLogs, version }
function SettingsService:getGuildStats()
    local gName = "Guilda"
    if GetGuildInfo then
        local name = GetGuildInfo("player")
        if name and name ~= "" then gName = name end
    end

    local activeDb = self._guildDb
        or (_G.GM and _G.GM.database and _G.GM.database.getActiveDatabase and _G.GM.database:getActiveDatabase())
        or self._db

    local totalMembers = 0
    if self._memberService and self._memberService.getAllMembers then
        local mList = self._memberService:getAllMembers()
        totalMembers = mList and #mList or 0
    elseif activeDb and type(activeDb.members) == "table" then
        for _ in pairs(activeDb.members) do totalMembers = totalMembers + 1 end
    end

    local totalGroups = 0
    if activeDb and type(activeDb.groups) == "table" then
        for _ in pairs(activeDb.groups) do totalGroups = totalGroups + 1 end
    end

    local totalLogs = 0
    if self._logRepository and self._logRepository.count then
        totalLogs = self._logRepository:count()
    elseif activeDb and type(activeDb.logs) == "table" then
        totalLogs = #activeDb.logs
    end

    return {
        guildName = gName,
        totalMembers = totalMembers,
        totalGroups = totalGroups,
        totalLogs = totalLogs,
        version = (self._db and self._db.version) or "1.4.3",
    }
end

_G.SettingsService = SettingsService
