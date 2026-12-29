---@class ProfessionService
--- Serviço central para gerenciamento, escaneamento local e pedidos das 6 profissões de fabricação.
---@field private _professionRepository ProfessionRepository
---@field private _craftOrderRepository CraftOrderRepository
---@field private _memberService MemberService
---@field private _guildRosterService GuildRosterService|nil
---@field private _syncService SyncService|nil
---@field private _listeners table<function>
local function cleanPlayerName(name)
    if not name or name == "" then return "" end
    local clean = name:match("^[^-]+") or name
    return clean:match("^%s*(.-)%s*$") or clean
end

ProfessionService = {}
ProfessionService.__index = ProfessionService

---@param professionRepository ProfessionRepository
---@param craftOrderRepository CraftOrderRepository
---@param memberService MemberService
---@param guildRosterService GuildRosterService|nil
---@param syncService SyncService|nil
---@return ProfessionService
function ProfessionService:new(professionRepository, craftOrderRepository, memberService, guildRosterService, syncService)
    local instance = setmetatable({}, self)

    instance._professionRepository = professionRepository
    instance._craftOrderRepository = craftOrderRepository
    instance._memberService = memberService
    instance._guildRosterService = guildRosterService
    instance._syncService = syncService
    instance._listeners = {}
    instance._eventFrame = nil

    return instance
end

--- Define ou atualiza a referência do SyncService
---@param syncService SyncService
function ProfessionService:setSyncService(syncService)
    self._syncService = syncService
end

--- Registra um listener para atualizações de profissões e pedidos
---@param listener function
function ProfessionService:addListener(listener)
    if type(listener) == "function" then
        table.insert(self._listeners, listener)
    end
end

--- Notifica todos os ouvintes registrados
function ProfessionService:notifyChanged()
    for _, l in ipairs(self._listeners) do
        pcall(l)
    end
end

--- Inicializa os eventos e ganchos da Blizzard para escaneamento automático
function ProfessionService:initHooks()
    if self._eventFrame then return end

    local frame = CreateFrame("Frame")
    self._eventFrame = frame

    local function safeRegister(evt)
        pcall(function() frame:RegisterEvent(evt) end)
    end

    safeRegister("PLAYER_ENTERING_WORLD")
    safeRegister("SKILL_LINES_CHANGED")
    safeRegister("PLAYER_REGEN_ENABLED")
    safeRegister("TRADE_SKILL_SHOW")
    safeRegister("TRADE_SKILL_LIST_UPDATE")
    safeRegister("TRADE_SKILL_DATA_SOURCE_CHANGED")
    safeRegister("TRADE_SKILL_CLOSE")
    safeRegister("CRAFT_SHOW")
    safeRegister("CRAFT_UPDATE")
    safeRegister("CRAFT_CLOSE")
    safeRegister("ADDON_LOADED")

    local function scheduleSkillScan(delay)
        if self._skillScanPending then return end
        local now = GetTime and GetTime() or 0
        if self._suppressSkillEventUntil and now < self._suppressSkillEventUntil then
            return
        end
        local waitSec = delay or 0.8
        if self._lastAutoSkillScan and (now - self._lastAutoSkillScan) < 10.0 then
            -- Agenda varredura final (trailing) ao fim da janela de 10s para não perder skill-ups consecutivos
            waitSec = math.max(waitSec, (10.0 - (now - self._lastAutoSkillScan)) + 0.2)
        end
        if C_Timer and C_Timer.After then
            self._skillScanPending = true
            C_Timer.After(waitSec, function()
                self._skillScanPending = false
                if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                    self._pendingSkillScanAfterCombat = true
                    return
                end
                self._lastAutoSkillScan = GetTime and GetTime() or 0
                self:scanAll()
            end)
        else
            if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                self._pendingSkillScanAfterCombat = true
                return
            end
            self._lastAutoSkillScan = now
            self:scanAll()
        end
    end

    local function scheduleTradeSkillScan(delay)
        self._tradeSkillScanToken = (self._tradeSkillScanToken or 0) + 1
        local token = self._tradeSkillScanToken
        if C_Timer and C_Timer.After then
            C_Timer.After(delay or 0.5, function()
                if self._tradeSkillScanToken == token and not (InCombatLockdown and InCombatLockdown()) then
                    self:scanTradeSkillFrame()
                end
            end)
        elseif not (InCombatLockdown and InCombatLockdown()) then
            self:scanTradeSkillFrame()
        end
    end

    local function scheduleCraftScan(delay)
        self._craftScanToken = (self._craftScanToken or 0) + 1
        local token = self._craftScanToken
        if C_Timer and C_Timer.After then
            C_Timer.After(delay or 0.5, function()
                if self._craftScanToken == token and not (InCombatLockdown and InCombatLockdown()) then
                    self:scanCraftFrame()
                end
            end)
        elseif not (InCombatLockdown and InCombatLockdown()) then
            self:scanCraftFrame()
        end
    end

    frame:SetScript("OnEvent", function(_, event, arg1, ...)
        if event == "PLAYER_ENTERING_WORLD" then
            if IsInInstance and IsInInstance() then
                return
            end
            if not self._initialScanDone then
                self._initialScanDone = true
                self:scanAll()
            elseif self._pendingSkillScanAfterCombat then
                -- Folga ampla pós-instância: t = 26s (somente se houve mudança de perícia na instância)
                self._pendingSkillScanAfterCombat = false
                scheduleSkillScan(26.0)
            end
        elseif event == "SKILL_LINES_CHANGED" then
            local now = GetTime and GetTime() or 0
            if self._suppressSkillEventUntil and now < self._suppressSkillEventUntil then
                return
            end
            if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                self._pendingSkillScanAfterCombat = true
            else
                scheduleSkillScan(1.0)
            end
        elseif event == "PLAYER_REGEN_ENABLED" then
            if IsInInstance and IsInInstance() then
                return
            end
            if self._pendingSkillScanAfterCombat then
                self._pendingSkillScanAfterCombat = false
                scheduleSkillScan(5.0)
            end
        elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE" or event == "TRADE_SKILL_DATA_SOURCE_CHANGED" then
            scheduleTradeSkillScan(0.5)
        elseif event == "CRAFT_SHOW" or event == "CRAFT_UPDATE" then
            scheduleCraftScan(0.5)
        elseif event == "ADDON_LOADED" then
            if (arg1 == "Blizzard_TradeSkillUI" or arg1 == "TradeSkillUI") and TradeSkillFrame and TradeSkillFrame.HookScript then
                pcall(function()
                    TradeSkillFrame:HookScript("OnShow", function() scheduleTradeSkillScan(0.5) end)
                end)
            elseif (arg1 == "Blizzard_CraftUI" or arg1 == "CraftUI") and CraftFrame and CraftFrame.HookScript then
                pcall(function()
                    CraftFrame:HookScript("OnShow", function() scheduleCraftScan(0.5) end)
                end)
            end
        end
    end)

    -- Hook adicional no TradeSkillFrame e CraftFrame se já existirem no momento da inicialização
    if TradeSkillFrame and TradeSkillFrame.HookScript then
        pcall(function()
            TradeSkillFrame:HookScript("OnShow", function() scheduleTradeSkillScan(0.5) end)
        end)
    end
    if CraftFrame and CraftFrame.HookScript then
        pcall(function()
            CraftFrame:HookScript("OnShow", function() scheduleCraftScan(0.5) end)
        end)
    end

    -- Fallback de escaneamento inicial caso PLAYER_ENTERING_WORLD já tenha passado (protegido contra combate e instâncias)
    if C_Timer and C_Timer.After then
        C_Timer.After(1.5, function()
            if self._initialScanDone then return end
            if (InCombatLockdown and InCombatLockdown()) or (IsInInstance and IsInInstance()) then
                self._pendingSkillScanAfterCombat = true
                return
            end
            self._initialScanDone = true
            self:scanAll()
        end)
    end
