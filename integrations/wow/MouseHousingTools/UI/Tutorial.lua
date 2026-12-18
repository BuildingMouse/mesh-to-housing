local _, MHT = ...
local Tutorial = {}
Tutorial.__index = Tutorial
MHT.Tutorial = Tutorial


local GAP = 6
local CURSOR_MARGIN = 40
local EVENT_SECONDS = 25
local WARNING_SECONDS = 5
local WARNING_TIMES = { split = 12, strays = 10, onSource = 10, asideShift = 3 }
-- Big aside piles get a Shift hint once a few copies have moved without it.
local ASIDE_SHIFT_ITEMS = 20
local ASIDE_SHIFT_AFTER = 3

local function placement(self)
    return self.window.placement
end

local function itemCount(self)
    local plan = placement(self).plan or self.window.plan
    return plan and #plan.items or 0
end

local function recent(self, name)
    local event = self.events[name]
    return event and GetTime() - event.time < EVENT_SECONDS and event or nil
end

local function preparing(self)
    return placement(self).stage == "preparing"
end

local function building(self)
    return placement(self).stage == "building"
end

local function check(box)
    return { box.box, box.label }
end

local STEPS = {}

-- Tab tips

STEPS.welcome = {
    text = "Welcome to Mouse Housing Tools! Build any shape with a few clicks of a mouse.",
    skip = true,
    near = function(w) return { w.frame } end,
    fromTop = 210,
}

STEPS.shape = {
    text = "Pick a shape you'd like to build.",
    mark = function(w) return { w.settingsPanel.sections.shapes.shapePicker } end,
}

STEPS.knobs = {
    text = "Adjust it here.",
    mark = function(w) return w.settingsPanel.sections.shapes:KnobFrames() end,
    clip = function(w) return w.settingsPanel.scroll end,
}

STEPS.room = {
    text = "Pick a room to compare sizes.",
    mark = function(w) return { w.roomPicker } end,
}

STEPS.time = {
    text = "This is about how long the build will take.",
    mark = function(w) return { w.footer.clock, w.footer.time } end,
}

STEPS.build = {
    text = function(self)
        if self.window.useExistingPile then
            return string.format("Let's build! Stack %d copies in one spot, then press Build.", itemCount(self))
        end
        if not MHT.Housing:Active() then return "Let's build! Open the housing editor and press Prepare items." end
        return "Let's build! Press Prepare items."
    end,
    mark = function(w) return { w.footer.start } end,
}

