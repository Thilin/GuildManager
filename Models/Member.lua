---@class Member
--- [Campos Nativos da Blizzard]
---@field _name string @Nome do personagem (sem realm ou com realm)
---@field _raceID string|number @Identificador ou nome da raça
---@field _rankName string @Nome do cargo/rank do membro na guilda (ex: "Oficial", "Membro")
---@field _rankIndex number @Índice do rank (0 = Guild Master, números maiores = ranks inferiores)
---@field _level number @Nível atual do personagem (1-60/70/80...)
---@field _classDisplayName string @Nome localizado da classe (ex: "Guerreiro", "Mago")
---@field _zone string @Zona atual onde o jogador está conectado (ex: "Ventobravo")
---@field _publicNote string @Nota pública da guilda (visível para todos os membros)
---@field _officerNote string @Nota de oficial (visível apenas para oficiais/GM)
---@field _isOnline boolean @Indica se o jogador está online no momento
---@field _status number @Status do jogador (0: Online, 1: AFK/Ausente, 2: DND/Não Perturbe)
---@field _class string @Token em inglês da classe (ex: "WARRIOR", "MAGE" - usado para cores de classe)
---@field _guid string @Identificador único global do personagem no WoW (GUID)
---
--- [Campos Customizados do Addon]
---@field _customNote string @Nota interna personalizada criada pela gestão da guilda
---@field _alts string[] @Lista de nomes dos personagens secundários (alts) associados
---@field _birthday string @Data de aniversário do jogador (formato MM/DD)
---@field _dateJoin string @Data em que o jogador entrou na guilda (formato AAAA-MM-DD)
---@field _dateLeft string @Última data em que o jogador saiu da guilda
---@field _lastRank string @Último cargo do jogador
---@field _timesLeft number @Quantidade de vezes que o jogador saiu e retornou à guilda
---@field _isMain boolean @Define se este personagem é o principal (Main) ou um Alt
---@field _isInGuild boolean @Indica se o jogador ainda pertence à guilda ou já saiu
---@field _recruiter string @Nome do membro que recrutou/convidou este jogador
Member = {}
Member.__index = Member

--- Construtor da entidade Member.
--- Recebe uma tabela com os atributos e instancia o objeto de domínio
---@param data table @Tabela com os valores iniciais do membro
---@return Member
function Member:new(data)
    local instance = setmetatable({}, self)
    data = data or {}

        -- Atributos nativos da API da Blizzard:
    instance._name = data.name or ""
    instance._race = data.race or data.raceName or (type(data.raceID) == "string" and data.raceID or "")
    instance._raceID = data.raceID or instance._race
    instance._rankName = data.rankName or ""
    instance._rankIndex = data.rankIndex or 0
    instance._level = data.level or 1
    instance._classDisplayName = data.classDisplayName or ""
    instance._zone = data.zone or ""
    instance._publicNote = data.publicNote or ""
    instance._officerNote = data.officerNote or ""
    instance._isOnline = data.isOnline or false
    instance._lastOnline = data.lastOnline or ""
    instance._status = data.status or 0
    instance._class = data.class or ""
    instance._achievementPoints = tonumber(data.achievementPoints) or 0
    instance._achievementRank = tonumber(data.achievementRank) or 0
    instance._guid = data.guid or ""

        -- Atributos customizados e gerenciais do Addon:
    instance._customNote = data.customNote or ""
    instance._alts = data.alts or {}
    instance._birthday = data.birthday or ""
    instance._dateJoin = data.dateJoin or ""
    instance._dateLeft = data.dateLeft or ""
    instance._lastRank = data.lastRank or ""
    instance._timesLeft = data.timesLeft or 0
    if data.isMain ~= nil then
        instance._isMain = (data.isMain == true)
    else
        instance._isMain = true
    end
    if data.isInGuild ~= nil then
        instance._isInGuild = (data.isInGuild == true)
    else
        instance._isInGuild = true
    end
    instance._recruiter = data.recruiter or ""
    instance._role = data.role or ""
    if data.rolePendingLeaderConfirm ~= nil then
        instance._rolePendingLeaderConfirm = (data.rolePendingLeaderConfirm == true)
    else
        instance._rolePendingLeaderConfirm = ((instance._role or "") ~= "")
    end
    instance._customDataTimestamp = tonumber(data.customDataTimestamp) or 0
    instance._professions = data.professions or {}
    instance._professionsTimestamp = tonumber(data.professionsTimestamp) or 0
    instance._rewards = {}
    if type(data.rewards) == "table" then
        for rId, mult in pairs(data.rewards) do
            local n = tonumber(mult)
            if rId ~= nil and n and n > 0 then
                instance._rewards[tostring(rId)] = n
            end
        end
    end
    instance._rewardsTimestamp = tonumber(data.rewardsTimestamp) or 0

    return instance
