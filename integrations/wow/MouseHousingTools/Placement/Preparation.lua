local _, MHT = ...
local Placement = MHT.Placement
local State = Placement.States

-- Making the pile: copies of the source placed from one cursor spot. Copies either
-- stack where the source is, or, when a new copy covers the cursor, move aside one by one.

-- Cooldown starts after the game confirms placement. Faster piles run into WoW's request limit.
local COPY_DELAY = 1
-- An aside pile spreads its wait out instead: after the click, before the copy moves, and after the move is saved.
local ASIDE_CLICK_WAIT = 0.25
local ASIDE_SAVE_WAIT = 0.25
local RETRIED = { TooManyRequests = true, DbError = true }
local RETRY_FOR = 60
local MAX_RETRY_DELAY = 10
local SOURCE_HOLD = 1.2
local CURSOR_TOLERANCE = 2
-- WoW can report the old hover for a while after a copy lands.
local PILE_DETECT_FRAMES = 30
-- After a moved copy is saved, WoW can briefly show it at its old spot again when the mode changes.
local ASIDE_SWITCH_FRAMES = 10
-- The cursor ray can still hit the moved copy for a few frames.
local ASIDE_SETTLE_FRAMES = 10
local ASIDE_CLEAR_FRAMES = 30
local MAX_ASIDE_STEPS = 10
-- Up to this many copies off the main pile are easy to put back by hand.
local FEW_OFF_PILE = 2
local PREPARING = "Preparing copies. Keep the cursor still..."

function Placement:ResetPreparation()
    self.copiesCreated, self.carried, self.fixingAside, self.asideShiftUsed = 0, nil, false, false
    self.copyRetries, self.retryDelay, self.retryWaited, self.landedWhilePaused = 0, nil, 0, false
    self.cursor, self.cursorAway, self.returnHold, self.cursorNote = nil, false, nil, nil
    self.hoverGUID, self.hoverX, self.hoverY, self.still = nil, nil, nil, 0
    self.pile, self.detectFrames, self.onSource = nil, 0, 0
    self.asideGUID, self.asideSteps, self.asideTotal, self.inPile = nil, 0, nil, {}
    self.shortage = nil
end

-- Copying

