local _, MHT = ...
local Test = {}
Test.__index = Test
MHT.ShiftSpeedTest = Test

-- Measures how much faster the addon's edits go while the player holds Shift. Two stacked copies get
-- the same edit, the second with Shift and shorter steps. Where a part's speed is right, they match.

local SAVE_TIMEOUT = 10
Test.Parts = { "move", "resize", "turn" }
local PART_OF = { Right = "move", ScaleUp = "resize", RotateRight = "turn" }
-- Uneven angles, so a wrong speed can't turn a copy into a look-alike pose.
local TURNS = { x = 60, y = 75, z = 90 }
local TURNS_TOTAL = 225

function Test.New(api, placement, notify)
    local motion = MHT.Motion.New(api)
    function motion.Speed() return 1 end
    return setmetatable({ api = api, placement = placement, notify = notify, motion = motion, state = "idle" }, Test)
end

function Test:Busy()
    return self.state ~= "idle"
end

function Test:SetState(state, message)
    self.state, self.age = state, 0
    self.notify(message)
end

local function pilePlan()
    local identity = MHT.Rotation.Identity()
    return MHT.Plan.New({ MHT.Plan.Placement(0, 0, 0, identity, 1), MHT.Plan.Placement(0, 0, 0, identity, 1) })
end

local function editFor(parts, profile)
    local edit = { x = parts.move.on and parts.move.seconds * profile.right or 0 }
    if parts.resize.on then edit.scale = 1 + profile.grow * parts.resize.seconds end
    if parts.turn.on then
        local stretch = parts.turn.seconds * profile.rotate / TURNS_TOTAL
        edit.turns = {}
        for axis, angle in pairs(TURNS) do edit.turns[axis] = angle * stretch end
    end
    return edit
end

function Test:Phases(withShift)
    local queue = MHT.Motion.Phases(self.edit, self.profile)
    for _, phase in ipairs(queue) do phase.reset = nil end
    if not withShift then return queue end
    for _, phase in ipairs(queue) do
        for _, control in ipairs(phase.controls) do
            control.duration = control.duration / self.parts[PART_OF[control.name]].speed
        end
    end
    return queue
end

function Test:Start(parts, profile)
    if self:Busy() then return end
    if not (parts.move.on or parts.resize.on or parts.turn.on) then return nil, "Turn on at least one part." end
    local started, reason = self.placement:Prepare(pilePlan())
    if not started then return nil, reason end
    self.parts, self.profile = MHT.Util.Copy(parts), profile
    self.edit = editFor(self.parts, profile)
    self.firstGUID, self.guid = nil, nil
    self.state, self.age = "pile", 0
    return true
end

-- WoW keeps the last item selected, so each copy waits for a fresh click.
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

function Test:Edit(queue, saving)
    self.motion:Begin(queue, self.guid, function()
        self:SetState(saving, "Saving the copy...")
        self.api:Commit()
    end)
end

function Test:Update(elapsed)
    if not self:Busy() then return end
    self.age = self.age + elapsed
    local state, shift = self.state, IsShiftKeyDown()
    if state == "pile" then
        if self.placement:Ready() then
            self.placement:End("Pile ready.")
            self:WaitForClick("first", "Click a copy without holding Shift.")
        elseif not self.placement:HasSession() then
            self:SetState("idle", self.placement.status or "The pile wasn't made.")
        end
        return
    end
    if not self.api:Active() then self:Abort("The housing editor closed, so the test stopped."); return end
    if state == "first" then
        local guid = self:Clicked()
        if guid and shift then
            self:Abort("Shift was held for the first copy. Start again without it.")
        elseif guid then
            self.guid, self.firstGUID = guid, guid
            self:SetState("firstmoving", "Editing the first copy...")
            self:Edit(self:Phases(false), "firstsaving")
        end
    elseif state == "firstmoving" then
        if shift then self:Abort("Shift was held during the first edit. Start again."); return end
        self.motion:Update(elapsed)
    elseif state == "second" then
        local guid = self:Clicked()
        if guid and guid ~= self.firstGUID then
            self.guid = guid
            self:SetState("shiftwait", "Hold Shift. The copy moves once Shift is down.")
        end
    elseif state == "shiftwait" then
        local selected = self.api:Selected()
        if not selected or selected.decorGUID ~= self.guid then
            self:Abort("The selection changed, so the test stopped.")
        elseif shift then
            self:SetState("secondmoving", "Editing the second copy. Keep holding Shift.")
            self:Edit(self:Phases(true), "secondsaving")
        end
    elseif state == "secondmoving" then
        if not shift then self:Abort("Shift was let go before the edit ended. Start again."); return end
        self.motion:Update(elapsed)
    elseif (state == "firstsaving" or state == "secondsaving") and self.age > SAVE_TIMEOUT then
        self:Abort("WoW didn't confirm the save.")
    end
end

function Test:Saved()
    if self.state == "firstsaving" then
        self:WaitForClick("second", "Now hold Shift and click the other copy.")
    else
        self.guid = nil
        self:SetState("idle", "Done. Compare the two copies.")
    end
end

function Test:OnEvent(event, ...)
    if not self:Busy() or self.state == "pile" then return end
    if event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_LEAVING_WORLD" or event == "HOUSING_DECOR_PLACE_FAILURE" then
        self:Abort("The test was interrupted.")
    elseif event == "HOUSING_DECOR_PLACE_SUCCESS" and (self.state == "firstsaving" or self.state == "secondsaving") then
        local guid, _, isNew, isPreview = ...
        if not isNew and not isPreview and (not guid or guid == self.guid) then self:Saved() end
    end
end

function Test:Abort(message)
    if not self:Busy() then return end
    if self.state == "pile" then
        self.state = "idle"
        self.placement:End(message)
        return
    end
    local moving = self.state == "firstmoving" or self.state == "secondmoving"
    self.motion:Stop()
    local selected = self.api:Selected()
    if moving and selected and selected.decorGUID == self.guid then pcall(self.api.Cancel, self.api) end
    self.guid = nil
    self:SetState("idle", message or "Test stopped.")
end
