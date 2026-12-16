local _, MHT = ...
local OptionsPage = {}
OptionsPage.__index = OptionsPage
MHT.OptionsPage = OptionsPage

-- The game's settings can't open inside the housing editor, so the window has its own page.

local LEFT_WIDTH, KEY_WIDTH = 364, 88

function OptionsPage.New(window, parent)
    local self = setmetatable({ window = window, rows = {} }, OptionsPage)
    local UI = MHT.UI
    local page = CreateFrame("Frame", nil, parent)
    self.frame = page
    UI.Heading(page, "Settings", 0, 8, 300)
    UI.Rule(page, 38, 964):SetPoint("TOPRIGHT", 0, -38)

    self:CreateGeneral(page)
    self:CreateKeys(page)

    page:RegisterEvent("UPDATE_BINDINGS")
    page:SetScript("OnEvent", function() if page:IsVisible() then self:RefreshKeys() end end)
    page:SetScript("OnHide", function() self:StopListening() end)
    page:Hide()
    return self
end

function OptionsPage:CreateGeneral(page)
    local UI, options = MHT.UI, MHT.preferences
    local panel = UI.Surface(page, LEFT_WIDTH, 100, "settings")
    panel:SetPoint("TOPLEFT", 0, -44)
    panel:SetPoint("BOTTOMLEFT", 0, 0)
    local width = LEFT_WIDTH - 36
    UI.Heading(panel, "General", 18, 16, width)

    UI.Text(panel, "Dye color of copies", 18, 52, width)
    UI.Muted(panel, "Which stored copies builds and copy keys use.", 18, 74, width)
    local choices = MHT.Preferences.StorageChoices
    self.storageNote = UI.Muted(panel, "", 18, 134, width)
    self.storage = UI.Dropdown(panel, 18, 96, width, choices, options.storageColor, function(id)
        options.storageColor = id
        self:RefreshGeneral()
    end)

    self.launcher = UI.Check(panel, "Show mouse button on the housing bar", 18, 174, options.showLauncher,
        function(checked)
            options.showLauncher = checked
            MHT.editorControls:Sync()
        end)
    UI.Muted(panel, "It opens this window. /mht works too.", 45, 202, width - 27)

    self.minimap = UI.Check(panel, "Show minimap button", 18, 236, options.showMinimap, function(checked)
        options.showMinimap = checked
        MHT.minimapButton:Sync()
    end)
    UI.Muted(panel, "Drag it to move it around the map.", 45, 264, width - 27)

    -- The tips wait until the settings close.
    self.tutorial = UI.Check(panel, "Show tutorial", 18, 298, options.showTutorial, function(checked)
        if checked then self.window.tutorial:Restart() else self.window.tutorial:TurnOff() end
    end)
    UI.Muted(panel, "Shows the tips again from the start.", 45, 326, width - 27)

    UI.Text(panel, "Sound when you can click the next item", 18, 366, width)
    self.clickSound = UI.Dropdown(panel, 18, 390, width, MHT.Sounds.ClickChoices, options.clickSound, function(id)
        options.clickSound = id
        MHT.Sounds.Play(id)
    end)
end

function OptionsPage:CreateKeys(page)
    local UI = MHT.UI
    local panel = UI.Surface(page, 400, 100, "settings")
    panel:SetPoint("TOPLEFT", 376, -44)
    panel:SetPoint("BOTTOMRIGHT", 0, 0)
    UI.Heading(panel, "Key bindings", 18, 16, 300)

    local listener = CreateFrame("Frame", nil, page)
    listener:SetAllPoints(page)
    listener:SetScript("OnKeyDown", function(_, key) self:OnInput(key) end)
    listener:EnableKeyboard(false)
    self.listener = listener

    for i, action in ipairs(MHT.BindingActions) do
        local y = 52 + (i - 1) * 36
        local row = { action = action, buttons = {} }
        for slot = 1, 2 do
            local button = UI.Button(panel, "", 0, 0, KEY_WIDTH, function(_, mouse) self:OnKeyBox(row, slot, mouse) end,
                nil, 28)
            button:RegisterForClicks("AnyUp")
            button:ClearAllPoints()
            button:SetPoint("TOPRIGHT", -(18 + (2 - slot) * (KEY_WIDTH + 8)), -y)
            row.buttons[slot] = button
        end
        local label = UI.Text(panel, _G["BINDING_NAME_" .. action], 18, 0)
        label:ClearAllPoints()
        label:SetPoint("LEFT", panel, "TOPLEFT", 18, -(y + 14))
        label:SetPoint("RIGHT", row.buttons[1], "LEFT", -8, 0)
        label:SetJustifyV("MIDDLE")
        self.rows[i] = row
    end
    local y = 60 + #MHT.BindingActions * 36
    local footnote = UI.Muted(panel, "They work in the housing editor only. Same as Options > Key Bindings > Mouse Housing Tools.", 18, y)
    footnote:SetPoint("TOPRIGHT", -18, -y)