end



--- Obtém a entidade Member do jogador local
---@return Member|nil
function ProfessionService:getLocalPlayerMember()
    local myGUID = UnitGUID and UnitGUID("player")
    local myFullName = nil

    if self._memberService and self._memberService.resolvePlayerFullName then
        myFullName = self._memberService:resolvePlayerFullName()
    end
    if not myFullName or myFullName == "" or not myFullName:find("%s") then
        if _G.GM and _G.GM.memberController and _G.GM.memberController.resolvePlayerFullName then
            local cFull = _G.GM.memberController:resolvePlayerFullName()
            if cFull and cFull ~= "" and cFull:find("%s") then
                myFullName = cFull
            end
        end
    end
    if not myFullName or myFullName == "" or not myFullName:find("%s") then
        local myBase = cleanPlayerName(UnitName and UnitName("player"))
        if myBase ~= "" and self._memberService and self._memberService.resolveFullName then
            local res = self._memberService:resolveFullName(myBase)
            if res and res ~= "" and res:find("%s") then
                myFullName = res
            end
        end
    end

    local member = nil
    if self._memberService then
        if myGUID and myGUID ~= "" and self._memberService.getMemberByGuid then
            member = self._memberService:getMemberByGuid(myGUID)
        end
        if not member and myFullName and myFullName ~= "" then
            member = self._memberService:getMember(myFullName)
        end
        if not member then
            local myBaseName = cleanPlayerName(UnitName and UnitName("player"))
            if myBaseName ~= "" then
                member = self._memberService:getMember(myBaseName)
            end
        end
    end

    -- Se o membro existe mas seu nome ainda não possui o sobrenome, renomeia corretamente (evita duplicar chave no GM_DB)
    if member and myFullName and myFullName ~= "" and myFullName:find("%s") then
        local oldName = member:getName() or ""
        if oldName == "" or not oldName:find("%s") or oldName ~= myFullName then
            if self._memberService and self._memberService.renameMember and oldName ~= "" then
                self._memberService:renameMember(member, oldName, myFullName)
            else
                member:setName(myFullName)
                if self._memberService then
                    self._memberService:saveMember(member, false)
                end
            end
        end
    end

    if not member and self._memberService then
        local myClass = UnitClass and select(2, UnitClass("player"))
        local myLevel = UnitLevel and UnitLevel("player")
        local myRace = UnitRace and UnitRace("player")
        local chosenName = (myFullName and myFullName ~= "") and myFullName or cleanPlayerName(UnitName and UnitName("player"))
        member = Member:new({
            name = chosenName,
            guid = myGUID or "",
            class = myClass or "",
            level = myLevel or 1,
            race = myRace or "",
            isInGuild = true,
            isMain = true,
        })
        self._memberService:saveMember(member, false)
    end

    return member
end

--- Extrai o ID numérico a partir de um link de item ou feitiço
---@param link string|nil
---@return number|nil
local function extractIdFromLink(link)
    if not link or type(link) ~= "string" then return nil end
    local itemId = link:match("item:(%d+)")
    if itemId then return tonumber(itemId) end
    local spellId = link:match("spell:(%d+)")
    if spellId then return tonumber(spellId) end
    local enchantId = link:match("enchant:(%d+)")
    if enchantId then return tonumber(enchantId) end
    return nil
end

--- Escaneia utilizando a API moderna GetProfessions() / GetProfessionInfo() se disponível
---@param member Member
---@return number @Quantidade de profissões detectadas por esta fonte
function ProfessionService:scanFromProfessionsAPI(member)
    local count = 0
    if not member then return 0 end
    if GetProfessions and GetProfessionInfo then
        local p1, p2, p3, p4, p5 = GetProfessions()
        local profs = { p1, p2, p3, p4, p5 }
        local foundAPI = {}
        for i = 1, 5 do
            local idx = profs[i]
            if idx then
                local name, icon, skillLevel, maxSkillLevel = GetProfessionInfo(idx)
                if name and name ~= "" then
                    local pKey = ProfessionData.getProfessionKey(name)
                    if pKey then
                        local uKey = pKey:upper()
                        foundAPI[uKey] = true
                        local existing = member:getProfession(uKey) or {}
                        member:setProfession(uKey, tonumber(skillLevel) or existing.rank or 1, tonumber(maxSkillLevel) or existing.maxRank or 300, existing.recipes or {})
                        count = count + 1
                    end
                end
            end
        end
        -- Se a API moderna retornou dados de profissões primárias (slots 1 e 2)
        if count > 0 and (profs[1] or profs[2]) and ProfessionData and ProfessionData.PRIMARY_KEYS then
            for _, pKey in ipairs(ProfessionData.PRIMARY_KEYS) do
                local uKey = pKey:upper()
                if not foundAPI[uKey] and member:hasProfession(uKey) then
                    member:removeProfession(uKey)
                end
            end
        end
    end
    if count > 0 and self._memberService then
        self._memberService:saveMember(member, false)
    end
    return count
end

