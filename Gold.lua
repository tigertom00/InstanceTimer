-------------------------------------------------------------------------------
--  Estimated gold per run. Stored on the run:
--    coins = copper picked up
--    loot  = { [item] = count }, item = item ID, or an item string when the
--            item has a random suffix ("... of the Bear")
--  Values are worked out when shown, so they follow the latest prices:
--    soulbound items   vendor price (or disenchant value, if you turn that on)
--    everything else   Auctionator's price minus the auction house cut,
--                      or the vendor price when that is higher or there is none
-------------------------------------------------------------------------------
local _, ns = ...

local CALLER = "InstanceTimer"
local AH_KEEP = 0.95 -- what's left after the 5% auction house cut
local ENCHANTING, DISENCHANT = 333, 13262
local BIND_ON_PICKUP, BIND_QUEST = 1, 4

local issecretvalue = issecretvalue or function() return false end
local GetItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo

---------------------------------------------------------------------------
-- Prices
---------------------------------------------------------------------------
local function Auctionator_(method, link)
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if not (api and api[method]) then return end
    local ok, price = pcall(api[method], CALLER, link)
    if ok and type(price) == "number" and price > 0 then return price end
end

function ns.HasAuctionator()
    return (Auctionator and Auctionator.API and Auctionator.API.v1) ~= nil
end

function ns.CanDisenchant()
    if GetProfessions and GetProfessionInfo then
        local first, second = GetProfessions()
        for _, index in pairs({ first, second }) do
            if select(7, GetProfessionInfo(index)) == ENCHANTING then return true end
        end
        return false
    end
    return IsPlayerSpell ~= nil and IsPlayerSpell(DISENCHANT) or false
end

local function Disenchanting() return ns.chardb.disenchant and ns.CanDisenchant() end

local cache, disenchanting = {}, false
function ns.ForgetPrices()
    wipe(cache)
    disenchanting = Disenchanting()
end

-- Returns { value, how, link, noPrice }, or nil while the game still loads the item.
-- how = "vendor" | "auction" | "disenchant"
local function Price(item)
    local p = cache[item]
    if p then return p end
    local _, link, quality, _, _, _, _, _, _, _, sell, _, _, bind = GetItemInfo(item)
    if not link then return end -- GetItemInfo asked the server; see GET_ITEM_INFO_RECEIVED
    p = { value = sell or 0, sell = sell or 0, how = "vendor", link = link }
    if bind == BIND_ON_PICKUP then
        local shards = disenchanting and Auctionator_("GetDisenchantPriceByItemLink", link)
        if shards and shards * AH_KEEP > p.value then
            p.value, p.how = math.floor(shards * AH_KEEP), "disenchant"
        end
    elseif bind ~= BIND_QUEST and quality and quality > 0 then
        local auction = Auctionator_("GetAuctionPriceByItemLink", link)
        if not auction then
            p.noPrice = true
        elseif auction * AH_KEEP > p.value then
            p.value, p.how = math.floor(auction * AH_KEEP), "auction"
        end
    end
    cache[item] = p
    return p
end

