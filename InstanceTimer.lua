-------------------------------------------------------------------------------
--  InstanceTimer (WoW Forever)
--  The clock starts when you zone into a dungeon or raid and stops when the
--  last boss dies. Leaving and coming back (a corpse run) is the same run, until
--  the instance is reset or an hour has passed.
--
--  Every run is one entry in InstanceTimerDB.runs, newest first:
--    id, char, key, map, name, start, seen   seen = last moment inside
--    finish, finishBy                        set when cleared
--    bosses = { { name, seconds, id }, ... }
--    open                                    can still be continued
--    coins, loot                             see Gold.lua
-------------------------------------------------------------------------------
local ADDON, ns = ...

local RESUME = 3600 -- seconds you can be outside before a run is over
local MIN_RUN = 60  -- shorter visits without a boss kill aren't kept

local db, chardb
local inside = false
local reentry -- when you last came back into the current run

local issecretvalue = issecretvalue or function() return false end
local function Plain(v)
    if issecretvalue(v) then return nil end
    return v
end

local function Now() return GetServerTime() end
local function Print(msg) print("|cff0cd29fInstanceTimer:|r " .. msg) end
ns.Print = Print

function ns.Clock(sec)
    sec = math.max(0, math.floor(sec or 0))
    local h, m, s = math.floor(sec / 3600), math.floor(sec % 3600 / 60), sec % 60
    if h > 0 then return ("%d:%02d:%02d"):format(h, m, s) end
    return ("%d:%02d"):format(m, s)
end

---------------------------------------------------------------------------
-- Run log
---------------------------------------------------------------------------
-- Runs and characters of your other accounts, brought in by the AccountLink addon.
-- Only shown, never saved here. data = { [account] = { runs, chars, weekly } }
local linked = {}
ns.linkedRuns = {}
function InstanceTimer_SetOtherAccounts(data)
    linked = type(data) == "table" and data or {}
    for account, theirs in pairs(linked) do
        for _, run in ipairs(theirs.runs or {}) do run.account = account end
        for _, char in pairs(theirs.chars or {}) do char.account = account end
    end
    ns.LinkRuns()
end

function ns.Linked() return db and not db.hideOthers and linked or {} end
function ns.HasLinked() return next(linked) ~= nil end

