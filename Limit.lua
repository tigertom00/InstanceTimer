-------------------------------------------------------------------------------
--  The hourly limit: "Players can now reset and enter each dungeon a maximum of
--  5 times per hour" (hotfix of 20 November 2026).
--
--  Blizzard doesn't say whether the hour starts when you enter or when you leave,
--  or whether your characters share it. This counts from entering, for all
--  characters on the account together. If the game turns you away while that count
--  says there's room, and counting from leaving explains it, it switches to that.
--
--  InstanceTimerDB.entries = { { map, name, start, left, char }, ... }, oldest first
-------------------------------------------------------------------------------
local _, ns = ...

local LIMIT, HOUR = 5, 3600
local COLORS = { "|cff33ff33", "|cffffd100", "|cffff5555" }

local issecretvalue = issecretvalue or function() return false end
local full = {} -- map -> true while it's at the limit
local refusedAt = 0

local function Frees(entry, fromLeaving)
    return (fromLeaving and entry.left or entry.start) + HOUR
end

-- How many count right now, and when the next one stops counting
function ns.LimitOf(map, fromLeaving)
    local now, n, frees = GetServerTime(), 0, nil
    for _, entry in ipairs(ns.db.entries) do
        local at = Frees(entry, fromLeaving)
        if entry.map == map and at > now then
            n = n + 1
            if not frees or at < frees then frees = at end
        end
    end
    return n, frees and frees - now
end

local function Count(map) return ns.LimitOf(map, ns.db.fromLeaving) end

-- Dungeons entered within the hour, the latest first: { map, name, n, frees }
function ns.Limits()
    local out, seen = {}, {}
    for i = #ns.db.entries, 1, -1 do
        local entry = ns.db.entries[i]
        if not seen[entry.map] then
            seen[entry.map] = true
            local n, frees = Count(entry.map)
            if n > 0 then out[#out + 1] = { map = entry.map, name = entry.name, n = n, frees = frees } end
        end
    end
    return out
end

local function Color(n) return COLORS[n >= LIMIT and 3 or n == LIMIT - 1 and 2 or 1] end

-- "4 of 5, 12:30" with how long until the next one is free again
function ns.LimitLine(l)
    return ("%s%d of %d|r, %s"):format(Color(l.n), l.n, LIMIT, ns.Clock(l.frees))
end

-- For the Titan plugin: "4/5" for the dungeon entered last, and how long to wait when
-- it's full. "0/5" with none in the past hour.
function ns.LimitText()
    if ns.db.hideLimit then return end
    local l = ns.Limits()[1]
    if not l then return ("%s0/%d|r"):format(Color(0), LIMIT) end
    local text = ("%s%d/%d|r"):format(Color(l.n), l.n, LIMIT)
    if l.n >= LIMIT then text = text .. " " .. ns.Clock(l.frees) end
    return text
end

function ns.AddLimitsToTooltip(tt)
    local limits = ns.Limits()
    if #limits == 0 then return end
    tt:AddLine(" ")
    tt:AddLine("Entered in the past hour", 1, 0.82, 0)
    for _, l in ipairs(limits) do
        tt:AddDoubleLine(l.name, ("%s%d of %d|r"):format(Color(l.n), l.n, LIMIT), 0.8, 0.8, 0.8, 1, 1, 1)
        tt:AddDoubleLine(l.n >= LIMIT and "  you can enter again in" or "  next one is free again in", ns.Clock(l.frees),
            0.5, 0.5, 0.5, 0.8, 0.8, 0.8)
    end
end

-- A new copy of a dungeon was entered
function ns.LogEntry(run, start)
    if run.raid then return end
    local entries = ns.db.entries
    while entries[1] and entries[1].left < start - 2 * HOUR do table.remove(entries, 1) end
    local map = ns.WING_MAP[run.key] or run.map
    entries[#entries + 1] = { map = map, name = run.name, start = start, left = GetServerTime(), char = run.char }
    local n, frees = Count(map)
    if n >= LIMIT - 1 and not ns.db.hideLimit then
        ns.Print(("%s: %s%d of %d|r this hour%s."):format(run.name, Color(n), n, LIMIT,
            n >= LIMIT and ", the next is possible in " .. ns.Clock(frees) or ""))
    end
end

-- Every second
function ns.TickLimit(run)
    if run then -- inside
        for i = #ns.db.entries, 1, -1 do
            local entry = ns.db.entries[i]
            if entry.char == run.char then
                if entry.map == (ns.WING_MAP[run.key] or run.map) then entry.left = GetServerTime() end
                break
            end
        end
    end
    for _, l in ipairs(ns.Limits()) do
        if l.n >= LIMIT then full[l.map] = l.name end
    end
    for map, name in pairs(full) do
        if Count(map) < LIMIT then
            full[map] = nil
            if not ns.db.hideLimit then ns.Print(("you can enter %s again."):format(name)) end
        end
    end
end

-- "You have entered too many instances recently."
local function Refused()
    if GetServerTime() - refusedAt < 5 then return end -- it comes as a red text and in chat
    refusedAt = GetServerTime()
    -- The game doesn't say which dungeon: take the one used most
    local l, most = nil, 0
    for _, limit in ipairs(ns.Limits()) do
        local n = ns.LimitOf(limit.map, true)
        if n > most then l, most = limit, n end
    end
    if not l then return end
    if l.n < LIMIT and not ns.db.fromLeaving then
        if ns.LimitOf(l.map, true) >= LIMIT then
            ns.db.fromLeaving = true
            l.n, l.frees = Count(l.map)
            ns.Print("the game counts the hour from when you leave, so that's how it's counted from now on.")
        end
    end
    if l.n >= LIMIT then
        ns.Print(("%s is full, you can enter again in %s."):format(l.name, ns.Clock(l.frees)))
    else
        ns.Print(("turned away after %d of %d in %s. Other characters or dungeons may count too."):format(l.n, LIMIT, l.name))
    end
end

-- Runs from before this version, for the past hour
function ns.StartLimit()
    if ns.db.entries then return end
    ns.db.entries = {}
    for i = #ns.db.runs, 1, -1 do
        local run = ns.db.runs[i]
        if not run.raid and run.start > GetServerTime() - 2 * HOUR then
            ns.db.entries[#ns.db.entries + 1] = { map = ns.WING_MAP[run.key] or run.map, name = run.name,
                start = run.start, left = run.seen, char = run.char }
        end
    end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("CHAT_MSG_SYSTEM")
ev:RegisterEvent("UI_ERROR_MESSAGE")
ev:SetScript("OnEvent", function(_, event, a1, a2)
    local text = event == "UI_ERROR_MESSAGE" and a2 or a1
    if not (ns.db and ns.db.entries) or issecretvalue(text) or type(text) ~= "string" then return end
    if text:find(TRANSFER_ABORT_TOO_MANY_INSTANCES or "too many instances", 1, true) then Refused() end
end)
