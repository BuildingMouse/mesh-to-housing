local _, MHT = ...
local Motion = {}
Motion.__index = Motion
MHT.Motion = Motion
local copy = MHT.Util.Copy

-- Moves the selected item by holding the editor's keys for timed durations. Shift speeds the editor
-- up, so time held with Shift counts for more.

local PHASE_WAIT = 0.08
-- A key is held for at least a frame, so a shorter press would overshoot by more than it moves.
local SHORTEST = 0.008
-- Shift changing while keys are down costs up to a frame at the wrong speed, so too many changes are reported.
local FLIPS, FLIP_SECONDS = 3, 10
-- WoW saves an item once it has been still for half a second, and keys pressed soon after a save lose part of
-- their move. The save a reset causes settles quicker than WoW's own.
local SAVE_AT, SAVE_WAIT = 0.5, 1
local RESET_SETTLE, OWN_SETTLE = 0.3, 0.75
-- The first key also waits for the server to answer the selection, though not forever.
local ANSWER_TIMEOUT = 3
local unanswered, lastSelection = 0, nil

-- Measured editor speeds: units, scale or degrees per second.
Motion.StandardProfile = { right = 1.0037, forward = 1.0037, up = 1.0037, grow = 0.195, shrink = 0.195,
                           rotate = 45, firstRotationAxis = 1 }

-- How many times faster each kind of edit goes while the player holds Shift, measured in game.
Motion.ShiftSpeeds = { move = 5, resize = 2.5, turn = 2 }
local RING_INDEX = { x = 1, y = 2, z = 3 }
local KIND = { Right = "move", Left = "move", Forward = "move", Back = "move", Up = "move", Down = "move",
    ScaleUp = "resize", ScaleDown = "resize", RotateLeft = "turn", RotateRight = "turn" }