end

function OptionsPage:Refresh()
    self:RefreshGeneral()
    self:RefreshKeys()
end

function OptionsPage:RefreshGeneral()
    local options = MHT.preferences
    self.storage:SetValue(options.storageColor)
    for _, choice in ipairs(MHT.Preferences.StorageChoices) do
        if choice.id == options.storageColor then self.storageNote:SetText(choice.note) end
    end
    self.launcher:SetChecked(options.showLauncher)
    self.minimap:SetChecked(options.showMinimap)
    self.tutorial:SetChecked(options.showTutorial)
    self.clickSound:SetValue(options.clickSound)
end

function OptionsPage:RefreshKeys()
    for _, row in ipairs(self.rows) do
        local keys = { GetBindingKey(row.action, nil, C_KeyBindings.GetBindingContextForAction(row.action)) }
        for slot, button in ipairs(row.buttons) do
            local waiting = self.pending and self.pending.row == row and self.pending.slot == slot
            button:SetText(waiting and "Press a key" or keys[slot] and GetBindingText(keys[slot]) or "Not set")
            button:SetSelected(waiting)
        end
    end
end

-- Keys

function OptionsPage:OnKeyBox(row, slot, mouse)
    local pending = self.pending
    if pending and pending.row == row and pending.slot == slot and mouse ~= "LeftButton" and mouse ~= "RightButton" then
        self:OnInput(mouse)
        return
    end
    if mouse == "RightButton" then
        self:StopListening()
        self:Clear(row.action, slot)
        return
    end
    if pending and pending.row == row and pending.slot == slot then
        self:StopListening()
        return
    end
    if InCombatLockdown() then
        self.window.footer:SetNote("Key bindings can't change in combat.")
        return
    end
    self.pending = { row = row, slot = slot }
    self.listener:EnableKeyboard(true)
    self:RefreshKeys()
end

function OptionsPage:StopListening()
    if not self.pending then return end
    self.pending = nil
    self.listener:EnableKeyboard(false)
    self:RefreshKeys()
end

function OptionsPage:OnInput(input)
    local pending = self.pending
    if not pending then return end
    if input == "ESCAPE" then
        self:StopListening()
        return
    end
    local key = GetConvertedKeyOrButton(input)
    -- Alt, Ctrl and Shift
    if IsMetaKey(key) then
        self.window.footer:SetNote(GetBindingText(key) .. " only works together with another key.")
        return
    end
    if IsKeyPressIgnoredForBinding(key) then return end
    self:StopListening()
    self:Bind(pending.row.action, pending.slot, CreateKeyChordStringUsingMetaKeyState(key))
end

-- The new key takes the slot, and the action's other key stays where it was.
function OptionsPage:Bind(action, slot, key)
    if InCombatLockdown() then
        self.window.footer:SetNote("Key bindings can't change in combat.")
        return
    end
    local context = C_KeyBindings.GetBindingContextForAction(action)
    local old = { GetBindingKey(action, nil, context) }
    local taken = GetBindingAction(key, nil, context)
    for _, existing in ipairs(old) do SetBinding(existing, nil, context) end
    SetBinding(key, nil, context)
    local seen = {}
    for i = 1, 2 do
        local bound = i == slot and key or old[i]
        if bound and not seen[bound] then
            seen[bound] = true
            SetBinding(bound, action, context)
        end
    end
    SaveBindings(GetCurrentBindingSet())
    local text = GetBindingText(key)
    if taken and taken ~= "" and taken ~= action then
        self.window.footer:SetNote(text .. " was on " .. GetBindingName(taken) .. ". It's now on " .. GetBindingName(action) .. ".")
    else
        self.window.footer:SetNote(text .. " set for " .. GetBindingName(action) .. ".")
    end
    self:RefreshKeys()
end

function OptionsPage:Clear(action, slot)
    if InCombatLockdown() then
        self.window.footer:SetNote("Key bindings can't change in combat.")
        return
    end
    local context = C_KeyBindings.GetBindingContextForAction(action)
    local key = select(slot, GetBindingKey(action, nil, context))
    if not key then return end
    SetBinding(key, "NONE", context)
    SaveBindings(GetCurrentBindingSet())
    self.window.footer:SetNote(GetBindingText(key) .. " cleared from " .. GetBindingName(action) .. ".")
    self:RefreshKeys()
end
