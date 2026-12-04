local _, MHT = ...
local CameraWatch = {}
CameraWatch.__index = CameraWatch
MHT.CameraWatch = CameraWatch

-- Moves follow the camera, so camera use while an item moves or a pile is made breaks the result.
-- This notices mouse drags, character movement, zoom and the camera and editor keys, and reports
-- them so the work can stop. It only listens, so the player's keys always keep working.

-- What each mode watches. Turning and resizing don't follow the camera, so "keys" only watches keys.
-- A capture needs the item keys, so it leaves them alone.
local MODES = {
    prepare = { drags = true, walking = true, cameraKeys = true, zoom = true, itemKeys = true },
    move = { drags = true, cameraKeys = true, itemKeys = true },
    capture = { drags = true, cameraKeys = true },
    keys = { itemKeys = true },
}

-- While preparing, a press this short is a click, not a camera drag.
local CLICK_SECONDS = 0.25
local ZOOM_TOLERANCE = 0.01

local CAMERA_ACTIONS = { "TURNLEFT", "TURNRIGHT", "PITCHUP", "PITCHDOWN", "MOVEANDSTEER", "NEXTVIEW", "PREVVIEW",
    "SETVIEW1", "SETVIEW2", "SETVIEW3", "SETVIEW4", "SETVIEW5", "FLIPCAMERAYAW" }
-- Zoom doesn't change which way moves go, but it does change the spot under the cursor.
local ZOOM_ACTIONS = { "CAMERAZOOMIN", "CAMERAZOOMOUT" }
local MODIFIERS = { LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true,
    LMETA = true, RMETA = true }

local DRAG_EVENTS = { "PLAYER_STARTED_LOOKING", "PLAYER_STOPPED_LOOKING", "PLAYER_STARTED_TURNING",
    "PLAYER_STOPPED_TURNING" }

local function now()
    return GetTime and GetTime() or 0
end

local function zoom()
    return GetCameraZoom and GetCameraZoom() or 0
end

function CameraWatch.New(api, onUsed)
    local self = setmetatable({ api = api, onUsed = onUsed, looking = false, turning = false, watched = {} },
        CameraWatch)
    self.events = CreateFrame("Frame")
    self.events:SetScript("OnEvent", function(_, event, ...) self:OnEvent(event, ...) end)
    -- Hears every key press and passes it on unchanged.
    local listener = CreateFrame("Frame", nil, UIParent)
    listener:EnableKeyboard(true)
    pcall(listener.SetPropagateKeyboardInput, listener, true)
    listener:SetScript("OnKeyDown", function(_, key) self:KeyDown(key) end)
    listener:Hide()
    self.listener = listener
    self:SetHousingParent(UIParent)
    return self
end

-- In the housing editor, only its child frames stay visible, and hidden frames hear no keys.
function CameraWatch:SetHousingParent(parent)
    local listener = self.listener
    listener:SetParent(parent)
    listener:ClearAllPoints()
    listener:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 0)
    listener:SetSize(1, 1)
    self:Listen(self.mode ~= nil)
end

function CameraWatch:Listen(on)
    local listener = self.listener
    if on and not listener:GetPropagateKeyboardInput() and not InCombatLockdown() then
        listener:SetPropagateKeyboardInput(true)
    end
    listener:SetShown(on and listener:GetPropagateKeyboardInput())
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
    self.zoom = rules.zoom and zoom() or nil
    self:WatchKeys(rules)
    self:Listen(true)
end

-- Events stop here, so a drag can't be followed past a stop.
function CameraWatch:Stop()
    self.mode, self.rules, self.looking, self.turning, self.pressedAt, self.zoom = nil, nil, false, false, nil, nil
    self.events:UnregisterAllEvents()
    self:Listen(false)
    self.watched = {}
end

-- The keys that stop the work, and what each one counts as. The item keys a capture uses never do.
function CameraWatch:WatchKeys(rules)
    local watched, itemKeys = {}, {}
    for _, key in ipairs(self.api:ItemKeys()) do itemKeys[key] = true end
    -- A capture takes the move keys with Shift too, so those don't reach the editor either.
    if not rules.itemKeys then
        for _, keys in pairs(self.api:MovementBindings()) do
            for _, key in ipairs(keys) do
                local shifted = MHT.Util.WithShift(key)
                if shifted then itemKeys[shifted] = true end
            end
        end
    end
    local function watch(key, kind)
        if watched[key] or itemKeys[key] and not rules.itemKeys then return end
        watched[key] = kind
    end
    for _, key in ipairs(self.api:EditorKeys()) do watch(key, "keys") end
    if rules.itemKeys then
        for key in pairs(itemKeys) do watch(key, "keys") end
    end
    local function actions(list, kind)
        for _, action in ipairs(list) do
            for _, key in ipairs({ GetBindingKey(action) }) do watch(key, kind) end
        end
    end
    if rules.cameraKeys then actions(CAMERA_ACTIONS, "camera") end
    if rules.zoom then actions(ZOOM_ACTIONS, "zoom") end
    self.watched = watched
end

-- Bindings name keys with their modifiers, such as SHIFT-A. WoW uses the plain key when the
-- combination has no binding of its own.
function CameraWatch:KeyDown(key)
    if not self.mode or MODIFIERS[key] then return end
    local full = (IsAltKeyDown() and "ALT-" or "") .. (IsControlKeyDown() and "CTRL-" or "")
        .. (IsShiftKeyDown() and "SHIFT-" or "") .. key
    local kind = self.watched[full]
    if not kind and full ~= key and (GetBindingAction(full) or "") == "" then kind = self.watched[key] end
    if kind then self:Used(kind) end
end

function CameraWatch:Dragging()
    return self.looking or self.turning or (IsMouselooking and IsMouselooking()) or false
end

function CameraWatch:Check(ignoring)
    if self.zoom and math.abs(zoom() - self.zoom) > ZOOM_TOLERANCE then
        self:Used("zoom")
        return
    end
    if not self.rules.drags then return end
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

function CameraWatch:Used(kind)
    local mode = self.mode
    self:Stop()
    self.onUsed(kind, mode)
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
    if self.mode ~= "prepare" then self:Check(self:IgnoringSelectionClick()) end
end
