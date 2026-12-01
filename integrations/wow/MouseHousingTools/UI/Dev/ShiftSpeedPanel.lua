local _, MHT = ...
local Panel = {}
Panel.__index = Panel
MHT.ShiftSpeedPanel = Panel

-- Speeds measured in game.
local PARTS = {
    move = { label = "Move", seconds = 5, speed = 5, limits = { 0.5, 30 } },
    resize = { label = "Resize", seconds = 1, speed = 2.5, limits = { 0.1, 5 } },
    turn = { label = "Turn", seconds = 5, speed = 2, limits = { 0.5, 20 } },
}

function Panel.New(parent, settings, start, finish)
    settings.parts = settings.parts or {}
    local self = setmetatable({ parts = settings.parts, inputs = {}, toggles = {} }, Panel)
    local UI = MHT.UI
    self.frame = CreateFrame("Frame", nil, parent)
    self.frame:SetAllPoints(parent)
    UI.Text(self.frame, "Shift speed", 18, 105, 740, "GameFontNormalLarge")
    for i, id in ipairs(MHT.ShiftSpeedTest.Parts) do
        local defaults = PARTS[id]
        local part = self.parts[id] or { on = id == "move" }
        self.parts[id] = part
        part.seconds = part.seconds or defaults.seconds
        part.speed = part.speed or defaults.speed
        local y = 150 + (i - 1) * 60
        self.toggles[id] = UI.Button(self.frame, defaults.label, 18, y + 18, 110, function()
            part.on = not part.on
            self:Refresh()
        end)
        self.inputs[#self.inputs + 1] = UI.Number(self.frame, "Seconds without Shift", 150, y, part.seconds,
            function(value) part.seconds = value end, defaults.limits)
        self.inputs[#self.inputs + 1] = UI.Number(self.frame, "Shift speed (x)", 410, y, part.speed,
            function(value) part.speed = value end, { 1, 50 })
    end
    self.start = UI.Button(self.frame, "Start", 18, 505, 95, start)
    self.finish = UI.Button(self.frame, "End", 121, 505, 95, finish)
    self:Refresh()
    return self
end

function Panel:Refresh()
    for id, button in pairs(self.toggles) do button:SetSelected(self.parts[id].on) end
end

function Panel:SetBlocked(busy)
    for _, input in ipairs(self.inputs) do input:SetEnabled(not busy) end
    for _, button in pairs(self.toggles) do button:SetEnabled(not busy) end
    self.start:SetEnabled(not busy)
    self.finish:SetEnabled(busy)
end
