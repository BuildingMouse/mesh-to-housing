local _, MHT = ...
local Window = {}
Window.__index = Window
MHT.Window = Window

-- The main window.

local MODES = { { "shapes", "Shapes" }, { "move", "Move" }, { "sketch", "3D Sketch", dev = true },
    { "sculpt", "3D Sculpt" }, { "christmas", "Christmas" } }
-- Default and smallest sizes. The full and the small window keep their saved state under these prefixes.
local SIZES = {
    window = { width = 1000, height = 724, minWidth = 820, minHeight = 650 },
    compact = { width = 640, height = 500, minWidth = 430, minHeight = 400 },
    moveCompact = { width = 490, height = 282, minWidth = 380, minHeight = 200 },
}

-- During work the footer and the build outlines catch up ten times a second, not every frame.
local PROGRESS_INTERVAL = 0.1
local NO_DEVELOPER = setmetatable({}, { __index = function() return function() return false end end })

local function centerOffset(frame)
    local x, y = frame:GetCenter()
    local px, py = (frame:GetParent() or UIParent):GetCenter()
    if x and y then return x - (px or 0), y - (py or 0) end
end

function Window.New(settings, uiState, hadSettings)
    local models = uiState.models or {}
    uiState.models = models
    models.percent, models.itemPercent = models.percent or 100, models.itemPercent or 100
    local move = uiState.move or {}
    uiState.move = move
    for _, axis in ipairs({ "x", "y", "z" }) do
        if not MHT.Util.Finite(move[axis]) then move[axis] = 0 end
    end

    local self = setmetatable({ settings = settings, uiState = uiState, modelSettings = uiState.models,
        moveSettings = move, mode = "shapes", hadSettings = hadSettings == true }, Window)
    self.placement = MHT.Placement.New(MHT.Housing, function(message, completed, total)
        self:OnPlacementMessage(message, completed, total)
    end, function(decorID) return self:PlanForItem(decorID) end)
    self.camera = MHT.CameraWatch.New(MHT.Housing, function(kind) self:OnCameraUsed(kind) end)
    self.cursorMarker = MHT.CursorMarker.New()
    self.mover = MHT.Mover.New(MHT.Housing, move, function(message, halted)
        self:OnMoveMessage(message, halted)
    end)
    self.hoverCopy = MHT.HoverCopy.New(MHT.Housing, function(message)
        self:SetStatus(message)
        self:UpdateControls()
    end)
    self:CreateFrame()
    self.developer = MHT.DeveloperWindow and MHT.DeveloperWindow.New(self) or NO_DEVELOPER
    self.settingsPanel = MHT.SettingsPanel.New(self, self.frame)
    self:CreatePreview()
    self.footer = MHT.Footer.New(self, self.frame)
    self.options = MHT.OptionsPage.New(self, self.frame)
    self.compact = self.uiState.compact == true
    self:Layout()
    self:ApplySavedPosition(UIParent)
    self.chrome = MHT.EditorChrome.New()
    self:SelectMode("shapes")
    self:RestoreBuild()
    self:FitToBuild()
    self.tutorial = MHT.Tutorial.New(self)
    self.placement.cameraTip = function() return self.tutorial:Waiting("camera") end
    self:Refresh()
    self.frame:Hide()
    return self
end