end

--- Obtém o nome do membro.
---@return string
function Member:getName()
    return self._name
end

--- Define o nome do membro com validação.
---@param name string
function Member:setName(name)
    if type(name) == "string" and name ~= "" then
        self._name = name
    end
end

--- Obtém o nível atual do membro.
---@return number
function Member:getLevel()
    return self._level
end

--- Define o nível do membro com validação de limites (1 a 80).
---@param level number
function Member:setLevel(level)
    local n = tonumber(level)
    if n and n >= 1 and n <= 80 then
        self._level = n
    end
end

--- Obtém o token da classe em inglês (ex: "WARRIOR").
---@return string
function Member:getClass()
    return self._class
end

--- Define o token da classe.
---@param class string
function Member:setClass(class)
    if type(class) == "string" then
        self._class = class
    end
end

--- Obtém o nome localizado da classe (ex: "Guerreiro").
---@return string
function Member:getClassDisplayName()
    return self._classDisplayName
end

--- Define o nome localizado da classe.
---@param displayName string
function Member:setClassDisplayName(displayName)
    if type(displayName) == "string" then
        self._classDisplayName = displayName
    end
end

--- Obtém o cargo/rank na guilda.
---@return string
function Member:getRankName()
    return self._rankName
end

--- Define o cargo na guilda.
---@param rankName string
function Member:setRankName(rankName)
    if type(rankName) == "string" then
        self._rankName = rankName
    end
end

--- Obtém o índice numérico do rank.
---@return number
function Member:getRankIndex()
    return self._rankIndex
end

--- Define o índice numérico do rank.
---@param rankIndex number
function Member:setRankIndex(rankIndex)
    local n = tonumber(rankIndex)
    if n then
        self._rankIndex = n
    end
end

--- Obtém a zona onde o jogador se encontra.
---@return string
function Member:getZone()
    return self._zone
end

--- Define a zona atual do jogador.
---@param zone string
function Member:setZone(zone)
    if type(zone) == "string" then
        self._zone = zone
    end
end

--- Verifica se o jogador está conectado no momento.
---@return boolean
function Member:isOnline()
    return self._isOnline
end

--- Define se o jogador está conectado.
---@param isOnline boolean
function Member:setOnline(isOnline)
    self._isOnline = (isOnline == true)
end

--- Obtém o tempo desde a última vez que o membro esteve online.
---@return string
function Member:getLastOnline()
    local raw = self._lastOnline or ""
    if raw == "" then return "" end
    local isEn = (_G.GM and _G.GM.GetLocale and _G.GM.GetLocale() == "enUS")
    if isEn then
        if raw == "< 1 hora" then return "< 1 hr" end
        local d = raw:match("^(%d+)%s+d%s+atr")
        if d then return d .. " d ago" end
        local h = raw:match("^(%d+)%s+h%s+atr")
        if h then return h .. " h ago" end
        local m = raw:match("^(%d+)%s+mês") or raw:match("^(%d+)%s+mes")
        if m then return m .. (tonumber(m) == 1 and " mo ago" or " mos ago") end
        local y = raw:match("^(%d+)%s+ano")
        if y then return y .. (tonumber(y) == 1 and " yr ago" or " yrs ago") end
    else
        if raw == "< 1 hr" then return "< 1 hora" end
        local d = raw:match("^(%d+)%s+d%s+ago")
        if d then return d .. " d atrás" end
        local h = raw:match("^(%d+)%s+h%s+ago")
        if h then return h .. " h atrás" end
        local m = raw:match("^(%d+)%s+mos?%s+ago")
        if m then return m .. (tonumber(m) == 1 and " mês atrás" or " meses atrás") end
        local y = raw:match("^(%d+)%s+yrs?%s+ago")
        if y then return y .. (tonumber(y) == 1 and " ano atrás" or " anos atrás") end
    end
    return raw