function Motion.Phases(edit, profile)
    local move = {}
    for _, axis in ipairs({ { "x", "right", "Right", "Left" }, { "y", "forward", "Forward", "Back" },
                            { "z", "up", "Up", "Down" } }) do
        local value = edit[axis[1]] or 0
        if math.abs(value) / profile[axis[2]] >= SHORTEST then
            move[#move + 1] = { name = value > 0 and axis[3] or axis[4], duration = math.abs(value) / profile[axis[2]] }
        end
    end
    local translation = { mode = "Translate", label = "Moving", controls = move }
    local resizing
    if edit.scale then
        local controls, growing = {}, edit.scale > 1
        if edit.scale ~= 1 then
            controls[1] = { name = growing and "ScaleUp" or "ScaleDown",
                            duration = math.abs(edit.scale - 1) / profile[growing and "grow" or "shrink"] }
        end
        resizing = { mode = "Scale", label = "Resizing", reset = true, controls = controls }
    end
    local result = { translation }
    if resizing then result[2] = resizing end
    local turns = {}
    for axis, angle in pairs(edit.turns or {}) do
        if math.abs(angle) / profile.rotate >= SHORTEST then turns[axis] = angle end
    end
    if next(turns) then
        result[#result + 1] = { mode = "Rotate", label = "Rotating", controls = {} }
        local first, previous = profile.firstRotationAxis or 1, nil
        for _, axis in ipairs(edit.order or { "x", "y", "z" }) do
            local i, angle = RING_INDEX[axis], turns[axis] or 0
            if angle ~= 0 then
                result[#result + 1] = {
                    label = "Rotating",
                    cycles = previous and (i - previous) % 3 or (i - first) % 3 + 1,
                    controls = { { name = angle > 0 and "RotateRight" or "RotateLeft",
                                   duration = math.abs(angle) / profile.rotate } },
                }
                previous = i
            end
        end
    end
    if #result > 1 then result[#result + 1] = { mode = "Translate", label = "Finishing", controls = {} } end
    return result
end

local function clock()
    return GetTime and GetTime() or 0
end

local function ping()
    if not GetNetStats then return 0 end
    local _, _, home, world = GetNetStats()
    return math.max(home or 0, world or 0) / 1000
end

local function speed(name, shift)
    return shift and Motion.ShiftSpeeds[KIND[name]] or 1
end

local function longest(controls, shift)
    local duration = 0
    for _, control in ipairs(controls) do duration = math.max(duration, control.duration / speed(control.name, shift)) end
    return duration
end

function Motion.Seconds(phases, shift)
    local total = 0
    for _, phase in ipairs(phases) do total = total + PHASE_WAIT + longest(phase.controls, shift) end
    return total
end

function Motion.MovePhases(target, item)
    return Motion.Phases(MHT.Maneuver.For(target, item), Motion.StandardProfile)
end

function Motion.New(api)
    return setmetatable({ api = api, active = {}, shiftFlips = {} }, Motion)
end

function Motion:MoveTo(target, item, guid, done, onPhase)
    self:Begin(Motion.MovePhases(target, item), guid, done, onPhase)
end

function Motion:Shift(shift, guid, done)
    self:Begin(Motion.Phases(shift, Motion.StandardProfile), guid, done)
end

function Motion:Begin(queue, guid, done, onPhase)
    self:Stop()
    self.queue, self.guid, self.done, self.onPhase = queue, guid, done, onPhase
    self.submode, self.rotationAxis = nil, nil
    self.still, self.savedAt, self.ownSave, self.resetAt = nil, nil, nil, nil
end

-- Placing a copy in Basic mode never gets an answer, so only Advanced mode counts.
function Motion.NoteSelection(event, selected)
    if event == "HOUSING_EXPERT_MODE_SELECTED_TARGET_CHANGED" and selected then
        unanswered, lastSelection = unanswered + 1, clock()
    elseif event == "HOUSE_EDITOR_MODE_CHANGED" then
        unanswered = 0
    elseif event == "HOUSING_DECOR_SELECT_RESPONSE" then
        unanswered = math.max(0, unanswered - 1)
    end
end

function Motion.WaitingForSelection()
    if unanswered > 0 and clock() - lastSelection >= ANSWER_TIMEOUT then unanswered = 0 end
    return unanswered > 0
end

-- WoW saved the moving item, after a reset or by itself.
function Motion:NoteSaved(guid)
    if self.queue and guid == self.guid and not next(self.active) then
        self.savedAt, self.ownSave = clock(), self.resetAt ~= clock()
    end
end

function Motion:SettleTime(own)
    return own and OWN_SETTLE + math.min(ping(), ANSWER_TIMEOUT) or RESET_SETTLE
end

function Motion:WaitingForSave(elapsed)
    if self.savedAt and clock() - self.savedAt < self:SettleTime(self.ownSave) then return true end
    -- A key started in the frames just before WoW's own save lands would lose its start, so wait for the save.
    return self.still ~= nil and not self.ownSave and self.still + 2 * elapsed >= SAVE_AT and self.still < SAVE_WAIT
end

function Motion:Checkpoint()
    if not self.queue then return nil end
    local queue = {}
    if self.submode then
        local first = Motion.StandardProfile.firstRotationAxis
        queue[1] = { mode = self.submode, label = "Resuming", controls = {},
            reset = self.phase and self.phase.reset and not self.phase.resetDone or nil,
            cycles = self.submode == "Rotate" and self.rotationAxis and (self.rotationAxis - first) % 3 + 1 or 0 }
    end
    if self.phase then
        local controls = {}
        if not self.phase.started then
            controls = copy(self.phase.controls)
        else
            for name, remaining in pairs(self.active) do controls[#controls + 1] = { name = name, duration = remaining } end
        end
        if #controls > 0 then queue[#queue + 1] = { label = self.phase.label or "Resuming", controls = controls } end
    end
    for _, phase in ipairs(self.queue) do queue[#queue + 1] = copy(phase) end
    return queue
end

function Motion:Resume(checkpoint, guid, done, onPhase)
    self:Begin(copy(checkpoint), guid, done, onPhase)
end

function Motion:Stop()
    for name in pairs(self.active) do
        pcall(self.api.Increment, self.api, name, false)
    end
    self.active, self.queue, self.phase = {}, nil, nil
end

function Motion:Speed(name, shift)
    return speed(name, shift)
end

function Motion:NoteShiftFlip()
    local now, flips = GetTime and GetTime() or 0, self.shiftFlips
    flips[#flips + 1] = now
    while now - flips[1] > FLIP_SECONDS do table.remove(flips, 1) end
    if #flips >= FLIPS then self.shiftFlips, self.unsteady = {}, true end
end

function Motion:TakeUnsteady()
    local unsteady = self.unsteady
    self.unsteady = nil
    return unsteady
end

function Motion:RemainingSeconds(shift)
    if not self.queue then return 0 end
    local current = 0
    if self.phase and self.phase.started then
        for name, remaining in pairs(self.active) do current = math.max(current, remaining / self:Speed(name, shift)) end
    elseif self.phase then
        current = (self.phase.wait or PHASE_WAIT) + longest(self.phase.controls, shift)
    end
    return current + Motion.Seconds(self.queue, shift)
end

function Motion:IsTranslating()
    return self.submode == "Translate" and next(self.active) ~= nil
end

function Motion:PreparingPhase()
    return self.phase ~= nil and not self.phase.started
end

-- The editor changes submode a few frames late; keys held before then act in the old one.
function Motion:SubmodeReady()
    return not self.submode or self.api:InSubmode(self.submode)
end

function Motion:WaitForSubmode(elapsed)
    self.phase.modeWait = (self.phase.modeWait or 0) + elapsed
    if self.phase.modeWait > 3 then error("Editing mode did not become ready. Click the copy again.") end
end

function Motion:Update(elapsed)
    if not self.queue then return end
    local selected = self.api:Selected()
    -- The selection can drop for a moment while the submode changes.
    if not selected and self:PreparingPhase() then self:WaitForSubmode(elapsed); return end
    if not selected or selected.decorGUID ~= self.guid then error("Selection changed; placement stopped.") end
    if elapsed > 0.25 and next(self.active) then error("Frame delay interrupted timed movement. Try again.") end
    if next(self.active) then self.still = 0 elseif self.still then self.still = self.still + elapsed end
    if not self.phase then
        self.phase = table.remove(self.queue, 1)
        if not self.phase then
            local done = self.done
            self.queue = nil
            done()
            return
        end
        if self.phase.mode then
            self.submode = self.phase.mode
            if self.submode == "Rotate" then self.rotationAxis = nil end
            self.api:PrepareSubmode(self.phase.mode)
            if not self.queue then return end
        end
        self.phase.setup = true
    end
    if self.phase.setup then
        if not self:SubmodeReady() then self:WaitForSubmode(elapsed); return end
        if self.phase.reset and not self.phase.resetDone then
            -- Reset acts on the active submode: resetting before Scale is active would undo the move.
            self.phase.resetDone, self.resetAt = true, clock()
            self.api:ResetSubmode()
            if not self.queue then return end
            if not self:SubmodeReady() then self:WaitForSubmode(elapsed); return end
        end
        self.phase.setup = nil
        for _ = 1, self.phase.cycles or 0 do
            self.rotationAxis = self.rotationAxis and self.rotationAxis % 3 + 1 or Motion.StandardProfile.firstRotationAxis
            self.api:CycleRotationAxis()
            if not self.queue then return end
        end
        if self.onPhase then self.onPhase(self.phase.label) end
        if not self.queue then return end
        self.phase.wait = PHASE_WAIT
        return
    end
    if self.phase.wait then
        self.phase.wait = math.max(0, self.phase.wait - elapsed)
        if self.phase.wait > 0 then return end
        if not self:SubmodeReady() then self:WaitForSubmode(elapsed); return end
        if #self.phase.controls > 0 and (Motion.WaitingForSelection() or self:WaitingForSave(elapsed)) then return end
        self.phase.wait = nil
        self.savedAt, self.ownSave, self.resetAt = nil, nil, nil
        local shift = IsShiftKeyDown() and true or false
        for _, control in ipairs(self.phase.controls) do
            -- A press lasts at least a frame, so one under half a frame is closer to the mark if skipped.
            if control.duration / self:Speed(control.name, shift) >= elapsed / 2 then
                self.active[control.name] = control.duration
                self.api:Increment(control.name, true)
                if not self.queue then return end
            end
        end
        self.phase.started = true
        self.lastShift = shift
        return
    end
    local shift = IsShiftKeyDown() and true or false
    if self.lastShift ~= nil and shift ~= self.lastShift and next(self.active) then self:NoteShiftFlip() end
    self.lastShift = shift
    for name, remaining in pairs(self.active) do
        local step = elapsed * self:Speed(name, shift)
        remaining = remaining - step
        -- Keys only let go on a frame, so stop on whichever frame lands nearer the mark.
        if remaining < step / 2 then
            self.api:Increment(name, false)
            self.active[name] = nil
        else
            self.active[name] = remaining
        end
    end
    if not next(self.active) then self.phase = nil end
end
