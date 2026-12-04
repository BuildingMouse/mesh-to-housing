local _, MHT = ...
local KeyCapture = {}
KeyCapture.__index = KeyCapture
MHT.KeyCapture = KeyCapture

-- Records the editor's move keys while the player moves the selected item. The addon takes those
-- keys over and passes them on, so it knows exactly how long each one was held.

local Axes = MHT.MovementCapture.Axes

function KeyCapture.New(api, name, notify)
    local self = setmetatable({
        api = api, name = name, notify = notify,
        recorder = MHT.MovementCapture.New(GetTimePreciseSec or GetTime),
        buttons = {}, held = {}, moving = {},
    }, KeyCapture)
    for _, axis in ipairs(Axes) do
        for _, direction in ipairs({ axis.positive, axis.negative }) do
            local button = CreateFrame("Button", self:ButtonName(direction), UIParent)
            button:RegisterForClicks("AnyDown", "AnyUp")
            button:SetScript("OnClick", function(_, key, down)
                local ok, reason = pcall(self.Input, self, direction, key, down)
                if not ok then self:Stop(MHT.Util.ErrorText(reason)) end
            end)
            self.buttons[direction] = button
        end
    end
    self.bindingOwner = CreateFrame("Frame")
    self:SetHousingParent(UIParent)
    return self
end

function KeyCapture:ButtonName(direction)
    return "MouseHousingTools" .. self.name .. direction .. "Binding"
end

function KeyCapture:Busy()
    return self.recorder.running
end

-- In the housing editor, only its child frames stay visible, and hidden buttons can't take clicks.
function KeyCapture:SetHousingParent(parent)
    for _, button in pairs(self.buttons) do
        button:SetParent(parent)
        button:ClearAllPoints()
        button:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 2, 2)
        button:SetSize(1, 1)
        button:SetAlpha(0)
        button:Show()
    end
end

function KeyCapture:Start(onlyAxis)
    if self:Busy() then return nil, "Movement capture is already running." end
    if not self.api:Active() or self.api:Mode() ~= Enum.HouseEditorMode.ExpertDecor then
        return nil, "Open Advanced mode first."
    end
    local selected = self.api:Selected()
    if not selected then return nil, "Select an item first." end
    local bindings, count = self.api:MovementBindings(), 0
    self.allowed = {}
    for _, axis in ipairs(Axes) do
        local enabled = not onlyAxis or onlyAxis == axis.axis
        self.allowed[axis.positive], self.allowed[axis.negative] = enabled, enabled
        if enabled then count = count + #bindings[axis.positive] + #bindings[axis.negative] end
    end
    if count == 0 then return nil, "Set housing movement keybinds first." end

    self.api:PrepareSubmode("Translate")
    for _, axis in ipairs(Axes) do
        for _, direction in ipairs({ axis.positive, axis.negative }) do self.api:Increment(direction, false) end
    end
    self.guid, self.selected, self.bindings = selected.decorGUID, selected, bindings
    self.held, self.moving = {}, {}
    self.stopReason = nil
    self.bindingsInstalled = true
    local taken = {}
    for _, keys in pairs(bindings) do
        for _, key in ipairs(keys) do taken[key] = true end
    end
    for direction, keys in pairs(bindings) do
        for _, key in ipairs(keys) do
            SetOverrideBindingClick(self.bindingOwner, true, key, self:ButtonName(direction), key)
            -- With Shift held first, WoW only falls back to the plain key when the Shift one is unbound.
            local shifted = MHT.Util.WithShift(key)
            if shifted and not taken[shifted] then
                SetOverrideBindingClick(self.bindingOwner, true, shifted, self:ButtonName(direction), key)
            end
        end
    end
    self.recorder:Start()
    return true
end

function KeyCapture:Input(direction, key, down)
    if not self:Busy() then return end
    if not self:CheckSelection() then return end
    if not self.allowed[direction] then return end
    self.held[direction] = self.held[direction] or {}
    self.held[direction][key] = down or nil
    self:SyncInputs()
end

function KeyCapture:SyncInputs()
    local desired = {}
    for _, axis in ipairs(Axes) do
        for _, pair in ipairs({ { axis.positive, axis.negative }, { axis.negative, axis.positive } }) do
            local active = self.held[pair[1]] and next(self.held[pair[1]]) ~= nil
                and not (self.held[pair[2]] and next(self.held[pair[2]]) ~= nil) or false
            desired[pair[1]] = active
        end
    end
    -- Release the previous direction before starting its opposite.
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

function KeyCapture:CheckSelection()
    if not self.api:Active() or self.api:Mode() ~= Enum.HouseEditorMode.ExpertDecor
        or self.api:PrecisionSubmode() ~= Enum.HousingPrecisionSubmode.Translate then
        self:Stop("The editor mode changed, so the capture stopped.")
        return false
    end
    local selected = self.api:Selected()
    if not selected or selected.decorGUID ~= self.guid then
        self:Stop("The selection changed, so the capture stopped.")
        return false
    end
    return true
end

function KeyCapture:Update(elapsed)
    if not self:Busy() or not self:CheckSelection() then return end
    self.recorder:Update(elapsed)
end

function KeyCapture:ClearBindings()
    if self.bindingsInstalled and not InCombatLockdown() then
        ClearOverrideBindings(self.bindingOwner)
        self.bindingsInstalled = false
    end
end

function KeyCapture:Stop(message)
    self.stopReason = message
    self.recorder:Stop()
    for direction in pairs(self.moving) do pcall(self.api.Increment, self.api, direction, false) end
    self.held, self.moving = {}, {}
    self:ClearBindings()
    self.notify(message)
end

function KeyCapture:OnEvent(event)
    if event == "PLAYER_REGEN_ENABLED" and not self:Busy() then self:ClearBindings() end
    if not self:Busy() then return end
    if event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_LEAVING_WORLD" or event == "UPDATE_BINDINGS" then
        self:Stop("The capture was interrupted.")
    elseif event == "HOUSE_EDITOR_MODE_CHANGED" or event == "HOUSING_DECOR_PRECISION_SUBMODE_CHANGED"
        or event == "HOUSING_EXPERT_MODE_SELECTED_TARGET_CHANGED" then
        self:CheckSelection()
    end
end
