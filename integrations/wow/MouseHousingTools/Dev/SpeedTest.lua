local _, MHT = ...
local Test = {}
Test.__index = Test
MHT.SpeedTest = Test

-- Measures and checks the editor speeds. A capture times the player's own keys over a known length.
-- A test runs the addon's own move, turn or build, so the result can be checked by eye. For each key
-- it ran, the results show how far the frames really let it go.

local WALL_TILE, FLOOR_TILE = 23708, 23553
local SAVE_TIMEOUT = 10
-- A capture with Shift held for only part of it can't tell either speed.
local MIXED = 0.05
local SCALE_KEYS = { ScaleUp = 1, ScaleDown = -1 }
local LOG_KEEP = 100

local function round(value, step)
    return math.floor(value * step + 0.5) / step
end

-- Like Mover.New, but its keys need their own name, since the Move tab's mover already uses "Move".
local function newMover(api, shift, notify)
    local mover = setmetatable({ api = api, shift = shift, notify = notify, motion = MHT.Motion.New(api),
        state = "idle", clicked = false, seen = 0 }, MHT.Mover)
    mover.keys = MHT.KeyCapture.New(api, "SpeedMove", function(message) mover:CaptureStopped(message) end)
    return mover
end

function Test.New(api, placement, settings, notify)
    settings.move = settings.move or { tiles = 3 }
    settings.move.width = nil
    settings.turn = settings.turn or { turns = 2 }
    settings.resize = settings.resize or { tiles = 4, percent = 75 }
    local self = setmetatable({ api = api, placement = placement, settings = settings, notify = notify,
        state = "idle", age = 0, trial = MHT.Speeds.Current(), shift = { x = 0, y = 0, z = 0 },
        motion = MHT.Motion.New(api), results = { entries = {} } }, Test)
    self.mover = newMover(api, self.shift, function(message)
        if self.state ~= "moving" then return end
        self.moverMessage = message
        if message then notify(message) end
    end)
    self.turnCapture = MHT.TurnCapture.New(api, function(message) self:TurnCaptured(message) end)
    return self
end

-- A pile or a build runs in the window's placement, which the footer can pause or end, so the test
-- only watches it then.
function Test:Busy()
    return self.state ~= "idle" and self.state ~= "pile" and self.state ~= "building"
end

function Test:Capturing(part)
    return self.state == (part == "move" and "movecapture" or "turncapture")
end

function Test:SetState(state, message)
    self.state, self.age = state, 0
    self.notify(message)
end

function Test:SetHousingParent(parent)
    self.mover:SetHousingParent(parent)
    self.turnCapture:SetHousingParent(parent)
end

-- Speeds

function Test:SetSpeed(part, key, value)
    self.trial[part][key] = value
    MHT.Speeds.Apply(self.trial)
end

function Test:SpeedsState()
    if not MHT.Util.Same(self.trial, self.settings.saved or MHT.Speeds.Shipped) then return "unsaved" end
    return self.settings.saved and "saved" or "shipped"
end

function Test:SaveSpeeds()
    local shipped = MHT.Util.Same(self.trial, MHT.Speeds.Shipped)
    self.settings.saved = not shipped and MHT.Util.Copy(self.trial) or nil
    self.notify(shipped and "Back to the shipped speeds." or "Speeds saved. Dev mode uses them after /reload too.")
end

function Test:UseShipped()
    self.trial = MHT.Util.Copy(MHT.Speeds.Shipped)
    MHT.Speeds.Apply(self.trial)
    self.notify("Shipped speeds in use. Save speeds to keep them.")
end

-- Results

function Test:BeginResults(title, entries)
    self.results = { title = title, entries = entries or {} }
end