--- Escaneia o Grimório do jogador (Spellbook) em busca de feitiços de profissão primária
--- No WoW Classic, todo personagem que aprende uma profissão ganha o feitiço correspondente no Grimório.
---@param member Member
---@return number @Quantidade de profissões detectadas
function ProfessionService:scanFromSpellBook(member)
    local count = 0
    if not member then return 0 end

    local function checkSpell(spellName, spellSubName)
        if not spellName or spellName == "" then return false end
        local pKey = ProfessionData.getProfessionKey(spellName)
        if pKey then
            local existing = member:getProfession(pKey) or {}
            local curRank = existing.rank or 0
            if curRank == 0 then
                local sub = (spellSubName or ""):lower()
                local estMax = 75
                if sub:find("perito") or sub:find("journeyman") then estMax = 150
                elseif sub:find("especialista") or sub:find("expert") then estMax = 225
                elseif sub:find("artes") or sub:find("artisan") then estMax = 300
                end
                member:setProfession(pKey, 1, estMax, existing.recipes or {})
                count = count + 1
            end
            return true
        end
        return false
    end

    if GetNumSpellTabs and GetSpellTabInfo and GetSpellBookItemName then
        local numTabs = GetNumSpellTabs()
        for t = 1, numTabs do
            local _, _, offset, numSpells = GetSpellTabInfo(t)
            if offset and numSpells then
                for s = offset + 1, offset + numSpells do
                    local spellName, spellSubName = GetSpellBookItemName(s, BOOKTYPE_SPELL or "spell")
                    checkSpell(spellName, spellSubName)
                end
            end
        end
    elseif GetSpellBookItemName then
        for s = 1, 150 do
            local spellName, spellSubName = GetSpellBookItemName(s, BOOKTYPE_SPELL or "spell")
            if not spellName then break end
            checkSpell(spellName, spellSubName)
        end
    end

    if count > 0 and self._memberService then
        self._memberService:saveMember(member, false)
    end

    return count
end

--- Escaneia as perícias do jogador local via GetSkillLineInfo (Classic / Forever)
--- Detecta quais das 6 profissões primárias o jogador possui e seus níveis atuais
---@param member Member|nil
---@return number @Quantidade de profissões primárias detectadas
function ProfessionService:scanPlayerSkills(member, skipExpand)
    member = member or self:getLocalPlayerMember()
    if not member then return 0 end

    -- Expande cabeçalhos apenas se algum estiver realmente recolhido (evita loop de SKILL_LINES_CHANGED)
    if not skipExpand and ExpandSkillHeader and GetNumSkillLines and GetSkillLineInfo then
        local hasCollapsed = false
        local n = GetNumSkillLines() or 0
        for i = 1, n do
            local _, isHeader, isExpanded = GetSkillLineInfo(i)
            local isH = (isHeader == 1 or isHeader == true or isHeader == "1")
            local isExp = (isExpanded == 1 or isExpanded == true or isExpanded == "1")
            if isH and not isExp then
                hasCollapsed = true
                break
            end
        end
        if hasCollapsed then
            self._suppressSkillEventUntil = (GetTime and GetTime() or 0) + 2.0
            pcall(ExpandSkillHeader, 0)
        end
    end

    local detectedCount = 0
    local foundPrimary = {}
    local anySkillLinesFound = 0
    local hasCollapsedHeader = false
    local changed = false

    if GetNumSkillLines and GetSkillLineInfo then
        local numSkills = GetNumSkillLines()
        if numSkills and numSkills > 0 then
            anySkillLinesFound = numSkills
            for i = 1, numSkills do
                local skillName, isHeader, isExpanded, skillRank, numTempPoints, skillModifier, skillMaxRank = GetSkillLineInfo(i)
                -- No WoW Classic C API, isHeader pode retornar 0 (número) que é truthy em Lua!
                -- Por isso comparamos explicitamente com 1 ou true.
                local isH = (isHeader == 1 or isHeader == true or isHeader == "1")
                local isExp = (isExpanded == 1 or isExpanded == true or isExpanded == "1")
                if isH and not isExp then
                    hasCollapsedHeader = true
                end
                if not isH and skillName and skillName ~= "" then
                    local profKey = ProfessionData.getProfessionKey(skillName)
                    if profKey then
                        local uKey = profKey:upper()
                        foundPrimary[uKey] = true
                        local existing = member:getProfession(uKey)
                        local currentRecipes = (existing and existing.recipes) or {}
                        local r = tonumber(skillRank) or (existing and existing.rank) or 1
                        local mr = tonumber(skillMaxRank) or (existing and existing.maxRank) or 300
                        if not existing or existing.rank ~= r or existing.maxRank ~= mr then
                            member:setProfession(uKey, r, mr, currentRecipes)
                            changed = true
                        end
                        detectedCount = detectedCount + 1
                    end
                end
            end
        end
    end

    -- Só limpa profissões primárias ausentes se TODOS os cabeçalhos estavam expandidos (evita wipe se ExpandSkillHeader falhou ou skipExpand == true)
    if not skipExpand and not hasCollapsedHeader and anySkillLinesFound >= 3 and ProfessionData and ProfessionData.PRIMARY_KEYS then
        for _, pKey in ipairs(ProfessionData.PRIMARY_KEYS) do
            local uKey = pKey:upper()
            if not foundPrimary[uKey] and member:hasProfession(uKey) then
                member:removeProfession(uKey)
                changed = true
            end
        end
    end

    if changed and self._memberService then
        self._memberService:saveMember(member, false)
    end

    return detectedCount
end

--- Escaneia receitas conhecidas pelo jogador com base no grimório e evolução de perícia
---@param member Member|nil
---@return number @Quantidade de receitas registradas
function ProfessionService:scanPlayerKnownRecipes(member)
    member = member or self:getLocalPlayerMember()
    if not member then return 0 end

    local count = 0
    local localName = UnitName and UnitName("player")
    local isLocal = false
    if localName and member.getName then
        local c1 = (member:getName():match("^[^-]+") or member:getName()):lower():gsub("%s+", "")
        local c2 = (localName:match("^[^-]+") or localName):lower():gsub("%s+", "")
        if c1 == c2 then isLocal = true end
    end

    local anyProfChanged = false
    for _, profKey in ipairs(ProfessionData.ORDER) do
        local prof = member:getProfession(profKey)
        if prof and (prof.rank or 0) > 0 then
            local knownRecipes = prof.recipes or {}
            local profChanged = false
            local catRecipes = ProfessionData.getRecipesForProfession(profKey)
            for _, r in ipairs(catRecipes) do
                local learns = false
                -- 1. Verifica se o feitiço é conhecido no grimório do jogador local
                if isLocal and r.id and type(r.id) == "number" then
                    if (IsSpellKnown and IsSpellKnown(r.id)) or (IsPlayerSpell and IsPlayerSpell(r.id)) then
                        learns = true
                    end
                end

                -- 2. Regra canônica de evolução de perícia (receitas de treinador até o rank atual)
                local reqSkill = r.skill or 1
                local isSpecial = (r.source == "drop" or r.source == "reputation" or r.source == "raid")
                if not isSpecial and (prof.rank or 0) >= reqSkill then
                    learns = true
                end

                if learns and r.id then
                    local canonId = tonumber(r.id) or r.id
                    if knownRecipes[canonId] ~= true then
                        knownRecipes[canonId] = true
                        profChanged = true
                    end
                    count = count + 1
                end
            end

            -- Sanitiza chaves redundantes/legadas (strings e itemIds) mantendo apenas canonId numérico
            for k in pairs(knownRecipes) do
                if type(k) == "string" then
                    local matched = ProfessionData.getRecipeById(k, profKey)
                    local canonId = (matched and tonumber(matched.id)) or tonumber(k)
                    if canonId and knownRecipes[canonId] ~= true then
                        knownRecipes[canonId] = true
                    end
                    knownRecipes[k] = nil
                    profChanged = true
                end
            end

            if profChanged then
                member:setProfession(profKey, prof.rank, prof.maxRank, knownRecipes)
                anyProfChanged = true
            end
        end
    end

    if anyProfChanged and self._memberService then
        self._memberService:saveMember(member, false)
    end
    return count
