---@class RewardService
---@field private _repository RewardRepository
---@field private _memberService MemberService|nil
---@field private _guildRosterService GuildRosterService|nil
---@field private _syncService SyncService|nil
---@field private _listeners function[]
RewardService = {}
RewardService.__index = RewardService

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

local function L(key, fallback)
    if _G.GM and _G.GM.L and _G.GM.L[key] then
        return _G.GM.L[key]
    end
    if _G.L and _G.L[key] then
        return _G.L[key]
    end
    return fallback or key
end

local function parseNumber(raw)
    if type(raw) == "number" then
        return raw
    end
    if type(raw) ~= "string" then
        return nil
    end
    local clean = raw:match("^%s*(.-)%s*$") or ""
    if clean == "" then return nil end
    clean = clean:gsub(",", ".")
    return tonumber(clean)
end

local function roundValue(n)
    return math.floor((n * 100) + 0.5) / 100
end

local function cleanCharName(name)
    if type(name) ~= "string" or name == "" then return "" end
    local s = name:gsub("%s*%-.+$", "")
    return s:match("^%s*(.-)%s*$") or ""
end

--- Formata um número para exibição limpa (inteiro sem casas decimais, decimal com até 2 casas).
---@param n number
---@return string
function RewardService.formatNumber(n)
    local val = tonumber(n) or 0
    local rounded = roundValue(val)
    if math.abs(rounded - math.floor(rounded)) < 0.001 then
        return tostring(math.floor(rounded))
    end
    local s = string.format("%.2f", rounded)
    s = s:gsub("0+$", ""):gsub("%.$", "")
    return s
end

--- Construtor do RewardService.
---@param repository RewardRepository
---@param memberService MemberService|nil
---@param guildRosterService GuildRosterService|nil
---@param syncService SyncService|nil
---@return RewardService
function RewardService:new(repository, memberService, guildRosterService, syncService)
    local instance = setmetatable({}, self)
    instance._repository = repository
    instance._memberService = memberService
    instance._guildRosterService = guildRosterService
    instance._syncService = syncService
    instance._listeners = {}
    instance._autoCountsCache = nil
    instance._autoCountsCacheSig = nil
    return instance
end

--- Invalida explicitamente o cache de contagens automáticas das recompensas padrão.
function RewardService:invalidateAutoCountsCache()
    self._autoCountsCache = nil
    self._autoCountsCacheSig = nil
end

function RewardService:setSyncService(syncService)
    self._syncService = syncService
end

function RewardService:addListener(cb)
    if type(cb) ~= "function" then return end
    for _, existing in ipairs(self._listeners) do
        if existing == cb then return end
    end
    table.insert(self._listeners, cb)
end

function RewardService:notifyListeners(event, payload)
    for _, cb in ipairs(self._listeners) do
        pcall(cb, event, payload)
    end
end

--- Verifica se o jogador local é Líder da Guilda ou Oficial (únicos autorizados a criar/editar/excluir Rewards).
---@return boolean
function RewardService:canManageRewards()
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

--- Retorna todos os Ganhos e Despesas cadastrados.
---@return RewardItem[]
function RewardService:getAllItems()
    if not self._repository then return {} end
    return self._repository:findAll()
end

--- Retorna um item específico por ID.
---@param id string
---@return RewardItem|nil
function RewardService:getItemById(id)
    if not self._repository then return nil end
    return self._repository:findById(id)
end

--- Cria um novo Ganho ou Despesa (apenas Líder e Oficiais).
---@param name string
---@param itemType string @"GAIN"|"EXPENSE"
---@param value number|string
---@param description string|nil
---@return RewardItem|nil, string|nil
function RewardService:createItem(name, itemType, value, description)
    if not self:canManageRewards() then
        return nil, L("REWARDS_ERR_OFFICER_ONLY", "Apenas o Líder da Guilda e Oficiais podem gerenciar Rewards.")
    end

    local cleanName = type(name) == "string" and (name:match("^%s*(.-)%s*$") or "") or ""
    if cleanName == "" then
        return nil, L("REWARDS_ERR_NAME_REQ", "Informe o nome do item.")
    end

    local numVal = parseNumber(value)
    if not numVal or numVal <= 0 then
        return nil, L("REWARDS_ERR_VALUE_REQ", "Informe um valor numérico maior que zero.")
    end
    numVal = roundValue(numVal)

    local cleanDesc = type(description) == "string" and (description:match("^%s*(.-)%s*$") or "") or ""
    local nowTs = getCurrentTimestamp()
    local id = string.format("RW_%d_%d", nowTs, math.random(1000, 9999))

    local item = RewardItem:new({
        id = id,
        name = cleanName,
        type = RewardItem.normalizeType(itemType),
        value = numVal,
        description = cleanDesc,
        createdAt = nowTs,
        updatedAt = nowTs,
    })

    if not self._repository or not self._repository:save(item) then
        return nil, L("REWARDS_ERR_SAVE", "Não foi possível salvar o item.")
    end

    if self._syncService and self._syncService.broadcastRewardItem then
        self._syncService:broadcastRewardItem(item, true)
    end

    self:notifyListeners("CATALOG_CHANGED", item)
    return item, nil
