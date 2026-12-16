local _, MHT = ...
local Footer = {}
Footer.__index = Footer
MHT.Footer = Footer

-- The main window's bottom bar.

-- Room for the longest time text, so the ticking clock never changes the layout.
local TIME_WIDTH = 130

local function formatTime(seconds)
    local rounded = math.max(0, math.ceil(seconds))
    if rounded < 60 then return rounded .. "s" end
    if rounded < 3600 then return string.format("%dm %02ds", math.floor(rounded / 60), rounded % 60) end
    return string.format("%dh %02dm", math.floor(rounded / 3600), math.floor(rounded / 60) % 60)
end

function Footer.New(window, parent)
    local self = setmetatable({}, Footer)
    local UI = MHT.UI
    local frame = UI.Surface(parent, 964, 78, "footer")
    self.frame = frame
    local body = CreateFrame("Frame", nil, frame)
    body:SetAllPoints()
    self.body = body
    self.count = UI.Heading(body, "", 14, 12, 170)
    self.count:SetWordWrap(false)
    local clock = MHT.Theme.Icon(body, "clock", 12)
    self.clock = clock
    clock:ClearAllPoints()
    clock:SetPoint("TOPLEFT", 14, -35)
    self.time = UI.Muted(body, "", 0, 0)
    self.time:ClearAllPoints()
    self.time:SetPoint("LEFT", clock, "RIGHT", 6, 0)
    MHT.Theme.Font(self.time, "value")
    local timeHint = CreateFrame("Frame", nil, body)
    timeHint:SetPoint("TOPLEFT", clock, "TOPLEFT", -4, 5)
    timeHint:SetPoint("BOTTOMRIGHT", self.time, "BOTTOMRIGHT", 4, -3)
    timeHint:EnableMouse(true)
    self.timeHint = timeHint
    UI.Tooltip(timeHint, "Time", "The addon's own work at the measured editor speeds. Clicking copies and waiting for WoW can add time.")
    self.progress = UI.Bar(body, 560, MHT.Theme.Colors.rail)
    self.progress:SetPoint("TOPLEFT", 14, -52)
    self.progress:EnableMouse(true)
    UI.Tooltip(self.progress, "Progress", "Copies made while preparing, then finished items and the current item's move. An item counts once WoW saves it.")
    self.progressFill = UI.Bar(self.progress, 560, MHT.Theme.Colors.gold)
    self.progressFill:SetPoint("LEFT", 0, 0)
    -- The buttons line up from the right edge, so they stay in place when the footer changes width.
    local function anchor(widget, ...)
        widget:ClearAllPoints()
        widget:SetPoint(...)
        return widget
    end
    self.start = anchor(UI.Button(body, "Prepare items", 0, 0, 120, function() window:StartPlacement() end, "primary", 40),
        "TOPRIGHT", -14, -14)
    -- After a preparation stops partway, this button starts it over as Restart.
    self.stop = anchor(UI.Button(body, "End", 0, 0, 120, function()
        if self.restart then window:RestartPreparation() else window:EndPlacement() end
    end, nil, 40),
        "TOPRIGHT", self.start, "TOPLEFT", -8, 0)
    self.skip = anchor(UI.Button(body, "Skip item", 0, 0, 120, function() window:SkipItem() end, nil, 40),
        "TOPRIGHT", self.stop, "TOPLEFT", -8, 0)
    UI.Tooltip(self.skip, "Skip item", "Leave this item where it is and continue with the next one.")
    self.skip:Hide()
    self.pile = anchor(UI.Check(body, "Use existing pile", 0, 0, false, function(checked) window:UseExistingPile(checked) end),
        "TOPRIGHT", self.start, "TOPLEFT", -120, -8)
    self.pile:SetLabelWidth(110)
    MHT.Theme.Font(self.pile.label, "secondary")
    UI.Tooltip(self.pile, "Use existing pile", "Skip preparation and move each copy you click from the pile.")

    -- The Move tab's actions take the build buttons' places.
    self.move = anchor(UI.Button(body, "Move item", 0, 0, 120, function() window:MoveItem() end, "primary", 40),
        "TOPRIGHT", -14, -14)
    UI.Tooltip(self.move, "Move item", "Move the selected item by the distance, then save it.")
    self.undo = anchor(UI.Button(body, "Undo", 0, 0, 80, function() window:UndoMove() end, nil, 40),
        "TOPRIGHT", self.move, "TOPLEFT", -8, 0)
    UI.Tooltip(self.undo, "Undo", "Move the selected item back by the distance. If its move was the last one stopped partway, only that part goes back.")
    -- While an item moves, Stop takes the check's place.
    self.moveStop = UI.Button(body, "Stop", 0, 0, 120, function() window:StopMove() end, nil, 40)
    UI.Tooltip(self.moveStop, "Stop", "Stop the move where the item is and turn Move on select off.")
    self.onSelect = UI.Check(body, "Move on select", 0, 0, false, function(checked) window:SetMoveOnSelect(checked) end)
    self.onSelect:SetLabelWidth(110)
    MHT.Theme.Font(self.onSelect.label, "secondary")
    UI.Tooltip(self.onSelect, "Move on select", "Every item you click in Advanced mode moves by the distance and is saved.")
    self.status = UI.Muted(body, "", 14, 61, 936)
    -- Shown instead of everything else while the settings page is open.
    self.done = anchor(UI.Button(frame, "Done", 0, 0, 120, function() window:CloseOptions() end, "primary", 40),
        "TOPRIGHT", -14, -14)
    self.note = UI.Muted(frame, "", 14, 0)
    self.note:ClearAllPoints()
    self.note:SetPoint("LEFT", 14, 0)
    self.note:SetPoint("RIGHT", self.done, "LEFT", -14, 0)
    self:SetOptions(false)
    self:SetMode("build")
    frame:HookScript("OnSizeChanged", function() self:Resize() end)
    return self
