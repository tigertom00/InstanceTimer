-- The window. It opens at a summary, with buttons to the run history (instances on
-- the left, the chosen one's runs on the right) and to the page in Lockouts.lua.
local _, ns = ...

local ROW = 20
local ACCENT = { 0.05, 0.82, 0.62 }
local WHITE = "Interface\\Buttons\\WHITE8X8"

local win, runsPage
local pages, tabs = {}, {}
local RefreshSummaryPage
local instances, runs, title, summary, goldLine
local selected -- key of the chosen instance, nil = all
local sortBy = "date" -- or "time", "gold"

local function Text(parent, font, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end
ns.Text = Text

---------------------------------------------------------------------------
-- A scrolling list that reuses its visible rows
---------------------------------------------------------------------------
local function CreateList(parent, count, columns, paint)
    local list = CreateFrame("Frame", nil, parent)
    list.items, list.offset, list.rows = {}, 0, {}
    list:EnableMouseWheel(true)

    local bar = CreateFrame("Slider", nil, list)
    bar:SetPoint("TOPRIGHT")
    bar:SetPoint("BOTTOMRIGHT")
    bar:SetWidth(8)
    bar:SetOrientation("VERTICAL")
    bar:SetThumbTexture(WHITE)
    bar:GetThumbTexture():SetSize(8, 36)
    bar:GetThumbTexture():SetVertexColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.8)
    local track = bar:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints()
    track:SetColorTexture(1, 1, 1, 0.05)
    bar:SetMinMaxValues(0, 0)
    bar:SetValueStep(1)
    bar:SetObeyStepOnDrag(true)
    bar:SetValue(0)

    for i = 1, count do
        local row = CreateFrame("Button", nil, list)
        row:SetHeight(ROW)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW)
        row:SetPoint("RIGHT", bar, "LEFT", -4, 0)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row.back = row:CreateTexture(nil, "BACKGROUND")
        row.back:SetAllPoints()
        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.08)
        row.cells = {}
        for c, col in ipairs(columns) do
            local fs = Text(row, nil, col.justify)
            fs:SetPoint("LEFT", col.x, 0)
            fs:SetWidth(col.w)
            row.cells[c] = fs
        end
        list.rows[i] = row
    end

    function list:Paint()
        for i, row in ipairs(self.rows) do
            local item = self.items[i + self.offset]
            row.item = item
            row:SetShown(item ~= nil)
            if item then
                row.back:SetColorTexture(1, 1, 1, (i + self.offset) % 2 == 0 and 0.03 or 0)
                paint(row, item)
            end
        end
    end

    function list:SetItems(items)
        self.items = items
        local max = math.max(0, #items - count)
        self.offset = math.min(self.offset, max)
        bar:SetMinMaxValues(0, max)
        bar:SetValue(self.offset)
        bar:SetShown(max > 0)
        self:Paint()
    end

    function list:Top()
        self.offset = 0
        bar:SetValue(0)
    end

    bar:SetScript("OnValueChanged", function(_, value)
        value = math.floor(value + 0.5)
        if value == list.offset then return end
        list.offset = value
        list:Paint()
    end)
    list:SetScript("OnMouseWheel", function(_, delta) bar:SetValue(list.offset - delta * 3) end)
    return list
end
ns.CreateList = CreateList

---------------------------------------------------------------------------
-- Contents
---------------------------------------------------------------------------
local function Average(s)
    if not s.average then return "-" end
    return s.clears > 0 and ns.Clock(s.average) or "|cff888888" .. ns.Clock(s.average) .. "|r"
end

local function InstanceItems()
    local seen, items, all = {}, {}, ns.AllRuns()
    for _, run in ipairs(all) do
        if not seen[run.key] then
            seen[run.key] = true
            items[#items + 1] = { key = run.key, name = ns.RunName(run), stats = ns.Stats(run.key, nil, true) }
        end
    end
    table.sort(items, function(a, b) return a.name < b.name end)
    table.insert(items, 1, { name = "All instances", stats = { runs = #all } })
    return items
end

local function RunItems()
    local items = {}
    for _, run in ipairs(ns.AllRuns()) do
        if not selected or run.key == selected then items[#items + 1] = run end
    end
    if sortBy == "gold" then
        local gold = {}
        for _, run in ipairs(items) do
            local g = ns.Gold(run)
            gold[run] = g and g.total or -1
        end
        table.sort(items, function(a, b)
            if gold[a] ~= gold[b] then return gold[a] > gold[b] end
            return a.id > b.id
        end)
    elseif sortBy == "time" then
        -- Cleared runs first, fastest at the top
        table.sort(items, function(a, b)
            if (a.finish ~= nil) ~= (b.finish ~= nil) then return a.finish ~= nil end
            local da, db_ = ns.Duration(a), ns.Duration(b)
            if da ~= db_ then return da < db_ end
            return a.id > b.id
        end)
    elseif #ns.linkedRuns > 0 then
        table.sort(items, function(a, b)
            if a.start ~= b.start then return a.start > b.start end
            return a.id > b.id
        end)
    end
    return items
end

local best = {}
function ns.RefreshHistory()
    if not (win and win:IsShown()) then return end
    if pages.summary:IsShown() then
        RefreshSummaryPage()
        return
    elseif pages.lockouts:IsShown() then
        ns.RefreshLockouts()
        return
    end
    local items = InstanceItems()
    wipe(best)
    local name, stats = "All instances", nil
    for _, item in ipairs(items) do
        if item.key then best[item.key] = item.stats.best end
        if item.key and item.key == selected then name, stats = item.name, item.stats end
    end
    if selected and not stats then selected = nil end
    instances:SetItems(items)

    local list = RunItems()
    runs:SetItems(list)
    title:SetText(name)
    local total, gold, goldRuns, goldTime = 0, 0, 0, 0
    for _, run in ipairs(list) do
        local d, g = ns.Duration(run), ns.Gold(run)
        total = total + d
        if g then
            gold, goldRuns = gold + g.total, goldRuns + 1
            goldTime = goldTime + math.max(run.seen - run.start, d)
        end
    end
    local line = ("%d runs, %s in total"):format(#list, ns.Clock(total))
    if stats then
        line = ("%d runs, %d cleared"):format(stats.runs, stats.clears)
        if stats.best then line = line .. (", best |cff33ff33%s|r"):format(ns.Clock(stats.best)) end
        line = line .. ", average " .. Average(stats)
    end
    summary:SetText(line)
    if goldRuns > 0 then
        goldLine:SetText(("%s in total, %s per run, %s per hour inside"):format(
            ns.Money(gold, true), ns.Money(gold / goldRuns), ns.Money(goldTime > 0 and gold * 3600 / goldTime or 0)))
    else
        goldLine:SetText("No loot recorded")
    end
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local function Header(parent, x, w, label, justify, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, 16)
    b:SetPoint("TOPLEFT", x, -90)
    local fs = Text(b, "GameFontNormalSmall", justify)
    fs:SetAllPoints()
    fs:SetText(label)
    if onClick then
        b:SetScript("OnClick", onClick)
        b:SetScript("OnEnter", function() fs:SetTextColor(1, 1, 1) end)
        b:SetScript("OnLeave", function() fs:SetTextColor(1, 0.82, 0) end)
    end
end
ns.Header = Header

-- page: "summary", "runs" or "lockouts"
local function ShowPage(page)
    for name, frame in pairs(pages) do frame:SetShown(name == page) end
    for name, tab in pairs(tabs) do
        local on = name == page
        tab.back:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], on and 0.35 or 0.1)
        tab.text:SetTextColor(1, 1, 1, on and 1 or 0.75)
    end
    if page ~= "runs" then ns.RequestLockouts() end
    ns.RefreshHistory()
end

-- A button that opens a page
local function PageButton(parent, w, h, label, page)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, h)
    b.back = b:CreateTexture(nil, "BACKGROUND")
    b.back:SetAllPoints()
    b.back:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.2)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.1)
    b.text = Text(b, "GameFontHighlight", "CENTER")
    b.text:SetAllPoints()
    b.text:SetText(label)
    b:SetScript("OnClick", function() ShowPage(page) end)
    return b
end

---------------------------------------------------------------------------
-- The summary page: this character's runs on the left, weekly and raids on the right
---------------------------------------------------------------------------
local function RunLine(run)
    local time = ns.Clock(ns.Duration(run))
    return { ns.RunName(run), run.finish and "|cff33ff33" .. time .. "|r" or "|cffaaaaaa" .. time .. "|r" }
end

local function SummaryItems()
    local items = {}
    local function Add(left, right, heading)
        items[#items + 1] = { left, right, heading = heading }
    end
    local run = ns.RunInside()
    if run then
        Add("|cffffd100This run|r", nil, true)
        items[#items + 1] = RunLine(run)
        local g = ns.Gold(run)
        if g then Add("Estimated gold", ns.Money(g.total, true)) end
        Add("")
    end

    local char, today = UnitName("player"), date("%d.%m.%y", GetServerTime())
    local n, cleared, gold, latest = 0, 0, 0, {}
    for _, r in ipairs(ns.db.runs) do
        if r.char == char and r ~= run then
            if #latest < 5 then latest[#latest + 1] = r end
        end
        if r.char == char and date("%d.%m.%y", r.start) == today then
            n = n + 1
            if r.finish then cleared = cleared + 1 end
            local g = ns.Gold(r)
            if g then gold = gold + g.total end
        end
    end
    Add("|cffffd100Today|r", nil, true)
    Add("Runs", ("%d, %d cleared"):format(n, cleared))
    Add("Estimated gold", ns.Money(gold, true))
    Add("")

    local limits = ns.Limits()
    if #limits > 0 then
        Add("|cffffd100Entered in the past hour|r", nil, true)
        for _, l in ipairs(limits) do Add(l.name, ns.LimitLine(l)) end
        Add("")
    end

    Add("|cffffd100Latest runs|r", nil, true)
    if #latest == 0 then Add("|cff888888None yet|r") end
    for _, r in ipairs(latest) do items[#items + 1] = RunLine(r) end
    return items
end

local summaryRuns, summaryLocks
function RefreshSummaryPage()
    summaryRuns:SetItems(SummaryItems())
    summaryLocks:SetItems(ns.LockoutSummary())
end

local function BuildSummary(page)
    local function Paint(row, item)
        for i = 1, 2 do row.cells[i]:SetText(item[i] or "") end
        if item.heading then row.back:SetColorTexture(1, 1, 1, 0.08) end
    end
    summaryRuns = CreateList(page, 18, { { x = 4, w = 260 }, { x = 268, w = 122, justify = "RIGHT" } }, Paint)
    summaryRuns:SetPoint("TOPLEFT", 14, -52)
    summaryRuns:SetSize(406, 18 * ROW)
    summaryLocks = CreateList(page, 18, { { x = 4, w = 320 }, { x = 328, w = 124, justify = "RIGHT" } }, Paint)
    summaryLocks:SetPoint("TOPLEFT", 436, -52)
    summaryLocks:SetSize(470, 18 * ROW)
    PageButton(page, 406, 28, "All instance runs", "runs"):SetPoint("TOPLEFT", 14, -430)
    PageButton(page, 470, 28, "All lockouts and weekly", "lockouts"):SetPoint("TOPLEFT", 436, -430)
end

-- Every second: the times on the summary page
function ns.TickSummary()
    if win and pages.summary:IsVisible() then RefreshSummaryPage() end
end

local function Build()
    win = CreateFrame("Frame", "InstanceTimerHistory", UIParent, "BackdropTemplate")
    win:SetSize(920, 484)
    win:SetPoint("CENTER")
    win:SetFrameStrata("HIGH")
    win:SetToplevel(true)
    win:SetClampedToScreen(true)
    win:SetMovable(true)
    win:EnableMouse(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving)
    win:SetScript("OnDragStop", win.StopMovingOrSizing)
    win:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    win:SetBackdropColor(0.04, 0.05, 0.06, 0.95)
    win:SetBackdropBorderColor(0, 0, 0, 1)
    win:Hide()
    table.insert(UISpecialFrames, "InstanceTimerHistory") -- Escape closes it

    local x = 14
    for _, info in ipairs({ { "summary", "Summary", 90 }, { "runs", "Instance runs", 120 },
        { "lockouts", "Lockouts and weekly", 160 } }) do
        local name, label, width = info[1], info[2], info[3]
        pages[name] = CreateFrame("Frame", nil, win)
        pages[name]:SetAllPoints()
        pages[name]:Hide()
        tabs[name] = PageButton(win, width, 24, label, name)
        tabs[name]:SetPoint("TOPLEFT", x, -10)
        x = x + width + 6
    end
    runsPage = pages.runs
    BuildSummary(pages.summary)
    ns.BuildLockouts(pages.lockouts)

    local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)

    local line = win:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(1, 1, 1, 0.1)
    line:SetPoint("TOPLEFT", 426, -44)
    line:SetPoint("BOTTOMLEFT", 426, 14)
    line:SetWidth(1)

    -- Left: instances
    Header(runsPage, 18, 170, "Instance")
    Header(runsPage, 190, 34, "Runs", "RIGHT")
    Header(runsPage, 228, 56, "Best", "RIGHT")
    Header(runsPage, 288, 56, "Average", "RIGHT")
    Header(runsPage, 348, 56, "Gold/run", "RIGHT")
    instances = CreateList(runsPage, 18, {
        { x = 4, w = 172 }, { x = 176, w = 34, justify = "RIGHT" },
        { x = 214, w = 56, justify = "RIGHT" }, { x = 274, w = 56, justify = "RIGHT" },
        { x = 334, w = 56, justify = "RIGHT" },
    }, function(row, item)
        local s = item.stats
        row.cells[1]:SetText(item.name)
        row.cells[2]:SetText(s.runs)
        row.cells[3]:SetText(s.best and "|cff33ff33" .. ns.Clock(s.best) .. "|r" or (item.key and "-" or ""))
        row.cells[4]:SetText(item.key and Average(s) or "")
        row.cells[5]:SetText(item.key and (s.goldRuns > 0 and ns.Money(s.gold / s.goldRuns, true) or "-") or "")
        if item.key == selected then
            row.back:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.25)
        end
    end)
    instances:SetPoint("TOPLEFT", 14, -108)
    instances:SetSize(406, 18 * ROW)
    for _, row in ipairs(instances.rows) do
        row:SetScript("OnClick", function(self)
            selected = self.item.key
            runs:Top()
            ns.RefreshHistory()
        end)
        row:SetScript("OnEnter", function(self)
            local s = self.item.stats
            if not (self.item.key and s.clears == 0) then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(self.item.name)
            GameTooltip:AddLine("Never cleared to the last boss, so the average is the time spent inside.", 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end

    -- Right: runs
    title = Text(runsPage, "GameFontNormal")
    title:SetPoint("TOPLEFT", 440, -44)
    summary = Text(runsPage)
    summary:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
    goldLine = Text(runsPage)
    goldLine:SetPoint("TOPLEFT", summary, "BOTTOMLEFT", 0, -3)
    local function SortBy(column)
        return function()
            sortBy = column
            runs:Top()
            ns.RefreshHistory()
        end
    end
    Header(runsPage, 440, 92, "Date", "LEFT", SortBy("date"))
    Header(runsPage, 534, 150, "Instance")
    Header(runsPage, 686, 76, "Character")
    Header(runsPage, 764, 62, "Time", "RIGHT", SortBy("time"))
    Header(runsPage, 830, 58, "Gold", "RIGHT", SortBy("gold"))
    runs = CreateList(runsPage, 18, {
        { x = 4, w = 92 }, { x = 98, w = 150 }, { x = 250, w = 76 }, { x = 328, w = 62, justify = "RIGHT" },
        { x = 394, w = 58, justify = "RIGHT" },
    }, function(row, run)
        row.cells[1]:SetText(date("%d.%m.%y  %H:%M", run.start))
        row.cells[2]:SetText(ns.RunName(run))
        row.cells[3]:SetText(run.char or "")
        local time = ns.Clock(ns.Duration(run))
        if not run.finish then
            time = "|cff888888" .. time .. "|r"
        elseif run.finish - run.start == best[run.key] then
            time = "|cff33ff33" .. time .. "|r"
        end
        row.cells[4]:SetText(time)
        local g = ns.Gold(run)
        row.cells[5]:SetText(g and ns.Money(g.total, true) or "-")
    end)
    runs:SetPoint("TOPLEFT", 436, -108)
    runs:SetSize(470, 18 * ROW)
    for _, row in ipairs(runs.rows) do
        row:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            ns.AddRunToTooltip(GameTooltip, self.item)
            if self.item.imported then GameTooltip:AddLine("From OneForAll's log", 0.5, 0.5, 0.5) end
            GameTooltip:AddLine(" ")
            if self.item.account then
                GameTooltip:AddLine("From your other account " .. self.item.account, 0.67, 0.67, 0.67)
            else
                GameTooltip:AddLine("|cffaaaaaaRight-click: change wing or delete|r")
            end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row:SetScript("OnClick", function(self, button)
            if button ~= "RightButton" or not MenuUtil or self.item.account then return end
            local run = self.item
            GameTooltip:Hide()
            MenuUtil.CreateContextMenu(self, function(_, root)
                root:CreateTitle(("%s, %s"):format(ns.RunName(run), ns.Clock(ns.Duration(run))))
                local map = ns.WING_MAP[run.key] or run.map
                if ns.WINGS[map] then
                    local sub = root:CreateButton("Change wing")
                    for _, key in ipairs(ns.WINGS[map]) do
                        sub:CreateRadio(ns.NAMES[key], function() return run.key == key end,
                            function() ns.SetWing(run, key) end)
                    end
                end
                root:CreateButton("Delete this run", function() ns.DeleteRun(run) end)
            end)
        end)
    end

    local hint = Text(runsPage, "GameFontDisableSmall", "RIGHT")
    hint:SetPoint("TOPRIGHT", -36, -16)
    hint:SetText("Green = best, grey = left before the last boss. Click Date, Time or Gold to sort.")

end

function ns.HistoryShown() return win and win:IsShown() end
-- A lockout or the weekly quest changed
function ns.LockoutsChanged()
    if win and not pages.runs:IsVisible() then ns.RefreshHistory() end
end

-- Left-click: always starts at the summary
function ns.ToggleWindow()
    if win and win:IsShown() then win:Hide() else ns.OpenPage("summary") end
end

function ns.OpenPage(page)
    if not win then Build() end
    if not win:IsShown() then ns.ForgetPrices() end
    win:Show()
    ShowPage(page)
end