end

--- Atualiza um Ganho ou Despesa existente (apenas Líder e Oficiais).
---@param id string
---@param name string
---@param itemType string
---@param value number|string
---@param description string|nil
---@return RewardItem|nil, string|nil
function RewardService:updateItem(id, name, itemType, value, description)
    if not self:canManageRewards() then
        return nil, L("REWARDS_ERR_OFFICER_ONLY", "Apenas o Líder da Guilda e Oficiais podem gerenciar Rewards.")
    end
    if not id or id == "" then
        return nil, L("REWARDS_ERR_NOT_FOUND", "Item não encontrado.")
    end

    local existing = self._repository and self._repository:findById(id)
    if not existing then
        return nil, L("REWARDS_ERR_NOT_FOUND", "Item não encontrado.")
    end

    local isDefault = (existing.isDefault and existing:isDefault()) or (RewardItem.isDefaultId and RewardItem.isDefaultId(id))
    local numVal = parseNumber(value)
    if isDefault then
        -- Recompensas padrão: apenas o VALOR pode ser alterado (aceita >= 0 para permitir zerar caso a guilda não pontue um item)
        if not numVal or numVal < 0 then
            return nil, L("REWARDS_ERR_VALUE_NONNEG", "Informe um valor numérico maior ou igual a zero.")
        end
        numVal = roundValue(numVal)
        local nextTs = math.max(getCurrentTimestamp(), (existing:getUpdatedAt() or 0) + 1)
        existing:setValue(numVal)
        existing:setUpdatedAt(nextTs)
    else
        local cleanName = type(name) == "string" and (name:match("^%s*(.-)%s*$") or "") or ""
        if cleanName == "" then
            return nil, L("REWARDS_ERR_NAME_REQ", "Informe o nome do item.")
        end

        if not numVal or numVal <= 0 then
            return nil, L("REWARDS_ERR_VALUE_REQ", "Informe um valor numérico maior que zero.")
        end
        numVal = roundValue(numVal)

        local cleanDesc = type(description) == "string" and (description:match("^%s*(.-)%s*$") or "") or ""
        local nextTs = math.max(getCurrentTimestamp(), (existing:getUpdatedAt() or 0) + 1)

        existing:setName(cleanName)
        existing:setType(itemType)
        existing:setValue(numVal)
        existing:setDescription(cleanDesc)
        existing:setUpdatedAt(nextTs)
    end

    if not self._repository:save(existing) then
        return nil, L("REWARDS_ERR_SAVE", "Não foi possível salvar o item.")
    end

    if self._syncService and self._syncService.broadcastRewardItem then
        self._syncService:broadcastRewardItem(existing, true)
    end

    self:notifyListeners("CATALOG_CHANGED", existing)
    return existing, nil
end

--- Exclui um Ganho ou Despesa (apenas Líder e Oficiais). Recompensas padrão não podem ser excluídas.
---@param id string
---@return boolean, string|nil
function RewardService:deleteItem(id)
    if not self:canManageRewards() then
        return false, L("REWARDS_ERR_OFFICER_ONLY", "Apenas o Líder da Guilda e Oficiais podem gerenciar Rewards.")
    end
    if not id or id == "" then
        return false, L("REWARDS_ERR_NOT_FOUND", "Item não encontrado.")
    end
    if RewardItem and RewardItem.isDefaultId and RewardItem.isDefaultId(id) then
        return false, L("REWARDS_ERR_DEFAULT_NO_DELETE", "Recompensas padrão não podem ser excluídas.")
    end

    local existing = self._repository and self._repository:findById(id)
    local prevTs = existing and existing:getUpdatedAt() or 0
    local deletedAt = math.max(getCurrentTimestamp(), prevTs + 1)

    self._repository:delete(id, deletedAt)

    if self._syncService and self._syncService.broadcastRewardDelete then
        self._syncService:broadcastRewardDelete(id, deletedAt, true)
    end

    self:notifyListeners("CATALOG_CHANGED", { deletedId = id })
    return true, nil
