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

function Mover:RemainingSeconds()
    if self.state == "moving" then return self.motion:RemainingSeconds() end
    return MHT.Motion.Seconds(MHT.Motion.Phases(self.shift, MHT.Motion.StandardProfile))
end

function Mover:Progress()
    if self.state ~= "moving" or self.total <= 0 then return nil end
    return math.max(0, 1 - self.motion:RemainingSeconds() / self.total)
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

function Mover:Move(clicked)
    if self:Busy() then return nil, "Wait for the current move to finish." end
    if not self:Advanced() then return nil, "Switch to Advanced mode and select an item." end
    local selected = self.api:Selected()
    if self:IsZero() then return nil, "Set a distance first, or capture one." end
    if not selected then return nil, "Select an item first." end
    self.guid, self.handled, self.resume = selected.decorGUID, selected.decorGUID, nil
    self.state = "moving"
    self.total = self:RemainingSeconds()
    self.motion:Shift(self.shift, self.guid, function() self:Save("Item moved.", clicked) end)
    self.notify("Moving the item...")
    return true
end

-- WoW drops an unfinished move, so the item goes back where it was.
function Mover:Halt(message, plain)
    self.motion:Stop()
    if self:StillSelected(self.guid) then pcall(self.api.Cancel, self.api) end
    self.state = "idle"
    if not plain then message = message .. BACK end
    self.notify(message, true)
    return message
end

-- A move started by a click asks for the next click once it's saved.
function Mover:Save(done, cue)
    self.state, self.age, self.done, self.cue = "saving", 0, done, cue
    self.notify("Saving the item...")
    self.api:Commit()
end

function Mover:Finish(message)
    self.state, self.age, self.done, self.pendingResume, self.cue = "idle", nil, nil, nil, nil
    self.notify(message)
end

-- A move stopped by the camera keeps the part already made, so it can be finished later.
function Mover:CanContinue()
    local selected = not self:Busy() and self.resume and self:SelectedItem()
    return selected and selected.decorGUID == self.resume.guid or false
end

function Mover:Continue()
    if self:Busy() then return nil, "Wait for the current move to finish." end
    if not self:CanContinue() then return nil, "Select the item that stopped first." end
    local checkpoint = self.resume.checkpoint
    self.guid, self.handled, self.resume = self.resume.guid, self.resume.guid, nil
    self.state = "moving"
    self.total = MHT.Motion.Seconds(checkpoint)
    self.motion:Resume(checkpoint, self.guid, function() self:Save("Item moved.") end)
    self.notify("Moving the item...")
    return true
end

function Mover:Stop(message)
    if self.state == "capturing" then
        self.keys:Stop(message)
    elseif self.state == "waiting" then
        self:Finish(message or "Capture cancelled.")
    elseif self.state == "moving" then
        self:Halt(message or "Move stopped.")
    elseif self.state == "saving" then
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
    self.state, self.guid, self.handled, self.resume = "capturing", self.keys.guid, self.keys.guid, nil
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
        self:Save(reason and "The distance was kept." or "Ready to move.")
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
        self.pendingResume = { guid = self.guid, checkpoint = self.motion:Checkpoint() }
        self.motion:Stop()
        self.notify(message, true)
        self.state, self.age, self.done = "saving", 0, message
        self.api:Commit()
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
            local moved, reason = self:Move(true)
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
            if not isPreview and not isNew and (not guid or guid == self.guid) then
                self.resume = self.pendingResume
                local cue = self.cue
                self:Finish(self.done)
                if cue then MHT.Sounds.ClickCue() end
            end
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