end

--- Define o tempo desde a última vez que o membro esteve online.
---@param lastOnline string
function Member:setLastOnline(lastOnline)
    self._lastOnline = tostring(lastOnline or "")
end

--- Obtém a nota pública da guilda.
---@return string
function Member:getPublicNote()
    return self._publicNote
end

--- Define a nota pública da guilda.
---@param note string
function Member:setPublicNote(note)
    self._publicNote = tostring(note or "")
end

--- Obtém a nota de oficial da guilda.
---@return string
function Member:getOfficerNote()
    return self._officerNote
end

--- Define a nota de oficial da guilda.
---@param note string
function Member:setOfficerNote(note)
    self._officerNote = tostring(note or "")
end

--- Obtém a nota gerencial customizada do GuildManager.
---@return string
function Member:getCustomNote()
    return self._customNote
end

--- Define a nota gerencial customizada do GuildManager.
---@param note string
function Member:setCustomNote(note)
    self._customNote = tostring(note or "")
end

--- Obtém a lista de nomes dos alts vinculados.
---@return string[]
function Member:getAlts()
    return self._alts
end

--- Define a lista de alts vinculados.
---@param alts string[]
function Member:setAlts(alts)
    self._alts = {}
    if type(alts) == "table" then
        local seen = {}
        local myNameLower = (self._name or ""):lower()
        for _, name in ipairs(alts) do
            if type(name) == "string" and name ~= "" then
                local lower = name:lower()
                if lower ~= myNameLower and not seen[lower] then
                    seen[lower] = true
                    table.insert(self._alts, name)
                end
            end
        end
    end
end

--- Adiciona um personagem secundário (alt) à lista deste membro.
--- Evita duplicações e não permite adicionar o próprio membro como alt dele mesmo.
---@param altName string
---@return boolean @Retorna true se adicionado com sucesso
function Member:addAlt(altName)
    if type(altName) ~= "string" or altName == "" or altName == self._name then
        return false
    end

    -- Verifica se já está presente na lista
    for _, name in ipairs(self._alts) do
        if string.lower(name) == string.lower(altName) then
            return false
        end
    end

    -- Insere o alt na lista
    table.insert(self._alts, altName)
    return true
end

--- Remove um personagem secundário da lista deste membro.
---@param altName string
---@return boolean @Retorna true se removido com sucesso
function Member:removeAlt(altName)
    if type(altName) ~= "string" or altName == "" then
        return false
    end

    local lowerAlt = string.lower(altName)
    for i, name in ipairs(self._alts) do
        if string.lower(name) == lowerAlt then
            table.remove(self._alts, i)
            return true
        end
    end

    return false
end

--- Verifica se o personagem é o personagem principal (Main).
---@return boolean
function Member:isMain()
    return self._isMain
end

--- Define se o personagem é o principal (Main).
---@param isMain boolean
function Member:setMain(isMain)
    self._isMain = (isMain == true)
end

--- Verifica se o personagem ainda pertence à guilda.
---@return boolean
function Member:isInGuild()
    return self._isInGuild
end

--- Define o pertencimento do personagem à guilda.
---@param inGuild boolean
function Member:setInGuild(inGuild)
    self._isInGuild = (inGuild == true)
end

--- Obtém o nome formatado com o código hexadecimal de cor da sua classe para o chat do WoW.
---@return string @Ex: "|cffc79c6eGuerreiro|r"
function Member:getColoredName()
    if self._class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[self._class] then
        local color = RAID_CLASS_COLORS[self._class]
        if color.colorStr then
            return "|c" .. color.colorStr .. self._name .. "|r"
        end
        local r = math.floor((color.r or 1) * 255)
        local g = math.floor((color.g or 1) * 255)
        local b = math.floor((color.b or 1) * 255)
        return string.format("|cff%02x%02x%02x%s|r", r, g, b, self._name)
    end
    return self._name