end

function Footer:SetOptions(open)
    if self.optionsOpen == open then return end
    self.optionsOpen = open
    self.body:SetShown(not open)
    self.done:SetShown(open)
    self.note:SetShown(open)
    self.note:SetText("")
end

function Footer:SetNote(text)
    self.note:SetText(text)
end

function Footer:SetCompact(compact)
    self.compact = compact
    self:Resize()
end

function Footer:SetMode(mode)
    if self.mode == mode then return end
    self.mode = mode
    local moving = mode == "move"
    if moving then
        for _, widget in ipairs({ self.start, self.stop, self.skip, self.pile }) do widget:Hide() end
    else
        self.start:Show()
    end
    for _, widget in ipairs({ self.count, self.clock, self.time, self.timeHint }) do widget:SetShown(not moving) end
    self.move:SetShown(moving)
    self.undo:SetShown(moving)
    self.onSelect:SetShown(moving)
    self.moveStop:Hide()
    self.laidOut = nil
    self:Resize()
end

function Footer:RowWidth()
    if self.mode == "move" then
        return 14 + 120 + 88 + 144 + 14
    end
    local buttons = 120
    if self.pile:IsShown() then buttons = buttons + 144 end
    if self.stop:IsShown() then buttons = buttons + 128 end
    if self.skip:IsShown() then buttons = buttons + 128 end
    return 14 + math.max(self.count:GetStringWidth(), TIME_WIDTH) + 16 + buttons + 14
end

