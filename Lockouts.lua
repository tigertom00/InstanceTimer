-------------------------------------------------------------------------------
--  A page of the window: raid lockouts with the bosses killed, and the
--  weekly dungeon quest ("In Demand") of Pix Xizzix in Booty Bay.
--
--  The game only tells about the character you're on, so each one's state is
--  kept: InstanceTimerDB.chars[GUID] =
--    { name, class, level, raids = { { name, size, reset, killed, total, bosses = { { name, dead } } } },
--      weekly = { week, quest, accepted, done, items = { true, false, ... } } }
--  InstanceTimerDB.weekly = { week, quest }: this week's quest, the same for everyone
-------------------------------------------------------------------------------
local _, ns = ...

local LEVEL = 60
local WEEK = 7 * 86400

-- The four quests take turns, one a week. Each asks for three items from last bosses.
local QUESTS = {
    [96075] = { name = "Blackrock Legal Records",
        { 272017, "ubrs", "General Drakkisath" }, { 272018, "lbrs", "Overlord Wyrmthalak" },
        { 272019, "230", "Emperor Dagran Thaurissan" } },
    [96076] = { name = "Ancient Elven Curiosities",
        { 272020, "dme", "Alzzin the Wildshaper" }, { 272021, "dmw", "Prince Tortheldrin" },
        { 272022, "dmn", "King Gordok" } },
    [96087] = { name = "Plague Records",
        { 272023, "289", "Darkmaster Gandling" }, { 272024, "stratud", "Baron Rivendare" },
        { 272025, "stratlive", "Balnazzar" } },
    [96088] = { name = "Titan Relics",
        { 272026, "109", "Shade of Eranikus" }, { 272027, "2974", "Varrox Bleakhoof" },
        { 272028, "3001", "Nanaya" } },
}

local GREEN, YELLOW, RED, GREY = "|cff33ff33", "|cffffd100", "|cffff5555", "|cff888888"

local issecretvalue = issecretvalue or function() return false end

-- The first result of a function that may not exist, fail or hide its answer
local function Ask(fn, ...)
    if not fn then return end
    local ok, v = pcall(fn, ...)
    if ok and not issecretvalue(v) then return v end
end

local function Left(sec)
    sec = math.max(0, sec)
    local d, h, m = math.floor(sec / 86400), math.floor(sec % 86400 / 3600), math.floor(sec % 3600 / 60)
    if d > 0 then return ("%dd %dh"):format(d, h) end
    if h > 0 then return ("%dh %dm"):format(h, m) end
    return ("%dm"):format(m)
end

-- When this week began, by the game's weekly reset
local function ThisWeek()
    local start = Ask(C_DateAndTime and C_DateAndTime.GetWeeklyResetStartTime)
    return type(start) == "number" and start > 0 and start or nil
end

local function Me()
    local guid = Ask(UnitGUID, "player")
    if not (guid and ns.db and ns.db.chars) then return end
    local me = ns.db.chars[guid]
    if not me then
        me = { raids = {} }
        ns.db.chars[guid] = me
    end
    me.name, me.level = UnitName("player"), UnitLevel("player")
    me.class = select(2, UnitClass("player"))
    return me
end