end

--- Serializa a entidade Member em uma tabela Lua pura (pronta para persistência no SavedVariables).
---@return table @Tabela com chave-valor dos dados a serem gravados no GM_DB
function Member:serialize()
    return {
        -- Campos nativos da Blizzard
        name = self._name,
        race = self:getRace(),
        raceID = self._raceID,
        rankName = self._rankName,
        rankIndex = self._rankIndex,
        level = self._level,
        classDisplayName = self._classDisplayName,
        zone = self._zone,
        publicNote = self._publicNote,
        officerNote = self._officerNote,
        isOnline = self._isOnline,
        lastOnline = self._lastOnline,
        status = self._status,
        class = self._class,
        achievementPoints = self._achievementPoints,
        achievementRank = self._achievementRank,
        guid = self._guid,

        -- Campos customizados do Addon
        customNote = self._customNote,
        alts = self._alts,
        birthday = self._birthday,
        dateJoin = self._dateJoin,
        dateLeft = self._dateLeft,
        lastRank = self._lastRank,
        timesLeft = self._timesLeft,
        isMain = self._isMain,
        isInGuild = self._isInGuild,
        recruiter = self._recruiter,
        role = self:getRole(),
        rolePendingLeaderConfirm = (self._rolePendingLeaderConfirm == true),
        customDataTimestamp = self._customDataTimestamp or 0,
        professions = self._professions or {},
        professionsTimestamp = self._professionsTimestamp or 0,
        rewards = self._rewards or {},
        rewardsTimestamp = self._rewardsTimestamp or 0,
    }
end

--- Atualiza os dados dinâmicos da API da Blizzard preservando os dados customizados já salvos.
---@param data table @Tabela com novos valores vindos do roster
function Member:updateFromRoster(data)
    if not data then return end

    if data.name and type(data.name) == "string" and data.name ~= "" then
        self._name = data.name
    end
    if data.rankName then self._rankName = data.rankName end
    if data.role and data.role ~= "" then self:setRole(data.role) end
    if data.rankIndex ~= nil then self._rankIndex = tonumber(data.rankIndex) or self._rankIndex end
    if data.level then self:setLevel(data.level) end
    if data.classDisplayName then self._classDisplayName = data.classDisplayName end
    if data.zone then self._zone = data.zone end
    if data.publicNote ~= nil then self._publicNote = tostring(data.publicNote) end
    if data.officerNote ~= nil then self._officerNote = tostring(data.officerNote) end
    if data.isOnline ~= nil then self._isOnline = (data.isOnline == true) end
    if data.lastOnline ~= nil then self._lastOnline = tostring(data.lastOnline) end
    if data.status ~= nil then self._status = tonumber(data.status) or self._status end
    if data.class then self._class = data.class end
    if data.achievementPoints ~= nil then self._achievementPoints = tonumber(data.achievementPoints) or self._achievementPoints end
    if data.achievementRank ~= nil then self._achievementRank = tonumber(data.achievementRank) or self._achievementRank end
    if data.guid and data.guid ~= "" then self._guid = data.guid end
    if data.race and data.race ~= "" then self._race = tostring(data.race) end
    if data.raceName and data.raceName ~= "" then self._race = tostring(data.raceName) end
    if data.raceID and data.raceID ~= "" then self._raceID = data.raceID end

    -- Se o jogador estava marcado como fora da guilda e reapareceu no roster:
    -- Atualiza a data de entrada para a data mais atual (data de retorno) e limpa a data de saída.
    if not self._isInGuild then
        self._isInGuild = true
        self._dateLeft = ""
        local rejoinDate = (data.dateJoin and data.dateJoin ~= "")
            and data.dateJoin
            or ((date and date("%Y-%m-%d")) or (os and os.date and os.date("%Y-%m-%d")) or "")
        if rejoinDate ~= "" then
            self._dateJoin = rejoinDate
        end
    end
end

---@return string
function Member:getGuid()
    return self._guid
end

---@param guid string
function Member:setGuid(guid)
    if type(guid) == "string" then
        self._guid = guid
    end
end