-- nil for a run without any loot data
function ns.Gold(run)
    if not (run.coins or run.loot) then return end
    local g = { coins = run.coins or 0, vendor = 0, auction = 0, disenchant = 0, noPrice = 0, items = {} }
    local sold = 0
    for item, count in pairs(run.loot or {}) do
        local p = Price(item)
        if p then
            local value = p.value * count
            g[p.how] = g[p.how] + value
            sold = sold + p.sell * count
            if p.noPrice then g.noPrice = g.noPrice + 1 end
            g.items[#g.items + 1] = { link = p.link, count = count, value = value, how = p.how }
        else
            g.loading = true
        end
    end
    if run.coinsMixed then g.coins = math.max(0, g.coins - sold) end
    g.total = g.coins + g.vendor + g.auction + g.disenchant
    return g
end

function ns.Money(copper, short)
    copper = math.floor(copper or 0)
    local gold, silver = math.floor(copper / 10000), math.floor(copper % 10000 / 100)
    if gold > 0 then
        local text = gold .. "|cffffd700g|r"
        if short or silver == 0 then return text end
        return text .. " " .. silver .. "|cffc7c7cfs|r"
    end
    if silver > 0 then return silver .. "|cffc7c7cfs|r" end
    return copper .. "|cffeda55fc|r"
end

local HOW = { vendor = "Vendor", auction = "Auction house", disenchant = "Disenchanting" }
function ns.AddGoldToTooltip(tt, run)
    local g = ns.Gold(run)
    if not g then return end
    tt:AddLine(" ")
    tt:AddDoubleLine("Estimated gold", ns.Money(g.total), 1, 0.82, 0, 1, 1, 1)
    tt:AddDoubleLine("Coins", ns.Money(g.coins), 0.8, 0.8, 0.8, 1, 1, 1)
    for _, how in ipairs({ "vendor", "auction", "disenchant" }) do
        if g[how] > 0 then tt:AddDoubleLine(HOW[how], ns.Money(g[how]), 0.8, 0.8, 0.8, 1, 1, 1) end
    end
    table.sort(g.items, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return a.link < b.link
    end)
    if #g.items > 0 then tt:AddLine(" ") end
    for i = 1, math.min(8, #g.items) do
        local it = g.items[i]
        tt:AddDoubleLine(it.link .. (it.count > 1 and " x" .. it.count or ""), ns.Money(it.value), 1, 1, 1, 1, 1, 1)
    end
    if #g.items > 8 then tt:AddLine(("and %d more"):format(#g.items - 8), 0.5, 0.5, 0.5) end
    if g.noPrice > 0 then
        tt:AddLine(("%d without an auction price, counted at vendor value"):format(g.noPrice), 0.5, 0.5, 0.5)
    end
    if g.loading then tt:AddLine("Some items are still loading", 0.5, 0.5, 0.5) end
end

---------------------------------------------------------------------------
-- Recording
---------------------------------------------------------------------------
-- "You receive loot: %s." -> its fixed first part
local function Prefix(format) return type(format) == "string" and format:match("^(.-)%%") or nil end
local LOOT_PREFIXES = {}
for _, format in ipairs({ LOOT_ITEM_SELF or "You receive loot: %s.", LOOT_ITEM_SELF_MULTIPLE or "You receive loot: %sx%d." }) do
    local prefix = Prefix(format)
    if prefix and prefix ~= "" then LOOT_PREFIXES[#LOOT_PREFIXES + 1] = prefix end
end

-- Keep only what decides the price: the ID and the random suffix or bonuses
local function ItemKey(itemString)
    local f = { strsplit(":", itemString) }
    local id = tonumber(f[2])
    local suffix, bonuses = tonumber(f[8]) or 0, tonumber(f[14]) or 0
    if not id or (suffix == 0 and bonuses == 0) then return id end
    local key = "item:" .. id .. "::::::" .. (suffix ~= 0 and suffix or "") .. "::::::"
    if bonuses > 0 then
        key = key .. bonuses
        for i = 1, bonuses do key = key .. ":" .. (f[14 + i] or "") end
    end
    return key
end

local function OnLoot(text)
    if issecretvalue(text) or type(text) ~= "string" then return end
    local run = ns.RunInside()
    if not run then return end
    local mine = false
    for _, prefix in ipairs(LOOT_PREFIXES) do
        if text:sub(1, #prefix) == prefix then mine = true break end
    end
    local itemString, rest = text:match("|H(item:[^|]+)|h.-|h(.*)$")
    local key = mine and itemString and ItemKey(itemString)
    if not key then return end
    run.loot = run.loot or {}
    run.loot[key] = (run.loot[key] or 0) + (tonumber(rest:match("x(%d+)")) or 1)
    ns.Changed()
end

-- Coins come from the loot message ("You loot 3 Silver, 12 Copper"), never from a
-- change in your money: that would count an item again when you sell it inside.
local COINS = {}
for format, worth in pairs({
    [GOLD_AMOUNT or "%d Gold"] = 10000, [SILVER_AMOUNT or "%d Silver"] = 100, [COPPER_AMOUNT or "%d Copper"] = 1,
}) do
    COINS[format:gsub("%%d", "(%%d+)")] = worth
end

local function OnMoney(text)
    if issecretvalue(text) or type(text) ~= "string" then return end
    local run = ns.RunInside()
    if not run then return end
    local gained = 0
    for pattern, worth in pairs(COINS) do
        gained = gained + (tonumber(text:match(pattern)) or 0) * worth
    end
    if gained <= 0 then return end
    run.coins = (run.coins or 0) + gained
    ns.Changed()
end

-- Fill in loot and coins from OneForAll's log for runs from before this version
function ns.ImportLoot()
    local chardb = ns.chardb
    if chardb.lootImported then return end
    local log = type(OneForAllCharDB) == "table" and OneForAllCharDB.runs
    if type(log) ~= "table" then return end
    local me = UnitName("player")
    for _, r in ipairs(log) do
        if type(r) == "table" and r.t0 and not r.open then
            for _, run in ipairs(ns.db.runs) do
                if run.char == me and not run.loot and not run.coins and math.abs(run.start - r.t0) <= 5 then
                    run.coins = r.gold or 0
                    run.loot = {}
                    for id, count in pairs(type(r.items) == "table" and r.items or {}) do run.loot[id] = count end
                    break
                end
            end
        end
    end
    chardb.lootImported = true
end

-- OneForAll counts everything you earn inside as gold, so items sold there were in
-- its coins as well as in the loot. Nova Instance Tracker logs looted coins alone:
-- use its number. Where it has none, the loot's vendor value is taken off instead
-- (run.coinsMixed, see ns.Gold).
function ns.FixCoins()
    local chardb = ns.chardb
    if chardb.coinsFixed or not chardb.lootImported then return end
    local visits = {}
    local me = UnitName("player"):match("^%S+")
    local nova = type(NITdatabase) == "table" and NITdatabase.global
    for _, realm in pairs(type(nova) == "table" and nova or {}) do
        local list = type(realm) == "table" and realm.instances
        for _, v in ipairs(type(list) == "table" and list or {}) do
            if type(v.playerName) == "string" and v.playerName:match("^%S+") == me and v.enteredTime and v.rawMoneyCount then
                visits[#visits + 1] = v
            end
        end
    end
    for _, run in ipairs(ns.db.runs) do
        if run.char == UnitName("player") and run.coins then
            local coins
            for _, v in ipairs(visits) do
                if v.enteredTime >= run.start - 10 and v.enteredTime <= run.seen then
                    coins = (coins or 0) + v.rawMoneyCount
                end
            end
            if coins then run.coins = coins else run.coinsMixed = true end
        end
    end
    chardb.coinsFixed = true
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "CHAT_MSG_MONEY", "CHAT_MSG_LOOT", "GET_ITEM_INFO_RECEIVED",
    "AUCTION_HOUSE_CLOSED", "SKILL_LINES_CHANGED" }) do ev:RegisterEvent(e) end
local refreshDue
ev:SetScript("OnEvent", function(_, event, a1)
    if not ns.db then return end
    if event == "CHAT_MSG_LOOT" then
        OnLoot(a1)
    elseif event == "CHAT_MSG_MONEY" then
        OnMoney(a1)
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        if refreshDue or not (ns.HistoryShown and ns.HistoryShown()) then return end
        refreshDue = true
        C_Timer.After(0.5, function()
            refreshDue = nil
            ns.Changed()
        end)
    elseif event == "SKILL_LINES_CHANGED" then
        if disenchanting ~= Disenchanting() then ns.ForgetPrices() end
    else
        ns.ForgetPrices()
    end
end)