-- The small window gives the progress bar and the status their own rows below the buttons.
-- When the buttons don't fit beside the count and the time, they move to a row of their own.
function Footer:Resize()
    local compact = self.compact
    local width = self.frame:GetWidth() - 28
    local stacked = compact and width + 28 < self:RowWidth()
    if self.laidOut and self.laidOut.width == width and self.laidOut.stacked == stacked
        and self.laidOut.compact == compact then return end
    self.laidOut = { width = width, stacked = stacked, compact = compact }
    local barY = stacked and 110 or compact and 62 or 52
    self.frame:SetHeight(stacked and 158 or compact and 104 or 78)
    self.start:SetPoint("TOPRIGHT", -14, stacked and -58 or -14)
    self.move:SetPoint("TOPRIGHT", -14, stacked and -58 or -14)
    self.onSelect:ClearAllPoints()
    self.moveStop:ClearAllPoints()
    if stacked then
        local label = math.min(self.onSelect.label:GetStringWidth(), self.onSelect.label:GetWidth())
        self.onSelect:SetPoint("TOPRIGHT", -(14 + 3 + label), -22)
        self.moveStop:SetPoint("TOPRIGHT", -14, -14)
    else
        self.onSelect:SetPoint("TOPRIGHT", self.undo, "TOPLEFT", -120, -8)
        self.moveStop:SetPoint("TOPRIGHT", self.undo, "TOPLEFT", -8, 0)
    end
    local barWidth = compact and width or width - 394
    self.progress:SetPoint("TOPLEFT", 14, -barY)
    self.progress:SetLength(barWidth)
    self.progressFill:SetLength(barWidth)
    self.status:SetPoint("TOPLEFT", 14, compact and -(barY + 12) or -61)
    self.status:SetWidth(math.max(1, width))
end

function Footer:SetCount(text)
    self.count:SetText(text)
    self:Resize()
end

function Footer:SetTime(seconds)
    self.time:SetText(seconds and "Time: " .. formatTime(seconds) or "Time: —")
end

function Footer:SetProgress(fraction)
    self.progress:SetShown(fraction ~= nil)
    self.progressFill:SetFraction(fraction or 0)
end

function Footer:SetStatus(message)
    self.status:SetText(message)
end

local function startText(placement, fromPile)
    if placement:Ready() then return "Build" end
    if placement:Paused() then return placement.stage == "preparing" and "Continue" or "Resume" end
    if placement.stage == "preparing" then return "Preparing…" end
    if placement.pauseRequested then return "Pausing…" end
    if placement:CanPause() then return "Pause" end
    if placement:Busy() then return "Placing…" end
    if fromPile then return "Build" end
    return placement.prepared and "Continue" or "Prepare items"
end

local function stopText(placement)
    if placement.stage == "preparing" then return "Stop" end
    return placement:HasSession() and "End build" or "End"
end

function Footer:Update(placement, canStart, running, fromPile)
    self.restart = not running and not fromPile and placement.prepared ~= nil
    self.start:SetEnabled(canStart)
    self.start:SetText(startText(placement, fromPile))
    self.stop:SetText(self.restart and "Restart" or stopText(placement))
    self.stop:SetEnabled(running or self.restart)
    self.stop:SetShown(running or self.restart)
    self.pile:SetChecked(fromPile)
    self.pile:SetShown(not running)
    self.pile:ClearAllPoints()
    self.pile:SetPoint("TOPRIGHT", self.restart and self.stop or self.start, "TOPLEFT", -120, -8)
    self.skip:SetShown(placement:CanSkip())
    self:Resize()
end

-- With Move on select on, clicks do the moving, so the button just says to click.
function Footer:UpdateMove(mover, busyElsewhere, onSelect, selected)
    local moving, idle = mover.state == "moving", not busyElsewhere and not mover:Busy()
    local waiting = onSelect and idle
    local resumable = not busyElsewhere and mover:CanContinue()
    self.move:SetEnabled(resumable or idle and not waiting and selected and not mover:IsZero())
    self.move:SetText(moving and "Moving…" or mover.state == "saving" and "Saving…" or resumable and "Continue"
        or waiting and "Click an item" or "Move item")
    self.undo:SetEnabled(idle and mover:CanUndo())
    self.moveStop:SetShown(moving)
    self.onSelect:SetShown(not moving)
    self.onSelect:SetChecked(onSelect)
    self.onSelect:SetEnabled(not busyElsewhere and not mover:Capturing() and not mover:WaitingToCapture())
    self:Resize()
end