--- Obtém a raça do membro.
---@return string
function Member:getRace()
    if self._race and self._race ~= "" then
        return self._race
    end
    if type(self._raceID) == "string" and self._raceID ~= "" then
        return self._raceID
    end
    return ""
end

--- Define a raça do membro.
---@param race string
function Member:setRace(race)
    self._race = tostring(race or "")
end

---@return string|number
function Member:getRaceID()
    return self._raceID
end

---@param raceID string|number
function Member:setRaceID(raceID)
    self._raceID = raceID
end

---@return number
function Member:getStatus()
    return self._status
end

---@param status number
function Member:setStatus(status)
    local n = tonumber(status)
    if n then
        self._status = n
    end
end

---@return number
function Member:getAchievementPoints()
    return self._achievementPoints
end

---@param points number
function Member:setAchievementPoints(points)
    local n = tonumber(points)
    if n then
        self._achievementPoints = n
    end
end

---@return number
function Member:getAchievementRank()
    return self._achievementRank
end

---@param rank number
function Member:setAchievementRank(rank)
    local n = tonumber(rank)
    if n then
        self._achievementRank = n
    end
end

---@return string
function Member:getBirthday()
    return self._birthday
end

---@param birthday string
function Member:setBirthday(birthday)
    self._birthday = tostring(birthday or "")
end

---@return string
function Member:getDateJoin()
    return self._dateJoin
end

---@param dateJoin string
function Member:setDateJoin(dateJoin)
    self._dateJoin = tostring(dateJoin or "")
end

---@return string
function Member:getDateLeft()
    return self._dateLeft
end

---@param dateLeft string
function Member:setDateLeft(dateLeft)
    self._dateLeft = tostring(dateLeft or "")
end

---@return string
function Member:getLastRank()
    return self._lastRank
end

---@param lastRank string
function Member:setLastRank(lastRank)
    self._lastRank = tostring(lastRank or "")
end

---@return number
function Member:getTimesLeft()
    return self._timesLeft
end

---@param times number
function Member:setTimesLeft(times)
    local n = tonumber(times)
    if n then
        self._timesLeft = n
    end
end

---@return string
function Member:getRecruiter()
    return self._recruiter
end

---@param recruiter string
function Member:setRecruiter(recruiter)
    self._recruiter = tostring(recruiter or "")
end

--- Obtém o timestamp da última atualização dos dados customizados deste membro.
---@return number
--- Obtém a função/role do membro ("TANK", "HEALER", "DPS" ou "")
---@return string
function Member:getRole()
    return self._role or ""
end

--- Define a função/role do membro (garante apenas TANK, HEALER, DPS ou "")
---@param role string|nil
function Member:setRole(role)
    if type(role) == "string" then
        local r = role:upper():match("^%s*(.-)%s*$") or ""
        if r == "TANK" or r == "HEALER" or r == "DPS" or r == "" then
            self._role = r
        end
    elseif role == nil then
        self._role = ""
    end
end

--- Verifica se a função/role deste membro foi atualizada localmente e aguarda confirmação do Líder da Guilda.
---@return boolean
function Member:isRolePendingLeaderConfirm()
    return self._rolePendingLeaderConfirm == true
end

--- Define se a função/role deste membro aguarda confirmação do Líder da Guilda.
---@param pending boolean
function Member:setRolePendingLeaderConfirm(pending)
    self._rolePendingLeaderConfirm = (pending == true)
end

function Member:getCustomDataTimestamp()
    return self._customDataTimestamp or 0
end

--- Define o timestamp da última atualização dos dados customizados deste membro.
---@param timestamp number
function Member:setCustomDataTimestamp(timestamp)
    self._customDataTimestamp = tonumber(timestamp) or 0
end

--- Obtém o timestamp da última atualização de profissões deste membro.
---@return number
function Member:getProfessionsTimestamp()
    return self._professionsTimestamp or 0
end

--- Define o timestamp da última atualização de profissões deste membro.
---@param timestamp number
function Member:setProfessionsTimestamp(timestamp)
    self._professionsTimestamp = tonumber(timestamp) or 0
end

--- Obtém a tabela de profissões do membro: [profKey] = { name = string, rank = number, maxRank = number, recipes = table<recipeId, boolean>, updatedAt = number }
---@return table<string, table>
function Member:getProfessions()
    if type(self._professions) ~= "table" then
        self._professions = {}
    end
    return self._professions