function Window:CreateFrame()
    local UI = MHT.UI
    local frame = UI.Surface(UIParent, SIZES.window.width, SIZES.window.height, "window")
    self.frame = frame
    frame:SetFrameStrata("FULLSCREEN_DIALOG")
    frame:SetFrameLevel(100)
    frame:SetClampedToScreen(true)
    frame:SetToplevel(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function()
        self.dragging = true
        frame:StartMoving()
    end)
    frame:SetScript("OnDragStop", function()
        self.dragging = false
        frame:StopMovingOrSizing()
        self:SavePosition()
    end)
    frame:SetScript("OnHide", function()
        self:SavePosition()
        -- Opening the editor closes every window Escape closes. This one comes back once the editor is up.
        local editor = HouseEditorFrame
        if C_HouseEditor and C_HouseEditor.IsHouseEditorActive() and not (editor and editor:IsShown()) then
            self.reopenInEditor = true
        end
    end)
    -- Escape closes the window.
    _G.MouseHousingToolsWindow = frame
    table.insert(UISpecialFrames, "MouseHousingToolsWindow")

    self.logo = MHT.Theme.Logo(frame, 18, 4, 54)
    self.title = UI.Text(frame, "Mouse Housing Tools", 84, 20, 540, "GameFontNormalLarge")
    self.title:SetTextColor(unpack(MHT.Theme.Colors.gold))
    local tabs = CreateFrame("Frame", nil, frame)
    tabs:SetPoint("TOPLEFT", 18, -60)
    tabs:SetPoint("TOPRIGHT", -18, -60)
    tabs:SetHeight(38)
    self.tabs = {}
    local x = 0
    for _, tab in ipairs(MODES) do
        if MHT.DEV_MODE or not tab.dev then
            local mode = tab[1]
            self.tabs[mode] = UI.Button(tabs, tab[2], x, 0, 132, function() self:SelectMode(mode) end, "tab", 34)
            x = x + 138
        end
    end
    UI.Rule(tabs, 38, 964):SetPoint("TOPRIGHT", 0, -38)
    self.tabFrame = tabs
    self.close = UI.CloseButton(frame, 0, 0, 28, function() frame:Hide() end)
    self.close:ClearAllPoints()
    self.sizeButton = UI.IconButton(frame, "shrink", 0, 0, 28, 14, function() self:ToggleCompact() end)
    self.sizeButton:ClearAllPoints()
    self.sizeButton:SetPoint("TOPRIGHT", self.close, "TOPLEFT", -6, 0)
    UI.Tooltip(self.sizeButton, "Window size", "Switch between the full window and a small preview. Drag the bottom-right corner to resize either one.")
    self.settingsButton = UI.IconButton(frame, "gear", 0, 0, 28, 14, function() self:ToggleOptions() end)
    self.settingsButton:ClearAllPoints()
    self.settingsButton:SetPoint("TOPRIGHT", self.sizeButton, "TOPLEFT", -6, 0)
    UI.Tooltip(self.settingsButton, "Settings", "Addon settings, key bindings and the tutorial.")
    if MHT.DEV_MODE and MHT.DeveloperWindow then
        self.developerButton = UI.Button(frame, "Developer tools", 0, 0, 132,
            function() self.developer:Open("test") end, nil, 30)
        self.developerButton:ClearAllPoints()
        self.developerButton:SetPoint("TOPRIGHT", self.settingsButton, "TOPLEFT", -8, 1)
    end
    self.grip = UI.ResizeGrip(frame, function() self:SaveSize() end)
end

-- The small window keeps only the preview, or the Move tab's numbers, and the footer.
function Window:Layout()
    local compact, frame, state, footer = self.compact, self.frame, self.uiState, self.footer
    local prefix = self:StatePrefix()
    local size = SIZES[prefix]
    frame:SetResizeBounds(size.minWidth, size.minHeight, 4096, 4096)
    frame:SetSize(math.max(size.minWidth, state[prefix .. "Width"] or size.width),
        math.max(size.minHeight, state[prefix .. "Height"] or size.height))
    local logo = compact and 28 or 54
    self.logo:SetSize(logo, logo)
    self.logo:SetPoint("TOPLEFT", compact and 12 or 18, compact and -8 or -4)
    MHT.Theme.Font(self.title, compact and "heading" or "title")
    self.title:SetPoint("TOPLEFT", compact and 48 or 84, compact and -14 or -20)
    self.close:SetPoint("TOPRIGHT", compact and -10 or -18, compact and -8 or -17)
    self.sizeButton.icon:SetShape(compact and "expand" or "shrink")
    self.sizeButton:SetEnabled(not self.optionsOpen)
    local moving, options = self.mode == "move", self.optionsOpen
    self.tabFrame:SetShown(not compact and not options)
    self.settingsPanel.frame:SetShown(not compact and not options)
    self.previewPanel:SetShown(not moving and not options)
    self.moveCard:SetShown(moving and not compact and not options)
    self.moveStrip:SetShown(moving and compact)
    self.options.frame:SetShown(options)
    self.footer:SetOptions(options)
    self.settingsButton.expanded = options
    self.settingsButton:Repaint()
    if self.developerButton then self.developerButton:SetShown(not compact) end

    -- The settings column keeps its width, and the preview and the footer take the rest.
    local margin, gap = compact and 12 or 18, compact and 8 or 12
    local panel = self.previewPanel
    panel:ClearAllPoints()
    footer.frame:ClearAllPoints()
    footer:SetCompact(compact)
    footer.frame:SetPoint("BOTTOMLEFT", margin, margin)
    footer.frame:SetPoint("BOTTOMRIGHT", -margin, margin)
    panel:SetPoint("TOPLEFT", compact and 12 or 394, compact and -44 or -104)
    panel:SetPoint("BOTTOMRIGHT", footer.frame, "TOPRIGHT", 0, gap)
    self.settingsPanel.frame:SetPoint("BOTTOMLEFT", footer.frame, "TOPLEFT", 0, gap)
    self.options.frame:SetPoint("TOPLEFT", 18, -60)
    self.options.frame:SetPoint("BOTTOMRIGHT", footer.frame, "TOPRIGHT", 0, gap)
    self.previewHeading:SetShown(not compact)
    self.roomPicker:SetShown(not compact)
    self.qualityPicker:SetShown(not compact)
    self.preview:SetRoom(compact and "none" or self.uiState.previewRoom)
    self.preview.frame:SetPoint("TOPLEFT", 14, compact and -14 or -44)
    self.preview.frame:SetPoint("BOTTOMRIGHT", -14, compact and 14 or 58)
    self.resetView:ClearAllPoints()
    if compact then
        self.resetView:SetPoint("TOPRIGHT", -20, -20)
    else
        self.resetView:SetPoint("BOTTOMRIGHT", -14, 16)
    end
    self:FitMoveStrip()