---------------------------------------------------------------------------
-- Raid lockouts
---------------------------------------------------------------------------
local function ScanRaids()
    local me = Me()
    if not me then return end
    local raids = {}
    for i = 1, GetNumSavedInstances() do
        local name, _, reset, _, locked, extended, _, isRaid, size, sizeName, total = GetSavedInstanceInfo(i)
        -- Can't be read right now: keep what's known
        if issecretvalue(name) or issecretvalue(reset) or issecretvalue(locked) then return end
        -- Expired ones stay in the game's list, but don't lock you
        if name and isRaid and (locked or extended) and reset > 0 then
            local raid = { name = name, size = sizeName or size, reset = GetServerTime() + reset, bosses = {}, killed = 0 }
            for b = 1, GetSavedInstanceEncounterInfo and total or 0 do
                local boss, _, dead = GetSavedInstanceEncounterInfo(i, b)
                if boss and not issecretvalue(boss) and not issecretvalue(dead) then
                    raid.bosses[#raid.bosses + 1] = { boss, dead and true or false }
                    if dead then raid.killed = raid.killed + 1 end
                end
            end
            raid.total = #raid.bosses
            raids[#raids + 1] = raid
        end
    end
    table.sort(raids, function(a, b) return a.name < b.name end)
    me.raids = raids
end

-- A character's lockouts that still count
local function ActiveRaids(char)
    local out = {}
    for _, raid in ipairs(char.raids or {}) do
        if raid.reset > GetServerTime() then out[#out + 1] = raid end
    end
    return out
end

---------------------------------------------------------------------------
-- The weekly quest
---------------------------------------------------------------------------
local loginAt

local function Learn(id)
    local week = ThisWeek()
    if week and id and QUESTS[id] then ns.db.weekly = { week = week, quest = id } end
end

local function KnownQuest(week)
    local w = ns.db.weekly
    if w and week and w.week == week and QUESTS[w.quest] then return w.quest end
    for _, theirs in pairs(week and ns.Linked() or {}) do -- seen on another account
        w = theirs.weekly
        if w and w.week == week and QUESTS[w.quest] then return w.quest end
    end
end

local function ScanWeekly()
    local me, week = Me(), ThisWeek()
    if not (me and week) or me.level < LEVEL or not C_QuestLog then return end
    local quest, accepted, done
    for id in pairs(QUESTS) do
        if Ask(C_QuestLog.IsOnQuest, id) == true then quest, accepted = id, true end
        -- The four share one flag, so this says that it's done, not which one it was
        if Ask(C_QuestLog.IsQuestFlaggedCompleted, id) == true then done = true end
    end
    if accepted then done = nil end
    -- Picked up before this was installed. Just after logging in the log could still hold last week's.
    if quest and not KnownQuest(week) and loginAt and GetTime() - loginAt > 10 then Learn(quest) end
    quest = quest or KnownQuest(week)

    local items = {}
    if quest then
        local all = done or Ask(C_QuestLog.IsComplete, quest) == true
        for i, item in ipairs(QUESTS[quest]) do
            local count = Ask(C_Item and C_Item.GetItemCount or GetItemCount, item[1])
            items[i] = all or (count or 0) > 0
        end
    end
    me.weekly = { week = week, quest = quest, accepted = accepted, done = done, items = items }
end

-- This week's state of a character; nil if they're too low
local function WeeklyOf(char, week)
    if (char.level or 0) < LEVEL then return end
    return char.weekly and char.weekly.week == week and char.weekly or { items = {} }
end

local function WeeklyStatus(w)
    if w.done then return GREEN .. "done|r" end
    if not w.accepted then return GREY .. "not picked up|r" end
    local n = 0
    for _, has in ipairs(w.items) do if has then n = n + 1 end end
    if n == 3 then return GREEN .. "ready to hand in|r" end
    return ("%s%d of 3|r"):format(YELLOW, n)
end

-- Quests on offer when talking to someone: one of the four is this week's
local function LearnOffered(event)
    if event == "QUEST_DETAIL" then
        Learn(Ask(GetQuestID))
    elseif event == "QUEST_GREETING" then
        for i = 1, Ask(GetNumAvailableQuests) or 0 do
            local ok, id = pcall(function() return (select(5, GetAvailableQuestInfo(i))) end)
            if ok and not issecretvalue(id) then Learn(id) end
        end
    elseif C_GossipInfo then
        for _, info in ipairs(Ask(C_GossipInfo.GetAvailableQuests) or {}) do
            if not issecretvalue(info.questID) then Learn(info.questID) end
        end
    end
end

---------------------------------------------------------------------------
-- Tooltip of the Titan plugin and the minimap button
---------------------------------------------------------------------------
function ns.AddLockoutsToTooltip(tt)
    local me, week = Me(), ThisWeek()
    if not me then return end
    local raids, weekly = ActiveRaids(me), week and WeeklyOf(me, week)
    if #raids == 0 and not weekly then return end
    tt:AddLine(" ")
    if weekly then
        local quest = QUESTS[weekly.quest or KnownQuest(week) or 0]
        tt:AddDoubleLine("Weekly: " .. (quest and quest.name or "Pix Xizzix"), WeeklyStatus(weekly), 1, 0.82, 0, 1, 1, 1)
        if quest and weekly.accepted then
            for i, item in ipairs(quest) do
                if not weekly.items[i] then tt:AddLine("  " .. ns.NAMES[item[2]] .. ": " .. item[3], 0.8, 0.8, 0.8) end
            end
        end
    end
    for _, raid in ipairs(raids) do
        tt:AddDoubleLine(raid.name, ("%d/%d  %s"):format(raid.killed, raid.total, Left(raid.reset - GetServerTime())),
            0.8, 0.8, 0.8, 1, 1, 1)
    end
end

---------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------
local raidList, weeklyList, questTitle, questNote

local function Colored(char)
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[char.class or ""]
    local name = c and c:WrapTextInColorCode(char.name or "?") or char.name or "?"
    return char.account and ("%s |cff888888%s|r"):format(name, char.account) or name
end

-- The one you're on first, then this account's, then the others', by name
local function Characters()
    local out, me = {}, Me()
    for _, char in pairs(ns.db.chars) do out[#out + 1] = char end
    for _, theirs in pairs(ns.Linked()) do
        for _, char in pairs(theirs.chars or {}) do out[#out + 1] = char end
    end
    table.sort(out, function(a, b)
        if (a == me) ~= (b == me) then return a == me end
        if a.account ~= b.account then return (a.account or "") < (b.account or "") end
        return (a.name or "") < (b.name or "")
    end)
    return out
end

local function RaidItems()
    local items, now = {}, GetServerTime()
    for _, char in ipairs(Characters()) do
        local raids = ActiveRaids(char)
        if #raids > 0 then
            if #items > 0 then items[#items + 1] = { "" } end
            items[#items + 1] = { Colored(char), heading = true }
            for _, raid in ipairs(raids) do
                items[#items + 1] = {
                    ("%s |cff888888%s|r"):format(raid.name, raid.size or ""),
                    ("%s%d/%d|r"):format(raid.killed >= raid.total and RED or YELLOW, raid.killed, raid.total),
                    Left(raid.reset - now),
                }
                for _, boss in ipairs(raid.bosses) do
                    items[#items + 1] = { "      " .. boss[1], boss[2] and RED .. "killed|r" or GREEN .. "alive|r" }
                end
            end
        end
    end
    if #items == 0 then items[1] = { GREY .. "No character is saved to a raid|r" } end
    return items
end

local function WeeklyItems(week, id)
    local items = {}
    local me = Me()
    local mine = me and WeeklyOf(me, week)
    for i, item in ipairs(QUESTS[id] or {}) do
        local status = ""
        if mine and (mine.accepted or mine.done) then
            status = mine.items[i] and GREEN .. "got it|r" or RED .. "missing|r"
        end
        items[i] = { ns.NAMES[item[2]], item[3], status }
    end
    if #items > 0 then items[#items + 1] = { "" } end
    items[#items + 1] = { YELLOW .. "Characters of level 60|r", heading = true }
    local any
    for _, char in ipairs(Characters()) do
        local w = WeeklyOf(char, week)
        if w then
            any = true
            items[#items + 1] = { Colored(char), "", WeeklyStatus(w) }
        end
    end
    if not any then items[#items + 1] = { GREY .. "None seen yet|r" } end
    return items
end

-- For the summary page: only the character you're on
function ns.LockoutSummary()
    local items = {}
    local me, week = Me(), ThisWeek()
    if not me then return items end
    local w = week and WeeklyOf(me, week)
    if w then
        local id = w.quest or KnownQuest(week)
        items[1] = { YELLOW .. "Weekly: " .. (id and QUESTS[id].name or "not known yet") .. "|r", WeeklyStatus(w), heading = true }
        for i, item in ipairs(QUESTS[id or 0] or {}) do
            items[#items + 1] = { ns.NAMES[item[2]] .. ": " .. item[3],
                (w.accepted or w.done) and (w.items[i] and GREEN .. "got it|r" or RED .. "missing|r") or nil }
        end
        if not id then items[#items + 1] = { GREY .. "Talk to Pix Xizzix in Booty Bay to see it here|r" } end
        items[#items + 1] = { "Resets in", Left(week + WEEK - GetServerTime()) }
        items[#items + 1] = { "" }
    end
    items[#items + 1] = { YELLOW .. "Raid lockouts|r", heading = true }
    local raids = ActiveRaids(me)
    for _, raid in ipairs(raids) do
        items[#items + 1] = { raid.name, ("%s%d/%d|r  %s"):format(raid.killed >= raid.total and RED or YELLOW,
            raid.killed, raid.total, Left(raid.reset - GetServerTime())) }
    end
    if #raids == 0 then items[#items + 1] = { GREY .. "Not saved to any raid|r" } end
    return items
end

function ns.RefreshLockouts()
    if not raidList then return end
    raidList:SetItems(RaidItems())
    local week = ThisWeek()
    if not week then
        questTitle:SetText("Weekly dungeon quest")
        questNote:SetText("The game doesn't say when the week resets")
        weeklyList:SetItems({})
        return
    end
    local me = Me()
    local mine = me and WeeklyOf(me, week)
    local id = mine and mine.quest or KnownQuest(week)
    questTitle:SetText("Weekly: " .. (id and QUESTS[id].name or "not known yet"))
    questNote:SetText(("%s Resets in %s."):format(
        id and "From Pix Xizzix in Booty Bay." or "Talk to Pix Xizzix in Booty Bay to see it here.",
        Left(week + WEEK - GetServerTime())))
    weeklyList:SetItems(WeeklyItems(week, id or 0))
end

function ns.BuildLockouts(page)
    local function Paint(row, item)
        for i = 1, 3 do row.cells[i]:SetText(item[i] or "") end
        if item.heading then row.back:SetColorTexture(1, 1, 1, 0.08) end
    end
    local raidTitle = ns.Text(page, "GameFontNormal")
    raidTitle:SetPoint("TOPLEFT", 18, -44)
    raidTitle:SetText("Raid lockouts")
    local raidNote = ns.Text(page)
    raidNote:SetPoint("TOPLEFT", raidTitle, "BOTTOMLEFT", 0, -3)
    raidNote:SetText("Log in once on a character to see it here")
    ns.Header(page, 18, 230, "Raid")
    ns.Header(page, 262, 54, "Bosses", "RIGHT")
    ns.Header(page, 320, 84, "Resets in", "RIGHT")
    raidList = ns.CreateList(page, 18, {
        { x = 4, w = 240 }, { x = 248, w = 54, justify = "RIGHT" }, { x = 306, w = 84, justify = "RIGHT" },
    }, Paint)
    raidList:SetPoint("TOPLEFT", 14, -108)
    raidList:SetSize(406, 18 * 20)

    questTitle = ns.Text(page, "GameFontNormal")
    questTitle:SetPoint("TOPLEFT", 440, -44)
    questNote = ns.Text(page)
    questNote:SetPoint("TOPLEFT", questTitle, "BOTTOMLEFT", 0, -3)
    ns.Header(page, 440, 170, "Dungeon")
    ns.Header(page, 614, 160, "Boss")
    ns.Header(page, 778, 110, "Quest item", "RIGHT")
    weeklyList = ns.CreateList(page, 18, {
        { x = 4, w = 170 }, { x = 178, w = 160 }, { x = 342, w = 110, justify = "RIGHT" },
    }, Paint)
    weeklyList:SetPoint("TOPLEFT", 436, -108)
    weeklyList:SetSize(470, 18 * 20)
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
-- Answered by UPDATE_INSTANCE_INFO
function ns.RequestLockouts()
    if RequestRaidInfo then RequestRaidInfo() end
end

local queued
local function QueueWeekly()
    if queued then return end
    queued = true
    C_Timer.After(0.5, function()
        queued = nil
        ScanWeekly()
        ns.LockoutsChanged()
    end)
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "UPDATE_INSTANCE_INFO", "BOSS_KILL", "ENCOUNTER_END", "QUEST_ACCEPTED",
    "QUEST_TURNED_IN", "QUEST_REMOVED", "QUEST_LOG_UPDATE", "BAG_UPDATE_DELAYED", "PLAYER_LEVEL_UP",
    "QUEST_DETAIL", "QUEST_GREETING", "GOSSIP_SHOW" }) do pcall(ev.RegisterEvent, ev, e) end
ev:SetScript("OnEvent", function(_, event, a1, a2)
    if not (ns.db and ns.db.chars) then return end
    if event == "PLAYER_LOGIN" then
        loginAt = GetTime()
        ns.RequestLockouts()
        C_Timer.After(12, QueueWeekly)
    elseif event == "UPDATE_INSTANCE_INFO" then
        ScanRaids()
        ns.LockoutsChanged()
    elseif event == "BOSS_KILL" or event == "ENCOUNTER_END" then
        C_Timer.After(3, ns.RequestLockouts) -- the lockout is made just after the kill
    else
        if event == "QUEST_ACCEPTED" then -- the quest is the first or the second value, depending on the client
            if not issecretvalue(a1) then Learn(a1) end
            if not issecretvalue(a2) then Learn(a2) end
        elseif event == "QUEST_TURNED_IN" then
            if not issecretvalue(a1) then Learn(a1) end
        elseif event == "QUEST_DETAIL" or event == "QUEST_GREETING" or event == "GOSSIP_SHOW" then
            LearnOffered(event)
        end
        QueueWeekly()
    end
end)
