local _, MHT = ...
local MovePanel = {}
MovePanel.__index = MovePanel
MHT.MovePanel = MovePanel

-- The Move tab's numbers and Capture, for both window sizes, and the full window's selected item.

local AXES = { { "x", "Right" }, { "y", "Forward" }, { "z", "Up" } }
local LIMIT = 100

function MovePanel.New(window, container, parent)
    local self = setmetatable({ window = window, container = container, controls = {}, fields = {}, edits = {},
        captureButtons = {}, settings = window.moveSettings }, MovePanel)
    local UI, width = MHT.UI, container.width

    self.frame = CreateFrame("Frame", nil, parent)
    self.frame:SetAllPoints(parent)
    UI.Heading(self.frame, "Distance", 0, 0, width)
    UI.Tooltip(self:Track(UI.ResetButton(self.frame, width - 24, 0, function() self:Reset() end)), "Reset distance")
    for i, axis in ipairs(AXES) do
        local y = 4 + i * 36
        UI.Text(self.frame, axis[2], 0, y + 8, 160)
        self:Field(self.frame, axis[1], width - 96, y, 96)
    end
    self:CaptureButton(self.frame, 0, 156, width)
    return self
end

function MovePanel:Track(control)
    self.controls[#self.controls + 1] = control
    return control
end

-- Read-only instead of disabled while something runs, so a capture's numbers stay easy to read.
function MovePanel:Field(parent, key, x, y, width)
    local field = MHT.UI.NumberBox(parent, x, y, width, self.settings[key], function(value)
        self.settings[key] = value
        self.window:Refresh()
    end, { -LIMIT, LIMIT })
    self.fields[#self.fields + 1] = { key = key, box = field }
    self.edits[#self.edits + 1] = field
    return field
end

function MovePanel:CaptureButton(parent, x, y, width)
    local button = MHT.UI.Button(parent, "Capture", x, y, width, function() self.window:ToggleCapture() end, nil, 30)
    MHT.UI.Tooltip(button, "Capture", "Select an item, press Capture and move it with your movement keys, "
        .. "not the mouse. The distance fills in as it moves.")
    self.captureButtons[#self.captureButtons + 1] = button
    return button
end

function MovePanel:CreateStrip(parent)
    local UI = MHT.UI
    local strip = UI.Surface(parent, 456, 114, "settings")
    self.stripRows = {}
    for _, axis in ipairs(AXES) do
        self.stripRows[#self.stripRows + 1] = { label = UI.Muted(strip, axis[2], 0, 0, 120),
            field = self:Field(strip, axis[1], 0, 0, 120) }
    end
    self.stripCapture = self:CaptureButton(strip, 0, 0, 100)
    return strip
end

-- Side by side when there's room, otherwise one row each.
function MovePanel:LayoutStrip(width)
    local inner = width - 28
    local wide = inner >= 354
    for i, row in ipairs(self.stripRows) do
        row.label:ClearAllPoints()
        row.field:ClearAllPoints()
        if wide then
            local column = (inner - 24) / 3
            local x = 14 + (i - 1) * (column + 12)
            row.label:SetPoint("TOPLEFT", x, -12)
            row.field:SetPoint("TOPLEFT", x, -32)
            row.field:SetWidth(column)
        else
            local y = 14 + (i - 1) * 36
            row.label:SetPoint("TOPLEFT", 14, -(y + 8))
            row.field:SetPoint("TOPRIGHT", -14, -y)
            row.field:SetWidth(math.min(140, inner - 96))
        end
    end
    local captureY = wide and 70 or 126
    self.stripCapture:ClearAllPoints()
    self.stripCapture:SetPoint("TOPLEFT", 14, -captureY)
    self.stripCapture:SetPoint("TOPRIGHT", -14, -captureY)
    return captureY + 44
end

function MovePanel:CreateCard(parent)
    local UI = MHT.UI
    local card = UI.Surface(parent, 588, 512, "deep")
    UI.Muted(card, "Selected item", 18, 18, 400)
    self.itemName = UI.Text(card, "", 18, 42, 400, "GameFontNormalLarge")
    self.itemName:SetPoint("RIGHT", card, "RIGHT", -18, 0)
    self.itemName:SetWordWrap(false)
    self.rule = UI.Text(card, MHT.Mover.CAPTURE_RULE, 0, 0)
    self.rule:ClearAllPoints()
    self.rule:SetPoint("BOTTOMLEFT", 18, 18)
    self.rule:SetPoint("RIGHT", card, "RIGHT", -18, 0)
    self.rule:SetTextColor(unpack(MHT.Theme.Colors.gold))
    self.rule:Hide()
    return card
end

function MovePanel:ShowItem(name, capturing)
    self.itemName:SetText(name or "Nothing selected")
    self.itemName:SetTextColor(unpack(name and MHT.Theme.Colors.heading or MHT.Theme.Colors.muted))
    self.rule:SetShown(capturing)
end

function MovePanel:Plan()
    return nil, self.window:MoveState()
end

function MovePanel:Reset()
    self.settings.x, self.settings.y, self.settings.z = 0, 0, 0
    self.window:Refresh()
end

function MovePanel:Refresh()
    local mover = self.window.mover
    local shown = mover:Capturing() and mover:Captured() or self.settings
    for _, field in ipairs(self.fields) do
        if not field.box:HasFocus() then field.box:SetNumber(shown[field.key]) end
    end
    self.container:SetContentHeight(200)
end

function MovePanel:UpdateControls(locked)
    for _, field in ipairs(self.fields) do field.box:SetReadOnly(locked) end
    local mover = self.window.mover
    local capturing = mover:Capturing() or mover:WaitingToCapture()
    for _, button in ipairs(self.captureButtons) do
        button:SetText(capturing and "Stop capture" or "Capture")
        button:SetSelected(capturing)
        button:SetEnabled(capturing or not locked)
    end
end