end

function Window:SetCompact(compact)
    if self.compact == compact then return end
    -- The settings page only fits the full window.
    if compact then self.optionsOpen, self.optionsCompact = nil, nil end
    self:SavePosition()
    self.compact = compact
    self.uiState.compact = compact or nil
    self:Layout()
    self:ApplySavedPosition(self.frame:GetParent())
end

function Window:ToggleCompact()
    if self.optionsOpen then return end
    self:SetCompact(not self.compact)
end

-- A build only needs the preview, so the window shrinks once when a build starts.
-- When the build ends, finished or ended by the player, the full window comes back.
function Window:FitToBuild()
    local state = self.uiState
    local running = self.placement:Busy() or self.placement:HasSession()
    if running and not state.sizedForBuild then
        state.sizedForBuild = true
        self:SetCompact(true)
    elseif not running and state.sizedForBuild then
        state.sizedForBuild = nil
        self:SetCompact(false)
    end
end

-- A capture whose key binding opened the window shows it small. The full one comes back when it ends.
function Window:FitToCapture()
    local capturing = self.mover:Capturing() or self.mover:WaitingToCapture()
    if capturing and self.captureOpenedByKey and not self.compact then
        self.sizedForCapture = true
        self:SetCompact(true)
    elseif not capturing and self.sizedForCapture then
        self.sizedForCapture = nil
        self:SetCompact(false)
    end
end