function Test:Watch(motion, entryFor)
    self.watched = motion
    MHT.KeyTally.Watch(motion, function(name, key)
        local entry = entryFor()
        entry.keys[#entry.keys + 1] = { name = name, key = key }
        self.notify(nil)
    end)
end

function Test:Unwatch()
    if self.watched then MHT.KeyTally.Watch(self.watched, nil) end
    self.watched = nil
end

local function shiftNote(key)
    if key.shiftFrames == 0 then return "" end
    if key.shiftFrames == key.frames then return ", Shift held" end
    return string.format(", Shift on %d of %d frames", key.shiftFrames, key.frames)
end

local function keyLine(name, key)
    local planned, counted, unit = MHT.KeyTally.Amounts(name, key)
    local off = counted - planned
    return string.format("%s: wanted %.3f%s, the frames gave %.3f%s. Off by %+.4f%s (%.3f%%), %d frames at %.0f fps, "
        .. "%.4f%s a frame%s.", name, planned, unit, counted, unit, off, unit, planned ~= 0 and 100 * off / planned or 0,
        key.frames, MHT.KeyTally.FPS(key), counted / math.max(1, key.frames), unit, shiftNote(key))
end

-- Where a tile's left and right edges ended up against the plan, from its frame errors. A size error
-- moves each edge by its distance from the resize pivot.
local function tileEdges(entry, width, pivot)
    local dx, ds = 0, 0
    for _, pressed in ipairs(entry.keys) do
        local planned, counted = MHT.KeyTally.Amounts(pressed.name, pressed.key)
        local sign = SCALE_KEYS[pressed.name]
        if sign then
            ds = sign * (counted - planned) / 100
        elseif pressed.name == "Right" or pressed.name == "Left" then
            dx = (pressed.name == "Right" and 1 or -1) * (counted - planned)
        end
    end
    return dx + (-width / 2 - pivot) * ds, dx + (width / 2 - pivot) * ds
end

-- The gap is to the tile on the left, or to the source for the first one. Below zero they overlap.
local function tileLine(entry, gap)
    local size, moves, note = "Size unchanged", {}, ""
    for _, pressed in ipairs(entry.keys) do
        local planned, counted = MHT.KeyTally.Amounts(pressed.name, pressed.key)
        local sign = SCALE_KEYS[pressed.name]
        if sign then
            size = string.format("Size %.3f%% (%+.4f%%)", 100 + sign * counted, sign * (counted - planned))
            note = string.format(" %.0f fps%s.", MHT.KeyTally.FPS(pressed.key), shiftNote(pressed.key))
        else
            moves[#moves + 1] = string.format("%s %+.4f u", pressed.name, counted - planned)
        end
    end
    local moved = #moves > 0 and ". " .. table.concat(moves, ", ") or ""
    local seam = gap and string.format("gap %+.4f u. ", gap) or ""
    return entry.label .. ": " .. seam .. size .. moved .. "." .. note
end

function Test:ResultLines()
    local lines, results = {}, self.results
    local right = 0
    for _, entry in ipairs(results.entries) do
        if entry.text then
            lines[#lines + 1] = entry.text
        elseif entry.label and #entry.keys > 0 then
            local left, nextRight = tileEdges(entry, results.width, results.pivot)
            lines[#lines + 1] = tileLine(entry, right and left - right)
            right = nextRight
        elseif entry.label then
            right = nil
        else
            for _, pressed in ipairs(entry.keys) do lines[#lines + 1] = keyLine(pressed.name, pressed.key) end
        end
    end
    return results.title, lines
end

-- Each finished run goes to MouseHousingToolsDB.devSpeedLog, which WoW writes on /reload.
function Test:Log(message)
    local title, lines = self:ResultLines()
    local entries = {}
    for _, entry in ipairs(self.results.entries) do
        local keys = {}
        for _, pressed in ipairs(entry.keys or {}) do
            local planned, counted, unit = MHT.KeyTally.Amounts(pressed.name, pressed.key)
            local key = MHT.Util.Copy(pressed.key)
            key.name, key.wanted, key.got, key.unit, key.fps = pressed.name, planned, counted, unit,
                MHT.KeyTally.FPS(pressed.key)
            keys[#keys + 1] = key
        end
        entries[#entries + 1] = { label = entry.label, text = entry.text, keys = keys }
    end
    MouseHousingToolsDB = MouseHousingToolsDB or {}
    local log = MouseHousingToolsDB.devSpeedLog or {}
    MouseHousingToolsDB.devSpeedLog = log
    log[#log + 1] = { time = date("%Y-%m-%d %H:%M:%S"), title = title, lines = lines, message = message,
        speeds = MHT.Util.Copy(self.trial), settings = MHT.Util.Copy(self.settings), entries = entries }
    while #log > LOG_KEEP do table.remove(log, 1) end
end

function Test.FrameText()
    local fps = GetFramerate and GetFramerate() or 0
    if fps <= 0 then return "" end
    local p, s, frame = MHT.Motion.StandardProfile, MHT.Motion.ShiftSpeeds, 1 / fps
    return string.format("At %.0f fps one frame is %.4f u (%.4f with Shift), %.3f° (%.3f°) and %.3f%% (%.3f%%).", fps, p.right * frame, p.right * frame * s.move,
        p.rotate * frame, p.rotate * frame * s.turn, p.grow * frame * 100, p.grow * frame * 100 * s.resize)
end

-- Captures

function Test.WallWidth()
    local d = MHT.ItemProfiles.Dimensions(WALL_TILE)
    return d and d[1] or 0
end

function Test:MoveDistance()
    return self.settings.move.tiles * Test.WallWidth()
end

function Test:Capture(part)
    if self:Busy() then return nil, "Wait for the current test to finish." end
    if part == "move" then
        local started, reason = self.mover:StartCapture()
        if not started then return nil, reason end
        self.captured = { plain = 0, shifted = 0 }
        self:SetState("movecapture", "Select the item at the start of the tiles, hold Right until it reaches the end, "
            .. "then Stop. Hold Shift the whole time to measure the Shift speed.")
        return true
    end
    local started, reason = self.turnCapture:Start()
    if not started then return nil, reason end
    self:SetState("turncapture", string.format("Turn the copy %d full turns with your rotate keys until it lines up "
        .. "again, then Stop. Hold Shift the whole time to measure the Shift speed.", self.settings.turn.turns))
    return true
end

function Test:StopCapture()
    if self.state == "movecapture" then
        self.mover:StopCapture()
    elseif self.state == "turncapture" then
        self.turnCapture:Stop()
    end
end

-- Sets the speed from a capture without Shift, or the Shift speed from one with it.
function Test:Captured(part, length, unit, seconds, plain, shifted)
    if seconds <= 0 then return self:SetState("idle", "Nothing was captured.") end
    if plain > MIXED and shifted > MIXED then
        return self:SetState("idle", "Shift changed during the capture, so it can't tell either speed. Capture again "
            .. "with Shift held the whole time, or not at all.")
    end
    local trial, text = self.trial[part], nil
    if shifted > MIXED then
        local shift = round(length / seconds / trial.speed, 100)
        text = string.format("Capture with Shift: %.3f%s in %.3f s, so Shift goes %.2fx (was %.2fx).", length, unit,
            seconds, shift, trial.shift)
        self:SetSpeed(part, "shift", shift)
    else
        local speed = round(length / seconds, part == "turn" and 100 or 10000)
        text = string.format("Capture: %.3f%s in %.3f s, so %.4f%s a second (was %.4f).", length, unit, seconds, speed,
            unit, trial.speed)
        self:SetSpeed(part, "speed", speed)
    end
    self:BeginResults(part == "move" and "Move capture" or "Turn capture", { { text = text } })
    self:Log(text)
    self:SetState("idle", text .. " Test it, then Save speeds.")
end

-- The recorder counts time with Shift at the Shift speed in use, so that's taken back out.
function Test:MoveCaptured()
    local c, reason = self.captured, self.mover.keys.stopReason
    if c.started and reason then return self:SetState("idle", reason) end
    local counted = c.started and math.abs(self.mover.keys.recorder:Snapshot().seconds.x) or 0
    local seconds = c.shifted > MIXED and counted / MHT.Motion.ShiftSpeeds.move or counted
    self:Captured("move", self:MoveDistance(), " u", seconds, c.plain, c.shifted)
end

-- The copy is saved where the player left it, so it doesn't jump back on the next click.
function Test:TurnCaptured(reason)
    if self.state ~= "turncapture" then return end
    local capture, recorder = self.turnCapture, self.turnCapture.recorder
    local selected = self.api:Selected()
    if selected and selected.decorGUID == capture.guid then pcall(self.api.Commit, self.api) end
    if reason then return self:SetState("idle", reason) end
    self:Captured("turn", 360 * self.settings.turn.turns, "°", math.abs(recorder.seconds), recorder.plain,
        recorder.shifted)
end

-- Tests

function Test:TestMove(withShift)
    if self:Busy() then return nil, "Wait for the current test to finish." end
    local move, distance = self.settings.move, self:MoveDistance()
    self.shift.x, self.shift.y, self.shift.z = (move.left and -1 or 1) * distance, 0, 0
    self:BeginResults(string.format("Move test%s: %d tiles, %.3f u to the %s.", withShift and " with Shift" or "",
        move.tiles, distance, move.left and "left" or "right"))
    if withShift then
        self:SetState("moveshift", "Select the item, then hold Shift. It moves once Shift is down.")
        return true
    end
    return self:BeginMove()
end

function Test:BeginMove()
    local entry = { keys = {} }
    self.results.entries[1] = entry
    self:Watch(self.mover.motion, function() return entry end)
    self.state = "moving"
    local moved, reason = self.mover:Move()
    if not moved then
        self:Unwatch()
        self.state = "idle"
        return nil, reason
    end
    return true
end

function Test:PileTurn()
    local identity = MHT.Rotation.Identity()
    return self:Prepare(MHT.Plan.New({ MHT.Plan.Placement(0, 0, 0, identity, 1),
        MHT.Plan.Placement(0, 0, 0, identity, 1) }), false)
end

function Test:TestTurn(withShift)
    if self:Busy() then return nil, "Wait for the current test to finish." end
    local turns = self.settings.turn.turns
    self.withShift = withShift
    self:BeginResults(string.format("Turn test%s: %d full turns, %d°.", withShift and " with Shift" or "", turns,
        360 * turns))
    self:WaitForClick("turnclick", "Click a copy in Advanced mode.")
    return true
end

-- WoW keeps the last item selected, so the test waits for a fresh click.
function Test:WaitForClick(state, message)
    local selected = self.api:Selected()
    self.staleGUID = selected and selected.decorGUID or nil
    self:SetState(state, message)
    if self.api:Mode() ~= Enum.HouseEditorMode.ExpertDecor then self.api:Switch("ExpertDecor") end
end

function Test:Clicked()
    local selected = self.api:Selected()
    local guid = selected and selected.decorGUID
    if self.staleGUID and guid ~= self.staleGUID then self.staleGUID = nil end
    if guid and not self.staleGUID and not selected.isLocked then return guid end
end

function Test:BeginTurn()
    local entry = { keys = {} }
    self.results.entries[1] = entry
    self:Watch(self.motion, function() return entry end)
    local turns = { z = 360 * self.settings.turn.turns }
    self.motion:Begin(MHT.Motion.Phases({ turns = turns }, MHT.Motion.StandardProfile), self.guid, function()
        self:SetState("turnsaving", "Saving the copy...")
        self.api:Commit()
    end)
    self:SetState("turning", "Turning the copy...")
end

-- The copies line up beside the source, edge to edge, so a wrong size leaves gaps or overlaps.
function Test:TestResize(withShift)
    if self:Busy() then return nil, "Wait for the current test to finish." end
    local d, reason = MHT.ItemProfiles.Dimensions(FLOOR_TILE)
    if not d then return nil, reason end
    local count, scale = self.settings.resize.tiles, self.settings.resize.percent / 100
    local identity, items, entries = MHT.Rotation.Identity(), {}, {}
    for i = 1, count do
        local label = "Tile " .. i
        items[i] = MHT.Plan.Placement(d[1] / 2 + d[1] * scale * (i - 0.5), 0, d[3] * (scale - 1) / 2, identity,
            scale, label)
        entries[i] = { label = label, keys = {} }
    end
    local plan = MHT.Plan.New(items, d)
    plan.requires = FLOOR_TILE
    self:BeginResults(string.format("Resize test%s: %d tiles at %g%%, %.4f u wide, counted from the source.",
        withShift and " with Shift" or "", count, scale * 100, d[1] * scale), entries)
    self.results.width, self.results.pivot = d[1], MHT.ItemProfiles.ResizePivot(FLOOR_TILE).x
    return self:Prepare(plan, true)
end

function Test:Prepare(plan, build)
    if self:Busy() then return nil, "Wait for the current test to finish." end
    local started, reason = self.placement:Prepare(plan)
    if not started then return nil, reason end
    self.buildAfter = build
    self:SetState("pile")
    return true
end

function Test:WatchBuild()
    local placement = self.placement
    self:Watch(placement.motion, function()
        local _, index = placement:Current()
        return self.results.entries[index or #self.results.entries]
    end)
end

-- Running

function Test:UpdatePlacement()
    local placement = self.placement
    if self.state == "building" then
        if not placement:HasSession() then
            self:Unwatch()
            self:Log(placement.status)
            self:SetState("idle")
        end
    elseif placement:Ready() then
        if not self.buildAfter then
            placement:End("Pile ready.")
            self:SetState("idle", "Pile ready. Click a copy, then Capture or Test.")
            return
        end
        self:WatchBuild()
        self:SetState("building")
        local started, reason = placement:Build()
        if not started then placement:End(reason) end
    elseif not placement:HasSession() then
        self:SetState("idle", placement.status or "The pile wasn't made.")
    end
end

function Test:Update(elapsed)
    self.age = self.age + elapsed
    local state, mover = self.state, self.mover
    if state == "pile" or state == "building" then return self:UpdatePlacement() end
    if state == "movecapture" and mover:Capturing() then
        local c = self.captured
        c.started = true
        if next(mover.keys.moving) then
            if IsShiftKeyDown() then c.shifted = c.shifted + elapsed else c.plain = c.plain + elapsed end
        end
    end
    if mover:Busy() then mover:Update(elapsed, false) end
    if state == "movecapture" and not mover:Busy() then
        self:MoveCaptured()
    elseif state == "moveshift" then
        if IsShiftKeyDown() and mover:SelectedItem() then
            local moved, reason = self:BeginMove()
            if not moved then self:SetState("idle", reason) end
        end
    elseif state == "moving" and not mover:Busy() then
        self:Unwatch()
        self:Log(self.moverMessage)
        self:SetState("idle", self.moverMessage == "Item moved."
            and "Done. Check the item ends at the other end of the tiles." or self.moverMessage)
    elseif state == "turncapture" then
        self.turnCapture:Update(elapsed)
    elseif state == "turnclick" then
        self.guid = self:Clicked()
        if self.guid and self.withShift then
            self:SetState("turnshift", "Hold Shift. The copy turns once Shift is down.")
        elseif self.guid then
            self:BeginTurn()
        end
    elseif state == "turnshift" then
        local selected = self.api:Selected()
        if not selected or selected.decorGUID ~= self.guid then
            self:Abort("The selection changed, so the test stopped.")
        elseif IsShiftKeyDown() then
            self:BeginTurn()
        end
    elseif state == "turning" then
        local ok, reason = pcall(self.motion.Update, self.motion, elapsed)
        if not ok then self:Abort(MHT.Util.ErrorText(reason)) end
    elseif state == "turnsaving" and self.age > SAVE_TIMEOUT then
        self:Abort("WoW didn't confirm the save.")
    end
end

function Test:OnEvent(event, ...)
    self.mover:OnEvent(event, ...)
    self.turnCapture:OnEvent(event)
    local state = self.state
    if state ~= "turning" and state ~= "turnsaving" then return end
    if event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_LEAVING_WORLD" or event == "HOUSING_DECOR_PLACE_FAILURE" then
        self:Abort("The test was interrupted.")
    elseif event == "HOUSING_DECOR_PLACE_SUCCESS" then
        local guid, _, isNew, isPreview = ...
        if isNew or isPreview then return end
        if state == "turning" then
            self.motion:NoteSaved(guid)
        elseif not guid or guid == self.guid then
            self:Unwatch()
            self.guid = nil
            self:Log("Turn saved.")
            self:SetState("idle", "Done. Check the copy lines up with the other one again.")
        end
    end
end

function Test:Abort(message)
    local state = self.state
    if state == "idle" then return end
    self.state = "idle"
    if state == "pile" or state == "building" then
        self.placement:End(message)
    elseif state == "movecapture" or state == "moving" then
        self.mover:Stop(message)
    elseif state == "turncapture" then
        self.turnCapture:Stop(message)
    elseif state == "turning" then
        self.motion:Stop()
        local selected = self.api:Selected()
        if selected and selected.decorGUID == self.guid then pcall(self.api.Cancel, self.api) end
    end
    self:Unwatch()
    self.guid = nil
    self:SetState("idle", message or "Test stopped.")
end
