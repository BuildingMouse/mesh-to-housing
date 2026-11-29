local _, MHT = ...
local CameraWatch = {}
CameraWatch.__index = CameraWatch
MHT.CameraWatch = CameraWatch

-- Moves follow the camera, so camera use while an item moves or a pile is made breaks the result.
-- This notices mouse drags and character movement, and turns off the camera keys. It only listens
-- while it watches, and gives the events and keys back when it stops.

-- While preparing, a press this short is a click, not a camera drag.
local CLICK_SECONDS = 0.25

local CAMERA_ACTIONS = { "TURNLEFT", "TURNRIGHT", "PITCHUP", "PITCHDOWN", "MOVEANDSTEER", "NEXTVIEW", "PREVVIEW",
    "SETVIEW1", "SETVIEW2", "SETVIEW3", "SETVIEW4", "SETVIEW5", "FLIPCAMERAYAW" }
-- Zoom doesn't change which way moves go, but it does change the spot under the cursor.
local ZOOM_ACTIONS = { "CAMERAZOOMIN", "CAMERAZOOMOUT" }

local DRAG_EVENTS = { "PLAYER_STARTED_LOOKING", "PLAYER_STOPPED_LOOKING", "PLAYER_STARTED_TURNING",
    "PLAYER_STOPPED_TURNING" }
local BUTTON_NAME = "MouseHousingToolsCameraBinding"

local function now()
    return GetTime and GetTime() or 0
end

function CameraWatch.New(api, onUsed, onBlocked)
    local self = setmetatable({ api = api, onUsed = onUsed, onBlocked = onBlocked,
        looking = false, turning = false }, CameraWatch)
    self.events = CreateFrame("Frame")
    self.events:SetScript("OnEvent", function(_, event) self:OnEvent(event) end)
    self.button = CreateFrame("Button", BUTTON_NAME, UIParent)
    self.button:RegisterForClicks("AnyDown")
    self.button:SetScript("OnClick", function()
        if self.mode then self.onBlocked(self.mode) end
    end)
    self.bindingOwner = CreateFrame("Frame")
    self:SetHousingParent(UIParent)
    return self
end

-- In the housing editor, only its child frames stay visible, and hidden buttons can't take clicks.
function CameraWatch:SetHousingParent(parent)
    local button = self.button
    button:SetParent(parent)
    button:ClearAllPoints()
    button:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 2, 2)
    button:SetSize(1, 1)
    button:SetAlpha(0)
    button:Show()
end

-- Runs every frame. Mode is "prepare", "move" or nil, and guid is the item being moved, if any.
function CameraWatch:Update(mode, guid)
    self:TrackItem(guid)
    local ignoring = self:IgnoringSelectionClick()
    if mode ~= self.mode then
        if self.mode then self:Stop() end
        if mode then self:Start(mode) end
    end
    if self.mode then self:Check(ignoring) end
end

function CameraWatch:Start(mode)
    self.mode, self.looking, self.turning, self.pressedAt = mode, false, false, nil
    for _, event in ipairs(DRAG_EVENTS) do self.events:RegisterEvent(event) end
    if mode == "prepare" then self.events:RegisterEvent("PLAYER_STARTED_MOVING") end
    self:BlockKeys(mode)
end

-- A drag that ends after this can't be heard, so the next start begins from a clean slate.
function CameraWatch:Stop()
    self.mode, self.looking, self.turning, self.pressedAt = nil, false, false, nil
    self.events:UnregisterAllEvents()
    self:FreeKeys()
end

-- Camera keys go to a hidden button while watching, so they do nothing. The item move keys stay
-- free, because a capture needs them.
function CameraWatch:BlockKeys(mode)
    if InCombatLockdown() then return end
    local moveKeys = {}
    for _, keys in pairs(self.api:MovementBindings()) do
        for _, key in ipairs(keys) do moveKeys[key] = true end
    end
    local function block(actions)
        for _, action in ipairs(actions) do
            for _, key in ipairs({ GetBindingKey(action) }) do
                if not moveKeys[key] then
                    SetOverrideBindingClick(self.bindingOwner, true, key, BUTTON_NAME, key)
                    self.blocking = true
                end
            end
        end
    end
    block(CAMERA_ACTIONS)
    if mode == "prepare" then block(ZOOM_ACTIONS) end
end

function CameraWatch:FreeKeys()
    if not self.blocking then return end
    if InCombatLockdown() then
        self.events:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    ClearOverrideBindings(self.bindingOwner)
    self.blocking = false
end

function CameraWatch:Dragging()
    return self.looking or self.turning or (IsMouselooking and IsMouselooking()) or false
end

function CameraWatch:Check(ignoring)
    local dragging = self:Dragging()
    if self.mode == "prepare" then
        -- A click can nudge the camera a little, so only a longer press counts.
        if not dragging then
            self.pressedAt = nil
            return
        end
        self.pressedAt = self.pressedAt or now()
        if now() - self.pressedAt > CLICK_SECONDS then self:Used("camera") end
    elseif dragging and not ignoring then
        self:Used("camera")
    end
end

-- Stops after reporting, so one drag is reported once. The report goes first, because taking the
-- keys back can end a running capture before it hears why.
function CameraWatch:Used(kind)
    self.onUsed(kind, self.mode)
    if self.mode then self:Stop() end
end

-- Selecting an item and dragging the camera use the same mouse button. The click that selected
-- the item is ignored until it's released.
function CameraWatch:TrackItem(guid)
    if self.itemGUID == guid then return end
    self.itemGUID = guid
    self.selectionClick = guid ~= nil and self:MouseHeld() or nil
end

function CameraWatch:MouseHeld()
    return IsMouseButtonDown() or self.looking or self.turning
end

function CameraWatch:IgnoringSelectionClick()
    if not self.selectionClick then return false end
    if not self:MouseHeld() then self.selectionClick = nil end
    return true
end

function CameraWatch:OnEvent(event)
    if event == "PLAYER_REGEN_ENABLED" then
        self.events:UnregisterEvent("PLAYER_REGEN_ENABLED")
        if not self.mode then self:FreeKeys() end
        return
    end
    if not self.mode then return end
    if event == "PLAYER_STARTED_MOVING" then
        self:Used("character")
        return
    end
    if event == "PLAYER_STARTED_LOOKING" or event == "PLAYER_STOPPED_LOOKING" then
        self.looking = event == "PLAYER_STARTED_LOOKING"
    elseif event == "PLAYER_STARTED_TURNING" or event == "PLAYER_STOPPED_TURNING" then
        self.turning = event == "PLAYER_STARTED_TURNING"
    end
    if self.mode == "move" then self:Check(self:IgnoringSelectionClick()) end
end