function ns.LinkRuns()
    wipe(ns.linkedRuns)
    for _, theirs in pairs(ns.Linked()) do
        for _, run in ipairs(theirs.runs or {}) do
            if run.key and run.start and run.seen and run.bosses then ns.linkedRuns[#ns.linkedRuns + 1] = run end
        end
    end
    if db then ns.Changed() end
end

-- Every run of every account, this one's first
function ns.AllRuns()
    local all = {}
    for _, run in ipairs(db.runs) do all[#all + 1] = run end
    for _, run in ipairs(ns.linkedRuns) do all[#all + 1] = run end
    return all
end

local function Changed()
    if ns.RefreshHistory then ns.RefreshHistory() end
    ns.UpdateDisplay()
end
ns.Changed = Changed

function ns.RunName(run) return ns.NAMES[run.key] or run.name or "?" end

local function Current()
    local id = chardb and chardb.current
    if not id then return end
    for _, run in ipairs(db.runs) do
        if run.id == id then return run end
    end
    chardb.current = nil
end
ns.Current = Current
function ns.RunInside() return inside and Current() or nil end

function ns.Duration(run)
    if run.finish then return run.finish - run.start end
    if inside and run.id == chardb.current and not run.account then return Now() - run.start end
    return run.seen - run.start
end

-- Best and average of the cleared runs; average of every visit if none was cleared.
-- gold and goldTime cover every run with loot data, cleared or not.
function ns.Stats(key, skip, withGold)
    local s = { runs = 0, clears = 0, gold = 0, goldRuns = 0, goldTime = 0 }
    local sum, all = 0, 0
    for _, run in ipairs(ns.AllRuns()) do
        if run.key == key and run ~= skip then
            local d = ns.Duration(run)
            s.runs = s.runs + 1
            all = all + d
            if run.finish then
                s.clears = s.clears + 1
                sum = sum + d
                if not s.best or d < s.best then s.best = d end
            end
            local g = withGold and ns.Gold(run)
            if g then
                s.gold = s.gold + g.total
                s.goldRuns = s.goldRuns + 1
                s.goldTime = s.goldTime + math.max(run.seen - run.start, d)
            end
        end
    end
    if s.clears > 0 then s.average = sum / s.clears
    elseif s.runs > 0 then s.average = all / s.runs end
    return s
end

local function Remove(run)
    for i, r in ipairs(db.runs) do
        if r == run then table.remove(db.runs, i) break end
    end
    if chardb.current == run.id then chardb.current = nil end
end

local function StartRun(map, name, start)
    db.lastID = (db.lastID or 0) + 1
    local run = {
        id = db.lastID, char = UnitName("player"), key = tostring(map), map = map, name = name,
        start = start, seen = Now(), bosses = {}, open = true,
    }
    table.insert(db.runs, 1, run)
    chardb.current = run.id
    reentry = nil
    return run
end

local function CloseRun(run)
    run.open = nil
    if chardb.current == run.id then chardb.current = nil end
    if not run.finish and #run.bosses == 0 and run.seen - run.start < MIN_RUN then Remove(run) end
end

-- This turned out to be a new run: end the old one and start the next at `start`
local function SplitRun(run, start)
    if not run.finish then run.seen = math.max(run.start, math.min(run.seen, start)) end
    local map, name = run.map, run.name
    CloseRun(run)
    return StartRun(map, name, start)
end

function ns.DeleteRun(run)
    local wasCurrent = run.id == chardb.current
    Remove(run)
    if wasCurrent and inside then StartRun(run.map, run.name, Now()) end
    Changed()
end

local function LastBossAt(run)
    local b = run.bosses[#run.bosses]
    return b and run.start + b[2] or run.start
end

local function Finish(run, id, quiet)
    run.finish, run.finishBy = Now(), id
    if quiet then return end
    local time = ns.Duration(run)
    local old = ns.Stats(run.key, run).best
    local note = ""
    if old and time < old then
        note = (" |cff33ff33New best, %s faster!|r"):format(ns.Clock(old - time))
    elseif old then
        note = (" |cffaaaaaa(best %s)|r"):format(ns.Clock(old))
    end
    Print(("%s done in |cffffffff%s|r.%s"):format(ns.RunName(run), ns.Clock(time), note))
end

---------------------------------------------------------------------------
-- Wings
---------------------------------------------------------------------------
-- The wings share one map, so nothing certain tells them apart until a boss dies.
-- Without a default wing, borrow OneForAll's guess.
local function WingFromOneForAll(map)
    local runs = type(OneForAllCharDB) == "table" and OneForAllCharDB.runs
    local r = type(runs) == "table" and runs[1]
    if type(r) ~= "table" or not r.open then return end
    for _, key in ipairs(ns.WINGS[map]) do
        if r.key == key then return key end
    end
end

function ns.DefaultWing(map)
    return db.defaultWing[map] or ns.DEFAULT_WING[map] or "auto"
end

local function CheckWing(run)
    if not ns.WINGS[run.map] or run.wingPicked or #run.bosses > 0 or run.finish then return end
    local key = ns.DefaultWing(run.map)
    if key == "auto" then key = WingFromOneForAll(run.map) end
    if key and key ~= run.key then
        run.key = key
        Changed()
    end
end

---------------------------------------------------------------------------
-- Bosses
---------------------------------------------------------------------------
local function IsFinal(id)
    if not id or db.notFinal[id] then return false end
    return db.final[id] or ns.FINAL[id] or ns.GUESS[id] or false
end

local function BossKilled(id, name)
    id, name = Plain(id), Plain(name)
    local run = Current()
    if not (run and inside and (id or name)) then return end

    for _, b in ipairs(run.bosses) do
        if (id and b[3] == id) or (name and b[1] == name) then
            -- Alive again after you came back in: somebody reset the instance
            if not (reentry and reentry > run.start + b[2]) then return end
            local entered = reentry
            run = SplitRun(run, entered)
            ns.LogEntry(run, entered)
            break
        end
    end

    local wing = id and ns.WING_OF[id]
    if wing and wing ~= run.key then
        if run.finish or #run.bosses > 0 then
            -- On to another wing of the same instance: a run of its own
            run = SplitRun(run, math.max(reentry or 0, run.finish or 0, LastBossAt(run)))
        end
        run.key = wing
    end

    run.bosses[#run.bosses + 1] = { name or ("Boss " .. id), Now() - run.start, id }
    if not run.finish then
        if IsFinal(id) then Finish(run, id) end
    elseif ns.GUESS[run.finishBy or 0] then
        Finish(run, run.finishBy)
    end
    Changed()
end

---------------------------------------------------------------------------
-- Entering and leaving
---------------------------------------------------------------------------
local function CheckInstance()
    local name, kind, _, _, _, _, _, map = GetInstanceInfo()
    local nowInside = IsInInstance() and (kind == "party" or kind == "raid") and map ~= nil
    local run = Current()

    if run and Now() - run.seen > RESUME then
        CloseRun(run)
        run = nil
    end
    if nowInside then
        if run and run.map ~= map then
            CloseRun(run)
            run = nil
        end
        local new = not run
        if new then
            inside = true
            run = StartRun(map, Plain(name) or "?", Now())
        elseif not inside then
            inside = true
            reentry = Now()
        end
        run.raid = kind == "raid" or nil
        if new then ns.LogEntry(run, run.start) end
        run.seen = Now()
        CheckWing(run)
    else
        inside = false
    end
    Changed()
end

local resetPattern = "^" .. (INSTANCE_RESET_SUCCESS or "%s has been reset.")
    :gsub("([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1"):gsub("%%s", ".+") .. "$"

local function CheckReset(msg)
    msg = Plain(msg)
    local run = Current()
    if inside or not run or type(msg) ~= "string" or not msg:find(resetPattern) then return end
    if msg:find(run.name, 1, true) then
        CloseRun(run)
        Changed()
    end
end

---------------------------------------------------------------------------
-- One-time import of OneForAll's run log. Its clock starts at the first kill,
-- so boss times are moved back to when you zoned in.
---------------------------------------------------------------------------
local function ImportOneForAll()
    if chardb.imported then return end
    local log = type(OneForAllCharDB) == "table" and OneForAllCharDB.runs
    if type(log) ~= "table" then return end
    local n = 0
    for _, r in ipairs(log) do
        local info = type(r) == "table" and ns.ONEFORALL[r.key]
        local stop = info and (r.t1 or r.last)
        if info and r.t0 and stop and not r.open then
            local offset = math.max(0, (r.ts or r.t0) - r.t0)
            db.lastID = (db.lastID or 0) + 1
            local run = {
                id = db.lastID, char = UnitName("player"), key = info[1], map = tonumber(info[1]),
                name = ns.NAMES[info[1]], start = r.t0, seen = math.max(r.t0, stop), bosses = {}, imported = true,
            }
            for boss, sec in pairs(type(r.kills) == "table" and r.kills or {}) do
                if type(sec) == "number" then
                    run.bosses[#run.bosses + 1] = { boss, offset + sec }
                    if boss == info[2] then run.finish = r.t0 + offset + sec end
                end
            end
            table.sort(run.bosses, function(a, b) return a[2] < b[2] end)
            if run.finish or #run.bosses > 0 or run.seen - run.start >= MIN_RUN then
                db.runs[#db.runs + 1] = run
                n = n + 1
            end
        end
    end
    chardb.imported = true
    table.sort(db.runs, function(a, b)
        if a.start ~= b.start then return a.start > b.start end
        return a.id > b.id
    end)
    if n > 0 then Print(("added %d earlier runs from OneForAll's log. Type /itimer to see them."):format(n)) end
end

---------------------------------------------------------------------------
-- Menu (right-click on the Titan plugin or the box)
---------------------------------------------------------------------------
function ns.ShowMenu(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        Print("menu not available on this client, see /itimer help")
        return
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("InstanceTimer")
        root:CreateButton("Summary", function() ns.OpenPage("summary") end)
        root:CreateButton("Run history", function() ns.OpenPage("runs") end)
        root:CreateButton("Lockouts and weekly", function() ns.OpenPage("lockouts") end)
        if ns.HasMinimapButton() then
            root:CreateCheckbox("Show the minimap button", function() return not db.minimap.hide end, function()
                ns.ShowMinimapButton(db.minimap.hide)
            end)
        end
        root:CreateCheckbox("Show the floating timer", function() return not db.hideBox end, function()
            db.hideBox = not db.hideBox
            ns.UpdateDisplay()
        end)
        root:CreateCheckbox("Lock the floating timer", function() return db.locked end, function()
            db.locked = not db.locked
        end)
        root:CreateCheckbox("Show gold when the run is done", function() return not db.hideGold end, function()
            db.hideGold = not db.hideGold
            ns.UpdateDisplay()
        end)
        root:CreateCheckbox("Show the hourly limit", function() return not db.hideLimit end, function()
            db.hideLimit = not db.hideLimit
            ns.UpdateDisplay()
        end)
        if ns.HasLinked() then
            root:CreateCheckbox("Show other accounts", function() return not db.hideOthers end, function()
                db.hideOthers = not db.hideOthers or nil
                ns.LinkRuns()
            end)
        end
        if ns.CanDisenchant() then
            root:CreateCheckbox("I disenchant soulbound items", function() return chardb.disenchant end, function()
                chardb.disenchant = not chardb.disenchant
                ns.ForgetPrices()
                Changed()
            end)
        end

        local run = Current()
        if not (run and inside) then return end
        root:CreateDivider()
        root:CreateTitle(ns.RunName(run))
        if run.finish then
            local by = run.finishBy
            root:CreateButton(by and "Keep timing (that wasn't the last boss)" or "Keep timing", function()
                if by then
                    db.notFinal[by] = true
                    db.final[by] = nil
                end
                run.finish, run.finishBy = nil, nil
                Changed()
            end)
        else
            root:CreateButton("Finish this run now", function()
                Finish(run)
                Changed()
            end)
            local last = run.bosses[#run.bosses]
            if last and last[3] then
                root:CreateButton(("Always finish at %s"):format(last[1]), function()
                    db.final[last[3]] = true
                    db.notFinal[last[3]] = nil
                    Finish(run, last[3], true)
                    run.finish = run.start + last[2]
                    Print(("%s now stops the clock."):format(last[1]))
                    Changed()
                end)
            end
        end
        root:CreateButton("Start a new run from now", function()
            SplitRun(run, Now())
            Changed()
        end)
        if ns.WINGS[run.map] then
            local sub = root:CreateButton("Wing (this run)")
            for _, key in ipairs(ns.WINGS[run.map]) do
                sub:CreateRadio(ns.NAMES[key], function() return run.key == key end, function()
                    run.key, run.wingPicked = key, true
                    Changed()
                end)
            end
            local def = root:CreateButton("Default wing")
            local function Option(key, label)
                def:CreateRadio(label, function() return ns.DefaultWing(run.map) == key end, function()
                    db.defaultWing[run.map] = key
                    CheckWing(run)
                end)
            end
            for _, key in ipairs(ns.WINGS[run.map]) do Option(key, ns.NAMES[key]) end
            Option("auto", "OneForAll's guess")
        end
    end)
end

-- Correct the wing of a run in the history
function ns.SetWing(run, key)
    run.key, run.wingPicked = key, true
    Changed()
end

---------------------------------------------------------------------------
-- Tooltip
---------------------------------------------------------------------------
function ns.AddRunToTooltip(tt, run)
    local status = run.finish and "|cff33ff33cleared|r"
        or (inside and run.id == chardb.current and not run.account and "|cffffd100running|r" or "|cffaaaaaaleft|r")
    tt:AddDoubleLine(ns.RunName(run), ns.Clock(ns.Duration(run)) .. "  " .. status, 1, 0.82, 0, 1, 1, 1)
    for _, b in ipairs(run.bosses) do
        tt:AddDoubleLine(b[1], ns.Clock(b[2]), 0.8, 0.8, 0.8, 1, 1, 1)
    end
    ns.AddGoldToTooltip(tt, run)
end

local function FillTooltip(tt)
    local run = Current()
    if run then
        ns.AddRunToTooltip(tt, run)
        local s = ns.Stats(run.key, run)
        if s.best then
            tt:AddLine(" ")
            tt:AddDoubleLine("Best", ns.Clock(s.best), 0.2, 1, 0.2, 0.2, 1, 0.2)
            tt:AddDoubleLine(("Average of %d"):format(s.clears), ns.Clock(s.average), 0.8, 0.8, 0.8, 1, 1, 1)
        end
    else
        tt:AddLine("InstanceTimer")
        tt:AddLine("Not in an instance", 0.6, 0.6, 0.6)
    end
    ns.AddLimitsToTooltip(tt)
    ns.AddLockoutsToTooltip(tt)
    tt:AddLine(" ")
    tt:AddLine("|cffaaaaaaLeft-click: summary, runs and lockouts|r")
    tt:AddLine("|cffaaaaaaRight-click: options|r")
end

local function OnClick(self, button)
    GameTooltip:Hide()
    if button == "RightButton" then ns.ShowMenu(self) else ns.ToggleWindow() end
end

---------------------------------------------------------------------------
-- Titan Panel / LibDataBroker plugin
---------------------------------------------------------------------------
local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
local broker = LDB and LDB:NewDataObject("InstanceTimer", {
    type = "data source",
    label = "Instance",
    text = "--",
    icon = "Interface\\Icons\\INV_Misc_PocketWatch_02",
    OnTooltipShow = FillTooltip,
    OnClick = OnClick,
})

---------------------------------------------------------------------------
-- Minimap button: the same tooltip and clicks as the Titan plugin
---------------------------------------------------------------------------
local icons = broker and LibStub("LibDBIcon-1.0", true)
function ns.HasMinimapButton() return icons ~= nil end

function ns.ShowMinimapButton(show)
    if not icons then return end
    db.minimap.hide = not show
    if show then icons:Show("InstanceTimer") else icons:Hide("InstanceTimer") end
end

---------------------------------------------------------------------------
-- Floating timer
---------------------------------------------------------------------------
local box = CreateFrame("Button", "InstanceTimerBox", UIParent, "BackdropTemplate")
box:SetSize(150, 40)
box:SetPoint("TOP", UIParent, "TOP", 0, -160)
box:SetFrameStrata("LOW")
box:SetClampedToScreen(true)
box:SetMovable(true)
box:RegisterForDrag("LeftButton")
box:RegisterForClicks("LeftButtonUp", "RightButtonUp")
box:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
box:SetBackdropColor(0.04, 0.05, 0.06, 0.75)
box:SetBackdropBorderColor(0, 0, 0, 1)
box:Hide()

local boxName = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
boxName:SetPoint("TOPLEFT", 6, -5)
boxName:SetPoint("TOPRIGHT", -6, -5)
boxName:SetWordWrap(false)
boxName:SetTextColor(0.75, 0.75, 0.75)
local boxTime = box:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
boxTime:SetPoint("BOTTOM", 0, 4)

box:SetScript("OnDragStart", function(self)
    if not db.locked then self:StartMoving() end
end)
box:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relPoint, x, y = self:GetPoint()
    db.box = { point, relPoint, x, y }
end)
box:SetScript("OnClick", OnClick)
box:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    FillTooltip(GameTooltip)
    GameTooltip:Show()
end)
box:SetScript("OnLeave", function() GameTooltip:Hide() end)

local function PlaceBox()
    box:ClearAllPoints()
    if db.box then
        box:SetPoint(db.box[1], UIParent, db.box[2], db.box[3], db.box[4])
    else
        box:SetPoint("TOP", UIParent, "TOP", 0, -160)
    end
end

function ns.UpdateDisplay()
    if not db then return end
    local run = Current()
    local text = "--"
    if run then
        local color = run.finish and "|cff33ff33" or (inside and "|cffffffff" or "|cffaaaaaa")
        text = color .. ns.Clock(ns.Duration(run)) .. "|r"
        -- Only once the run is done; until then it's in the tooltip
        local g = run.finish and not db.hideGold and ns.Gold(run)
        if g then text = text .. "  " .. ns.Money(g.total, true) end
        boxName:SetText(ns.RunName(run))
        boxTime:SetText(text)
    end
    local limit = not (inside and run and run.raid) and ns.LimitText() -- raids have no hourly limit
    if limit then text = run and text .. "  " .. limit or limit end
    if broker and broker.text ~= text then broker.text = text end
    box:SetShown(run ~= nil and inside and not db.hideBox)
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA",
    "ENCOUNTER_END", "BOSS_KILL", "CHAT_MSG_SYSTEM" }) do ev:RegisterEvent(e) end

ev:SetScript("OnEvent", function(_, event, a1, a2, _, _, a5)
    if event == "ADDON_LOADED" then
        if a1 ~= ADDON then return end
        InstanceTimerDB = InstanceTimerDB or {}
        InstanceTimerCharDB = InstanceTimerCharDB or {}
        db, chardb = InstanceTimerDB, InstanceTimerCharDB
        ns.db, ns.chardb = db, chardb
        db.runs = db.runs or {}
        db.final = db.final or {}       -- bosses you chose to stop the clock
        db.defaultWing = db.defaultWing or {} -- map ID -> wing key or "auto"
        db.chars = db.chars or {}       -- see Lockouts.lua
        db.minimap = db.minimap or {}   -- hide, minimapPos
        if icons then icons:Register("InstanceTimer", broker, db.minimap) end
        ns.StartLimit()
        db.notFinal = db.notFinal or {} -- bosses you said aren't the last one
        PlaceBox()
    elseif not db then
        return
    elseif event == "PLAYER_LOGIN" then
        ImportOneForAll()
        ns.ImportLoot()
        ns.FixCoins()
    elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
        CheckInstance()
    elseif event == "ENCOUNTER_END" then
        local success = Plain(a5)
        if success == 1 or success == true then BossKilled(a1, a2) end
    elseif event == "BOSS_KILL" then
        BossKilled(a1, a2)
    elseif event == "CHAT_MSG_SYSTEM" then
        CheckReset(a1)
    end
end)

C_Timer.NewTicker(1, function()
    if not db then return end
    local run = Current()
    ns.TickLimit(inside and run)
    ns.TickSummary()
    if not run then
        ns.UpdateDisplay()
        return
    end
    if inside then
        run.seen = Now()
        CheckWing(run)
    elseif Now() - run.seen > RESUME then
        CloseRun(run)
        Changed()
        return
    end
    ns.UpdateDisplay()
end)

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------
SLASH_INSTANCETIMER1 = "/itimer"
SLASH_INSTANCETIMER2 = "/instancetimer"
SlashCmdList.INSTANCETIMER = function(msg)
    msg = strlower(strtrim(msg or ""))
    if msg == "" then
        ns.ToggleWindow()
    elseif msg == "runs" then
        ns.OpenPage("runs")
    elseif msg == "lockouts" or msg == "weekly" then
        ns.OpenPage("lockouts")
    elseif msg == "minimap" then
        ns.ShowMinimapButton(db.minimap.hide)
        Print(db.minimap.hide and "minimap button hidden" or "minimap button shown")
    elseif msg == "show" or msg == "hide" then
        db.hideBox = msg == "hide" or nil
        ns.UpdateDisplay()
        Print(msg == "hide" and "floating timer off, the Titan plugin keeps running" or "floating timer on (shown inside instances)")
    elseif msg == "lock" or msg == "unlock" then
        db.locked = msg == "lock" or nil
        Print("floating timer " .. msg .. "ed")
    elseif msg == "reset" then
        db.box = nil
        PlaceBox()
        Print("floating timer moved back to the top of the screen")
    else
        Print("/itimer (summary) | runs | lockouts | minimap | show | hide | lock | unlock | reset")
    end
end
