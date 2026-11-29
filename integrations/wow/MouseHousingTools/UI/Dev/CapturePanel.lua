local _, MHT = ...
local CapturePanel = {}
CapturePanel.__index = CapturePanel
MHT.CapturePanel = CapturePanel

function CapturePanel.New(parent, api, start, notify)
    local self = setmetatable({ api = api, notify = notify, values = {}, keyLabels = {} }, CapturePanel)
    self.keys = MHT.KeyCapture.New(api, "Capture", function(message)
        self.stopReason = message
        self:Refresh()
        notify(message or "Capture stopped. Input totals kept; save the item with the housing controls if wanted.")
    end)
    self.recorder = self.keys.recorder
    local UI = MHT.UI
    self.frame = CreateFrame("Frame", nil, parent)
    self.frame:SetAllPoints(parent)
    UI.Text(self.frame, "Movement capture", 18, 105, 740, "GameFontNormalLarge")
    UI.Text(self.frame,
        "Select an item in Advanced mode, press Start, then use your housing movement keybinds. Stop keeps the totals; Start begins again from the item's current position.",
        18, 145, 740)
    self.itemLabel = UI.Text(self.frame, "No item captured.", 18, 205, 740)
    for i, axis in ipairs(MHT.MovementCapture.Axes) do
        UI.Text(self.frame, axis.axis:upper() .. "  " .. axis.positive .. " - " .. axis.negative,
            18, 255 + (i - 1) * 55, 200)
        self.keyLabels[axis.axis] = UI.Text(self.frame, "", 225, 255 + (i - 1) * 55, 220)
        self.values[axis.axis] = UI.Text(self.frame, "", 455, 255 + (i - 1) * 55, 300)
    end
    UI.Text(self.frame,
        "Ticks count active frames, with opposite directions subtracting. Signed hold time is shown too because frame lengths vary. These are input totals, not measured game coordinates. Mouse dragging is not recorded.",
        18, 425, 740)
    self.startButton = UI.Button(self.frame, "Start", 18, 505, 95, start)
    self.stopButton = UI.Button(self.frame, "Stop", 121, 505, 95, function() self:Stop() end)
    self:Refresh()
    self:SetBlocked(false)
    return self
end

function CapturePanel:Busy()
    return self.keys:Busy()
end

function CapturePanel:HasBindings()
    return self.keys.bindingsInstalled
end

function CapturePanel:SetHousingParent(parent)
    self.keys:SetHousingParent(parent)
end

function CapturePanel:SetBlocked(blocked)
    self.blocked = blocked
    self.startButton:SetEnabled(not blocked and not self:Busy())
    self.stopButton:SetEnabled(self:Busy())
end

function CapturePanel:Refresh()
    local result = self.recorder:Snapshot()
    for _, axis in ipairs(MHT.MovementCapture.Axes) do
        self.values[axis.axis]:SetText(string.format("%+d ticks    %+.3f s",
            result.ticks[axis.axis], result.seconds[axis.axis]))
    end
end

function CapturePanel:Start(coordinate)
    if self:Busy() then return end
    local started, reason = self.keys:Start(coordinate)
    if not started then return nil, reason end
    self.stopReason = nil
    local bindings = self.keys.bindings
    for _, axis in ipairs(MHT.MovementCapture.Axes) do
        local positive, negative = table.concat(bindings[axis.positive], ", "), table.concat(bindings[axis.negative], ", ")
        self.keyLabels[axis.axis]:SetText((positive ~= "" and positive or "unbound") .. " / "
            .. (negative ~= "" and negative or "unbound"))
    end
    local selected = self.keys.selected
    self.itemLabel:SetText(selected.name or ("Decor " .. tostring(selected.decorID)))
    self:Refresh()
    self.notify("Capturing movement. Use housing movement keys; Stop keeps the totals.")
    return true
end

function CapturePanel:Update(elapsed)
    if not self:Busy() then return end
    self.keys:Update(elapsed)
    self:Refresh()
end

function CapturePanel:Stop(message)
    self.keys:Stop(message)
end

function CapturePanel:OnEvent(event)
    self.keys:OnEvent(event)
end