end

--- Define todas as profissões do membro
---@param professions table
function Member:setProfessions(professions)
    self._professions = type(professions) == "table" and professions or {}
end

--- Resolve um identificador de receita para seu canonId numérico único (evita quadruplicação em prof.recipes).
---@param profKey string
---@param recipeId number|string
---@return number|nil
local function resolveCanonicalRecipeId(profKey, recipeId)
    if not recipeId then return nil end
    if ProfessionData and ProfessionData.getRecipeById then
        local rDef = ProfessionData.getRecipeById(recipeId, profKey)
        if rDef and rDef.id then
            local defNum = tonumber(rDef.id)
            if defNum then
                return defNum
            end
        end
    end
    local numId = tonumber(recipeId)
    if numId then
        return numId
    end
    return nil
end

--- Define ou atualiza uma profissão específica do membro
---@param profKey string @"ALCHEMY", "TAILORING", "LEATHERWORKING", "ENCHANTING", "BLACKSMITHING", "ENGINEERING", "MINING", "HERBALISM", "SKINNING", "COOKING", "FIRST_AID", "FISHING"
---@param rank number|nil
---@param maxRank number|nil
---@param recipes table|nil
---@param updatedAt number|nil
function Member:setProfession(profKey, rank, maxRank, recipes, updatedAt)
    if not profKey or profKey == "" then return end
    if type(self._professions) ~= "table" then
        self._professions = {}
    end

    local uKey = tostring(profKey):upper()
    local r = tonumber(rank)

    -- Se o rank for 0 ou negativo, a profissão foi desaprendida: remove completamente!
    if r and r <= 0 then
        self:removeProfession(profKey)
        return
    end

    -- Normaliza para a chave em caixa alta
    self._professions[uKey] = self._professions[uKey] or self._professions[profKey] or {}
    local prof = self._professions[uKey]
    if uKey ~= profKey then
        self._professions[profKey] = nil
    end

    if r ~= nil then prof.rank = r end
    if maxRank ~= nil then prof.maxRank = tonumber(maxRank) or 300 end
    if type(recipes) == "table" then
        -- Persiste exclusivamente canonId numérico (limpando chaves redundantes string/itemId/texto legadas)
        local normalized = {}
        if type(prof.recipes) == "table" and prof.recipes ~= recipes then
            for existingId, ev in pairs(prof.recipes) do
                if ev == true then
                    local cid = resolveCanonicalRecipeId(uKey, existingId)
                    if cid then
                        normalized[cid] = true
                    end
                end
            end
        end
        for rId, v in pairs(recipes) do
            if v == true then
                local cid = resolveCanonicalRecipeId(uKey, rId)
                if cid then
                    normalized[cid] = true
                end
            end
        end
        prof.recipes = normalized
    end
    local ts = tonumber(updatedAt)
    if not ts or ts == 0 then
        if GetServerTime then
            local st = GetServerTime()
            if st and st > 0 then ts = st end
        end
        if not ts or ts == 0 then
            ts = time and time() or 0
        end
    end
    if ts and ts > 0 then
        prof.updatedAt = ts
        if (self._professionsTimestamp or 0) < ts then
            self._professionsTimestamp = ts
        end
    end
end

--- Remove completamente uma profissão do membro (desaprendida ou substituída)
---@param profKey string
function Member:removeProfession(profKey)
    if not profKey or type(self._professions) ~= "table" then return end
    local uKey = tostring(profKey):upper()
    local lKey = tostring(profKey):lower()
    self._professions[profKey] = nil
    self._professions[uKey] = nil
    self._professions[lKey] = nil
    local ts = (GetServerTime and GetServerTime()) or (time and time()) or 0
    if ts > 0 and (self._professionsTimestamp or 0) < ts then
        self._professionsTimestamp = ts
    end
end

--- Retorna os dados de uma profissão específica
---@param profKey string
---@return table|nil
function Member:getProfession(profKey)
    if not profKey or type(self._professions) ~= "table" then return nil end
    local uKey = tostring(profKey):upper()
    local lKey = tostring(profKey):lower()
    return self._professions[uKey] or self._professions[profKey] or self._professions[lKey]