function Window:CreatePreview()
    local UI = MHT.UI
    local panel = UI.Surface(self.frame, 588, 512, "deep")
    self.previewPanel = panel
    self.previewHeading = UI.Heading(panel, "Preview", 14, 14, 270)
    local move = self.settingsPanel.sections.move
    self.moveCard = move:CreateCard(self.frame)
    self.moveCard:SetAllPoints(panel)
    self.moveStrip = move:CreateStrip(self.frame)
    self.moveStrip:SetPoint("TOPLEFT", 12, -44)
    self.moveStrip:SetPoint("TOPRIGHT", -12, -44)
    self.frame:HookScript("OnSizeChanged", function() self:FitMoveStrip() end)
    self.preview = MHT.Preview.New(panel)
    MHT.Theme.Skin(self.preview.frame, nil)

    local rooms = {}
    for _, room in ipairs(MHT.Rooms.Entries) do rooms[#rooms + 1] = { id = room.id, name = "Room: " .. room.name } end
    rooms[#rooms + 1] = { id = "none", name = "Room: None" }
    local roomID = self.uiState.previewRoom
    if roomID ~= "none" and not MHT.Rooms.Get(roomID) then roomID = MHT.Rooms.DEFAULT_ID end
    self.uiState.previewRoom = roomID
    local picker = UI.Dropdown(panel, 14, 470, 150, rooms, roomID, function(id)
        self.uiState.previewRoom = id
        self.preview:SetRoom(id)
    end)
    self.roomPicker = picker
    picker:ClearAllPoints()
    picker:SetPoint("BOTTOMLEFT", 14, 12)
    picker.menu:ClearAllPoints()
    picker.menu:SetPoint("BOTTOMLEFT", picker, "TOPLEFT", 0, 2)
    UI.Tooltip(picker, "Preview room",
        "Small is twice as wide as Tiny, Medium three times and Large four times. All rooms are as high as Tiny.")
    self.preview:SetRoom(roomID)

    local qualities = { { id = "full", name = "Preview: Full" }, { id = "simplified", name = "Preview: Simplified" },
        { id = "points", name = "Preview: Points" }, { id = "off", name = "Preview: Off" } }
    local quality = self.uiState.previewQuality
    if quality ~= "simplified" and quality ~= "points" and quality ~= "off" then quality = "full" end
    self.uiState.previewQuality = quality
    local qualityPicker = UI.Dropdown(panel, 0, 0, 190, qualities, quality, function(id)
        self.uiState.previewQuality = id
        self.preview:ChooseQuality(id)
    end)
    local shown = { hidden = "full", outlines = "simplified", points = "points" }
    self.preview.onDetail = function(detail) qualityPicker:SetValue(shown[detail]) end
    self.qualityPicker = qualityPicker
    qualityPicker:ClearAllPoints()
    qualityPicker:SetPoint("LEFT", picker, "RIGHT", 8, 0)
    qualityPicker.menu:ClearAllPoints()
    qualityPicker.menu:SetPoint("BOTTOMLEFT", qualityPicker, "TOPLEFT", 0, 2)
    UI.Tooltip(qualityPicker, "Preview",
        "Simplified lets items show through each other. Points shows each item as a dot. Off draws nothing. Big shapes switch to a lighter preview by themselves. Pick Full to draw them in full anyway.")
    self.preview:SetQuality(quality)

    local reset = UI.ResetButton(panel, 0, 0, function() self.preview:ResetView() end)
    -- The small window puts the button over the preview's corner.
    reset:SetFrameLevel(self.preview.frame:GetFrameLevel() + 2)
    self.resetView = reset
    UI.Tooltip(reset, "Reset view", "Drag to turn the preview, right-drag to move it, and scroll to zoom.")
end

-- A build paused before a /reload comes back paused.
function Window:RestoreBuild()
    local saved = self.uiState.buildProgress
    if not saved then return end
    if self.tabs[saved.mode] then self:SelectMode(saved.mode) end
    if not self.placement:RestoreBuild(saved.placement) then self.uiState.buildProgress = nil end
end

function Window:SaveBuildProgress()
    local placement = self.placement
    self.uiState.buildProgress = placement.stage == "building"
        and { placement = placement:SaveBuild(), mode = self.mode } or nil
end

function Window:Busy()
    return self.placement:Busy() or self.developer:Busy() or self.mover:Busy() or self.hoverCopy:Busy()
end

-- Settings stay fixed from Prepare until the build ends.
function Window:Locked()
    return self:Busy() or self.placement:HasSession()
end

function Window:SelectMode(mode)
    if self:Locked() then return end
    self.mode = mode
    self.optionsOpen = nil
    self:Layout()
    self.settingsPanel:ScrollToTop()
    self:Refresh()
end

-- Rebuilds the plan from the settings.
function Window:Refresh()
    self.settingsPanel:Refresh()
    local plan, reason = self.settingsPanel:Plan()
    self.plan = plan
    local prepared = self.placement.prepared
    if prepared and not (plan and MHT.Util.Same(prepared.plan, plan)) then self.placement.prepared = nil end
    self.preview:SetPlan(plan, self.settingsPanel:Section().points, self:PreviewView())
    self:UpdateProgress(true)
    self:SetStatus(plan and self:StartHint(plan) or reason or "")
    self:UpdateControls()
end

function Window:ShapeTab()
    return MHT.Layout.Tabs[self.mode] ~= nil
end

function Window:PlanForItem(decorID)
    if not self:ShapeTab() or not self.uiState.shapeItemID then return nil end
    if not MHT.ItemProfiles.Dimensions(decorID) then
        return nil, "This item's size isn't known, so the shape can't be built from it."
    end
    local plan, reason = self.settingsPanel:Section():PlanFor(decorID, decorID)
    if plan then
        self.uiState.shapeItemID = decorID
        self.refreshPending = true
    end
    return plan, reason
end

function Window:ChoosingShape()
    return self.mode == "shapes" and self.tutorial ~= nil and self.tutorial:ChoosingShape()
end

function Window:PreviewView()
    if not self:ShapeTab() then return self.mode end
    local shape = self.settings[MHT.Layout.Tabs[self.mode].key]
    if shape == "circle" and self.settings.circle.orientation == "vertical" then return "vertical" end
    local stairs = self.settings.stairs
    if shape == "stairs" and stairs.curveEnabled and stairs.curve ~= 0 then
        return stairs.curve > 0 and "curveRight" or "curveLeft"
    end
    return shape
end

function Window:StartHint(plan)
    local item = plan.requires and "the " .. MHT.ItemProfiles.Name(plan.requires) or "the item"
    local prepared = self:PreparedCount()
    local unmoved = prepared > 0 and self.placement.prepared.unmoved
    if self.useExistingPile then
        return string.format("Stack %d copies of %s in one spot, then press Build and click them one at a time.",
            #plan.items, item)
    end
    if unmoved then
        return string.format("Press Continue, then click the copy that wasn't moved aside yet. Then %d more copies follow.",
            #plan.items - prepared)
    end
    if prepared > 0 then
        return string.format("Press Continue to make the other %d copies, then hover %s and hold the cursor still.",
            #plan.items - prepared, item)
    end
    return string.format("Press Prepare items, then hover %s to copy and hold the cursor still.", item)
end

-- Copies from a stopped preparation of this shape. The next Prepare items only makes the rest.
function Window:PreparedCount()
    local prepared = self.placement.prepared
    return prepared and prepared.count or 0
end

-- Forgets the kept copies and prepares all of them again.
function Window:RestartPreparation()
    if self:Locked() then return end
    self.placement.prepared = nil
    self:Refresh()
    self:StartPlacement()
end

function Window:UseExistingPile(checked)
    if self:Locked() then return end
    self.useExistingPile = checked
    self:Refresh()
end

-- Prepares the pile, builds from it once it is ready, and pauses or resumes the build.
function Window:StartPlacement()
    local placement = self.placement
    if placement:CanPause() then placement:Pause(); return end
    if self:Busy() then return end
    local ok, started, reason
    if placement:Ready() or placement:Paused() then
        ok, started, reason = pcall(placement.Build, placement)
    else
        self.settingsPanel:CommitEdits()
        self:Refresh()
        if not self.plan then return end
        local start = self.useExistingPile and placement.BuildFromPile or placement.Prepare
        ok, started, reason = pcall(start, placement, self.plan)
    end
    if not ok then placement:Abort(MHT.Util.ErrorText(started))
    elseif not started then self:SetStatus(reason) end
end

-- Ends whatever runs: a dev tool, a move, or a build.
function Window:EndPlacement(message)
    if self.hoverCopy:Stop(message) then return end
    if self.developer:Stop(message) or self.mover:Stop(message) then return end
    self.placement:End(message)
end

-- A build pauses on an error; anything else ends.
function Window:OnError(message)
    if self.hoverCopy:Stop(message) then return end
    if self.developer:Stop(message) or self.mover:Stop(message) then return end
    self.placement:Abort(message)
end

-- The Move tab

function Window:MoveItem()
    if self:Locked() then return end
    self.settingsPanel:CommitEdits()
    local mover = self.mover
    local moved, reason
    if mover:CanContinue() then moved, reason = mover:Continue() else moved, reason = mover:Move() end
    if not moved then self:SetStatus(reason) end
end

function Window:UndoMove()
    if self:Locked() then return end
    local undone, reason = self.mover:Undo()
    if not undone then self:SetStatus(reason) end
end

function Window:ToggleCapture(openedByKey)
    if self.mover:Capturing() or self.mover:WaitingToCapture() then
        self.mover:StopCapture()
        return
    end
    if self:Locked() then return end
    self.captureOpenedByKey = openedByKey
    local started, reason = self.mover:StartCapture()
    if not started then self:SetStatus(reason) end
end

function Window:StopMove()
    self.moveOnSelect = false
    self.mover:Stop()
    self:UpdateControls()
end

function Window:SetMoveOnSelect(checked)
    self.moveOnSelect = checked
    if checked then self.mover:WatchFromHere() end
    self:SetStatus(self:MoveState())
    self:UpdateControls()
end

function Window:WatchMoveSelection()
    local item = self.mover:SelectedItem()
    local guid = item and item.decorGUID
    if guid == self.moveItemGUID then return end
    self.moveItemGUID = guid
    self.moveItemName = item and (item.name or MHT.ItemProfiles.Name(item.decorID))
    if not self.mover:Busy() and guid ~= self.moveNoteGUID then
        self.moveNoteGUID = nil
        self:SetStatus(self:MoveState())
    end
    self:UpdateControls()
end

-- The small Move window is only as tall as its strip and the footer.
function Window:FitMoveStrip()
    if not (self.compact and self.mode == "move") then return end
    local stripHeight = self.settingsPanel.sections.move:LayoutStrip(self.frame:GetWidth() - 24)
    self.moveStrip:SetHeight(stripHeight)
    local height = 44 + stripHeight + 8 + self.footer.frame:GetHeight() + 12
    self.frame:SetResizeBounds(SIZES.moveCompact.minWidth, height, 4096, height)
    if math.abs(self.frame:GetHeight() - height) > 0.5 then self.frame:SetHeight(height) end
end

-- The status line between messages.
function Window:MoveState()
    local mover = self.mover
    if mover:Capturing() then return MHT.Mover.CAPTURING end
    if mover:WaitingToCapture() then return MHT.Mover.WAITING end
    if not self.moveItemGUID then return "Click an item in Advanced mode." end
    if mover:CanContinue() then return "Press Continue to finish the move." end
    if mover:IsZero() then return "Set a distance first." end
    if self.moveOnSelect then return "Click the next item." end
    return "Ready to move."
end

-- Move on select only watches while the player can see the Move tab.
function Window:WatchesSelection()
    return self.moveOnSelect and self.mode == "move" and self.frame:IsShown()
        and not self.placement:Busy() and not self.placement:HasSession() and not self.developer:Busy()
end

-- A move cut short turns Move on select off. A message stays until another item is selected.
function Window:OnMoveMessage(message, halted)
    self:FitToCapture()
    if halted then self.moveOnSelect = false end
    local item = self.mover:SelectedItem()
    self.moveNoteGUID = item and item.decorGUID or false
    self:Refresh()
    if message then self:SetStatus(message) end
end

-- The camera

-- The mouse says what went wrong, beside the window or, when it's closed, in a corner of the screen.
function Window:OnCameraUsed(kind)
    local placement = self.placement
    local preparing = placement:WatchingCamera() == "prepare"
    local capturing = self.mover:Capturing()
    local stopped = placement:CameraUsed(kind)
    local message = stopped or self.mover:CameraUsed(kind)
    if not message then return end
    local what = stopped and (preparing and "prepare" or "build") or capturing and "capture" or "move"
    self.tutorial:OnCameraUsed(what, kind)
end

function Window:WatchCamera()
    local placement, mover = self.placement, self.mover
    local guid = placement.activeGUID or mover:Busy() and mover.guid or nil
    self.camera:Update(placement:WatchingCamera() or mover:WatchingCamera(), guid, placement.state == "asideselect")
end

function Window:SkipItem()
    local ok, skipped, reason = pcall(self.placement.Skip, self.placement)
    if not ok then self.placement:Abort(MHT.Util.ErrorText(skipped))
    elseif not skipped then self:SetStatus(reason) end
end

function Window:SetStatus(message)
    self.footer:SetStatus(message)
end

function Window:OnPlacementMessage(message, completed, total)
    if self.placement.splitPile then
        self.useExistingPile = true
        self.tutorial:Warn(self.placement.splitPile)
        self.placement.splitPile = nil
    end
    self:SaveBuildProgress()
    self:FitToBuild()
    self:SetStatus(message)
    self.developer:OnPlacementMessage(message, completed, total)
    self:UpdateProgress()
    self:UpdateControls()
end

function Window:UpdateProgress(reset)
    local placement, footer = self.placement, self.footer
    self.nextProgress = GetTime() + PROGRESS_INTERVAL
    if self.mode == "move" then
        footer:SetProgress(nil)
        self.preview:SetItemLooks({})
        self.preview:SetCone(false)
        return
    end
    self.preview:SetCone(not placement:HasSession() or placement.stage ~= "preparing" and placement:Completed() == 0)
    local running = not reset and (placement:Busy() or placement:HasSession()) and placement.plan ~= nil
    local plan = running and placement.plan or self.plan
    local total = plan and #plan.items or 0
    footer:SetCount(self:CountText(total, running))
    local shift = IsShiftKeyDown() and true or false
    if running then
        footer:SetTime(placement:RemainingSeconds(shift))
        footer:SetProgress(not placement:Ready() and placement:Progress() or nil)
        self.preview:SetItemLooks(self:ItemLooks())
    else
        self.preview:SetItemLooks({})
        footer:SetTime(plan and MHT.Placement.Estimate(plan, self.useExistingPile, self:PreparedCount(), shift))
        footer:SetProgress(nil)
    end
end

-- The current item stays highlighted between moves, so the preview always shows what comes next.
function Window:ItemLooks()
    local placement, looks = self.placement, {}
    if placement.stage ~= "building" then return looks end
    local _, current = placement:Current()
    for index, item in ipairs(placement.items) do
        looks[index] = index == current and "placing" or item.state == "saved" and "built" or "waiting"
    end
    return looks
end

function Window:CountText(total, running)
    local placement = self.placement
    if total == 0 then return "Items: —" end
    if not running then
        local prepared = self:PreparedCount()
        if prepared > 0 then return string.format("Prepared %d / %d", prepared, total) end
        return string.format("%d items", total)
    end
    if placement.stage == "preparing" then return string.format("Preparing %d / %d", placement.copiesCreated, total) end
    if placement:Ready() then return string.format("%d copies ready", total) end
    return string.format("%d / %d", placement:Completed(), total)
end

function Window:UpdateControls()
    local placement, developer = self.placement, self.developer
    local busy, locked = self:Busy(), self:Locked()
    developer:UpdateControls(placement:Busy() or placement:HasSession(), locked)
    self.settingsPanel:UpdateControls(locked)
    for mode, tab in pairs(self.tabs) do
        tab:SetEnabled(not locked)
        tab:SetSelected(self.mode == mode)
    end
    if self.developerButton then self.developerButton:SetEnabled(not locked) end
    self.footer:SetMode(self.mode == "move" and "move" or "build")
    if self.mode == "move" then
        local blocked = placement:Busy() or placement:HasSession() or developer:Busy() or self.hoverCopy:Busy()
        self.footer:UpdateMove(self.mover, blocked, self.moveOnSelect, self.moveItemGUID ~= nil)
        self.settingsPanel.sections.move:ShowItem(self.moveItemName)
        return
    end
    local canStart = placement:CanPause()
        or not busy and (placement:Ready() or placement:Paused() or not locked and self.plan ~= nil)
    self.footer:Update(placement, canStart, locked, self.useExistingPile)
end

function Window:Update(elapsed)
    if self:ShapeTab() and self.frame:IsShown() and not self:Locked() then
        self.settingsPanel:Section():WatchSelection()
    end
    self:WatchCamera()
    for _, motion in ipairs({ self.placement.motion, self.mover.motion }) do
        if motion:TakeUnsteady() then self.tutorial:Warn("shift") end
    end
    local placement = self.placement
    -- The cross only shows while the step waits for the cursor. The aside click can land anywhere on the copy.
    local away = placement.cursorAway and placement:StateInfo().cursor and placement.cursor
    self.cursorMarker:Show(away or nil, placement.returnHold ~= nil)
    self.developer:Update(elapsed)
    self.hoverCopy:Update(elapsed)
    self.placement:Update(elapsed)
    self.mover:Update(elapsed, self:WatchesSelection())
    if self.refreshPending then
        self.refreshPending = nil
        self:Refresh()
    end
    local shift = IsShiftKeyDown() and true or false
    local due = (self.placement:Busy() or self.mover:Busy()) and GetTime() >= (self.nextProgress or 0)
    if due or shift ~= self.shiftDown then self:UpdateProgress() end
    self.shiftDown = shift
    if self.mode == "move" and not self.hoverCopy:Busy() then
        self:WatchMoveSelection()
        if self.mover:Capturing() then self.settingsPanel:Section():Refresh() end
    end
    -- The storage stays up until the item to copy is chosen, since the player may still need to place it.
    self.chrome:SetSuppressed(self.placement:Busy() and self.placement.state ~= "arming")
    if self.placement:HasSession() then pcall(MHT.Housing.WatchGrid, MHT.Housing) end
    -- The tips are extra, so a mistake in them must not stop a build.
    local ok, reason = pcall(self.tutorial.Update, self.tutorial, elapsed)
    if not ok then self.tutorial:Fail(reason) end
end

function Window:OnEvent(event, ...)
    self.hoverCopy:OnEvent(event, ...)
    self.developer:OnEvent(event, ...)
    self.placement:OnEvent(event, ...)
    self.mover:OnEvent(event, ...)
    if (event == "HOUSE_EDITOR_MODE_CHANGED" or event == "HOUSING_DECOR_PLACE_SUCCESS"
        or event == "HOUSING_STORAGE_UPDATED" or event == "HOUSING_NUM_DECOR_PLACED_CHANGED")
        and not self:Locked() then
        self.settingsPanel:Refresh()
    end
end

function Window:Toggle()
    if self.frame:IsShown() then
        self.frame:Hide()
    else
        self:ApplySavedPosition(self.frame:GetParent() or UIParent)
        self.frame:Show()
        self.frame:Raise()
    end
end

function Window:StatePrefix()
    if not self.compact then return "window" end
    return self.mode == "move" and "moveCompact" or "compact"
end

-- The settings page needs the full window. Closing it goes back to the small one.
function Window:OpenOptions()
    if not self.frame:IsShown() then self:Toggle() end
    if self.optionsOpen then return end
    local compact = self.compact
    self:SetCompact(false)
    self.optionsOpen, self.optionsCompact = true, compact
    self.options:Refresh()
    self:Layout()
end

function Window:CloseOptions()
    if not self.optionsOpen then return end
    local compact = self.optionsCompact
    self.optionsOpen, self.optionsCompact = nil, nil
    self:Layout()
    if compact then self:SetCompact(true) end
end

function Window:ToggleOptions()
    if self.optionsOpen then self:CloseOptions() else self:OpenOptions() end
end

-- Also resets every shape's settings and ends any build.
function Window:ResetWindow()
    self.frame:StopMovingOrSizing()
    self.dragging = false
    if self.placement:Busy() or self.placement:HasSession() then self.placement:End() end
    self.uiState.buildProgress = nil
    local settings = self.settings
    for id in pairs(MHT.Layout.Shapes) do MHT.Layout.Reset(settings, id) end
    for _, tab in pairs(MHT.Layout.Tabs) do settings[tab.key] = tab.order[1] end
    self.uiState.shapeItemID = nil
    self:Refresh()
    for prefix in pairs(SIZES) do
        for _, suffix in ipairs({ "X", "Y", "Width", "Height" }) do
            self.uiState[prefix .. suffix] = nil
        end
    end
    self:Layout()
    self:ApplySavedPosition(self.frame:GetParent() or UIParent)
    self.frame:Show()
    self.frame:Raise()
end

function Window:SavePosition()
    local x, y = centerOffset(self.frame)
    local prefix = self:StatePrefix()
    if x then self.uiState[prefix .. "X"], self.uiState[prefix .. "Y"] = x, y end
end

function Window:ApplySavedPosition(parent)
    local state, prefix = self.uiState, self:StatePrefix()
    self.frame:ClearAllPoints()
    self.frame:SetPoint("CENTER", parent or UIParent, "CENTER",
        state[prefix .. "X"] or state.windowX or 0, state[prefix .. "Y"] or state.windowY or 0)
end

function Window:SaveSize()
    local prefix = self:StatePrefix()
    self.uiState[prefix .. "Width"], self.uiState[prefix .. "Height"] = self.frame:GetSize()
    self:SavePosition()
    self:ApplySavedPosition(self.frame:GetParent())
end

-- In the housing editor, only its child frames stay visible.
function Window:ReopenInEditor()
    if not self.reopenInEditor then return end
    self.reopenInEditor = nil
    if not self.frame:IsShown() then self:Toggle() end
end

function Window:SetHousingParent(parent)
    parent = parent or UIParent
    if self.frame:GetParent() == parent then return end
    self:SavePosition()
    local shown = self.frame:IsShown()
    self.frame:SetParent(parent)
    self:ApplySavedPosition(parent)
    self.frame:SetFrameStrata("FULLSCREEN_DIALOG")
    self.frame:SetFrameLevel((parent.GetFrameLevel and parent:GetFrameLevel() or 0) + 90)
    self.developer:SetParent(parent)
    self.mover:SetHousingParent(parent)
    self.camera:SetHousingParent(parent)
    self.cursorMarker:SetParent(parent)
    self.tutorial.guide:SetParent(parent)
    self.frame:SetShown(shown)
end
