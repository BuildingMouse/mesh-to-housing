local _, MHT = ...
local Mover = {}
Mover.__index = Mover
MHT.Mover = Mover

-- Moves the selected item by a set distance, or captures that distance from the player's own move.

local SAVE_TIMEOUT = 10
local SPEEDS = { x = "right", y = "forward", z = "up" }
local BACK = " WoW put the item back where it was."
Mover.CAPTURING = "Use your movement keys, not the mouse, and keep the camera still."
Mover.WAITING = "Select an item in Advanced mode to capture its move."

local function round(value)
    return math.floor(value * 1000 + 0.5) / 1000
end

local KEYS = { Right = { "x", 1 }, Left = { "x", -1 }, Forward = { "y", 1 }, Back = { "y", -1 }, Up = { "z", 1 },
    Down = { "z", -1 } }

-- How much of a move a checkpoint still has to make.
local function left(checkpoint)
    local distance = { x = 0, y = 0, z = 0 }
    for _, phase in ipairs(checkpoint or {}) do
        for _, control in ipairs(phase.controls) do
            local key = KEYS[control.name]
            if key then
                local axis, sign = key[1], key[2]
                distance[axis] = distance[axis] + sign * control.duration * MHT.Motion.StandardProfile[SPEEDS[axis]]
            end
        end
    end
    return distance
end

function Mover.New(api, shift, notify)
    local self = setmetatable({ api = api, shift = shift, notify = notify, motion = MHT.Motion.New(api),
        state = "idle", clicked = false, seen = 0 }, Mover)
    self.keys = MHT.KeyCapture.New(api, "Move", function(message) self:CaptureStopped(message) end)
    return self
end

function Mover:Busy()
    return self.state ~= "idle"
end

function Mover:Capturing()
    return self.state == "capturing"
end

function Mover:WaitingToCapture()
    return self.state == "waiting"
end

function Mover:IsZero()
    local shift = self.shift
    return shift.x == 0 and shift.y == 0 and shift.z == 0
end

function Mover:SetHousingParent(parent)
    self.keys:SetHousingParent(parent)
end

function Mover:Advanced()
    return self.api:Active() and self.api:Mode() == Enum.HouseEditorMode.ExpertDecor
end

function Mover:SelectedItem()
    return self:Advanced() and self.api:Selected() or nil
end

function Mover:StillSelected(guid)
    local selected = self:SelectedItem()
    return selected and selected.decorGUID == guid
end

function Mover:Move()
    if self:Busy() then return nil, "Wait for the current move to finish." end
    if not self:Advanced() then return nil, "Switch to Advanced mode and select an item." end
    local selected = self.api:Selected()
    if self:IsZero() then return nil, "Set a distance first, or capture one." end
    if not selected then return nil, "Select an item first." end
    self:Begin(selected.decorGUID, MHT.Util.Copy(self.shift), { x = 0, y = 0, z = 0 }, "Item moved.")
    return true
end

-- An undo is a move the other way. Either kind keeps how far the item was from where it started.
function Mover:Begin(guid, shift, before, done)
    self.guid, self.handled, self.resume = guid, guid, nil
    self.trip = { shift = shift, before = before, done = done }
    self.state = "moving"
    self.motion:Shift(shift, guid, function() self:Save(done, true) end)
    self.notify("Moving the item...")
end

-- How far the item is from where it was before its last move, once the trip so far is saved.
function Mover:Made(checkpoint)
    local trip, rest, made = self.trip, left(checkpoint), {}
    for axis in pairs(SPEEDS) do made[axis] = round(trip.before[axis] + trip.shift[axis] - rest[axis]) end
    return made
end

-- Undo takes any item back by the whole distance. Only the last move that stopped partway is kept,
-- so that item goes back just as far as it got.
function Mover:Remember(guid, made, cut)
    if cut and (made.x ~= 0 or made.y ~= 0 or made.z ~= 0) then
        self.stopped = { guid = guid, made = made }
    elseif self.stopped and self.stopped.guid == guid then
        self.stopped = nil
    end
end

function Mover:UndoDistance(guid)
    if self.stopped and self.stopped.guid == guid then return self.stopped.made end
    if not self:IsZero() then return MHT.Util.Copy(self.shift) end
end

function Mover:CanUndo()
    local selected = not self:Busy() and self:SelectedItem()
    return selected and self:UndoDistance(selected.decorGUID) ~= nil or false
end

