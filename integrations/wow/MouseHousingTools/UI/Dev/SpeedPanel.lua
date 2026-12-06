local _, MHT = ...
local Panel = {}
Panel.__index = Panel
MHT.SpeedPanel = Panel

-- The speed fields are trial values that apply right away. Save speeds keeps them for dev mode.

local ROWS = {
    { part = "move", title = "Move", y = 88, unit = "Speed (u / s)", limits = { 0.1, 10 },
      sizes = { { "tiles", "Wall tiles", { 1, 20, integer = true } } },
      buttons = { "capture", "test", "shift" },
      hint = "Line up Large Wooden Wall Tiles and select an item at their start. Test moves it to the end." },
    { part = "turn", title = "Turn", y = 178, unit = "Speed (° / s)", limits = { 1, 720 },
      sizes = { { "turns", "Full turns", { 1, 20, integer = true } } },
      buttons = { "pile", "capture", "test", "shift" },
      hint = "Make the pile and click a copy. It should match the other copy after its full turns." },
    { part = "resize", title = "Resize", y = 268, unit = "Speed (size / s)", limits = { 0.01, 2 },
      sizes = { { "tiles", "Floor tiles", { 2, 6, integer = true } }, { "percent", "Size (%)", { 20, 200 } } },
      buttons = { "test", "shift" },
      hint = "Hover a Small Wooden Floor Tile at 100%. The copies line up beside it with no gaps." },
}
local BUTTONS = { pile = { "Pile of 2", 95 }, capture = { "Capture", 95 }, test = { "Test", 95 },
    shift = { "Test with Shift", 125 } }
local TESTS = { move = "TestMove", turn = "TestTurn", resize = "TestResize" }
local SAVED = { shipped = "Shipped speeds.", saved = "Saved speeds.",
    unsaved = "Not saved. These speeds last until /reload." }
local FRAME_EVERY = 0.5

function Panel.New(parent, test, start, finish)
    local self = setmetatable({ test = test, start = start, speeds = {}, inputs = {}, buttons = {}, captures = {},
        sinceFrame = FRAME_EVERY }, Panel)
    local UI = MHT.UI
    self.frame = CreateFrame("Frame", nil, parent)
    self.frame:SetAllPoints(parent)
    for _, row in ipairs(ROWS) do
        local part, y = row.part, row.y
        UI.Heading(self.frame, row.title, 18, y + 26, 85)
        local trial = test.trial[part]
        self.speeds[part] = {
            speed = UI.Number(self.frame, row.unit, 110, y, trial.speed,
                function(value) self:SetSpeed(part, "speed", value) end, row.limits),
            shift = UI.Number(self.frame, "With Shift (x)", 240, y, trial.shift,
                function(value) self:SetSpeed(part, "shift", value) end, { 1, 20 }),
        }
        for i, size in ipairs(row.sizes) do
            local key, settings = size[1], test.settings[part]
            self.inputs[#self.inputs + 1] = UI.Number(self.frame, size[2], 240 + i * 130, y, settings[key],
                function(value) settings[key] = value; self:Refresh() end, size[3])
        end
        local x = 18
        for _, id in ipairs(row.buttons) do
            local label, width = BUTTONS[id][1], BUTTONS[id][2]
            local button = UI.Button(self.frame, label, x, y + 54, width, function() self:Press(part, id) end)
            self.buttons[#self.buttons + 1] = button
            if id == "capture" then self.captures[part] = button end
            x = x + width + 8
        end
        UI.Muted(self.frame, row.hint, 470, y + 54, 320)
    end
    self.distance = UI.Muted(self.frame, "", 500, 114, 130)
    self.left = UI.Check(self.frame, "Move left", 640, 112, test.settings.move.left,
        function(checked) test.settings.move.left = checked or nil end)
    self.save = UI.Button(self.frame, "Save speeds", 18, 360, 120, function() test:SaveSpeeds() end)
    self.shipped = UI.Button(self.frame, "Shipped speeds", 146, 360, 130, function() test:UseShipped() end)
    self.finish = UI.Button(self.frame, "End", 284, 360, 95, finish)
    self.saved = UI.Muted(self.frame, "", 395, 368, 395)
    UI.Rule(self.frame, 400, 810)
    self.title = UI.Heading(self.frame, "", 18, 410, 774)
    self.lines = UI.Text(self.frame, "", 18, 432, 774)
    self.lines:SetHeight(102)
    self.frameText = UI.Muted(self.frame, "", 18, 538, 774)
    self:Refresh(false)
    return self
end

function Panel:SetSpeed(part, key, value)
    self.test:SetSpeed(part, key, value)
    self:Refresh()
end

function Panel:CommitEdits()
    for _, fields in pairs(self.speeds) do
        for _, edit in pairs(fields) do
            if edit:HasFocus() then edit:Commit(); edit:ClearFocus() end
        end
    end
    for _, edit in ipairs(self.inputs) do
        if edit:HasFocus() then edit:Commit(); edit:ClearFocus() end
    end
end

function Panel:Press(part, id)
    self:CommitEdits()
    if id == "capture" and self.test:Capturing(part) then
        self.test:StopCapture()
    elseif id == "pile" then
        self.start("PileTurn")
    elseif id == "capture" then
        self.start("Capture", part)
    else
        self.start(TESTS[part], id == "shift")
    end
end

function Panel:Refresh(blocked)
    if blocked ~= nil then self.blocked = blocked end
    blocked = self.blocked
    local test = self.test
    for part, fields in pairs(self.speeds) do
        for key, edit in pairs(fields) do
            if not edit:HasFocus() then edit:SetNumber(test.trial[part][key]) end
            edit:SetEnabled(not blocked)
        end
    end
    for _, edit in ipairs(self.inputs) do edit:SetEnabled(not blocked) end
    for _, button in ipairs(self.buttons) do button:SetEnabled(not blocked) end
    for part, button in pairs(self.captures) do
        local capturing = test:Capturing(part)
        button:SetText(capturing and "Stop" or "Capture")
        button:SetEnabled(capturing or not blocked)
    end
    self.left:SetEnabled(not blocked)
    self.distance:SetText(string.format("%.3f u each, %.3f u in all", MHT.SpeedTest.WallWidth(), test:MoveDistance()))
    local state = test:SpeedsState()
    self.save:SetEnabled(not blocked and state == "unsaved")
    self.shipped:SetEnabled(not blocked and not MHT.Util.Same(test.trial, MHT.Speeds.Shipped))
    self.finish:SetEnabled(blocked)
    self.saved:SetText(SAVED[state])
    local title, lines = test:ResultLines()
    self.title:SetText(title or "Results")
    self.lines:SetText(table.concat(lines, "\n"))
end

function Panel:Update(elapsed)
    if not self.frame:IsVisible() then return end
    self.sinceFrame = self.sinceFrame + elapsed
    if self.sinceFrame < FRAME_EVERY then return end
    self.sinceFrame = 0
    self.frameText:SetText(MHT.SpeedTest.FrameText())
end