end

--- Retorna todos os membros da família de alts (Main + Alts) e o membro principal (Main).
---@param member Member|nil
---@return Member[] family, Member|nil primaryMember
function RewardService:getFamilyMembers(member)
    if not member then return {}, nil end

    -- Fast-path O(1): se é Main e não possui alts vinculados, evita construir o grafo completo da guilda
    local alts = member.getAlts and member:getAlts()
    local isMain = (not member.isMain) or (member:isMain() ~= false)
    if isMain and (type(alts) ~= "table" or #alts == 0) then
        return { member }, member
    end

    local family = nil
    if self._memberService and self._memberService.getAltFamily then
        family = self._memberService:getAltFamily(member)
    end
    if type(family) ~= "table" or #family == 0 then
        family = { member }
    end

    local primary = nil
    for _, m in ipairs(family) do
        if m and m.isMain and m:isMain() then
            primary = m
            break
        end
    end
    if not primary then
        primary = family[1] or member
    end

    return family, primary
end

--- Obtém o mapa efetivo de multiplicadores compartilhado pela família (Main + Alts).
---@param member Member|nil
---@return table<string, number> rewardsMap, number timestamp, Member|nil primaryMember, Member[] family
function RewardService:getEffectiveRewards(member)
    local family, primary = self:getFamilyMembers(member)
    if #family == 0 then
        return {}, 0, nil, {}
    end

    -- Escolhe a fonte mais atualizada dentro da família (maior rewardsTimestamp; em empate prefere o Main)
    local bestMember = primary or member
    local bestTs = (bestMember and bestMember.getRewardsTimestamp and bestMember:getRewardsTimestamp()) or 0
    local bestHasEntries = (bestMember and bestMember.getRewards and next(bestMember:getRewards()) ~= nil) or false

    for _, m in ipairs(family) do
        if m and m ~= bestMember then
            local mTs = (m.getRewardsTimestamp and m:getRewardsTimestamp()) or 0
            local mHas = (m.getRewards and next(m:getRewards()) ~= nil) or false
            if mTs > bestTs or (mTs == bestTs and not bestHasEntries and mHas) then
                bestMember = m
                bestTs = mTs
                bestHasEntries = mHas
            end
        end
    end

    local rawMap = (bestMember and bestMember.getRewards and bestMember:getRewards()) or {}
    local copy = {}
    for k, v in pairs(rawMap) do
        local n = tonumber(v)
        if n and n > 0 then
            copy[tostring(k)] = n
        end
    end

    return copy, bestTs, primary, family
end

--- Constrói em passada única O(N) o mapa de contagens automáticas das 5 recompensas padrão por personagem (lowercase):
--- - SYS_DUNGEON: masmorras registradas no Guild Activity (getDungeonDashboardData)
--- - SYS_RECRUITMENT: recrutamentos registrados no Guild Activity (getRecruitmentDashboardData)
--- - SYS_QUESTS_DONE: quests entregues registradas no Guild Activity (GuildQuestService)
--- - SYS_QUESTS_HELPED: quests ajudadas registradas no Guild Activity (GuildQuestService)
--- - SYS_GOLD: moedas de ouro (apenas ouro inteiro) depositadas no Banco da Guilda (GuildBankService moneyLog)
---@param rawMembers Member[]|nil
---@return table<string, table<string, number>>
function RewardService:buildAutoCountsMap(rawMembers)
    local logRev = (_G.GM and _G.GM.logRepository and ((_G.GM.logRepository.getRevision and _G.GM.logRepository:getRevision()) or (_G.GM.logRepository.count and _G.GM.logRepository:count()))) or 0
    local dgRev = 0
    if _G.GM and _G.GM.dungeonService then
        dgRev = _G.GM.dungeonService._revision or (_G.GM.dungeonService.getAllDungeonRuns and #(_G.GM.dungeonService:getAllDungeonRuns() or {})) or 0
    end
    local gqRev = 0
    if _G.GM and _G.GM.guildQuestService then
        gqRev = _G.GM.guildQuestService._revision or (_G.GM.guildQuestService.getAllGuildQuests and #(_G.GM.guildQuestService:getAllGuildQuests() or {})) or 0
    end
    local gbRev, gbMoneyTs, gbMoneyCount = 0, 0, 0
    if _G.GM and _G.GM.guildBankService then
        gbRev = _G.GM.guildBankService._revision or 0
        if _G.GM.guildBankService.getSnapshot then
            local snap = _G.GM.guildBankService:getSnapshot()
            if type(snap) == "table" then
                gbMoneyTs = tonumber(snap.moneyLogUpdatedAt) or tonumber(snap.updatedAt) or 0
                gbMoneyCount = type(snap.moneyLog) == "table" and #snap.moneyLog or 0
            end
        end
    end
    local cacheSig = string.format("%d:%d:%d:%d:%d:%d", logRev, dgRev, gqRev, gbRev, gbMoneyTs, gbMoneyCount)
    if self._autoCountsCache and self._autoCountsCacheSig == cacheSig then
        return self._autoCountsCache
    end

    local countsByLower = {}
    local activeByLower = {}
    local activeByFirst = {}

    local members = rawMembers or (self._memberService and self._memberService.getAllMembers and self._memberService:getAllMembers()) or {}
    for i = 1, #members do
        local m = members[i]
        if m and m.getName then
            local clean = cleanCharName(m:getName())
            if clean ~= "" then
                local low = clean:lower()
                activeByLower[low] = low
                local first = (clean:match("^(%S+)") or clean):lower()
                if activeByFirst[first] == nil then
                    activeByFirst[first] = low
                elseif activeByFirst[first] ~= low then
                    activeByFirst[first] = false
                end
            end
        end
    end

    local function resolveKey(rawName)
        local clean = cleanCharName(rawName)
        if clean == "" then return "" end
        local low = clean:lower()
        if activeByLower[low] then
            return activeByLower[low]
        end
        if not clean:find("%s") then
            local uniqueMatch = activeByFirst[low]
            if type(uniqueMatch) == "string" and uniqueMatch ~= "" then
                return uniqueMatch
            end
        end
        return low
    end

    local function addCount(rawName, rewardId, amount)
        local n = tonumber(amount) or 0
        if n <= 0 then return end
        local key = resolveKey(rawName)
        if key == "" then return end
        local bucket = countsByLower[key]
        if not bucket then
            bucket = {}
            countsByLower[key] = bucket
        end
        bucket[rewardId] = (bucket[rewardId] or 0) + n
    end

    -- 1. Masmorras (Guild Activity)
    if _G.GM and _G.GM.activityService and _G.GM.activityService.getDungeonDashboardData then
        local ok, dgData = pcall(_G.GM.activityService.getDungeonDashboardData, _G.GM.activityService, 0)
        if ok and dgData and type(dgData.rows) == "table" then
            for i = 1, #dgData.rows do
                local r = dgData.rows[i]
                if r and (r.totalKills or 0) > 0 then
                    addCount(r.name or r.nameLower, RewardItem.DEFAULT_ID_DUNGEON, r.totalKills)
                end
            end
        end
    end

    -- 2. Recrutamentos (Guild Activity)
    if _G.GM and _G.GM.activityService and _G.GM.activityService.getRecruitmentDashboardData then
        local ok, recData = pcall(_G.GM.activityService.getRecruitmentDashboardData, _G.GM.activityService, 0)
        if ok and recData and type(recData.rows) == "table" then
            for i = 1, #recData.rows do
                local r = recData.rows[i]
                if r and (r.totalRecruits or 0) > 0 then
                    addCount(r.name or r.nameLower, RewardItem.DEFAULT_ID_RECRUITMENT, r.totalRecruits)
                end
            end
        end
    end

    -- 3 & 4. Quests Feitas e Quests Ajudadas (Guild Activity / GuildQuestService)
    if _G.GM and _G.GM.guildQuestService and _G.GM.guildQuestService.getDashboardData then
        local ok, gqData = pcall(_G.GM.guildQuestService.getDashboardData, _G.GM.guildQuestService, 0)
        if ok and gqData and type(gqData.rows) == "table" then
            for i = 1, #gqData.rows do
                local r = gqData.rows[i]
                if r then
                    local nm = r.name or r.nameLower
                    if (r.turnedInCount or 0) > 0 then
                        addCount(nm, RewardItem.DEFAULT_ID_QUESTS_DONE, r.turnedInCount)
                    end
                    if (r.helpedCount or 0) > 0 then
                        addCount(nm, RewardItem.DEFAULT_ID_QUESTS_HELPED, r.helpedCount)
                    end
                end
            end
        end
    end

    -- 5. Gold depositado no Banco da Guilda (APENAS moedas de ouro inteiras: floor(copper / 10000))
    if _G.GM and _G.GM.guildBankService and _G.GM.guildBankService.getSnapshot then
        local ok, snap = pcall(_G.GM.guildBankService.getSnapshot, _G.GM.guildBankService)
        local moneyLog = (ok and type(snap) == "table") and snap.moneyLog or nil
        if type(moneyLog) == "table" then
            for i = 1, #moneyLog do
                local e = moneyLog[i]
                if type(e) == "table" and tostring(e.type or ""):lower() == "deposit" then
                    local goldCoins = math.floor((tonumber(e.amount) or 0) / 10000)
                    if goldCoins > 0 and e.name and e.name ~= "" then
                        addCount(e.name, RewardItem.DEFAULT_ID_GOLD, goldCoins)
                    end
                end
            end
        end
    end

    self._autoCountsCache = countsByLower
    self._autoCountsCacheSig = cacheSig
    return countsByLower
end

--- Soma as contagens automáticas para uma família (Main + Alts vinculados) a partir do mapa pré-computado.
---@param countsByLower table<string, table<string, number>>
---@param primaryMember Member|nil
---@param family Member[]|nil
---@return table<string, number>|nil
local function sumFamilyAutoCounts(countsByLower, primaryMember, family)
    if type(countsByLower) ~= "table" then return nil end
    local merged = nil
    local seen = {}

    local function accumulateKey(rawName)
        local clean = cleanCharName(rawName)
        if clean == "" then return end
        local low = clean:lower()
        if seen[low] then return end
        seen[low] = true
        local bucket = countsByLower[low]
        if bucket then
            merged = merged or {}
            for k, v in pairs(bucket) do
                merged[k] = (merged[k] or 0) + v
            end
        end
    end

    if type(family) == "table" and #family > 0 then
        for i = 1, #family do
            local fm = family[i]
            if fm and fm.getName then
                accumulateKey(fm:getName())
            end
            local fmAlts = fm and fm.getAlts and fm:getAlts()
            if type(fmAlts) == "table" then
                for j = 1, #fmAlts do
                    accumulateKey(fmAlts[j])
                end
            end
        end
    elseif primaryMember then
        if primaryMember.getName then
            accumulateKey(primaryMember:getName())
        end
        local alts = primaryMember.getAlts and primaryMember:getAlts()
        if type(alts) == "table" then
            for j = 1, #alts do
                accumulateKey(alts[j])
            end
        end
    end

    return merged
end

--- Calcula o resumo completo de Ganhos, Despesas, Multiplicadores e Totais para um membro (compartilhado com Main/Alts).
---@param member Member|nil
---@return table
function RewardService:calculateMemberSummary(member)
    local items = self:getAllItems()
    local rewardsMap, ts, primary, family = self:getEffectiveRewards(member)
    local autoCountsByLower = self:buildAutoCountsMap()
    local familyAuto = sumFamilyAutoCounts(autoCountsByLower, primary or member, family)

    local gains = {}
    local expenses = {}
    local gainsTotal = 0
    local expensesTotal = 0

    for _, item in ipairs(items) do
        local id = item:getId()
        local isDefault = (item.isDefault and item:isDefault()) or false
        local mult = 0
        if isDefault then
            mult = (familyAuto and tonumber(familyAuto[id])) or 0
        else
            mult = tonumber(rewardsMap[id]) or 0
        end
        if mult < 0 then mult = 0 end
        local val = item:getValue() or 0
        local rowTotal = roundValue(val * mult)

        local entry = {
            item = item,
            id = id,
            name = item:getName(),
            description = item:getDescription(),
            type = item:getType(),
            isDefault = isDefault,
            value = val,
            multiplier = mult,
            total = rowTotal,
        }

        if item:isExpense() then
            table.insert(expenses, entry)
            expensesTotal = roundValue(expensesTotal + rowTotal)
        else
            table.insert(gains, entry)
            gainsTotal = roundValue(gainsTotal + rowTotal)
        end
    end

    return {
        gains = gains,
        expenses = expenses,
        gainsTotal = gainsTotal,
        expensesTotal = expensesTotal,
        balance = roundValue(gainsTotal - expensesTotal),
        timestamp = ts,
        primaryMember = primary,
        familyCount = #family,
        family = family,
    }
end

--- Atualiza o multiplicador de um Reward para o membro e compartilha automaticamente com o Main e todos os Alts vinculados.
---@param member Member
---@param rewardId string
---@param multiplier number|string
---@return boolean, string|nil
function RewardService:setMemberRewardMultiplier(member, rewardId, multiplier)
    if not self:canManageRewards() then
        return false, L("REWARDS_ERR_OFFICER_ONLY", "Apenas o Líder da Guilda e Oficiais podem editar Recompensas.")
    end
    if not member or not rewardId or rewardId == "" then
        return false, L("REWARDS_ERR_NOT_FOUND", "Membro ou item inválido.")
    end
    if RewardItem and RewardItem.isDefaultId and RewardItem.isDefaultId(rewardId) then
        return false, L("REWARDS_ERR_DEFAULT_AUTO", "Este ganho é contabilizado automaticamente e não pode ser editado manualmente.")
    end

    local numMult = parseNumber(multiplier)
    if numMult == nil or numMult < 0 then
        numMult = 0
    end
    numMult = roundValue(numMult)

    local rewardsMap, bestTs, primary, family = self:getEffectiveRewards(member)
    local key = tostring(rewardId)
    local prevMult = tonumber(rewardsMap[key]) or 0
    if math.abs(prevMult - numMult) < 0.0001 then
        return true, nil
    end

    if numMult > 0 then
        rewardsMap[key] = numMult
    else
        rewardsMap[key] = nil
    end

    local maxTs = bestTs or 0
    for _, m in ipairs(family) do
        local mTs = (m.getRewardsTimestamp and m:getRewardsTimestamp()) or 0
        if mTs > maxTs then maxTs = mTs end
    end
    local nextTs = math.max(getCurrentTimestamp(), maxTs + 1)

    for _, m in ipairs(family) do
        if m and m.setRewards then
            m:setRewards(rewardsMap)
            m:setRewardsTimestamp(nextTs)
            if self._memberService and self._memberService.saveMember then
                self._memberService:saveMember(m, false)
            end
        end
    end

    -- Registra no histórico de alterações de pontos (quem alterou, o que alterou e quem teve o ponto alterado)
    local syncTarget = primary or member
    local rewardItem = self:getItemById(key)
    local unitVal = (rewardItem and rewardItem:getValue()) or 0
    local rewardName = (rewardItem and rewardItem:getName()) or key
    local rewardType = (rewardItem and rewardItem:getType()) or RewardItem.TYPE_GAIN

    local actorName = (self._memberService and self._memberService.resolvePlayerFullName and self._memberService:resolvePlayerFullName())
        or (UnitName and UnitName("player")) or "Unknown"
    local actorClass = ""
    if UnitClass then
        local _, clsToken = UnitClass("player")
        actorClass = clsToken or ""
    end

    local targetName = (syncTarget and syncTarget.getName and syncTarget:getName()) or ""
    local targetClass = (syncTarget and syncTarget.getClass and syncTarget:getClass()) or ""
    local dateStr = (date and date("%Y-%m-%d %H:%M:%S")) or (os and os.date and os.date("%Y-%m-%d %H:%M:%S")) or ""
    local histEntry = {
        id = string.format("RH_%d_%d", nextTs, math.random(1000, 9999)),
        timestamp = nextTs,
        date = dateStr,
        actor = actorName,
        actorClass = actorClass,
        target = targetName,
        targetClass = targetClass,
        rewardId = key,
        rewardName = rewardName,
        rewardType = rewardType,
        unitValue = unitVal,
        oldMult = prevMult,
        newMult = numMult,
        oldTotal = roundValue(unitVal * prevMult),
        newTotal = roundValue(unitVal * numMult),
    }
    if self._repository and self._repository.addHistoryEntry then
        self._repository:addHistoryEntry(histEntry)
    end

    -- Compartilha via P2P (transmite a partir do Main/primário; receptores também propagam para toda a família)
    if self._syncService and self._syncService.broadcastMemberRewards then
        self._syncService:broadcastMemberRewards(syncTarget, true)
    end
    if self._syncService and self._syncService.broadcastRewardHistoryEntry then
        self._syncService:broadcastRewardHistoryEntry(histEntry, true)
    end

    self:notifyListeners("MEMBER_REWARDS_CHANGED", syncTarget)
    return true, nil
end

--- Retorna todas as entradas do histórico de alterações de pontos (mais recentes primeiro).
---@return table[]
function RewardService:getHistory()
    if not self._repository or not self._repository.getHistory then
        return {}
    end
    return self._repository:getHistory()
end

--- Aplica uma entrada de histórico de pontos recebida via SyncService (deduplicada por ID).
---@param entry table
---@return boolean
function RewardService:applySyncedHistoryEntry(entry)
    if not self._repository or not self._repository.addHistoryEntry or type(entry) ~= "table" then
        return false
    end
    local ts = tonumber(entry.timestamp) or getCurrentTimestamp()
    local dateStr = entry.date
    if not dateStr or dateStr == "" then
        if date then
            dateStr = date("%Y-%m-%d %H:%M:%S", ts)
        elseif os and os.date then
            dateStr = os.date("%Y-%m-%d %H:%M:%S", ts)
        else
            dateStr = ""
        end
    end
    entry.timestamp = ts
    entry.date = dateStr

    local added = self._repository:addHistoryEntry(entry)
    if added then
        self:notifyListeners("HISTORY_CHANGED", entry)
    end
    return added
end

--- Aplica um RewardItem recebido via SyncService respeitando LWW e tombstones.
---@param itemData table
---@return boolean @true se houve alteração local
function RewardService:applySyncedItem(itemData)
    if not self._repository or type(itemData) ~= "table" then return false end
    local id = tostring(itemData.id or "")
    if id == "" then return false end

    local isDefault = RewardItem and RewardItem.isDefaultId and RewardItem.isDefaultId(id)
    local incomingTs = tonumber(itemData.updatedAt) or 0
    if not isDefault then
        local deletedAt = self._repository:getDeletedAt(id)
        if deletedAt > 0 and deletedAt >= incomingTs then
            return false
        end
    end

    local existing = self._repository:findById(id)
    if existing and (existing:getUpdatedAt() or 0) >= incomingTs then
        return false
    end

    local item
    if isDefault then
        local def = RewardItem.getDefaultDef(id)
        local incomingVal = tonumber(itemData.value)
        if incomingVal == nil or incomingVal < 0 then
            incomingVal = (existing and existing:getValue()) or (def and def.defaultValue) or 0
        end
        item = RewardItem:new({
            id = id,
            type = def and def.type or RewardItem.TYPE_GAIN,
            value = roundValue(incomingVal),
            createdAt = existing and existing:getCreatedAt() or 0,
            updatedAt = incomingTs,
        })
    else
        item = RewardItem:new({
            id = id,
            name = itemData.name or "",
            type = RewardItem.normalizeType(itemData.type),
            value = tonumber(itemData.value) or 0,
            description = itemData.description or "",
            createdAt = existing and existing:getCreatedAt() or incomingTs,
            updatedAt = incomingTs,
        })
    end

    self._repository:save(item)
    self:notifyListeners("CATALOG_CHANGED", item)
    return true
end

--- Aplica uma exclusão (tombstone) de RewardItem recebida via SyncService respeitando LWW.
---@param id string
---@param deletedAt number
---@return boolean
function RewardService:applySyncedDelete(id, deletedAt)
    if not self._repository or not id or id == "" then return false end
    if RewardItem and RewardItem.isDefaultId and RewardItem.isDefaultId(id) then
        return false
    end
    local delTs = tonumber(deletedAt) or 0

    local existing = self._repository:findById(id)
    if existing and (existing:getUpdatedAt() or 0) > delTs then
        return false
    end

    local prevDel = self._repository:getDeletedAt(id)
    if prevDel >= delTs and not existing then
        return false
    end

    self._repository:delete(id, delTs)
    self:notifyListeners("CATALOG_CHANGED", { deletedId = id })
    return true
end

--- Aplica multiplicadores de Rewards de um membro recebidos via SyncService (propagando para toda a família Main/Alts).
---@param memberName string
---@param rewardsMap table<string, number>
---@param timestamp number
---@return boolean
function RewardService:applySyncedMemberRewards(memberName, rewardsMap, timestamp)
    if not self._memberService or not memberName or memberName == "" then return false end
    local member = self._memberService:getMember(memberName)
    if not member then return false end

    local incomingTs = tonumber(timestamp) or 0
    local _, bestTs, primary, family = self:getEffectiveRewards(member)
    if bestTs >= incomingTs and incomingTs > 0 then
        return false
    end

    local appliedTs = (incomingTs > 0) and incomingTs or getCurrentTimestamp()
    for _, m in ipairs(family) do
        if m and m.setRewards then
            m:setRewards(rewardsMap)
            m:setRewardsTimestamp(appliedTs)
            self._memberService:saveMember(m, false)
        end
    end

    self:notifyListeners("MEMBER_REWARDS_CHANGED", primary or member)
    return true
end

--- Constrói os dados consolidados da Dashboard de Rewards em O(N) puro.
--- Carrega APENAS os personagens principais (Mains) ativos da guilda, sem carregar alts nem executar BFS de grafo.
---@return table
function RewardService:getDashboardData()
    local allItems = self:getAllItems()
    local gainItems = {}
    local expenseItems = {}

    for _, item in ipairs(allItems) do
        if item:isExpense() then
            table.insert(expenseItems, item)
        else
            local idx = #gainItems + 1
            table.insert(gainItems, {
                item = item,
                id = item:getId(),
                code = "G" .. idx,
                name = item:getName(),
                value = item:getValue() or 0,
                description = item:getDescription() or "",
                isDefault = (item.isDefault and item:isDefault()) or false,
            })
        end
    end

    local rows = {}
    local columnTotalsById = {}
    for _, g in ipairs(gainItems) do
        columnTotalsById[g.id] = 0
    end
    local grandGainsTotal = 0
    local grandExpensesTotal = 0

    local rawMembers = (self._memberService and self._memberService.getAllMembers and self._memberService:getAllMembers()) or {}
    local autoCountsByLower = self:buildAutoCountsMap(rawMembers)
    local numGains = #gainItems
    local numExpenses = #expenseItems
    local onlyAddonUsers = (_G.GM and _G.GM.settingsService and _G.GM.settingsService:get("rewardsOnlyAddonUsers") == true)
    local actSvc = onlyAddonUsers and (_G.GM and _G.GM.activityService) or nil
    local addonFamilySet = nil
    if onlyAddonUsers and actSvc and actSvc.buildAddonUsersFamilySet then
        addonFamilySet = actSvc:buildAddonUsersFamilySet(rawMembers)
    end

    for i = 1, #rawMembers do
        local m = rawMembers[i]
        -- Carrega exclusivamente personagens ativos na guilda e que sejam principais (Main)
        local passesAddon = true
        if onlyAddonUsers then
            if addonFamilySet then
                local mKey = cleanCharName(m and m.getName and m:getName() or ""):lower()
                passesAddon = (addonFamilySet[mKey] == true)
            elseif actSvc and actSvc.memberHasAddon then
                passesAddon = actSvc:memberHasAddon(m, true)
            end
        end
        if m and (not m.isInGuild or m:isInGuild()) and (not m.isMain or m:isMain() ~= false) and passesAddon then
            local mName = m:getName() or ""
            local rewardsMap = (m.getRewards and m:getRewards()) or nil
            local hasRewards = (type(rewardsMap) == "table" and next(rewardsMap) ~= nil)
            local familyAuto = sumFamilyAutoCounts(autoCountsByLower, m, nil)
            local hasAuto = (familyAuto ~= nil)

            local gainTotalsById = nil
            local gainMultsById = nil
            local gainsTotal = 0
            local expensesTotal = 0

            if hasRewards or hasAuto then
                if numGains > 0 then
                    gainTotalsById = {}
                    gainMultsById = {}
                    for gi = 1, numGains do
                        local g = gainItems[gi]
                        local mult = 0
                        if g.isDefault then
                            mult = (familyAuto and tonumber(familyAuto[g.id])) or 0
                        elseif rewardsMap then
                            mult = tonumber(rewardsMap[g.id]) or 0
                        end
                        if mult > 0 then
                            local total = roundValue(g.value * mult)
                            gainTotalsById[g.id] = total
                            gainMultsById[g.id] = mult
                            gainsTotal = roundValue(gainsTotal + total)
                            columnTotalsById[g.id] = roundValue(columnTotalsById[g.id] + total)
                        end
                    end
                end

                if hasRewards and numExpenses > 0 then
                    for ei = 1, numExpenses do
                        local expItem = expenseItems[ei]
                        local mult = tonumber(rewardsMap[expItem:getId()]) or 0
                        if mult > 0 then
                            expensesTotal = roundValue(expensesTotal + roundValue((expItem:getValue() or 0) * mult))
                        end
                    end
                end

                grandGainsTotal = roundValue(grandGainsTotal + gainsTotal)
                grandExpensesTotal = roundValue(grandExpensesTotal + expensesTotal)
            end

            rows[#rows + 1] = {
                member = m,
                name = mName,
                nameLower = mName:lower(),
                class = (m.getClass and m:getClass()) or "",
                gainTotalsById = gainTotalsById,
                gainMultsById = gainMultsById,
                gainsTotal = gainsTotal,
                expensesTotal = expensesTotal,
                balance = roundValue(gainsTotal - expensesTotal),
            }
        end
    end

    return {
        gainItems = gainItems,
        expenseItems = expenseItems,
        rows = rows,
        columnTotalsById = columnTotalsById,
        grandGainsTotal = grandGainsTotal,
        grandExpensesTotal = grandExpensesTotal,
        grandBalance = roundValue(grandGainsTotal - grandExpensesTotal),
    }
end

_G.RewardService = RewardService
