local _, MHT = ...
local KeyCapture = MHT.KeyCapture
local TurnCapture = setmetatable({}, { __index = KeyCapture })
TurnCapture.__index = TurnCapture
MHT.TurnCapture = TurnCapture

-- KeyCapture for the rotate keys. Its recorder keeps time with and without Shift apart, so one capture can
-- tell either speed.

local DIRECTIONS = { "RotateRight", "RotateLeft" }
local clock = GetTimePreciseSec or GetTime

local Recorder = {}
Recorder.__index = Recorder

function Recorder:Start()
    self.running, self.active, self.seconds, self.plain, self.shifted, self.last = true, {}, 0, 0, 0, clock()
end

function Recorder:Flush()
    if not self.running then return end
    local now = clock()
    local seconds, sign = now - self.last, (self.active.RotateRight and 1 or 0) - (self.active.RotateLeft and 1 or 0)
    self.last = now
    self.seconds = self.seconds + sign * seconds
    if sign == 0 then return end
    if IsShiftKeyDown() then self.shifted = self.shifted + seconds else self.plain = self.plain + seconds end
end

function Recorder:SetActive(direction, active)
    self:Flush()
    self.active[direction] = active or nil
end

function Recorder:Update()
    self:Flush()
end

function Recorder:Stop()
    self:Flush()
    self.running, self.active = false, {}
end

function TurnCapture.New(api, notify)
    local self = setmetatable({ api = api, name = "Turn", notify = notify, buttons = {}, held = {}, moving = {},
        recorder = setmetatable({ running = false }, Recorder) }, TurnCapture)
    for _, direction in ipairs(DIRECTIONS) do
        local button = CreateFrame("Button", self:ButtonName(direction), UIParent)
        button:RegisterForClicks("AnyDown", "AnyUp")
        button:SetScript("OnClick", function(_, key, down)
            local ok, reason = pcall(self.Input, self, direction, key, down)
            if not ok then self:Stop(MHT.Util.ErrorText(reason)) end
        end)
        self.buttons[direction] = button
    end
    self.bindingOwner = CreateFrame("Frame")
    self:SetHousingParent(UIParent)
    return self
end

function TurnCapture:Start()
    if self:Busy() then return nil, "The capture is already running." end
    if not self.api:Active() or self.api:Mode() ~= Enum.HouseEditorMode.ExpertDecor then
        return nil, "Open Advanced mode first."
    end
    local selected = self.api:Selected()
    if not selected then return nil, "Click a copy first." end
    local bindings, taken = {}, {}
    for _, direction in ipairs(DIRECTIONS) do
        bindings[direction] = self.api:IncrementKeys(direction)
        for _, key in ipairs(bindings[direction]) do taken[key] = true end
    end
    if not next(taken) then return nil, "Set housing rotate keybinds first." end
    self.api:PrepareSubmode("Rotate")
    for _, direction in ipairs(DIRECTIONS) do self.api:Increment(direction, false) end
    self.guid, self.allowed, self.ready = selected.decorGUID, { RotateRight = true, RotateLeft = true }, false
    self.held, self.moving, self.stopReason, self.bindingsInstalled = {}, {}, nil, true
    for direction, keys in pairs(bindings) do
        for _, key in ipairs(keys) do
            SetOverrideBindingClick(self.bindingOwner, true, key, self:ButtonName(direction), key)
            local shifted = MHT.Util.WithShift(key)
            if shifted and not taken[shifted] then
                SetOverrideBindingClick(self.bindingOwner, true, shifted, self:ButtonName(direction), key)
            end
        end
    end
    self.recorder:Start()
    return true
end

function TurnCapture:SyncInputs()
    local function down(direction) return self.held[direction] and next(self.held[direction]) ~= nil end
    local right, left = down("RotateRight"), down("RotateLeft")
    local desired = { RotateRight = right and not left, RotateLeft = left and not right }
    for direction in pairs(self.moving) do
        if not desired[direction] then
            self.recorder:SetActive(direction, false)
            self.api:Increment(direction, false)
            self.moving[direction] = nil
        end
    end
    for direction, active in pairs(desired) do
        if active and not self.moving[direction] then
            self.recorder:SetActive(direction, true)
            self.api:Increment(direction, true)
            self.moving[direction] = true
        end
    end
end

-- The editor switches to Rotate a few frames after Start asks, so the submode only counts once it's there.
function TurnCapture:CheckSelection()
    local selected = self.api:Active() and self.api:Mode() == Enum.HouseEditorMode.ExpertDecor and self.api:Selected()
    if not selected or selected.decorGUID ~= self.guid then
        self:Stop("The selection changed, so the capture stopped.")
        return false
    end
    if self.api:InSubmode("Rotate") then
        self.ready = true
    elseif self.ready then
        self:Stop("The editor mode changed, so the capture stopped.")
        return false
    end
    return true
end
