-- The run history window: instances on the left, the chosen one's runs on the right
local _, ns = ...

local ROW = 20
local ACCENT = { 0.05, 0.82, 0.62 }
local WHITE = "Interface\\Buttons\\WHITE8X8"

local win, instances, runs, title, summary, goldLine
local selected -- key of the chosen instance, nil = all
local sortBy = "date" -- or "time", "gold"

local function Text(parent, font, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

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

---------------------------------------------------------------------------
-- Contents
---------------------------------------------------------------------------
local function Average(s)
    if not s.average then return "-" end
    return s.clears > 0 and ns.Clock(s.average) or "|cff888888" .. ns.Clock(s.average) .. "|r"
end

local function InstanceItems()
    local seen, items = {}, {}
    for _, run in ipairs(ns.db.runs) do
        if not seen[run.key] then
            seen[run.key] = true
            items[#items + 1] = { key = run.key, name = ns.RunName(run), stats = ns.Stats(run.key, nil, true) }
        end
    end
    table.sort(items, function(a, b) return a.name < b.name end)
    table.insert(items, 1, { name = "All instances", stats = { runs = #ns.db.runs } })
    return items
end

local function RunItems()
    local items = {}
    for _, run in ipairs(ns.db.runs) do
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
    end
    return items
end

local best = {}
function ns.RefreshHistory()
    if not (win and win:IsShown()) then return end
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

    local heading = Text(win, "GameFontNormalLarge")
    heading:SetPoint("TOPLEFT", 14, -12)
    heading:SetText("Instance runs")
    heading:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])

    local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)

    local line = win:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(1, 1, 1, 0.1)
    line:SetPoint("TOPLEFT", 426, -44)
    line:SetPoint("BOTTOMLEFT", 426, 14)
    line:SetWidth(1)

    -- Left: instances
    Header(win, 18, 170, "Instance")
    Header(win, 190, 34, "Runs", "RIGHT")
    Header(win, 228, 56, "Best", "RIGHT")
    Header(win, 288, 56, "Average", "RIGHT")
    Header(win, 348, 56, "Gold/run", "RIGHT")
    instances = CreateList(win, 18, {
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
    title = Text(win, "GameFontNormal")
    title:SetPoint("TOPLEFT", 440, -44)
    summary = Text(win)
    summary:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
    goldLine = Text(win)
    goldLine:SetPoint("TOPLEFT", summary, "BOTTOMLEFT", 0, -3)
    local function SortBy(column)
        return function()
            sortBy = column
            runs:Top()
            ns.RefreshHistory()
        end
    end
    Header(win, 440, 92, "Date", "LEFT", SortBy("date"))
    Header(win, 534, 150, "Instance")
    Header(win, 686, 76, "Character")
    Header(win, 764, 62, "Time", "RIGHT", SortBy("time"))
    Header(win, 830, 58, "Gold", "RIGHT", SortBy("gold"))
    runs = CreateList(win, 18, {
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
            GameTooltip:AddLine("|cffaaaaaaRight-click: change wing or delete|r")
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        row:SetScript("OnClick", function(self, button)
            if button ~= "RightButton" or not MenuUtil then return end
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

    local hint = Text(win, "GameFontDisableSmall", "RIGHT")
    hint:SetPoint("TOPRIGHT", -36, -16)
    hint:SetText("Green = best, grey = left before the last boss. Click Date, Time or Gold to sort.")

    win:SetScript("OnShow", ns.RefreshHistory)
end

function ns.HistoryShown() return win and win:IsShown() end

function ns.ToggleHistory()
    if not win then Build() end
    if not win:IsShown() then ns.ForgetPrices() end
    win:SetShown(not win:IsShown())
end