end

--- Escaneia a janela de TradeSkill clássica (Alquimia, Alfaiataria, Couraria, Ferraria, Engenharia)
---@param member Member|nil
---@return number @Quantidade de receitas registradas
function ProfessionService:scanTradeSkillFrame(member)
    member = member or self:getLocalPlayerMember()
    if not member then return 0 end

    local profName = nil
    local currentLevel = nil
    local maxLevel = nil

    -- 1. Tenta C_TradeSkillUI.GetTradeSkillLine() (Modern Classic / Dragonflight namespace)
    if C_TradeSkillUI and C_TradeSkillUI.GetTradeSkillLine then
        local lineId, dispName, curL, maxL = C_TradeSkillUI.GetTradeSkillLine()
        if dispName and dispName ~= "" and dispName ~= "UNKNOWN" then
            profName = dispName
            currentLevel = tonumber(curL)
            maxLevel = tonumber(maxL)
        end
    end

    -- 2. Tenta global GetTradeSkillLine() clássico
    if not profName and GetTradeSkillLine then
        local a, b, c = GetTradeSkillLine()
        if type(a) == "string" and a ~= "" and a ~= "UNKNOWN" then
            profName = a
            currentLevel = tonumber(b)
            maxLevel = tonumber(c)
        elseif type(b) == "string" and b ~= "" and b ~= "UNKNOWN" then
            profName = b
            currentLevel = tonumber(c)
            maxLevel = tonumber(select(4, GetTradeSkillLine()))
        end
    end

    -- 3. Fallback: Lê o título da janela (TradeSkillFrameTitleText / TitleText) se estiver aberta
    if not profName then
        local title = (TradeSkillFrameTitleText and TradeSkillFrameTitleText.GetText and TradeSkillFrameTitleText:GetText())
            or (TradeSkillFrame and TradeSkillFrame.TitleText and TradeSkillFrame.TitleText.GetText and TradeSkillFrame.TitleText:GetText())
            or (ProfessionsFrame and ProfessionsFrame.TitleText and ProfessionsFrame.TitleText.GetText and ProfessionsFrame.TitleText:GetText())
        if title and title ~= "" then
            profName = title
        end
    end

    -- 4. Fallback para rank/nível: Lê o texto da barra de perícia (ex: "Leatherworking 101/150")
    local rankText = (TradeSkillRankFrameSkillRank and TradeSkillRankFrameSkillRank.GetText and TradeSkillRankFrameSkillRank:GetText())
        or (TradeSkillRankFrame and TradeSkillRankFrame.GetText and TradeSkillRankFrame:GetText())
    if rankText and rankText ~= "" then
        local r, m = rankText:match("(%d+)%s*/%s*(%d+)")
        if r and m then
            if not currentLevel or currentLevel == 0 then currentLevel = tonumber(r) end
            if not maxLevel or maxLevel == 0 then maxLevel = tonumber(m) end
        end
        if not profName or profName == "" then
            local pName = rankText:match("^(.-)%s*%d+%s*/")
            if pName and pName ~= "" then
                profName = pName
            end
        end
    end

    if not profName or profName == "" then
        return 0
    end

    local profKey = ProfessionData.getProfessionKey(profName)
    if not profKey then
        return 0
    end

    -- REGISTRA IMEDIATAMENTE A PROFISSÃO NO MEMBRO
    local existingProf = member:getProfession(profKey) or {}
    local knownRecipes = existingProf.recipes or {}
    member:setProfession(profKey, currentLevel or existingProf.rank or 1, maxLevel or existingProf.maxRank or 150, knownRecipes)

    local learnedCount = 0

    -- 1. Varredura via C_TradeSkillUI (Modern Classic Era / 1.15)
    if C_TradeSkillUI then
        local recipeIDs = nil
        if C_TradeSkillUI.GetAllRecipeIDs then
            local ok, list = pcall(C_TradeSkillUI.GetAllRecipeIDs)
            if ok and type(list) == "table" and #list > 0 then
                recipeIDs = list
            end
        end
        if (not recipeIDs or #recipeIDs == 0) and C_TradeSkillUI.GetFilteredRecipeIDs then
            local ok, list = pcall(C_TradeSkillUI.GetFilteredRecipeIDs)
            if ok and type(list) == "table" and #list > 0 then
                recipeIDs = list
            end
        end

        if recipeIDs and #recipeIDs > 0 then
            for _, rId in ipairs(recipeIDs) do
                local info = nil
                if C_TradeSkillUI.GetRecipeInfo then
                    local ok, rInfo = pcall(C_TradeSkillUI.GetRecipeInfo, rId)
                    if ok and rInfo then info = rInfo end
                end

                local isLearned = true
                if info and info.learned ~= nil then
                    isLearned = (info.learned == true)
                end

                if isLearned then
                    local rName = (info and info.name) or (GetSpellInfo and GetSpellInfo(rId)) or ("Receita " .. tostring(rId))
                    local iconTex = (info and info.icon) or (GetSpellTexture and GetSpellTexture(rId))
                    if not iconTex and C_TradeSkillUI.GetRecipeIcon then
                        local okI, ico = pcall(C_TradeSkillUI.GetRecipeIcon, rId)
                        if okI and ico then iconTex = ico end
                    end
                    local minSkill = (info and (info.skillLevel or info.requiredSkillRank or info.minSkillLineRank)) or currentLevel or 1
                    local categoryName = "Diversos"
                    if info and info.categoryID and C_TradeSkillUI.GetCategoryInfo then
                        local okCat, catInfo = pcall(C_TradeSkillUI.GetCategoryInfo, info.categoryID)
                        if okCat and catInfo and catInfo.name then
                            categoryName = catInfo.name
                        end
                    end

                    -- Busca O(1) no catálogo padrão via ProfessionData.getRecipeById + índice lazy por nome
                    local foundRecipe = ProfessionData.getRecipeById(rId, profKey)
                    if not foundRecipe then
                        if not self._tsNameIndex or self._tsNameIndexProf ~= profKey then
                            local idx = {}
                            for _, r in ipairs(ProfessionData.getRecipesForProfession(profKey)) do
                                if r.name then idx[r.name:lower()] = r end
                                if r.namePT then idx[r.namePT:lower()] = r end
                            end
                            self._tsNameIndex = idx
                            self._tsNameIndexProf = profKey
                        end
                        foundRecipe = self._tsNameIndex[rName:lower()]
                    end

                    local finalId = tonumber((foundRecipe and foundRecipe.id) or rId)

                    if finalId then
                        ProfessionData.registerDynamicRecipe(profKey, {
                            id = finalId,
                            name = rName,
                            namePT = rName,
                            prof = profKey,
                            skill = minSkill,
                            category = categoryName,
                            categoryPT = categoryName,
                            quality = (info and info.quality) or 1,
                            icon = iconTex or ProfessionData.PROFESSIONS[profKey].icon,
                            reagents = {},
                        })

                        if not knownRecipes[finalId] then
                            knownRecipes[finalId] = true
                            learnedCount = learnedCount + 1
                        end
                    end
                end
            end
        end
    end

    -- 2. Varredura via GetNumTradeSkills (Classic Legacy / Vanilla 1.12)
    if GetNumTradeSkills and GetTradeSkillInfo then
        local num = GetNumTradeSkills() or 0
        if num > 0 then
            for i = 1, num do
                local rName, skillType = GetTradeSkillInfo(i)
                if skillType ~= "header" and rName and rName ~= "" then
                    local itemLink = GetTradeSkillItemLink and GetTradeSkillItemLink(i)
                    local recipeLink = GetTradeSkillRecipeLink and GetTradeSkillRecipeLink(i)
                    local extractedId = extractIdFromLink(recipeLink) or extractIdFromLink(itemLink) or rName

                    local iconTex = GetTradeSkillIcon and GetTradeSkillIcon(i)
                    local foundRecipe = nil
                    if type(extractedId) == "number" then
                        foundRecipe = ProfessionData.getRecipeById(extractedId, profKey)
                    end
                    if not foundRecipe then
                        if not self._tsNameIndex or self._tsNameIndexProf ~= profKey then
                            local idx = {}
                            for _, r in ipairs(ProfessionData.getRecipesForProfession(profKey)) do
                                if r.name then idx[r.name:lower()] = r end
                                if r.namePT then idx[r.namePT:lower()] = r end
                            end
                            self._tsNameIndex = idx
                            self._tsNameIndexProf = profKey
                        end
                        foundRecipe = self._tsNameIndex[rName:lower()]
                    end

                    local finalId = tonumber((foundRecipe and foundRecipe.id) or extractedId)
                    if finalId then
                        ProfessionData.registerDynamicRecipe(profKey, {
                            id = finalId,
                            name = rName,
                            namePT = rName,
                            prof = profKey,
                            skill = currentLevel or 1,
                            category = "Geral",
                            categoryPT = "Geral",
                            quality = 1,
                            icon = iconTex or ProfessionData.PROFESSIONS[profKey].icon,
                            reagents = {},
                        })

                        if not knownRecipes[finalId] then
                            knownRecipes[finalId] = true
                            learnedCount = learnedCount + 1
                        end
                    end
                end
            end
        end
    end

    -- 3. Fallback: Leitura direta dos botões visíveis na interface do TradeSkillFrame
    -- Ignora cabeçalhos de categoria em qualquer idioma e NUNCA registra textos de UI em GM_DB.dynamicRecipes
    for i = 1, 50 do
        local btn = _G["TradeSkillSkill" .. i]
        if btn and btn.IsShown and btn:IsShown() then
            local isHeader = false
            if GetTradeSkillInfo and btn.GetID then
                local slotIdx = btn:GetID()
                if slotIdx and slotIdx > 0 then
                    local _, sType = GetTradeSkillInfo(slotIdx)
                    if sType == "header" or sType == "subheader" then
                        isHeader = true
                    end
                end
            end
            if not isHeader then
                local bText = (btn.GetText and btn:GetText())
                    or (btn.Text and btn.Text.GetText and btn.Text:GetText())
                    or (_G["TradeSkillSkill" .. i .. "Text"] and _G["TradeSkillSkill" .. i .. "Text"].GetText and _G["TradeSkillSkill" .. i .. "Text"]:GetText())
                if bText and bText ~= "" then
                    local cleanName = bText:match("^[+-]?%s*(.-)%s*%[?%d*%]?$") or bText
                    cleanName = cleanName:match("^%s*(.-)%s*$") or ""
                    if cleanName ~= "" then
                        if not self._tsNameIndex or self._tsNameIndexProf ~= profKey then
                            local idx = {}
                            for _, r in ipairs(ProfessionData.getRecipesForProfession(profKey)) do
                                if r.name then idx[r.name:lower()] = r end
                                if r.namePT then idx[r.namePT:lower()] = r end
                            end
                            self._tsNameIndex = idx
                            self._tsNameIndexProf = profKey
                        end
                        -- Só contabiliza receitas reais já catalogadas com ID numérico (evita poluir dynamicRecipes com cabeçalhos ptBR/enUS)
                        local foundRecipe = self._tsNameIndex[cleanName:lower()]
                        local finalId = foundRecipe and tonumber(foundRecipe.id)
                        if finalId and not knownRecipes[finalId] then
                            knownRecipes[finalId] = true
                            learnedCount = learnedCount + 1
                        end
                    end
                end
            end
        end
    end

    -- 4. Verificação cruzada com o catálogo de receitas de nível compatível via IsSpellKnown
    if IsSpellKnown or IsPlayerSpell then
        for _, r in ipairs(ProfessionData.getRecipesForProfession(profKey)) do
            if r.id and type(r.id) == "number" and (r.skill or 0) <= (currentLevel or 300) then
                local known = (IsSpellKnown and IsSpellKnown(r.id)) or (IsPlayerSpell and IsPlayerSpell(r.id))
                if not known and C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo then
                    local ok, rInfo = pcall(C_TradeSkillUI.GetRecipeInfo, r.id)
                    if ok and rInfo and rInfo.learned == true then
                        known = true
                    end
                end
                if known and not knownRecipes[r.id] then
                    knownRecipes[r.id] = true
                    learnedCount = learnedCount + 1
                end
            end
        end
    end

    -- Limpa eventuais cabeçalhos textuais legados em GM_DB.dynamicRecipes[profKey]
    if _G.GM_DB and _G.GM_DB.dynamicRecipes and type(_G.GM_DB.dynamicRecipes[profKey]) == "table" then
        for dKey in pairs(_G.GM_DB.dynamicRecipes[profKey]) do
            if not tonumber(dKey) then
                _G.GM_DB.dynamicRecipes[profKey][dKey] = nil
            end
        end
    end

    -- Compacta knownRecipes mantendo apenas canonId numérico e compara com o estado anterior
    -- (evita saveMember / bump de timestamp / broadcast P2P em todo clique ou busca na janela TradeSkill)
    local prevRecipes = (existingProf and type(existingProf.recipes) == "table") and existingProf.recipes or {}
    local compacted = {}
    local hasRecipeDiff = false
    local newCount, prevCount = 0, 0
    for k, v in pairs(prevRecipes) do
        if v == true then
            prevCount = prevCount + 1
        end
    end
    for k, v in pairs(knownRecipes) do
        if v == true then
            local matched = ProfessionData.getRecipeById(k, profKey)
            local canonId = (matched and tonumber(matched.id)) or tonumber(k)
            if canonId then
                if not compacted[canonId] then
                    compacted[canonId] = true
                    newCount = newCount + 1
                    if prevRecipes[canonId] ~= true then
                        hasRecipeDiff = true
                    end
                end
            end
        end
    end
    if newCount ~= prevCount then
        hasRecipeDiff = true
    end

    local finalRank = currentLevel or existingProf.rank or 1
    local finalMaxRank = maxLevel or existingProf.maxRank or 150
    local hasRankDiff = (existingProf.rank ~= finalRank) or (existingProf.maxRank ~= finalMaxRank)

    if hasRankDiff or hasRecipeDiff then
        member:setProfession(profKey, finalRank, finalMaxRank, compacted)
        if self._memberService then
            self._memberService:saveMember(member, false)
        end

        self:notifyChanged()

        local sync = self._syncService or (_G.GM and _G.GM.syncService)
        if sync then
            if sync.broadcastMemberProfessions then
                sync:broadcastMemberProfessions(member, profKey)
            elseif sync.broadcastPlayerProfessions then
                sync:broadcastPlayerProfessions(member, profKey)
            end
        end
    end

    return learnedCount
end

--- Escaneia a janela de Craft clássica (Encantamento no Classic Vanilla)
---@param member Member|nil
---@return number @Quantidade de receitas de encantamento registradas
function ProfessionService:scanCraftFrame(member)
    member = member or self:getLocalPlayerMember()
    if not member then return 0 end

    if not GetCraftDisplaySkillLine or not GetNumCrafts or not GetCraftInfo then
        return 0
    end

    local craftSkillName, craftRank, craftMaxRank = GetCraftDisplaySkillLine()
    if not craftSkillName or craftSkillName == "" then return 0 end

    local profKey = ProfessionData.getProfessionKey(craftSkillName)
    if not profKey or profKey ~= "ENCHANTING" then
        return 0
    end

    local existingProf = member:getProfession("ENCHANTING") or {}
    local prevCraftRecipes = (type(existingProf.recipes) == "table") and existingProf.recipes or {}
    local knownRecipes = {}
    for k, v in pairs(prevCraftRecipes) do
        if v == true then knownRecipes[k] = true end
    end

    local learnedCount = 0
    local numCrafts = GetNumCrafts() or 0

    local craftNameIndex = {}
    for _, r in ipairs(ProfessionData.getRecipesForProfession("ENCHANTING")) do
        if r.name then craftNameIndex[r.name:lower()] = r end
        if r.namePT then craftNameIndex[r.namePT:lower()] = r end
    end

    for i = 1, numCrafts do
        local craftName, craftSubSpellName, craftType = GetCraftInfo(i)
        if craftType ~= "header" and craftName and craftName ~= "" then
            local craftLink = GetCraftItemLink and GetCraftItemLink(i)
            local extractedId = extractIdFromLink(craftLink)

            local foundRecipe = nil
            if extractedId then
                foundRecipe = ProfessionData.getRecipeById(extractedId, "ENCHANTING")
            end
            if not foundRecipe then
                foundRecipe = craftNameIndex[craftName:lower()]
            end

            local finalRecipeId = tonumber((foundRecipe and foundRecipe.id) or extractedId)

            if finalRecipeId then
                if not foundRecipe then
                    local iconTex = GetCraftIcon and GetCraftIcon(i)
                    ProfessionData.registerDynamicRecipe("ENCHANTING", {
                        id = finalRecipeId,
                        name = craftName,
                        namePT = craftName,
                        prof = "ENCHANTING",
                        skill = craftRank or 1,
                        category = "Enchant",
                        categoryPT = "Encantamentos",
                        quality = 2,
                        icon = iconTex or "Interface\\Icons\\Trade_Engraving",
                        reagents = {},
                    })
                end

                knownRecipes[finalRecipeId] = true
                learnedCount = learnedCount + 1
            end
        end
    end

    -- Compacta knownRecipes mantendo apenas canonId numérico e só salva/transmite se algo mudou
    local compactedCraft = {}
    local hasCraftDiff = false
    local newCraftCount, prevCraftCount = 0, 0
    for _, v in pairs(prevCraftRecipes) do
        if v == true then prevCraftCount = prevCraftCount + 1 end
    end
    for k, v in pairs(knownRecipes) do
        if v == true then
            local matched = ProfessionData.getRecipeById(k, "ENCHANTING")
            local canonId = (matched and tonumber(matched.id)) or tonumber(k)
            if canonId and not compactedCraft[canonId] then
                compactedCraft[canonId] = true
                newCraftCount = newCraftCount + 1
                if prevCraftRecipes[canonId] ~= true then
                    hasCraftDiff = true
                end
            end
        end
    end
    if newCraftCount ~= prevCraftCount then
        hasCraftDiff = true
    end

    local finalCraftRank = tonumber(craftRank) or existingProf.rank or 1
    local finalCraftMax = tonumber(craftMaxRank) or existingProf.maxRank or 300
    local hasCraftRankDiff = (existingProf.rank ~= finalCraftRank) or (existingProf.maxRank ~= finalCraftMax)

    if hasCraftRankDiff or hasCraftDiff then
        member:setProfession("ENCHANTING", finalCraftRank, finalCraftMax, compactedCraft)
        if self._memberService then
            self._memberService:saveMember(member, false)
        end

        self:notifyChanged()

        local sync = self._syncService or (_G.GM and _G.GM.syncService)
        if sync then
            if sync.broadcastMemberProfessions then
                sync:broadcastMemberProfessions(member, "ENCHANTING")
            elseif sync.broadcastPlayerProfessions then
                sync:broadcastPlayerProfessions(member, "ENCHANTING")
            end
        end
    end

    return learnedCount
end

--- Executa um escaneamento completo de todas as fontes disponíveis
--- (GetProfessions, GetSkillLineInfo, Spellbook, TradeSkillFrame e CraftFrame)
---@return number @Total de profissões primárias registradas para o jogador
function ProfessionService:scanAll()
    local member = self:getLocalPlayerMember()
    if not member then return 0 end

    -- 1. Scan por GetProfessions() moderna
    self:scanFromProfessionsAPI(member)

    -- 2. Scan por GetSkillLineInfo() clássica (Perícias - K)
    self:scanPlayerSkills(member)

    -- 3. Scan pelo Grimório / Spellbook
    self:scanFromSpellBook(member)

    -- 4. Scan de receitas conhecidas / treinador do jogador local
    self:scanPlayerKnownRecipes(member)

    -- 5. Scan pela janela de TradeSkill ativa
    self:scanTradeSkillFrame(member)

    -- 6. Scan pela janela de Craft (Encantamento) ativa
    self:scanCraftFrame(member)

    -- Salva o membro no banco local (sem disparar sync de dados customizados em loop)
    if self._memberService then
        self._memberService:saveMember(member, false)
    end
    self:notifyChanged()

    local count = 0
    local orderKeys = (ProfessionData and ProfessionData.PRIMARY_KEYS) or (ProfessionData and ProfessionData.ORDER) or {}
    for _, pKey in ipairs(orderKeys) do
        local p = member:getProfession(pKey)
        if p and (p.rank or 0) > 0 then
            count = count + 1
        end
    end

    return count
end

-- =========================================================================
-- CONSULTAS E BUSCAS DE ARTESÃOS E RECEITAS
-- =========================================================================

--- Verifica se o jogador local possui uma determinada profissão primária (rank > 0)
---@param profKey string
---@return boolean
function ProfessionService:playerHasProfession(profKey)
    if not profKey or profKey == "" then return false end
    local key = (ProfessionData and ProfessionData.getProfessionKey and ProfessionData.getProfessionKey(profKey)) or profKey

    -- 1. Verifica no objeto Member do jogador local
    local member = self:getLocalPlayerMember()
    if member and member.hasProfession and member:hasProfession(key) then
        return true
    end

    -- 2. Fallback via GetSkillLineInfo (WoW Classic / Forever)
    if GetNumSkillLines and GetSkillLineInfo then
        local numSkills = GetNumSkillLines()
        for i = 1, numSkills do
            local skillName, isHeader, _, skillRank = GetSkillLineInfo(i)
            local isH = (isHeader == 1 or isHeader == true or isHeader == "1")
            if not isH and skillName and skillName ~= "" then
                local k = ProfessionData and ProfessionData.getProfessionKey and ProfessionData.getProfessionKey(skillName)
                if k == key and (tonumber(skillRank) or 0) > 0 then
                    if member and member.setProfession then
                        local existing = member:getProfession(key) or {}
                        member:setProfession(key, tonumber(skillRank) or 1, 300, existing.recipes or {})
                    end
                    return true
                end
            end
        end
    end

    -- 3. Fallback via GetProfessions (API moderna se disponível)
    if GetProfessions and GetProfessionInfo then
        local p1, p2, p3, p4, p5 = GetProfessions()
        local profs = { p1, p2, p3, p4, p5 }
        for i = 1, 5 do
            local idx = profs[i]
            if idx then
                local name, _, rank = GetProfessionInfo(idx)
                if name and name ~= "" then
                    local k = ProfessionData and ProfessionData.getProfessionKey and ProfessionData.getProfessionKey(name)
                    if k == key and (tonumber(rank) or 0) > 0 then
                        if member and member.setProfession then
                            local existing = member:getProfession(key) or {}
                            member:setProfession(key, tonumber(rank) or 1, 300, existing.recipes or {})
                        end
                        return true
                    end
                end
            end
        end
    end

    return false
end

--- Retorna os membros da guilda que possuem a profissão informada
---@param profKey string
---@return table[]
function ProfessionService:getGuildMembersWithProfession(profKey)
    return self._professionRepository:getMembersWithProfession(profKey)
end

--- Retorna os membros da guilda que sabem fabricar a receita especificada
---@param profKey string
---@param recipeId number|string
---@return table[]
function ProfessionService:getCraftersForRecipe(profKey, recipeId)
    return self._professionRepository:getCraftersForRecipe(profKey, recipeId)
end

--- Retorna a lista de receitas filtrada para exibição na UI em O(N + R).
--- Filtros de texto/categoria executam antes da contagem de crafters, que usa mapa pré-computado em O(N).
---@param profKey string
---@param filterText string|nil @Termo de busca (nome do item ou receita)
---@param filterCategory string|nil @Categoria (ex: "Potions", "Armor") ou "ALL"
---@param onlyGuildCrafters boolean|nil @Se verdadeiro, exibe apenas receitas conhecidas por membros da guilda
---@return table[]
function ProfessionService:getRecipes(profKey, filterText, filterCategory, onlyGuildCrafters)
    local all = self._professionRepository:getAllRecipes(profKey)
    local result = {}

    local cleanSearch = filterText and filterText:lower():match("^%s*(.-)%s*$") or ""
    local hasCatFilter = (filterCategory and filterCategory ~= "" and filterCategory ~= "ALL" and filterCategory ~= "TODAS")
    local targetCat = hasCatFilter and filterCategory:upper() or nil
    local normText = ProfessionData and ProfessionData.normalizeText

    -- Pré-computa a contagem de artesãos por receita em uma única passada O(N) sobre membros da profissão
    local crafterCounts = self._professionRepository.getRecipeCrafterCountMap
        and self._professionRepository:getRecipeCrafterCountMap(profKey)
        or {}

    for i = 1, #all do
        local recipe = all[i]

        -- 1. Filtro de busca textual (antes da contagem)
        local matchesSearch = true
        if cleanSearch ~= "" then
            local nameEn = (recipe.name or ""):lower()
            local namePt = (recipe.namePT or ""):lower()
            if not nameEn:find(cleanSearch, 1, true) and not namePt:find(cleanSearch, 1, true) then
                matchesSearch = false
            end
        end

        -- 2. Filtro de categoria (antes da contagem)
        local matchesCat = true
        if matchesSearch and hasCatFilter then
            local cat = (recipe.category or ""):upper()
            local catPt = (recipe.categoryPT or ""):upper()
            if cat ~= targetCat and catPt ~= targetCat then
                matchesCat = false
            end
        end

        -- 3. Lookup O(1) da quantidade de artesãos somente para receitas que passaram nos filtros
        if matchesSearch and matchesCat then
            local crafterCount = crafterCounts[recipe.id]
                or (recipe.id and crafterCounts[tostring(recipe.id)])
                or (recipe.itemId and (crafterCounts[recipe.itemId] or crafterCounts[tostring(recipe.itemId)]))
                or (recipe.name and (crafterCounts[recipe.name] or (normText and crafterCounts["N:" .. normText(recipe.name)])))
                or (recipe.namePT and (crafterCounts[recipe.namePT] or (normText and crafterCounts["N:" .. normText(recipe.namePT)])))
                or 0

            if not onlyGuildCrafters or crafterCount > 0 then
                result[#result + 1] = {
                    recipe = recipe,
                    crafterCount = crafterCount,
                }
            end
        end
    end

    return result
end

-- =========================================================================
-- GERENCIAMENTO DE PEDIDOS DE PROFISSÃO (CRAFTING ORDERS)
-- =========================================================================

--- Cria um novo pedido de fabricação e sincroniza com a guilda
---@param data table
---@return CraftOrder|nil
function ProfessionService:createOrder(data)
    if not data or not data.recipeName or data.recipeName == "" then return nil end

    local myName = cleanPlayerName(UnitName and UnitName("player"))
    if self._memberService and self._memberService.resolvePlayerFullName then
        local full = self._memberService:resolvePlayerFullName()
        if full and full ~= "" then myName = full end
    end
    data.requester = data.requester or myName

    -- Se o artesão direcionado foi informado, resolve para o nome canônico (nome e sobrenome) se disponível
    if data.crafter and data.crafter ~= "" and self._memberService and self._memberService.resolveFullName then
        local resolved = self._memberService:resolveFullName(data.crafter)
        if resolved and resolved ~= "" then
            data.crafter = resolved
        end
    end

    local order = CraftOrder:new(data)
    local saved = self._craftOrderRepository:save(order)
    if not saved then return nil end

    self:notifyChanged()

    -- Transmite o novo pedido via SyncService
    if self._syncService and self._syncService.broadcastCraftOrder then
        self._syncService:broadcastCraftOrder(order, "CREATE")
    end

    local L = (_G.GM and _G.GM.L) or _G.L or setmetatable({}, { __index = function(_, k) return k end })
    print(string.format("|cff00ff00[GuildManager]|r %s: |cffffff00%s|r", L["ORDER_CREATED_SUCCESS"] or "Pedido criado com sucesso", order:getRecipeName()))

    return order
end

--- Aceita um pedido de fabricação (assume a ordem como artesão)
---@param orderId string
---@param crafterName string|nil
---@return boolean
function ProfessionService:acceptOrder(orderId, crafterName)
    local order = self._craftOrderRepository:findById(orderId)
    if not order then return false end

    local L = (_G.GM and _G.GM.L) or _G.L or setmetatable({}, { __index = function(_, k) return k end })

    -- Validação: O artesão deve possuir a profissão exigida pelo pedido
    if not self:playerHasProfession(order:getProfessionKey()) then
        print(string.format("|cffff0000[GuildManager]|r %s", L["ORDER_ACCEPT_NO_PROFESSION"] or "Você não possui a profissão necessária para aceitar este pedido."))
        return false
    end

    -- Solicitante não pode aceitar o próprio pedido
    local myName = cleanPlayerName(UnitName and UnitName("player"))
    local myFullName = (self._memberService and self._memberService.resolvePlayerFullName and self._memberService:resolvePlayerFullName()) or ""
    local req = order:getRequester() or ""
    if req ~= "" and (cleanPlayerName(req):lower() == myName:lower() or (myFullName ~= "" and cleanPlayerName(req):lower() == cleanPlayerName(myFullName):lower())) then
        print("|cffff0000[GuildManager]|r " .. (L["ORDER_CANNOT_ACCEPT_OWN"] or "You cannot accept your own order."))
        return false
    end

    if not crafterName or crafterName == "" then
        if self._memberService and self._memberService.resolvePlayerFullName then
            local full = self._memberService:resolvePlayerFullName()
            if full and full ~= "" then crafterName = full end
        end
        if not crafterName or crafterName == "" then
            crafterName = cleanPlayerName(UnitName and UnitName("player"))
        end
    end
    order:setAcceptedBy(crafterName)
    order:setStatus(CraftOrder.STATUS.IN_PROGRESS)

    self._craftOrderRepository:save(order)
    self:notifyChanged()

    if self._syncService and self._syncService.broadcastCraftOrder then
        self._syncService:broadcastCraftOrder(order, "UPDATE")
    end

    print(string.format("|cff00ff00[GuildManager]|r %s |cffffff00%s|r!", L["ORDER_ACCEPTED_SUCCESS"] or "Você aceitou o pedido de", order:getRecipeName()))

    return true
end

--- Conclui um pedido de fabricação
---@param orderId string
---@return boolean
function ProfessionService:completeOrder(orderId)
    local order = self._craftOrderRepository:findById(orderId)
    if not order then return false end

    order:setStatus(CraftOrder.STATUS.COMPLETED)
    self._craftOrderRepository:save(order)
    self:notifyChanged()

    if self._syncService and self._syncService.broadcastCraftOrder then
        self._syncService:broadcastCraftOrder(order, "UPDATE")
    end

    local L = (_G.GM and _G.GM.L) or _G.L or setmetatable({}, { __index = function(_, k) return k end })
    print(string.format("|cff00ff00[GuildManager]|r %s: |cffffff00%s|r!", L["ORDER_COMPLETED_SUCCESS"] or "Pedido concluído", order:getRecipeName()))

    return true
end

--- Cancela um pedido de fabricação e remove da lista de pedidos da guilda
---@param orderId string
---@return boolean
function ProfessionService:cancelOrder(orderId)
    local order = self._craftOrderRepository:findById(orderId)
    if not order then return false end

    -- Transmite cancelamento para a guilda via SyncService antes de deletar localmente
    if self._syncService and self._syncService.broadcastCraftOrder then
        order:setStatus(CraftOrder.STATUS.CANCELLED)
        self._syncService:broadcastCraftOrder(order, "DELETE")
    end

    -- Remove o pedido do repositório/banco persistente
    self._craftOrderRepository:delete(orderId)
    self:notifyChanged()

    local L = (_G.GM and _G.GM.L) or _G.L or setmetatable({}, { __index = function(_, k) return k end })
    print(string.format("|cffff4444[GuildManager]|r %s: |cffffff00%s|r", L["ORDER_CANCELLED_SUCCESS"] or "Pedido cancelado", order:getRecipeName()))

    return true
end

--- Recusa um pedido de fabricação direcionado e libera para qualquer artesão da guilda
---@param orderId string
---@return boolean
function ProfessionService:declineOrder(orderId)
    local order = self._craftOrderRepository:findById(orderId)
    if not order then return false end

    -- Se o pedido era direcionado a um artesão específico, libera para qualquer artesão da guilda
    if order:getCrafter() ~= "" then
        order:setCrafter("")
        self._craftOrderRepository:save(order)
        if self._syncService and self._syncService.broadcastCraftOrder then
            self._syncService:broadcastCraftOrder(order, "UPDATE")
        end
        self:notifyChanged()
        local L = (_G.GM and _G.GM.L) or _G.L or setmetatable({}, { __index = function(_, k) return k end })
        print(string.format("|cffff9900[GuildManager]|r %s: |cffffff00%s|r", L["ORDER_DECLINED_SUCCESS"] or "Pedido recusado e liberado para a guilda", order:getRecipeName()))
        return true
    else
        return self:cancelOrder(orderId)
    end
end

--- Retorna todos os pedidos de fabricação
---@return CraftOrder[]
function ProfessionService:getAllOrders()
    return self._craftOrderRepository:findAll()
end

--- Retorna um pedido específico
---@param orderId string
---@return CraftOrder|nil
function ProfessionService:getOrder(orderId)
    return self._craftOrderRepository:findById(orderId)
end
