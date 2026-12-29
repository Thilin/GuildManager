---@class GuildBankService
---@field private _db table
---@field private _memberService MemberService|nil
---@field private _guildRosterService GuildRosterService|nil
---@field private _syncService SyncService|nil
---@field private _listeners table
GuildBankService = {}
GuildBankService.__index = GuildBankService

local SLOTS_PER_TAB = 98
local MAX_TABS = 8
local MAX_LOG_ENTRIES = 25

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

local function cleanCharName(name)
    if not name or type(name) ~= "string" then return "" end
    local s = name:gsub("%s*%-.+$", "")
    return s:match("^%s*(.-)%s*$") or ""
end

--- Extrai itemId, enchantId e suffixId de um ItemLink do WoW.
---@param link string|nil
---@return number|nil itemId, number enchantId, number suffixId
local function parseItemLinkMeta(link)
    if type(link) ~= "string" or link == "" then return nil, 0, 0 end
    local itemStr = link:match("|Hitem:([^|]+)|h") or link:match("item:([^|]+)")
    if not itemStr then return nil, 0, 0 end
    local p1, p2, _, _, _, _, p7 = strsplit(":", itemStr)
    local itemId = tonumber(p1)
    local enchantId = tonumber(p2) or 0
    local suffixId = tonumber(p7) or 0
    return itemId, enchantId, suffixId
end

--- Constrói uma itemString válida a partir de itemId/enchant/suffix para consultas de tooltip e GetItemInfo.
---@param itemId number
---@param enchantId number|nil
---@param suffixId number|nil
---@return string
function GuildBankService.buildItemString(itemId, enchantId, suffixId)
    local id = tonumber(itemId) or 0
    local ench = tonumber(enchantId) or 0
    local suf = tonumber(suffixId) or 0
    if id <= 0 then return "" end
    if ench == 0 and suf == 0 then
        return "item:" .. tostring(id)
    end
    return string.format("item:%d:%d:0:0:0:0:%d", id, ench, suf)
end

local function ensureGuildBankTable(db)
    if type(db) ~= "table" then
        return { updatedAt = 0, takenBy = "", takenByClass = "", money = 0, numTabs = 0, tabs = {}, moneyLog = {}, moneyLogUpdatedAt = 0 }
    end
    if type(db.guildBank) ~= "table" then
        db.guildBank = { updatedAt = 0, takenBy = "", takenByClass = "", money = 0, numTabs = 0, tabs = {}, moneyLog = {}, moneyLogUpdatedAt = 0 }
    end
    local gb = db.guildBank
    if type(gb.tabs) ~= "table" then gb.tabs = {} end
    if type(gb.moneyLog) ~= "table" then gb.moneyLog = {} end
    gb.updatedAt = tonumber(gb.updatedAt) or 0
    gb.money = tonumber(gb.money) or 0
    gb.numTabs = tonumber(gb.numTabs) or 0
    gb.moneyLogUpdatedAt = tonumber(gb.moneyLogUpdatedAt) or 0
    gb.takenBy = gb.takenBy or ""
    gb.takenByClass = gb.takenByClass or ""
    return gb
end

--- Construtor do serviço de Banco da Guilda (Foto + Históricos + Sincronização P2P).
---@param db table
---@param memberService MemberService|nil
---@param guildRosterService GuildRosterService|nil
---@param syncService SyncService|nil
---@return GuildBankService
function GuildBankService:new(db, memberService, guildRosterService, syncService)
    local instance = setmetatable({}, self)
    instance._memberService = memberService
    instance._guildRosterService = guildRosterService
    instance._syncService = syncService
    instance._listeners = {}
    instance._hooksInitialized = false
    instance._isBankOpen = false
    instance._queryToken = 0
    instance._liveSession = nil
    instance:setDatabase(db)
    return instance
end

---@param db table
function GuildBankService:setDatabase(db)
    self._db = db or {}
    ensureGuildBankTable(self._db)
    self:notifyListeners("GUILDBANK_DATABASE_CHANGED")
end