end

--- Verifica se o membro possui uma determinada profissão primária ou secundária
---@param profKey string
---@return boolean
function Member:hasProfession(profKey)
    local prof = self:getProfession(profKey)
    return prof ~= nil and (tonumber(prof.rank) or 0) > 0
end

--- Verifica se o membro conhece uma receita específica
---@param profKey string
---@param recipeId number|string|table
---@return boolean
function Member:knowsRecipe(profKey, recipeId)
    if not profKey or not recipeId or type(self._professions) ~= "table" then return false end
    local prof = self:getProfession(profKey)
    if not prof or (prof.rank or 0) <= 0 then return false end

    local recipeDef = nil
    local rawId = recipeId
    if type(recipeId) == "table" then
        recipeDef = recipeId
        rawId = recipeDef.id
    elseif ProfessionData and ProfessionData.getRecipeById then
        recipeDef = ProfessionData.getRecipeById(recipeId, profKey)
    end

    local recDict = prof.recipes or {}

    -- 1. Correspondência direta por ID no dicionário de receitas salvas (número ou string)
    if rawId then
        if recDict[rawId] == true then return true end
        local numId = tonumber(rawId)
        if numId and recDict[numId] == true then return true end
        local strId = tostring(rawId)
        if recDict[strId] == true then return true end
    end

    -- 2. Correspondência cruzada com o catálogo de receitas (id, itemId, name, namePT e normalização)
    if recipeDef then
        if recipeDef.id and (recDict[recipeDef.id] == true or recDict[tostring(recipeDef.id)] == true) then
            return true
        end
        if recipeDef.itemId and (recDict[recipeDef.itemId] == true or recDict[tostring(recipeDef.itemId)] == true) then
            return true
        end
        if recipeDef.name and recDict[recipeDef.name] == true then
            return true
        end
        if recipeDef.namePT and recDict[recipeDef.namePT] == true then
            return true
        end
        if ProfessionData and ProfessionData.normalizeText then
            local n1 = ProfessionData.normalizeText(recipeDef.name)
            if n1 ~= "" and recDict[n1] == true then return true end
            local n2 = ProfessionData.normalizeText(recipeDef.namePT)
            if n2 ~= "" and recDict[n2] == true then return true end
        end
    end

    -- 3. Se rawId for uma string com o nome da receita
    if type(rawId) == "string" then
        local lower = rawId:lower()
        for k, v in pairs(recDict) do
            if v == true and type(k) == "string" and k:lower() == lower then
                return true
            end
        end
    end

    -- 4. Verificação em tempo real para o jogador local via Grimório/IsSpellKnown
    local localName = UnitName and UnitName("player")
    local isLocalPlayer = false
    if localName and self.getName then
        local c1 = (self:getName():match("^[^-]+") or self:getName()):lower():gsub("%s+", "")
        local c2 = (localName:match("^[^-]+") or localName):lower():gsub("%s+", "")
        if c1 == c2 then isLocalPlayer = true end
    end

    if isLocalPlayer and recipeDef and recipeDef.id and type(recipeDef.id) == "number" then
        if (IsSpellKnown and IsSpellKnown(recipeDef.id)) or (IsPlayerSpell and IsPlayerSpell(recipeDef.id)) then
            self:addRecipe(profKey, recipeDef.id)
            return true
        end
    end

    -- 5. Lógica de Perícia e Treinador (Baseline Trainer Recipes):
    -- No WoW Classic, as receitas aprendidas no treinador acompanham a evolução natural da perícia.
    -- Se o membro possui nível de perícia >= perícia requerida e a receita é de treinador (não sendo drop raro, reputação ou raid),
    -- ele tem capacidade de fabricar a receita para a guilda.
    local reqSkill = (recipeDef and recipeDef.skill) or 1
    local isSpecial = recipeDef and (recipeDef.source == "drop" or recipeDef.source == "reputation" or recipeDef.source == "raid")
    if not isSpecial and (prof.rank or 0) >= reqSkill then
        return true
    end

    return false
end