function Placement:UpdateArming(elapsed)
    local hovered = self.api:Hovered()
    local x, y = GetCursorPosition()

    if not hovered or hovered.isLocked or not hovered.decorGUID then
        self.hoverGUID = nil
        self.still = 0
        return
    end

    if self.hoverGUID ~= hovered.decorGUID
        or not self.hoverX
        or math.abs(x - self.hoverX) + math.abs(y - self.hoverY) > 2 then
        self.hoverGUID = hovered.decorGUID
        self.hoverX = x
        self.hoverY = y
        self.still = 0
    end

    self.still = self.still + elapsed
    if self.still < SOURCE_HOLD then return end

    local carried = self.carried
    if carried and hovered.decorID ~= carried.decorID then
        self:Abort("The copies made so far are of another item. Hover that item, or start the count over.")
        return
    end
    local ok, reason, shortage = self:UseSource(hovered)
    if ok then
        ok, reason, shortage = self.api:CheckStock(hovered, #self.plan.items - self.copiesCreated, self.storageColor)
    end
    if not ok then
        self.shortage = shortage
        self:Abort(reason)
        return
    end
    self.api:UsePlacementSettings()
    self.api:WantGrid(false)
    self.cursor = { x = x, y = y }
    self:SetState("basic", PREPARING)
    self:EnsureMode("BasicDecor")
end

-- A copy goes wherever the cursor points, so copying waits while the cursor is off
-- its spot. Once back, it must hold still there, like the first hover.
function Placement:CursorReady(elapsed)
    local x, y = GetCursorPosition()
    if math.abs(x - self.cursor.x) + math.abs(y - self.cursor.y) > CURSOR_TOLERANCE then
        if self.state == "copy" and self.api:HasPendingCopy() then
            -- The pending copy follows the cursor; cancel it before it lands elsewhere.
            pcall(self.api.Cancel, self.api)
            self.state = "basic"
        end
        self.cursorAway, self.returnHold = true, nil
    elseif self.cursorAway then
        self.returnHold = (self.returnHold or 0) + elapsed
        if self.returnHold >= SOURCE_HOLD then self.cursorAway, self.returnHold = false, nil end
    end

    local waiting = self:StateInfo().cursor
    local note = waiting and (self.returnHold and "Hold the cursor still to continue."
        or self.cursorAway and "Cursor moved. Put it back where it was to continue.") or nil
    if note ~= self.cursorNote then
        self.cursorNote = note
        self.notify(note or self.status, self:Completed(), #self.plan.items)
    end
    if self.cursorAway and waiting then
        self.age = 0
        return false
    end
    return true
end

function Placement:BeginCopy()
    self:SetState("copy")
    -- Keep using the captured source when copies overlap it.
    self.api:BeginCopy(self.source, #self.plan.items - self.copiesCreated, self.storageColor)
end

function Placement:IsNewCopy(item)
    local guid = item and item.decorGUID
    return guid ~= nil and guid ~= self.source.decorGUID and not self.inPile[guid]
        and (item.decorID == nil or item.decorID == self.source.decorID)
end

function Placement:NextCopy()
    local hovered = self.api:Hovered()
    local newCopy = self:IsNewCopy(hovered)
    if not self.pile and MHT.ItemProfiles.PileAside(self.source.decorID) then self.pile = "aside" end
    if not self.pile then
        self.detectFrames = self.detectFrames + 1
        if not newCopy and self.detectFrames < PILE_DETECT_FRAMES then return end
        if newCopy then
            self.pile = "aside"
        elseif hovered and hovered.decorGUID == self.source.decorGUID then
            self.pile = "source"
        else
            self:Abort("The cursor no longer points at the item being copied.")
            return
        end
    elseif self.pile == "source" and newCopy then
        -- Some items hide new copies inside the source, so from here the copies move aside.
        self.pile, self.onSource = "aside", self.copiesCreated - 1
        self:BeginAside("This item hides its copies from the cursor, so they move aside from now on. "
            .. "Click the new copy without moving the mouse.")
        return
    end
    if self.pile == "aside" then
        self:BeginAside("Click the new copy without moving the mouse. It moves aside.")
    elseif self.copiesCreated < #self.plan.items then
        self:BeginCopy()
    else
        self:PileReady()
    end
end

-- A copy that was placed but hadn't started moving aside.
local UNMOVED_STATES = { nextcopy = true, asideexpert = true, asideselect = true, asideclicked = true }

function Placement:UnmovedCopy()
    if self.pile ~= "aside" or not UNMOVED_STATES[self.state] then return nil end
    return { source = { decorGUID = self.source.decorGUID, decorID = self.source.decorID }, asideTotal = self.asideTotal }
end

-- A copy that was placed but never moved aside waits for its click before the rest are made.
function Placement:FixUnmovedCopy(unmoved)
    self.source, self.pile, self.asideTotal, self.fixingAside = unmoved.source, "aside", unmoved.asideTotal, true
    self.api:UsePlacementSettings()
    self.api:WantGrid(false)
    self:BeginAside("Click the copy that wasn't moved aside yet. It moves aside.")
end

-- How many copies each run made. A run after a stop can start from another spot.
function Placement:Batches()
    local carried = self.carried
    local batches = MHT.Util.Copy(carried and carried.batches or {})
    local made = self.copiesCreated - (carried and carried.count or 0) - self.onSource
    if self.onSource > 0 then batches[#batches + 1] = self.onSource end
    if made > 0 then batches[#batches + 1] = made end
    return batches
end

function Placement:PileReady()
    self.cursor = nil
    self.cursorAway, self.returnHold = false, nil
    pcall(self.api.RestoreSettings, self.api, self.saved)
    pcall(self.api.GridDone, self.api)
    self.saved = nil
    self.stage = "ready"
    if self.carried or self.onSource > 0 then
        local biggest = 0
        for _, count in ipairs(self:Batches()) do biggest = math.max(biggest, count) end
        local few = #self.plan.items - biggest <= FEW_OFF_PILE
        self.splitPile = not few and "split" or self.onSource > 0 and "onSource" or "strays"
        self:End(string.format("All %d copies are made. Check they're all in one pile, then press Build.",
            #self.plan.items))
        return
    end
    self:SetState("ready", string.format(
        "%d copies ready. Press Build, then click the pile's copies one at a time.", #self.plan.items))
end

function Placement:CopyPlaced(_, isNew)
    if not isNew then return end
    self.copiesCreated = self.copiesCreated + 1
    local retried = self.retryWaited > 0
    self.copyRetries, self.retryDelay, self.retryWaited = 0, nil, 0
    if self.copiesCreated < #self.plan.items or self.pile ~= "source" then
        self:SetState("nextcopy", retried and PREPARING or nil)
    else
        self:PileReady()
    end
end

-- Returns true when the failed copy is retried, or preparation pauses so it can continue later.
function Placement:RetryCopy(name, failure)
    if not RETRIED[name] then return false end
    if self.state == "throttled" then return true end
    if self.state ~= "copy" and self.state ~= "placing" then return false end
    if self.retryWaited >= RETRY_FOR then
        self:PausePreparation(failure)
        return true
    end
    self.copyRetries = self.copyRetries + 1
    self.retryDelay = math.min(2 ^ self.copyRetries, MAX_RETRY_DELAY)
    self.retryWaited = self.retryWaited + self.retryDelay
    self:SetState("throttled", string.format(
        "WoW rejected copy %d / %d (%s). Retrying in %d seconds. Keep the cursor still.",
        self.copiesCreated + 1, #self.plan.items, name, self.retryDelay))
    return true
end

-- Keeps the copies made so far and the cursor spot.
function Placement:PausePreparation(failure)
    if self:StateInfo().copying and self.api:Mode() == Enum.HouseEditorMode.BasicDecor
        and self.api:HasPendingCopy() then
        pcall(self.api.Cancel, self.api)
    end
    if self.saved then pcall(self.api.RestoreSettings, self.api, self.saved) end
    self.saved, self.landedWhilePaused = nil, false
    self:SetState("paused", string.format("%s Preparation paused with %d copies. Don't move the camera.",
        failure, self.copiesCreated))
end

-- WoW can still save the copy it reported as failed.
function Placement:CopyLandedWhilePaused(isNew)
    if not isNew then return end
    self.copiesCreated = self.copiesCreated + 1
    self.landedWhilePaused = true
end

function Placement:ContinuePreparation()
    if not self.api:Active() then return nil, "Open the housing editor first." end
    self.saved = self.api:SaveSettings()
    self.api:UsePlacementSettings()
    self.api:WantGrid(false)
    self.copyRetries, self.retryDelay, self.retryWaited = 0, nil, 0
    self.cursorAway, self.returnHold, self.modeRequest = false, nil, nil
    local landed = self.landedWhilePaused
    self.landedWhilePaused = false
    self:SetState(landed and "nextcopy" or "basic", PREPARING)
    return true
end

local function placePending(self, message)
    local pending = self.api:PendingInfo()
    if pending and (not pending.decorID or pending.decorID == self.source.decorID) then
        self:SetState("placing", message)
        self.api:PlaceCopy()
        return true
    end
end

-- Moving copies aside

function Placement:BeginAside(prompt)
    self.asidePrompt = prompt
    -- The steps between clicks are quick, so the footer keeps the click prompt instead of flickering.
    self:SetState("asideexpert")
    self:EnsureMode("ExpertDecor")
end

function Placement:AskAsideClick(reason)
    self.asideClick, self.asideSeen = false, 0
    self:SetState("asideselect", (reason or "") .. self.asidePrompt)
end

function Placement:UpdateAsideSelection(elapsed)
    if not self:EnsureMode("ExpertDecor") then return end
    local selected = self.api:Selected()
    local guid = selected and selected.decorGUID
    -- Only the player's own click counts: WoW sometimes reports a selection by itself, or for one frame.
    local down = IsMouseButtonDown()
    if down then self.asideClick, self.asideSeen = true, 0 end
    if self:IsNewCopy(selected) then
        if not down and self.asideClick then
            self.asideSeen = self.asideSeen + 1
            if self.asideSeen >= 2 then
                self.clickedGUID = guid
                self:SetState("asideclicked")
            end
        end
        return
    end
    self.asideSeen = 0
    if guid and self.lastRejectedGUID ~= guid then
        self.lastRejectedGUID = guid
        self.notify((guid == self.source.decorGUID and "That is the original item under the copy. "
            or "That is not the new copy. ") .. "Click the new copy without moving the mouse.",
            self:Completed(), #self.plan.items)
    end
end

-- Until the first copy clears the cursor, it moves one step per click; later copies move the whole way at once.
function Placement:MoveCopyAside(guid, elapsed)
    self.lastRejectedGUID, self.activeGUID, self.asideGUID = nil, guid, guid
    local shift = self.asideTotal or MHT.ItemProfiles.AsideStep(self.source.decorID)
    self:SetState("asidemoving")
    self.motion:Shift(shift, guid, function()
        self:SetState("asidecommitting")
        self.api:Commit()
    end)
    self:StepAside(elapsed)
end

function Placement:StepAside(elapsed)
    if IsShiftKeyDown() then self.asideShiftUsed = true end
    if self.api:Mode() ~= Enum.HouseEditorMode.ExpertDecor then
        -- Leaving Advanced mode cancels the unfinished move.
        self.motion:Stop()
        self.activeGUID = nil
        self:AskAsideClick("The editor mode changed, so the copy moved back. ")
        return
    end
    local selected = self.api:Selected()
    local guid = selected and selected.decorGUID
    if guid ~= self.activeGUID and (guid or not self.motion:PreparingPhase()) then
        -- WoW cancels the move when the copy loses the selection.
        self.motion:Stop()
        self.activeGUID, self.lastRejectedGUID = nil, guid
        self:AskAsideClick(guid and "Another item was selected, so the copy moved back. "
            or "The copy lost its selection and moved back. ")
        return
    end
    self.motion:Update(elapsed)
end

function Placement:CopyAsideSaved(guid, isNew)
    if isNew or guid and guid ~= self.activeGUID then return end
    self.activeGUID = nil
    if self.fixingAside then
        -- The cursor spot is gone, so the next copy starts from a fresh hover.
        self.fixingAside = false
        self:SetState("arming", "Copy moved aside. Hover the item to copy and hold the cursor still.")
        return
    end
    if not self.asideTotal then self.asideSteps = self.asideSteps + 1 end
    if self.copiesCreated < #self.plan.items then
        self.switchFrames = 0
        self:SetState("asidewait")
    else
        self:FinishAside()
    end
end

function Placement:FinishAside()
    if not self.asideTotal then
        local step = MHT.ItemProfiles.AsideStep(self.source.decorID)
        self.asideTotal = { x = step.x * self.asideSteps, y = step.y * self.asideSteps, z = step.z * self.asideSteps }
    end
    self.inPile[self.asideGUID] = true
    self.asideGUID = nil
    if self.copiesCreated < #self.plan.items then self:BeginCopy() else self:PileReady() end
end

-- The next copy may only be placed once the cursor points at the original again.
function Placement:UpdateAsideSettle()
    if not self:EnsureMode("BasicDecor") then return end
    self.settleFrames = self.settleFrames + 1
    if self.settleFrames < ASIDE_SETTLE_FRAMES then return end
    local hovered = self.api:Hovered()
    local guid = hovered and hovered.decorGUID
    if guid == self.source.decorGUID then
        self:FinishAside()
    elseif self.settleFrames >= ASIDE_SETTLE_FRAMES + ASIDE_CLEAR_FRAMES then
        -- Hover and selection can report different GUIDs for the same copy, so anything but the source counts as covered.
        if self.asideTotal then
            self:Abort(guid and "A moved copy still covers the cursor spot."
                or "The cursor no longer points at the item being copied.")
        elseif self.asideSteps >= MAX_ASIDE_STEPS then
            self:Abort(string.format("The copy still covers the cursor after %d steps aside.", self.asideSteps))
        else
            self:BeginAside("The copy still covers the cursor. Click it again without moving the mouse.")
        end
    end
end

-- Time

local function frames(count)
    return count / math.max(1, GetFramerate() or 60)
end

function Placement.PrepareSeconds(count)
    return SOURCE_HOLD + count * COPY_DELAY
end

-- Copies moved aside since this run started.
function Placement:MovedAside()
    local count = 0
    for _ in pairs(self.inPile) do count = count + 1 end
    return count
end

function Placement:PileCount()
    if self.pile ~= "aside" then return self.copiesCreated end
    return (self.carried and self.carried.count or 0) + self.onSource + self:MovedAside()
end

function Placement:PrepareRemaining(shift)
    local perCopy = COPY_DELAY
    if self.pile == "aside" then
        local step = self.asideTotal or MHT.ItemProfiles.AsideStep(self.source.decorID)
        local move = MHT.Motion.Seconds(MHT.Motion.Phases(step, MHT.Motion.StandardProfile), shift)
        perCopy = ASIDE_CLICK_WAIT + ASIDE_SAVE_WAIT + move + frames(ASIDE_SWITCH_FRAMES + ASIDE_SETTLE_FRAMES)
    end
    local hold = self.state == "arming" and math.max(0, SOURCE_HOLD - self.still) or 0
    return hold + (#self.plan.items - self:PileCount()) * perCopy
end

-- States

State.arming = { waits = true, update = Placement.UpdateArming }

State.basic = { cursor = true, update = function(self)
    if self:EnsureMode("BasicDecor") then self:BeginCopy() end
end }

State.copy = { cursor = true, copying = true, update = function(self)
    if self.api:Mode() ~= Enum.HouseEditorMode.BasicDecor then
        -- Leaving Basic mode drops the pending copy; start it again.
        self.state = "basic"
    elseif self.api:HasPendingCopy() then
        placePending(self)
    end
end }

State.placing = { copying = true, saved = Placement.CopyPlaced }

State.nextcopy = { cursor = true, update = function(self)
    -- An aside pile has its own waits, so it asks for the click right away.
    local wait = self.pile == "aside" and 0 or COPY_DELAY
    if self.age >= wait and self:EnsureMode("BasicDecor") and not self.api:HasPendingCopy() then
        self:NextCopy()
    end
end }

State.throttled = { cursor = true, copying = true, saved = Placement.CopyPlaced, update = function(self)
    if self.api:Mode() ~= Enum.HouseEditorMode.BasicDecor then
        self:Abort("Editor mode changed while waiting to retry the copy.")
    elseif self.age >= self.retryDelay then
        if not self.api:HasPendingCopy() then
            self:BeginCopy()
        elseif not placePending(self, "Retrying the copy...") then
            self:Abort("The pending item changed while waiting to retry the copy.")
        end
    end
end }

State.asideexpert = { update = function(self)
    if self:EnsureMode("ExpertDecor") then self:AskAsideClick() end
end }

State.asideselect = { waits = true, update = Placement.UpdateAsideSelection }

State.asideclicked = { waits = true, update = function(self, elapsed)
    local selected = self.api:Selected()
    if not selected or selected.decorGUID ~= self.clickedGUID then
        self:AskAsideClick("The copy lost its selection. ")
    elseif self.age >= ASIDE_CLICK_WAIT then
        self:MoveCopyAside(self.clickedGUID, elapsed)
    end
end }

State.asidemoving = { waits = true, update = Placement.StepAside }

State.asidecommitting = { action = "saving the copy moved aside", saved = Placement.CopyAsideSaved }

State.asidewait = { update = function(self)
    self.switchFrames = self.switchFrames + 1
    if self.switchFrames >= ASIDE_SWITCH_FRAMES and self.age >= ASIDE_SAVE_WAIT then
        self.settleFrames = 0
        self:SetState("asidesettle")
        self:EnsureMode("BasicDecor")
    end
end }

State.asidesettle = { cursor = true, update = Placement.UpdateAsideSettle }