---@param cb function
function GuildBankService:addListener(cb)
    if type(cb) ~= "function" then return end
    for i = 1, #self._listeners do
        if self._listeners[i] == cb then return end
    end
    self._listeners[#self._listeners + 1] = cb
end

function GuildBankService:notifyListeners(eventName, payload)
    for i = 1, #self._listeners do
        pcall(self._listeners[i], eventName, payload)
    end
end

--- Retorna o snapshot atual do Banco da Guilda salvo no banco da guilda ativa.
---@return table
function GuildBankService:getSnapshot()
    return ensureGuildBankTable(self._db)
end

--- Resolve o nome canônico completo e a classe do jogador local.
---@return string name, string classToken
function GuildBankService:_getLocalPlayerIdentity()
    local name = (self._memberService and self._memberService.resolvePlayerFullName and self._memberService:resolvePlayerFullName())
        or (UnitName and UnitName("player")) or ""
    local classTok = ""
    if UnitClass then
        local _, tok = UnitClass("player")
        classTok = tok or ""
    end
    return cleanCharName(name), classTok
end

--- Lê os metadados (nome, ícone, permissão) de todas as abas compradas enquanto o banco está aberto.
function GuildBankService:_scanLiveTabsMetadata()
    if not self._isBankOpen or not self._liveSession then return end
    if not GetNumGuildBankTabs or not GetGuildBankTabInfo then return end

    local okNum, numTabs = pcall(GetNumGuildBankTabs)
    if not okNum or type(numTabs) ~= "number" or numTabs <= 0 then return end
    numTabs = math.min(numTabs, MAX_TABS)
    self._liveSession.numTabs = numTabs

    if GetGuildBankMoney then
        local okM, money = pcall(GetGuildBankMoney)
        if okM and type(money) == "number" then
            self._liveSession.money = money
        end
    end

    for tab = 1, numTabs do
        local okInfo, name, icon, isViewable = pcall(GetGuildBankTabInfo, tab)
        if okInfo then
            local tData = self._liveSession.tabs[tab]
            if not tData then
                tData = { slots = {}, isViewable = false }
                self._liveSession.tabs[tab] = tData
            end
            tData.name = (type(name) == "string" and name ~= "") and name or ("Tab " .. tostring(tab))
            tData.icon = icon or 134400
            tData.isViewable = (isViewable == true)
        end
    end
end

--- Escaneia exatamente todos os 98 slots de uma aba específica do Banco da Guilda enquanto o banco está aberto.
---@param tab number
---@param isBackgroundQuery boolean|nil
function GuildBankService:_scanLiveTabSlots(tab, isBackgroundQuery)
    if not self._isBankOpen or not self._liveSession then return end
    if not tab or tab < 1 or tab > MAX_TABS then return end
    if not GetGuildBankItemInfo or not GetGuildBankItemLink then return end

    local tData = self._liveSession.tabs[tab]
    if not tData or not tData.isViewable then return end

    local maxSlots = _G.MAX_GUILDBANK_SLOTS_PER_TAB or SLOTS_PER_TAB
    local slots = {}
    local itemCountTotal = 0
    for slot = 1, maxSlots do
        local okInfo, texture, itemCount = pcall(GetGuildBankItemInfo, tab, slot)
        if okInfo and texture and itemCount and itemCount > 0 then
            local okLink, link = pcall(GetGuildBankItemLink, tab, slot)
            local linkStr = (okLink and type(link) == "string") and link or ""
            local itemId, enchantId, suffixId = parseItemLinkMeta(linkStr)
            if itemId and itemId > 0 then
                slots[slot] = {
                    itemId = itemId,
                    count = itemCount,
                    link = linkStr,
                    enchant = enchantId,
                    suffix = suffixId,
                }
                itemCountTotal = itemCountTotal + 1
            end
        end
    end

    -- Proteção contra race condition em consultas em segundo plano:
    -- Se a aba não é a aba atualmente exibida pelo cliente e retornou 0 itens, mas o banco salvo já tinha itens nela,
    -- não sobrescreve com {} (evita zerar abas ainda não recebidas do servidor por GUILDBANKBAGSLOTS_CHANGED fora de ordem).
    if isBackgroundQuery and itemCountTotal == 0 then
        local existingTab = self._db and self._db.guildBank and self._db.guildBank.tabs and self._db.guildBank.tabs[tab]
        if existingTab and type(existingTab.slots) == "table" and next(existingTab.slots) ~= nil then
            return
        end
    end

    tData.slots = slots
    self._liveSession.scannedTabs[tab] = true
end

--- Lê o histórico de itens de uma aba específica enquanto o banco está aberto.
---@param tab number
function GuildBankService:_scanLiveTabItemLog(tab)
    if not self._isBankOpen or not self._liveSession then return end
    if not tab or tab < 1 or tab > MAX_TABS then return end
    if not GetNumGuildBankTransactions or not GetGuildBankTransaction then return end

    local tData = self._liveSession.tabs[tab]
    if not tData or not tData.isViewable then return end

    local okCount, numTx = pcall(GetNumGuildBankTransactions, tab)
    if not okCount or type(numTx) ~= "number" then return end

    -- Só substitui se retornou transações OU se explicitamente consultamos o log desta aba
    if numTx <= 0 and not self._liveSession.queriedItemLogs[tab] then
        return
    end

    local entries = {}
    -- A API da Blizzard retorna da mais antiga (1) para a mais recente (numTx); armazenamos mais recente primeiro
    local startIdx = numTx
    local minIdx = math.max(1, numTx - MAX_LOG_ENTRIES + 1)
    for i = startIdx, minIdx, -1 do
        local okTx, txType, playerName, itemLink, count, tab1, tab2, year, month, day, hour = pcall(GetGuildBankTransaction, tab, i)
        if okTx and type(txType) == "string" and txType ~= "" then
            local itemId, enchantId, suffixId = parseItemLinkMeta(itemLink)
            entries[#entries + 1] = {
                type = txType,
                name = cleanCharName(playerName or ""),
                itemId = itemId or 0,
                enchant = enchantId or 0,
                suffix = suffixId or 0,
                link = (type(itemLink) == "string") and itemLink or "",
                count = tonumber(count) or 1,
                tab1 = tonumber(tab1) or 0,
                tab2 = tonumber(tab2) or 0,
                year = tonumber(year) or 0,
                month = tonumber(month) or 0,
                day = tonumber(day) or 0,
                hour = tonumber(hour) or 0,
            }
        end
    end

    self._liveSession.itemLogs[tab] = entries
    self._liveSession.scannedItemLogs[tab] = true
end

--- Remove pares duplicados (buyTab + withdrawForTab) gerados simultaneamente pela API do WoW para a mesma compra de aba.
---@param entries table
---@return table
local function dedupeMoneyLogEntries(entries)
    if type(entries) ~= "table" then return {} end
    local tabPurchaseKeyCount = {}
    for i = 1, #entries do
        local e = entries[i]
        if type(e) == "table" then
            local t = tostring(e.type or ""):lower()
            if t == "buytab" then
                local k = string.format("%s|%d|%d|%d|%d|%d",
                    tostring(e.name or ""):lower(),
                    tonumber(e.amount) or 0,
                    tonumber(e.year) or 0,
                    tonumber(e.month) or 0,
                    tonumber(e.day) or 0,
                    tonumber(e.hour) or 0)
                tabPurchaseKeyCount[k] = (tabPurchaseKeyCount[k] or 0) + 1
            end
        end
    end

    local result = {}
    for i = 1, #entries do
        local e = entries[i]
        if type(e) == "table" then
            local t = tostring(e.type or ""):lower()
            local skip = false
            if t == "withdrawfortab" then
                local k = string.format("%s|%d|%d|%d|%d|%d",
                    tostring(e.name or ""):lower(),
                    tonumber(e.amount) or 0,
                    tonumber(e.year) or 0,
                    tonumber(e.month) or 0,
                    tonumber(e.day) or 0,
                    tonumber(e.hour) or 0)
                if (tabPurchaseKeyCount[k] or 0) > 0 then
                    tabPurchaseKeyCount[k] = tabPurchaseKeyCount[k] - 1
                    skip = true
                end
            end
            if not skip then
                result[#result + 1] = e
            end
        end
    end
    return result
end

--- Lê o histórico de depósitos/saques/reparos de dinheiro do Banco da Guilda enquanto o banco está aberto.
function GuildBankService:_scanLiveMoneyLog()
    if not self._isBankOpen or not self._liveSession then return end
    if not GetNumGuildBankMoneyTransactions or not GetGuildBankMoneyTransaction then return end

    local okCount, numTx = pcall(GetNumGuildBankMoneyTransactions)
    if not okCount or type(numTx) ~= "number" then return end

    if numTx <= 0 and not self._liveSession.queriedMoneyLog then
        return
    end

    local entries = {}
    local minIdx = math.max(1, numTx - MAX_LOG_ENTRIES + 1)
    for i = numTx, minIdx, -1 do
        local okTx, txType, playerName, amount, year, month, day, hour = pcall(GetGuildBankMoneyTransaction, i)
        if okTx and type(txType) == "string" and txType ~= "" then
            entries[#entries + 1] = {
                type = txType,
                name = cleanCharName(playerName or ""),
                amount = tonumber(amount) or 0,
                year = tonumber(year) or 0,
                month = tonumber(month) or 0,
                day = tonumber(day) or 0,
                hour = tonumber(hour) or 0,
            }
        end
    end

    self._liveSession.moneyLog = dedupeMoneyLogEntries(entries)
    self._liveSession.moneyLogLoaded = true
end

--- Agenda consultas escalonadas ao servidor enquanto o banco está aberto para obter todas as abas visíveis + logs.
function GuildBankService:_scheduleBackgroundQueries()
    if not self._isBankOpen or not self._liveSession then return end
    self._queryToken = (self._queryToken or 0) + 1
    local tok = self._queryToken

    local numTabs = self._liveSession.numTabs or 0
    if numTabs <= 0 then return end

    local queue = {}
    local currentTab = (GetCurrentGuildBankTab and GetCurrentGuildBankTab()) or 1

    -- 1. Prioriza o histórico de dinheiro (captura depósitos rápidos de ouro mesmo em visitas curtas ao banco)
    queue[#queue + 1] = { kind = "MONEY_LOG" }

    -- 2. Consulta os slots de todas as abas visíveis
    for tab = 1, numTabs do
        local tData = self._liveSession.tabs[tab]
        if tData and tData.isViewable then
            if tab == currentTab then
                self._liveSession.queriedTabs[tab] = true
                self:_scanLiveTabSlots(tab, false)
            else
                queue[#queue + 1] = { kind = "TAB", tab = tab }
            end
        end
    end

    -- 3. Consulta o histórico de itens de cada aba visível
    for tab = 1, numTabs do
        local tData = self._liveSession.tabs[tab]
        if tData and tData.isViewable then
            queue[#queue + 1] = { kind = "ITEM_LOG", tab = tab }
        end
    end

    local idx = 1
    local function runNext()
        if not self._isBankOpen or self._queryToken ~= tok or not self._liveSession then
            return
        end
        if InCombatLockdown and InCombatLockdown() then
            return
        end
        local job = queue[idx]
        if not job then
            self._liveSession.activeQueryTab = nil
            self._liveSession.activeLogQueryTab = nil
            return
        end
        idx = idx + 1

        if job.kind == "TAB" then
            self._liveSession.activeQueryTab = job.tab
            self._liveSession.queriedTabs[job.tab] = true
            if QueryGuildBankTab then
                pcall(QueryGuildBankTab, job.tab)
            end
        elseif job.kind == "ITEM_LOG" then
            self._liveSession.activeQueryTab = nil
            self._liveSession.activeLogQueryTab = job.tab
            self._liveSession.queriedItemLogs[job.tab] = true
            if QueryGuildBankLog then
                pcall(QueryGuildBankLog, job.tab)
            end
        elseif job.kind == "MONEY_LOG" then
            self._liveSession.activeQueryTab = nil
            self._liveSession.activeLogQueryTab = nil
            self._liveSession.queriedMoneyLog = true
            local moneyTabIdx = (_G.MAX_GUILDBANK_TABS or MAX_TABS) + 1
            if QueryGuildBankLog then
                pcall(QueryGuildBankLog, moneyTabIdx)
            end
        end

        if queue[idx] and C_Timer and C_Timer.After then
            C_Timer.After(0.45, runNext)
        end
    end

    if #queue > 0 then
        if C_Timer and C_Timer.After then
            C_Timer.After(0.25, runNext)
        else
            for _, job in ipairs(queue) do
                if job.kind == "TAB" and QueryGuildBankTab then
                    self._liveSession.queriedTabs[job.tab] = true
                    pcall(QueryGuildBankTab, job.tab)
                elseif job.kind == "ITEM_LOG" and QueryGuildBankLog then
                    self._liveSession.queriedItemLogs[job.tab] = true
                    pcall(QueryGuildBankLog, job.tab)
                elseif job.kind == "MONEY_LOG" and QueryGuildBankLog then
                    self._liveSession.queriedMoneyLog = true
                    pcall(QueryGuildBankLog, (_G.MAX_GUILDBANK_TABS or MAX_TABS) + 1)
                end
            end
        end
    end
end

--- Chamado quando o jogador abre a janela do Banco da Guilda.
function GuildBankService:_onBankOpened()
    if not (IsInGuild and IsInGuild()) then return end
    if self._isBankOpen then return end

    self._isBankOpen = true
    self._liveSession = {
        money = 0,
        numTabs = 0,
        tabs = {},
        queriedTabs = {},
        scannedTabs = {},
        queriedItemLogs = {},
        scannedItemLogs = {},
        itemLogs = {},
        queriedMoneyLog = false,
        moneyLogLoaded = false,
        moneyLog = nil,
    }

    self:_scanLiveTabsMetadata()
    if self._liveSession.numTabs > 0 then
        self:_scheduleBackgroundQueries()
    else
        -- Aguarda GUILDBANK_UPDATE_TABS (ou tenta novamente após 0.4s)
        local tok = self._queryToken
        if C_Timer and C_Timer.After then
            C_Timer.After(0.4, function()
                if self._isBankOpen and self._queryToken == tok and self._liveSession then
                    self:_scanLiveTabsMetadata()
                    if self._liveSession.numTabs > 0 then
                        self:_scheduleBackgroundQueries()
                    end
                end
            end)
        end
    end
end

--- Faz flush imediato das abas de histórico sujas na sessão ativa (usado no debounce e antes de fechar o banco).
function GuildBankService:_flushLiveBankLogs(session)
    if not session then return end
    local dirty = session._dirtyLogTabs
    if dirty then
        for tab in pairs(dirty) do
            dirty[tab] = nil
            local tData = session.tabs and session.tabs[tab]
            if tData and tData.isViewable then
                self:_scanLiveTabItemLog(tab)
            end
        end
    end
    if session._dirtyMoneyLog then
        session._dirtyMoneyLog = false
        self:_scanLiveMoneyLog()
    end
end

--- Chamado quando o jogador FECHA a janela do Banco da Guilda: gera oficialmente a foto e compartilha com toda a guilda!
function GuildBankService:_onBankClosed()
    if not self._isBankOpen then return end
    local session = self._liveSession
    -- Garante flush síncrono de qualquer log pendente no debounce de 0.15s ANTES de encerrar a sessão
    if session then
        self:_flushLiveBankLogs(session)
    end
    self._isBankOpen = false
    self._queryToken = (self._queryToken or 0) + 1
    self._liveSession = nil

    if not session or (session.numTabs or 0) <= 0 then
        return
    end
    if not (IsInGuild and IsInGuild()) then
        return
    end

    local gb = ensureGuildBankTable(self._db)
    local nowTs = getCurrentTimestamp()
    local myName, myClass = self:_getLocalPlayerIdentity()

    gb.updatedAt = nowTs
    gb.takenBy = myName
    gb.takenByClass = myClass
    gb.money = tonumber(session.money) or gb.money or 0
    gb.numTabs = math.max(tonumber(session.numTabs) or 0, 0)

    local scannedTabCount = 0
    local totalItemSlots = 0
    local updatedTabIndices = {}

    for tab = 1, gb.numTabs do
        local sTab = session.tabs[tab]
        if sTab then
            local dstTab = gb.tabs[tab]
            if type(dstTab) ~= "table" then
                dstTab = { slots = {}, itemLog = {}, updatedAt = 0, itemLogUpdatedAt = 0 }
                gb.tabs[tab] = dstTab
            end
            dstTab.name = sTab.name or dstTab.name or ("Tab " .. tostring(tab))
            dstTab.icon = sTab.icon or dstTab.icon or 134400

            -- Só sobrescreve os slots da aba se o jogador tinha permissão de visualização e ela foi escaneada
            if sTab.isViewable and session.scannedTabs[tab] then
                dstTab.slots = sTab.slots or {}
                dstTab.updatedAt = nowTs
                dstTab.takenBy = myName
                scannedTabCount = scannedTabCount + 1
                updatedTabIndices[#updatedTabIndices + 1] = tab
                for _ in pairs(dstTab.slots) do
                    totalItemSlots = totalItemSlots + 1
                end
            end

            if sTab.isViewable and session.scannedItemLogs[tab] and type(session.itemLogs[tab]) == "table" then
                dstTab.itemLog = session.itemLogs[tab]
                dstTab.itemLogUpdatedAt = nowTs
            end
        end
    end

    if session.moneyLogLoaded and type(session.moneyLog) == "table" then
        gb.moneyLog = session.moneyLog
        gb.moneyLogUpdatedAt = nowTs
    end

    if scannedTabCount == 0 and not session.moneyLogLoaded then
        return
    end

    self._revision = (self._revision or 0) + 1
    if _G.GM and _G.GM.rewardService and _G.GM.rewardService.invalidateAutoCountsCache then
        _G.GM.rewardService:invalidateAutoCountsCache()
    end
    self:notifyListeners("GUILDBANK_SNAPSHOT_TAKEN", gb)

    local curL = getCurL()
    local chatFmt = curL["GUILDBANK_PHOTO_TAKEN_CHAT_FMT"] or "|cff2ecc71[GuildManager]|r Foto do |cffffd100Banco da Guilda|r gerada (%d aba(s), %d slot(s) ocupados) e compartilhada com a guilda!"
    if print then
        print(string.format(chatFmt, scannedTabCount, totalItemSlots))
    end

    -- Envia a foto completa (saldo + abas atualizadas + itens exatos + históricos) para toda a guilda
    if self._syncService and self._syncService.broadcastGuildBankSnapshot then
        self._syncService:broadcastGuildBankSnapshot(gb, updatedTabIndices)
    end
end

-- =========================================================================
-- APLICAÇÃO DE DADOS SINCRONIZADOS VIA P2P (OUTROS MEMBROS DA GUILDA)
-- =========================================================================

---@param snapTs number
---@param money number
---@param numTabs number
---@param takenBy string
---@param takenByClass string
function GuildBankService:applySyncedHeader(snapTs, money, numTabs, takenBy, takenByClass)
    local gb = ensureGuildBankTable(self._db)
    local ts = tonumber(snapTs) or 0
    if ts <= 0 or ts < (gb.updatedAt or 0) then return false end

    gb.updatedAt = ts
    gb.money = tonumber(money) or gb.money or 0
    local nTabs = math.min(MAX_TABS, math.max(0, tonumber(numTabs) or 0))
    if nTabs > 0 then
        gb.numTabs = nTabs
    end
    if type(takenBy) == "string" and takenBy ~= "" then
        gb.takenBy = cleanCharName(takenBy)
    end
    if type(takenByClass) == "string" and takenByClass ~= "" then
        gb.takenByClass = takenByClass
    end

    self:notifyListeners("GUILDBANK_SYNC_UPDATED", gb)
    return true
end

---@param tabIdx number
---@param tabTs number
---@param icon any
---@param tabName string
---@param takenBy string
function GuildBankService:applySyncedTabMeta(tabIdx, tabTs, icon, tabName, takenBy)
    local idx = tonumber(tabIdx) or 0
    if idx < 1 or idx > MAX_TABS then return false end
    local gb = ensureGuildBankTable(self._db)
    local dst = gb.tabs[idx]
    if type(dst) ~= "table" then
        dst = { slots = {}, itemLog = {}, updatedAt = 0, itemLogUpdatedAt = 0 }
        gb.tabs[idx] = dst
    end
    local ts = tonumber(tabTs) or 0
    if ts > 0 and ts < (dst.updatedAt or 0) then
        return false
    end

    if type(tabName) == "string" and tabName ~= "" then
        dst.name = tabName
    end
    if icon and icon ~= "" then
        local numIcon = tonumber(icon)
        dst.icon = numIcon or icon
    end
    if type(takenBy) == "string" and takenBy ~= "" then
        dst.takenBy = cleanCharName(takenBy)
    end
    if idx > (gb.numTabs or 0) then
        gb.numTabs = idx
    end

    self:notifyListeners("GUILDBANK_SYNC_UPDATED", gb)
    return true
end

---@param tabIdx number
---@param tabTs number
---@param slots table
---@param takenBy string|nil
function GuildBankService:applySyncedTabSlots(tabIdx, tabTs, slots, takenBy)
    local idx = tonumber(tabIdx) or 0
    if idx < 1 or idx > MAX_TABS or type(slots) ~= "table" then return false end
    local gb = ensureGuildBankTable(self._db)
    local dst = gb.tabs[idx]
    if type(dst) ~= "table" then
        dst = { name = "Tab " .. tostring(idx), icon = 134400, slots = {}, itemLog = {}, updatedAt = 0, itemLogUpdatedAt = 0 }
        gb.tabs[idx] = dst
    end
    local ts = tonumber(tabTs) or 0
    if ts <= 0 or ts < (dst.updatedAt or 0) then
        return false
    end

    dst.slots = slots
    dst.updatedAt = ts
    if type(takenBy) == "string" and takenBy ~= "" then
        dst.takenBy = cleanCharName(takenBy)
    end
    if idx > (gb.numTabs or 0) then
        gb.numTabs = idx
    end

    self:notifyListeners("GUILDBANK_SYNC_UPDATED", gb)
    return true
end

---@param tabIdx number
---@param logTs number
---@param entries table
function GuildBankService:applySyncedTabItemLog(tabIdx, logTs, entries)
    local idx = tonumber(tabIdx) or 0
    if idx < 1 or idx > MAX_TABS or type(entries) ~= "table" then return false end
    local gb = ensureGuildBankTable(self._db)
    local dst = gb.tabs[idx]
    if type(dst) ~= "table" then
        dst = { name = "Tab " .. tostring(idx), icon = 134400, slots = {}, itemLog = {}, updatedAt = 0, itemLogUpdatedAt = 0 }
        gb.tabs[idx] = dst
    end
    local ts = tonumber(logTs) or 0
    if ts <= 0 or ts < (dst.itemLogUpdatedAt or 0) then
        return false
    end

    dst.itemLog = entries
    dst.itemLogUpdatedAt = ts
    self:notifyListeners("GUILDBANK_SYNC_UPDATED", gb)
    return true
end

---@param logTs number
---@param entries table
function GuildBankService:applySyncedMoneyLog(logTs, entries)
    if type(entries) ~= "table" then return false end
    local gb = ensureGuildBankTable(self._db)
    local ts = tonumber(logTs) or 0
    if ts <= 0 or ts < (gb.moneyLogUpdatedAt or 0) then
        return false
    end

    gb.moneyLog = dedupeMoneyLogEntries(entries)
    gb.moneyLogUpdatedAt = ts
    self._revision = (self._revision or 0) + 1
    if _G.GM and _G.GM.rewardService and _G.GM.rewardService.invalidateAutoCountsCache then
        _G.GM.rewardService:invalidateAutoCountsCache()
    end
    self:notifyListeners("GUILDBANK_SYNC_UPDATED", gb)
    return true
end

-- =========================================================================
-- HOOKS DE EVENTOS DO BANCO DA GUILDA
-- =========================================================================

function GuildBankService:initHooks()
    if self._hooksInitialized then return end
    self._hooksInitialized = true

    local frame = CreateFrame("Frame")
    local guildBankInteractionType = (_G.Enum and _G.Enum.PlayerInteractionType and _G.Enum.PlayerInteractionType.GuildBanker) or 10

    local events = {
        "GUILDBANKFRAME_OPENED",
        "GUILDBANKFRAME_CLOSED",
        "GUILDBANKBAGSLOTS_CHANGED",
        "GUILDBANK_UPDATE_TABS",
        "GUILDBANK_UPDATE_MONEY",
        "GUILDBANKLOG_UPDATE",
        "PLAYER_INTERACTION_MANAGER_FRAME_SHOW",
        "PLAYER_INTERACTION_MANAGER_FRAME_HIDE",
    }
    for _, ev in ipairs(events) do
        pcall(frame.RegisterEvent, frame, ev)
    end

    frame:SetScript("OnEvent", function(_, event, arg1)
        if event == "GUILDBANKFRAME_OPENED" then
            self:_onBankOpened()
        elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" then
            if arg1 == guildBankInteractionType then
                self:_onBankOpened()
            end
        elseif event == "GUILDBANKFRAME_CLOSED" then
            self:_onBankClosed()
        elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
            if arg1 == guildBankInteractionType then
                self:_onBankClosed()
            end
        elseif event == "GUILDBANK_UPDATE_TABS" then
            if self._isBankOpen and self._liveSession then
                local prevNum = self._liveSession.numTabs or 0
                self:_scanLiveTabsMetadata()
                if prevNum == 0 and (self._liveSession.numTabs or 0) > 0 then
                    self:_scheduleBackgroundQueries()
                end
            end
        elseif event == "GUILDBANK_UPDATE_MONEY" then
            if self._isBankOpen and self._liveSession and GetGuildBankMoney then
                local okM, money = pcall(GetGuildBankMoney)
                if okM and type(money) == "number" then
                    self._liveSession.money = money
                end
            end
        elseif event == "GUILDBANKBAGSLOTS_CHANGED" then
            if self._isBankOpen and self._liveSession then
                self:_scanLiveTabsMetadata()
                local curTab = (GetCurrentGuildBankTab and GetCurrentGuildBankTab()) or 1
                self._liveSession.queriedTabs[curTab] = true
                self:_scanLiveTabSlots(curTab, false)
                local qTab = self._liveSession.activeQueryTab
                if qTab and qTab ~= curTab then
                    self:_scanLiveTabSlots(qTab, true)
                end
            end
        elseif event == "GUILDBANKLOG_UPDATE" then
            if self._isBankOpen and self._liveSession then
                local session = self._liveSession
                session._dirtyLogTabs = session._dirtyLogTabs or {}
                local curTab = (GetCurrentGuildBankTab and GetCurrentGuildBankTab()) or 1
                if curTab and curTab >= 1 then
                    session._dirtyLogTabs[curTab] = true
                end
                if session.activeLogQueryTab and session.activeLogQueryTab >= 1 then
                    session._dirtyLogTabs[session.activeLogQueryTab] = true
                end
                -- Também marca qualquer aba já consultada cujo log ainda não tenha sido lido
                if session.queriedItemLogs then
                    for qTab in pairs(session.queriedItemLogs) do
                        if not session.scannedItemLogs[qTab] then
                            session._dirtyLogTabs[qTab] = true
                        end
                    end
                end
                session._dirtyMoneyLog = true

                if C_Timer and C_Timer.After then
                    if not session._logScanPending then
                        session._logScanPending = true
                        C_Timer.After(0.15, function()
                            session._logScanPending = false
                            if self._isBankOpen and self._liveSession == session then
                                self:_flushLiveBankLogs(session)
                            end
                        end)
                    end
                else
                    self:_flushLiveBankLogs(session)
                end
            end
        end
    end)

    self._eventFrame = frame
end

_G.GuildBankService = GuildBankService