--- Adiciona uma receita aprendida ao registro da profissão do membro (persiste apenas canonId numérico).
---@param profKey string
---@param recipeId number|string
---@param preserveTimestamp boolean|nil @Se true, preserva o updatedAt atual da profissão (usado em recebimento via Sync P2P)
function Member:addRecipe(profKey, recipeId, preserveTimestamp)
    if not profKey or not recipeId then return end
    if type(self._professions) ~= "table" then
        self._professions = {}
    end
    local uKey = tostring(profKey):upper()
    local canonId = resolveCanonicalRecipeId(uKey, recipeId)
    if not canonId then return end

    self._professions[uKey] = self._professions[uKey] or self._professions[profKey] or { rank = 0, maxRank = 300, recipes = {} }
    if uKey ~= profKey then
        self._professions[profKey] = nil
    end
    local prof = self._professions[uKey]
    prof.recipes = prof.recipes or {}
    prof.recipes[canonId] = true

    if not preserveTimestamp then
        local ts = nil
        if GetServerTime then
            local st = GetServerTime()
            if st and st > 0 then ts = st end
        end
        if not ts or ts == 0 then ts = time and time() or 0 end
        if ts and ts > 0 then
            prof.updatedAt = ts
            if (self._professionsTimestamp or 0) < ts then
                self._professionsTimestamp = ts
            end
        end
    end
end

--- Retorna um array ordenado e deduplicado com os IDs canônicos das receitas que o membro conhece
---@param profKey string
---@return number[]
function Member:getCanonicalRecipeIds(profKey)
    local result = {}
    if not profKey or type(self._professions) ~= "table" then return result end
    local prof = self:getProfession(profKey)
    if not prof or type(prof.recipes) ~= "table" then return result end

    local seen = {}
    for rKey, val in pairs(prof.recipes) do
        if val == true then
            local canonId = nil
            local num = tonumber(rKey)
            if num then
                canonId = num
            end
            if ProfessionData and ProfessionData.getRecipeById then
                local rDef = ProfessionData.getRecipeById(rKey, profKey)
                if rDef and rDef.id and type(rDef.id) == "number" then
                    canonId = rDef.id
                end
            end
            if canonId and not seen[canonId] then
                seen[canonId] = true
                table.insert(result, canonId)
            end
        end
    end

    table.sort(result)
    return result
end

--- Retorna o mapa de multiplicadores de Rewards deste membro (rewardId -> multiplicador).
---@return table<string, number>
function Member:getRewards()
    if type(self._rewards) ~= "table" then
        self._rewards = {}
    end
    return self._rewards
end

--- Define o mapa completo de multiplicadores de Rewards (clona e sanitiza valores > 0).
---@param rewardsMap table<string, number>|nil
function Member:setRewards(rewardsMap)
    local clean = {}
    if type(rewardsMap) == "table" then
        for rId, mult in pairs(rewardsMap) do
            local n = tonumber(mult)
            if rId ~= nil and n and n > 0 then
                clean[tostring(rId)] = n
            end
        end
    end
    self._rewards = clean
end

--- Retorna o multiplicador de um item de Reward específico (padrão 0).
---@param rewardId string
---@return number
function Member:getRewardMultiplier(rewardId)
    if not rewardId or rewardId == "" or type(self._rewards) ~= "table" then
        return 0
    end
    return tonumber(self._rewards[tostring(rewardId)]) or 0
end

--- Define o multiplicador de um item de Reward específico (remove a chave se <= 0).
---@param rewardId string
---@param mult number
function Member:setRewardMultiplier(rewardId, mult)
    if not rewardId or rewardId == "" then return end
    if type(self._rewards) ~= "table" then
        self._rewards = {}
    end
    local n = tonumber(mult) or 0
    local key = tostring(rewardId)
    if n > 0 then
        self._rewards[key] = n
    else
        self._rewards[key] = nil
    end
end

--- Retorna o timestamp da última atualização de Rewards deste membro.
---@return number
function Member:getRewardsTimestamp()
    return self._rewardsTimestamp or 0
end

--- Define o timestamp da última atualização de Rewards deste membro.
---@param ts number
function Member:setRewardsTimestamp(ts)
    self._rewardsTimestamp = tonumber(ts) or 0
end