STEPS.moveDistance = {
    text = "Type a distance, or press Capture.",
    mark = function(w)
        local move, frames = w.settingsPanel.sections.move, {}
        for _, field in ipairs(move.fields) do frames[#frames + 1] = field.box end
        for _, button in ipairs(move.captureButtons) do frames[#frames + 1] = button end
        return frames
    end,
    done = function(self)
        local mover = self.window.mover
        return mover:Capturing() or mover:WaitingToCapture() or self.state.seen.moveCapture
    end,
}

STEPS.moveButton = {
    text = "Now click any item and press Move item. I'll move it for you.",
    mark = function(w) return { w.footer.move } end,
    done = function(self) return self.window.mover.state == "moving" end,
}

STEPS.moveUndo = {
    text = "You can press Undo to move it back.",
    mark = function(w) return { w.footer.undo } end,
    ready = function(self) return not self.window.mover:Busy() end,
    done = function(self) return self.window.mover.undone == true end,
}

STEPS.moveSmall = {
    text = "You can make the window smaller here.",
    mark = function(w) return { w.sizeButton } end,
    ready = function(self) return not self.window.mover:Busy() end,
    done = function(self) return self.window.compact end,
}

STEPS.moveOnSelect = {
    text = "You can move on select.",
    mark = function(w) return check(w.footer.onSelect) end,
    done = function(self) return self.window.moveOnSelect == true end,
}

STEPS.moveClick = {
    text = "Now click the items you want to move.",
    near = function(w) return { w.footer.onSelect } end,
    unless = function(self) return not self.window.moveOnSelect end,
    done = function(self) return self.window.mover.state == "moving" end,
}

STEPS.moveDone = {
    text = "Well done! You can move whole builds this way.",
    near = function(w) return { w.footer.onSelect } end,
    unless = function(self) return not self.window.moveOnSelect end,
    ready = function(self) return not self.window.mover:Busy() end,
}

STEPS.moveBig = {
    text = "Make the window bigger here to get back to the other tabs.",
    mark = function(w) return { w.sizeButton } end,
    unless = function(self) return not self.window.compact end,
    done = function(self) return not self.window.compact end,
}

-- Tips for what happens during a build or a move.

STEPS.shortage = {
    when = function(self) return recent(self, "shortage") and not placement(self):HasSession() end,
    text = function(self)
        local event = self.events.shortage
        if event.kind == "budget" then return "That's more than your remaining budget. Lower the item count." end
        return string.format("You need %d of this item in storage!", event.count)
    end,
}

STEPS.stack = {
    when = function(self) return preparing(self) and placement(self).state == "arming" end,
    text = "Hover the item you want and keep still.",
}

STEPS.cursor = {
    when = function(self)
        local p = placement(self)
        return preparing(self) and p.cursorAway == true and p:StateInfo().cursor == true
    end,
    text = "Put your cursor back so the cross turns green, then wait.",
}

STEPS.aside = {
    when = function(self)
        local p = placement(self)
        return preparing(self) and p.pile == "aside" and p.state == "asideselect"
    end,
    text = "Click the new copy without moving the mouse. I'll move it aside.",
}

STEPS.fast = {
    when = function(self)
        return preparing(self) and placement(self).pile == "source" and not self.state.seen.aside
    end,
    text = "Keep still while I make copies.",
}

STEPS.ready = {
    when = function(self) return placement(self):Ready() end,
    text = "Your pile is ready! Make sure all the copies are in one spot.",
}

STEPS.readyBuild = {
    when = function(self) return placement(self):Ready() and self.state.seen.ready end,
    text = "Press Build, then click the copies one at a time. I'll move them for you.",
    mark = function(w) return { w.footer.start } end,
}

STEPS.camera = {
    when = function(self) return building(self) and placement(self).state == "aligning" end,
    text = "Please point your camera straight at the pile, lined up with the grid, like in the preview. "
        .. "I'll start when you close this.",
    near = function(w) return { w.preview.frame } end,
    markClose = true,
}

STEPS.fromPile = {
    when = function(self)
        local p = placement(self)
        return building(self) and p.fromPile and p.state == "select" and p:Completed() == 0
    end,
    text = "Click the copies one at a time. I'll move them for you.",
}

STEPS.handsOff = {
    when = function(self) return building(self) and placement(self):Completed() == 0 end,
    text = "Please don't move the camera while I move items, or it'll ruin the build.",
}

STEPS.pause = {
    when = function(self)
        local p = placement(self)
        return building(self) and p:Busy() and p:Completed() >= 2 and #p.items > 2
    end,
    text = "You can pause or end the build here.",
    mark = function(w) return { w.footer.start, w.footer.stop } end,
}

-- After the player pauses, when the next item is a fresh one. Other pauses have their own messages.
STEPS.paused = {
    when = function(self)
        local p = placement(self)
        if not building(self) or not p:Paused() then return false end
        local item = p:Current()
        return item ~= nil and item.state == "waiting"
    end,
    text = "Press Resume, then click the next item.",
    mark = function(w) return { w.footer.start } end,
}

STEPS.shift = {
    when = function(self)
        local p = placement(self)
        return building(self) and p:Busy() and (p:Completed() >= 2 or IsShiftKeyDown())
    end,
    text = "Holding Shift moves items faster, but less precisely.",
    topic = "shift",
}

STEPS.finished = {
    when = function(self) return recent(self, "finished") and not placement(self):HasSession() end,
    text = function(self)
        local event = self.events.finished
        if event.saved == event.total then return "All done! Have fun building!" end
        return "Have fun building!"
    end,
    seconds = 10,
}

STEPS.moveWaiting = {
    when = function(self) return self.window.mode == "move" and self.window.mover:WaitingToCapture() end,
    text = "Select an item in Advanced mode.",
    mark = function(w) return w.settingsPanel.sections.move.captureButtons end,
}

STEPS.moveCapture = {
    when = function(self) return self.window.mode == "move" and self.window.mover:Capturing() end,
    text = "Move the item with your movement keys, then press Stop capture. I'll remember the distance.",
    mark = function(w) return w.settingsPanel.sections.move.captureButtons end,
}

local TRACKS = {
    shapes = { "welcome", "shape", "knobs", "room", "time", "build" },
    move = { "welcome", "moveDistance", "moveButton", "moveUndo", "moveSmall", "moveOnSelect", "moveClick", "moveDone", "moveBig" },
}

local SITUATIONS = { "shortage", "cursor", "stack", "aside", "fast", "ready", "readyBuild", "camera", "fromPile",
    "handsOff", "paused", "pause", "shift", "finished", "moveWaiting", "moveCapture" }
local IS_SITUATION = {}
for _, id in ipairs(SITUATIONS) do IS_SITUATION[id] = true end

-- Warnings

local function dont(kind)
    return kind == "character" and "walk" or MHT.Placement.DONT[kind]
end

local WARNINGS = {
    prepare = function(event)
        return "Please don't " .. dont(event.kind) .. " while I make copies. Press the button again to continue."
    end,
    build = function(event)
        return "Please don't " .. dont(event.kind) .. " while I move items. Press Resume and click the same item."
    end,
    move = function(event) return "Please don't " .. dont(event.kind) .. " while I move items." end,
    capture = function(event) return "Please don't " .. dont(event.kind) .. " while I capture." end,
    shift = function() return "Please don't press Shift so often while I move items." end,
    split = function() return "Looks like your copies aren't all in one spot. Put them in one pile first. The Move tab can help." end,
    asideShift = function() return "You can hold Shift to move the copies aside faster." end,
    strays = function() return "Looks like a copy or two ended up off the pile. Put them back before you build." end,
    onSource = function() return "A copy or two stayed on the item you copied. Move them onto the pile before you build." end,
}

-- Warnings that go away as soon as the player does what they ask.
local WARNING_DONE = {
    prepare = function(self) return placement(self):Busy() end,
}

local WARNING_MARKS = {
    prepare = function(w) return { w.footer.start } end,
    build = function(w) return { w.footer.start } end,
    move = function(w) return { w.footer.move } end,
    split = function(w) return { w.tabs.move } end,
    onSource = function(w) return { w.tabs.move } end,
}

-- Setup

function Tutorial.New(window)
    local state = window.uiState.tutorial
    if type(state) ~= "table" then state = {} end
    state.seen = state.seen or {}
    window.uiState.tutorial = state
    local p = window.placement
    local running = p:HasSession()
    local self = setmetatable({ window = window, state = state, events = {}, hadSession = running,
        lastStage = p.stage, enabled = MHT.preferences.showTutorial }, Tutorial)
    if running then self:SeeTrack() end
    self.guide = MHT.Guide.New(window.frame:GetParent() or UIParent, window.frame, function() self:Close() end,
        function() self:TurnOff() end)
    return self
end

-- The Shapes tab starts with no shape until the player picks one
function Tutorial:ChoosingShape()
    return self.enabled and not self.failed and not self.state.seen.shape and not self.window.hadSettings
        and not placement(self):HasSession()
end

function Tutorial:ShapePicked()
    self.state.seen.shape = true
end

function Tutorial:SeeTrack()
    for _, id in ipairs(TRACKS[self.window.mode] or {}) do self.state.seen[id] = true end
end

function Tutorial:Waiting(id)
    return self.enabled and not self.failed and not self.state.seen[id]
end

function Tutorial:Restart()
    self.state = { seen = {} }
    self.window.uiState.tutorial = self.state
    self.events, self.current, self.failed, self.warning = {}, nil, nil, nil
    self.enabled = true
    MHT.Preferences.TutorialPending(true)
    self.window:Refresh()
end

function Tutorial:TurnOff()
    self.state.off = true
    self.enabled = false
    MHT.Preferences.TutorialPending(false)
    self.current = nil
    self.guide:Hide()
    self.window:Refresh()
end

function Tutorial:Fail(reason)
    self.failed, self.current, self.warning = true, nil, nil
    pcall(self.guide.Hide, self.guide)
    pcall(self.window.Refresh, self.window)
    if MHT.DEV_MODE then geterrorhandler()(reason) end
end

function Tutorial:Close()
    local id = self.current
    if id then self.state.seen[id] = true end
    self.current = nil
    self.guide:Hide()
    if id == "shape" then self.window:Refresh() end
end

-- What happened

function Tutorial:Warn(kind, event)
    local tip = self.displayed and STEPS[self.current]
    if tip and tip.topic == kind then return end
    self.warning = { step = { text = WARNINGS[kind](event or {}), mark = WARNING_MARKS[kind], warning = true },
        done = WARNING_DONE[kind], shown = 0, seconds = WARNING_TIMES[kind] or WARNING_SECONDS }
end

function Tutorial:OnCameraUsed(what, kind)
    self:Warn(what, { kind = kind })
end

function Tutorial:WatchSession()
    local p = placement(self)
    local running = p:HasSession()
    if running and not self.hadSession then
        self.events.shortage, self.events.finished = nil, nil
        self.asideShiftTold = false
        self:SeeTrack()
    elseif not running and self.hadSession then
        if self.lastStage == "building" then
            self.events.finished = { time = GetTime(), saved = p:CountItems("saved"),
                skipped = p:CountItems("skipped"), total = #p.items }
        elseif p.shortage then
            self.events.shortage = { time = GetTime(), kind = p.shortage, count = itemCount(self) }
        end
    end
    self.hadSession = running
    self.lastStage = running and p.stage or nil
    if not self.asideShiftTold and preparing(self) and p.pile == "aside" and #p.plan.items > ASIDE_SHIFT_ITEMS
        and p:MovedAside() >= ASIDE_SHIFT_AFTER and not p.asideShiftUsed then
        self.asideShiftTold = true
        self:Warn("asideShift")
    end
end


function Tutorial:Pick()
    if not self.enabled then return nil end
    local seen = self.state.seen
    for _, id in ipairs(SITUATIONS) do
        if not seen[id] and STEPS[id].when(self) then return id end
    end
    if placement(self):HasSession() then return nil end
    for _, id in ipairs(TRACKS[self.window.mode] or {}) do
        local step = STEPS[id]
        if not seen[id] and step.unless and step.unless(self) then seen[id] = true end
        if not seen[id] then
            if step.ready and not step.ready(self) then return nil end
            return id
        end
    end
end

function Tutorial:Leave(id)
    if IS_SITUATION[id] and self.displayed and not STEPS[id].when(self) then self.state.seen[id] = true end
end

function Tutorial:UpdateWarning(elapsed)
    local warning = self.warning
    if not warning then return false end
    if warning.shown >= warning.seconds or warning.done and warning.done(self) then
        self.warning = nil
        self.guide:Hide()
        return false
    end
    if self:Show(warning.step) then warning.shown = warning.shown + elapsed end
    return true
end

function Tutorial:Update(elapsed)
    if self:UpdateWarning(elapsed) or self.failed then return end
    if self.window.optionsOpen then
        self.guide:Hide()
        return
    end
    self:WatchSession()
    local id = self:Pick()
    if id ~= self.current then
        if self.current then self:Leave(self.current) end
        self.current, self.shownFor, self.displayed = id, 0, false
    end
    if not id then
        self.guide:Hide()
        return
    end
    local step = STEPS[id]
    if step.done and step.done(self) or step.seconds and self.shownFor >= step.seconds then
        self.state.seen[id] = true
        self.current = nil
        self.guide:Hide()
        return
    end
    if self:Show(step) then
        if MHT.preferences.showTutorial then MHT.Preferences.TutorialPending(false) end
        self.displayed = true
        self.shownFor = self.shownFor + elapsed
    end
end

-- Placing the guide

local function regionScale(region)
    if region.GetEffectiveScale then return region:GetEffectiveScale() end
    return region:GetParent():GetEffectiveScale()
end

local function regionRect(region)
    local left, bottom, width, height = region:GetRect()
    if not left or region:GetObjectType() ~= "FontString" then return left, bottom, width, height end
    local textWidth, textHeight = math.min(width, region:GetStringWidth()), math.min(height, region:GetStringHeight())
    local justify, vertical = region:GetJustifyH(), region:GetJustifyV()
    if justify == "RIGHT" then left = left + width - textWidth
    elseif justify == "CENTER" then left = left + (width - textWidth) / 2 end
    if vertical == "TOP" then bottom = bottom + height - textHeight
    elseif vertical ~= "BOTTOM" then bottom = bottom + (height - textHeight) / 2 end
    return left, bottom, textWidth, textHeight
end

local function bounds(regions, frame, clip)
    local scale, box = frame:GetEffectiveScale(), nil
    for _, region in ipairs(regions or {}) do
        if region and region:IsVisible() then
            local left, bottom, width, height = regionRect(region)
            if left and width > 0 and height > 0 then
                local s = regionScale(region) / scale
                left, bottom, width, height = left * s, bottom * s, width * s, height * s
                box = box or { left = left, bottom = bottom, right = left + width, top = bottom + height }
                box.left, box.bottom = math.min(box.left, left), math.min(box.bottom, bottom)
                box.right, box.top = math.max(box.right, left + width), math.max(box.top, bottom + height)
            end
        end
    end
    if box and clip then
        local limit = bounds({ clip }, frame)
        if not limit then return nil end
        box.left, box.right = math.max(box.left, limit.left), math.min(box.right, limit.right)
        box.bottom, box.top = math.max(box.bottom, limit.bottom), math.min(box.top, limit.top)
        if box.right <= box.left or box.top <= box.bottom then return nil end
    end
    return box
end

function Tutorial:Show(step)
    local w, guide = self.window, self.guide
    local text = type(step.text) == "function" and step.text(self) or step.text
    guide:HighlightClose(step.markClose == true)
    if not w.frame:IsShown() then
        if not step.warning then
            guide:Hide()
            return false
        end
        guide:SetMessage(text, false, false)
        guide:PlaceInCorner()
        return true
    end
    -- The guide is anchored to the window, so it follows a drag
    if w.dragging and guide.frame:IsShown() then return true end
    local frame = w.frame
    local marked = step.mark and bounds(step.mark(w, self), frame, step.clip and step.clip(w))
    if step.mark and not marked and not step.warning then
        guide:Hide()
        return false
    end
    local width, height, bubbleHeight = guide:SetMessage(text, step.skip == true, not step.warning)
    local target = marked or bounds(step.near and step.near(w) or { w.footer.frame }, frame)
    if not target then
        guide:Hide()
        return false
    end

    local scale = frame:GetEffectiveScale()
    local screenWidth = GetScreenWidth() * UIParent:GetEffectiveScale() / scale
    local screenHeight = GetScreenHeight() * UIParent:GetEffectiveScale() / scale
    local left, bottom, frameWidth, frameHeight = frame:GetRect()
    local middle = step.fromTop and bottom + frameHeight - math.min(step.fromTop, frameHeight / 2)
        or (target.top + target.bottom) / 2
    local top = math.max(height, math.min(screenHeight, guide:TopFor(middle)))
    local sides = {
        { x = left - GAP - width, flipped = false },
        { x = left + frameWidth + GAP, flipped = true },
    }
    local right = (target.left + target.right) / 2 > left + frameWidth / 2
    if guide.frame:IsShown() and self.placed == step then right = guide.flipped end
    if right then sides[1], sides[2] = sides[2], sides[1] end
    local spot = preparing(self) and placement(self).cursor
    local function clear(x)
        if not spot then return true end
        local sx, sy = spot.x / scale, spot.y / scale
        return sx < x - CURSOR_MARGIN or sx > x + width + CURSOR_MARGIN
            or sy < top - height - CURSOR_MARGIN or sy > top + CURSOR_MARGIN
    end
    local chosen
    for _, side in ipairs(sides) do
        if side.x >= 0 and side.x + width <= screenWidth and clear(side.x) then chosen = side; break end
    end
    if not chosen then
        local onRight = screenWidth - left - frameWidth > left
        local x = onRight and left + frameWidth + GAP or left - GAP - width
        chosen = { x = math.max(0, math.min(screenWidth - width, x)), flipped = onRight }
        if not clear(chosen.x) then
            guide:Hide()
            return false
        end
    end
    guide:Place(frame, chosen.x, top, chosen.flipped)
    guide:Highlight(frame, marked)
    self.placed = step
    return true
end