function Mover:Undo()
    if self:Busy() then return nil, "Wait for the current move to finish." end
    local selected = self:SelectedItem()
    if not selected then return nil, "Switch to Advanced mode and select an item." end
    local made = self:UndoDistance(selected.decorGUID)
    if not made then return nil, "Set a distance first, or capture one." end
    local back = {}
    for axis, value in pairs(made) do back[axis] = -value end
    self:Begin(selected.decorGUID, back, MHT.Util.Copy(made), "Move undone.")
    self.undone = true
    return true
end

-- WoW drops an unfinished move, so the item goes back where it was.
function Mover:Halt(message, plain)
    self.motion:Stop()
    if self:StillSelected(self.guid) then pcall(self.api.Cancel, self.api) end
    self.state, self.trip = "idle", nil
    if not plain then message = message .. BACK end
    self.notify(message, true)
    return message
end

-- Stop saves the item where it got to, so Undo can take that part back.
function Mover:StopHere(message)
    if not self:StillSelected(self.guid) then return self:Halt(message) end
    self.made, self.cut = self:Made(self.motion:Checkpoint()), true
    self.motion:Stop()
    self.notify(message, true)
    self:AwaitSave(message)
end

-- wait for WoW to save the item
function Mover:AwaitSave(done, cue)
    self.state, self.age, self.done, self.cue, self.sent = "saving", 0, done, cue, false
end

-- A finished move plays the click sound once it's saved.
function Mover:Save(done, cue, now)
    self:AwaitSave(done, cue)
    self.made, self.cut = self.trip and self:Made(nil), false
    self.notify("Saving the item...")
    if now then self:SendSave() end
end

function Mover:SendSave()
    self.sent, self.age = true, 0
    if self:StillSelected(self.guid) then
        self.api:Commit()
    else
        self:Finish("The item was let go before WoW saved it.")
    end
end

function Mover:Finish(message)
    self.state, self.age, self.done, self.pendingResume, self.cue, self.sent = "idle", nil, nil, nil, nil, nil
    self.trip, self.made, self.cut = nil, nil, nil
    self.notify(message)
end

function Mover:Saved(message)
    if self.made then self:Remember(self.guid, self.made, self.cut) end
    self.resume = self.pendingResume
    local cue = self.cue
    self:Finish(message)
    if cue then MHT.Sounds.ClickCue() end
end

-- A move stopped by the camera keeps the part already made, so it can be finished later.
function Mover:CanContinue()
    local selected = not self:Busy() and self.resume and self:SelectedItem()
    return selected and selected.decorGUID == self.resume.guid or false
end

function Mover:Continue()
    if self:Busy() then return nil, "Wait for the current move to finish." end
    if not self:CanContinue() then return nil, "Select the item that stopped first." end
    local checkpoint, trip = self.resume.checkpoint, self.resume.trip
    self.guid, self.handled, self.resume, self.trip = self.resume.guid, self.resume.guid, nil, trip
    self.state = "moving"
    self.motion:Resume(checkpoint, self.guid, function() self:Save(trip.done, true) end)
    self.notify("Moving the item...")
    return true
end

function Mover:Stop(message)
    if self.state == "capturing" then
        self.keys:Stop(message)
    elseif self.state == "waiting" then
        self:Finish(message or "Capture cancelled.")
    elseif self.state == "moving" then
        self:StopHere(message or "Move stopped.")
    elseif self.state == "saving" then
        if self.made then self:Remember(self.guid, self.made, self.cut) end
        self:Finish(message)
    else
        return false
    end
    return true
end

-- Capturing

function Mover:StartCapture()
    if self:Busy() then return nil, "Wait for the current move to finish." end
    if not self:SelectedItem() then
        self.state = "waiting"
        self.notify(Mover.WAITING)
        return true
    end
    local started, reason = self.keys:Start()
    if not started then return nil, reason end
    self.state, self.guid, self.handled, self.resume, self.trip = "capturing", self.keys.guid, self.keys.guid, nil, nil
    self.notify(Mover.CAPTURING)
    return true
end

function Mover:StopCapture()
    if self.state == "capturing" then
        self.keys:Stop()
    elseif self.state == "waiting" then
        self:Finish("Capture cancelled.")
    end
end

function Mover:Captured()
    local seconds = self.keys.recorder:Snapshot().seconds
    local captured = {}
    for axis, speed in pairs(SPEEDS) do captured[axis] = round(seconds[axis] * MHT.Motion.StandardProfile[speed]) end
    return captured
end

