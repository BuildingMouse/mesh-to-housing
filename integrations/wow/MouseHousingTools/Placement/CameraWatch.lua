local _, MHT = ...
local CameraWatch = {}
CameraWatch.__index = CameraWatch
MHT.CameraWatch = CameraWatch

-- Moves follow the camera, so camera use while an item moves or a pile is made breaks the result.
-- This notices mouse drags, Shift and character movement, and turns off the camera and editor keys.
-- It only listens while it watches, and gives the events and keys back when it stops.

-- What each mode watches. Turning and resizing don't follow the camera, so "keys" only blocks keys.
-- A capture needs the item keys, so it keeps them.
local MODES = {
    prepare = { drags = true, walking = true, cameraKeys = true, zoom = true, itemKeys = true },
    move = { drags = true, shift = true, cameraKeys = true, itemKeys = true },
    capture = { drags = true, shift = true, cameraKeys = true },
    keys = { itemKeys = true },
}

-- While preparing, a press this short is a click, not a camera drag.
local CLICK_SECONDS = 0.25

local CAMERA_ACTIONS = { "TURNLEFT", "TURNRIGHT", "PITCHUP", "PITCHDOWN", "MOVEANDSTEER", "NEXTVIEW", "PREVVIEW",
    "SETVIEW1", "SETVIEW2", "SETVIEW3", "SETVIEW4", "SETVIEW5", "FLIPCAMERAYAW" }
-- Zoom doesn't change which way moves go, but it does change the spot under the cursor.
local ZOOM_ACTIONS = { "CAMERAZOOMIN", "CAMERAZOOMOUT" }

local DRAG_EVENTS = { "PLAYER_STARTED_LOOKING", "PLAYER_STOPPED_LOOKING", "PLAYER_STARTED_TURNING",
    "PLAYER_STOPPED_TURNING" }

local function now()
    return GetTime and GetTime() or 0
end

local function shiftDown()
    return IsShiftKeyDown and IsShiftKeyDown() or false
end

function CameraWatch.New(api, onUsed, onBlocked)
    local self = setmetatable({ api = api, onUsed = onUsed, onBlocked = onBlocked,
        looking = false, turning = false, buttons = {} }, CameraWatch)
    self.events = CreateFrame("Frame")
    self.events:SetScript("OnEvent", function(_, event, ...) self:OnEvent(event, ...) end)
    for _, kind in ipairs({ "camera", "editor" }) do
        local button = CreateFrame("Button", self:ButtonName(kind), UIParent)
        button:RegisterForClicks("AnyDown")
        button:SetScript("OnClick", function()
            if self.mode then self.onBlocked(self.mode, kind) end
        end)
        self.buttons[kind] = button
    end
    self.bindingOwner = CreateFrame("Frame")
    self:SetHousingParent(UIParent)
    return self
end

function CameraWatch:ButtonName(kind)
    return kind == "editor" and "MouseHousingToolsEditorKeyBinding" or "MouseHousingToolsCameraBinding"
end

-- In the housing editor, only its child frames stay visible, and hidden buttons can't take clicks.
function CameraWatch:SetHousingParent(parent)
    for _, button in pairs(self.buttons) do
        button:SetParent(parent)
        button:ClearAllPoints()
        button:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 2, 2)
        button:SetSize(1, 1)
        button:SetAlpha(0)
        button:Show()
    end
end

-- Runs every frame, with one of the modes above or nil.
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
    local rules = MODES[mode]
    self.mode, self.rules, self.looking, self.turning, self.pressedAt = mode, rules, false, false, nil
    if rules.drags then
        for _, event in ipairs(DRAG_EVENTS) do self.events:RegisterEvent(event) end
    end
    if rules.walking then self.events:RegisterEvent("PLAYER_STARTED_MOVING") end
    if rules.shift then self.events:RegisterEvent("MODIFIER_STATE_CHANGED") end
    self:BlockKeys(rules)
end

-- Events stop here, so a drag can't be followed past a stop.
function CameraWatch:Stop()
    self.mode, self.rules, self.looking, self.turning, self.pressedAt = nil, nil, false, false, nil
    self.events:UnregisterAllEvents()
    self:FreeKeys()
end

-- While watching, blocked keys go to hidden buttons, so they do nothing. Editor keys win over camera
-- keys, and the item keys a capture uses are never blocked.
function CameraWatch:BlockKeys(rules)
    if InCombatLockdown() then return end
    local itemKeys, taken = {}, {}
    for _, key in ipairs(self.api:ItemKeys()) do itemKeys[key] = true end
    local function bind(key, kind)
        if taken[key] or itemKeys[key] and not rules.itemKeys then return end
        taken[key] = true
        SetOverrideBindingClick(self.bindingOwner, true, key, self:ButtonName(kind), key)
        self.blocking = true
    end
    for _, key in ipairs(self.api:EditorKeys()) do bind(key, "editor") end
    if rules.itemKeys then
        for key in pairs(itemKeys) do bind(key, "editor") end
    end
    local function block(actions)
        for _, action in ipairs(actions) do
            for _, key in ipairs({ GetBindingKey(action) }) do bind(key, "camera") end
        end
    end
    if rules.cameraKeys then block(CAMERA_ACTIONS) end
    if rules.zoom then block(ZOOM_ACTIONS) end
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
    local rules = self.rules
    if rules.shift and shiftDown() then
        self:Used("shift")
        return
    end
    if not rules.drags then return end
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

-- Report before giving the keys back, since that can end a capture.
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

function CameraWatch:OnEvent(event, ...)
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
    if event == "MODIFIER_STATE_CHANGED" then
        local key, down = ...
        if down == 1 and (key == "LSHIFT" or key == "RSHIFT") then self:Used("shift") end
        return
    end
    if event == "PLAYER_STARTED_LOOKING" or event == "PLAYER_STOPPED_LOOKING" then
        self.looking = event == "PLAYER_STARTED_LOOKING"
    elseif event == "PLAYER_STARTED_TURNING" or event == "PLAYER_STOPPED_TURNING" then
        self.turning = event == "PLAYER_STARTED_TURNING"
    end
    if self.mode ~= "prepare" then self:Check(self:IgnoringSelectionClick()) end
end