-- The item is saved where the player left it, so it doesn't jump back when they click the next one.
function Mover:CaptureStopped(reason)
    if self.state ~= "capturing" then return end
    local captured = self:Captured()
    if captured.x == 0 and captured.y == 0 and captured.z == 0 then
        self:Finish(reason or "Nothing was captured, so the distance didn't change.")
        return
    end
    for axis, value in pairs(captured) do self.shift[axis] = value end
    if self:StillSelected(self.guid) then
        self:Save(reason and "The distance was kept." or "Ready to move.", nil, true)
    else
        self:Finish((reason and reason .. " " or "") .. "The distance was kept, but the item moved back.")
    end
end

-- The camera

-- A capture only holds for the camera angle it was made at, like the moves made from it.
function Mover:WatchingCamera()
    if self.state == "capturing" then return "capture" end
    if self.state == "moving" and self.motion:IsTranslating() then return "move" end
    if self.state == "moving" or self.state == "saving" then return "keys" end
end

-- A capture or move stopped by the camera keeps what was done so far, and the item stays there.
function Mover:CameraUsed(kind)
    local dont = "Please don't " .. MHT.Placement.DONT[kind]
    if self.state == "capturing" then
        local message = "Capture stopped. " .. dont .. " while capturing."
        self.keys:Stop(message)
        self.notify(nil, true)
        return message
    elseif self.state == "moving" then
        local message = "Move stopped. " .. dont .. " while an item moves. Press Continue to finish it."
        local checkpoint = self.motion:Checkpoint()
        self.pendingResume = { guid = self.guid, checkpoint = checkpoint, trip = self.trip }
        self.made, self.cut = self:Made(checkpoint), true
        self.motion:Stop()
        self.notify(message, true)
        self:AwaitSave(message)
        return message
    end
end

-- Move on select

-- Only the player's own click counts: WoW sometimes reports a selection by itself, or for one frame.
-- An item that was just moved or captured doesn't move again until another one is clicked.
function Mover:WatchSelection()
    if not self:Advanced() or self:IsZero() then
        self.clicked = false
        return
    end
    local selected = self.api:Selected()
    local guid = selected and selected.decorGUID
    local down = IsMouseButtonDown()
    if down then self.clicked, self.seen = true, 0 end
    if not guid or guid == self.handled then
        self.seen = 0
        return
    end
    if not down and self.clicked then
        self.seen = self.seen + 1
        if self.seen >= 2 then
            self.clicked = false
            local moved, reason = self:Move()
            if not moved then self.notify(reason) end
        end
    end
end

-- Whatever is selected when move on select turns on stays where it is.
function Mover:WatchFromHere()
    local selected = self:Advanced() and self.api:Selected()
    self.handled, self.clicked, self.seen = selected and selected.decorGUID, false, 0
end

function Mover:Update(elapsed, watch)
    if self.state == "waiting" then
        if self:SelectedItem() then
            self.state = "idle"
            local started, reason = self:StartCapture()
            if not started then self:Finish(reason) end
        end
    elseif self.state == "capturing" then
        self.keys:Update(elapsed)
    elseif self.state == "moving" then
        local selected = self.api:Available() and self.api:Selected()
        if selected and selected.decorGUID ~= self.guid then
            self:Halt("Another item was selected before the move finished.")
            return
        end
        local ok, reason = pcall(self.motion.Update, self.motion, elapsed)
        if not ok then self:Halt(MHT.Util.ErrorText(reason)) end
    elseif self.state == "saving" then
        self.age = self.age + elapsed
        if not self.sent and self.age > MHT.Motion.SaveWait() then self:SendSave() return end
        if self.age > SAVE_TIMEOUT then self:Finish("The game didn't confirm the save.") end
    elseif watch then
        self:WatchSelection()
    else
        self.clicked = false
    end
end

function Mover:OnEvent(event, ...)
    self.keys:OnEvent(event)
    if self.state == "saving" then
        if event == "HOUSING_DECOR_PLACE_SUCCESS" then
            local guid, _, isNew, isPreview = ...
            if not isPreview and not isNew and (not guid or guid == self.guid) then self:Saved(self.done) end
        elseif event == "HOUSING_DECOR_PLACE_FAILURE" then
            self:Finish("WoW didn't save the item (" .. tostring((...)) .. ").")
        end
    elseif self.state == "moving" and (event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_LEAVING_WORLD") then
        self:Halt("The move was interrupted.")
    elseif self.state == "moving" and event == "HOUSING_DECOR_PLACE_SUCCESS" then
        local guid, _, isNew, isPreview = ...
        if not isNew and not isPreview then self.motion:NoteSaved(guid) end
    end
end
