local _, MHT = ...
local EditorControls = {}
EditorControls.__index = EditorControls
MHT.EditorControls = EditorControls

local MEDIA = "Interface\\AddOns\\MouseHousingTools\\Media\\"

local function editorIsActive()
    return C_HouseEditor and C_HouseEditor.IsHouseEditorActive() and not InCombatLockdown()
end

local function housingParent()
    return HouseEditorFrame or UIParent
end

-- Moves the window into the housing editor and puts a mouse button on the housing bar.
function EditorControls.New(window)
    local self = setmetatable({ window = window, currentParent = UIParent }, EditorControls)
    self:Attach()
    return self
end

-- As the bar's child, the button follows the bar into the editor. The bar loads on demand, so this waits for it.
function EditorControls:Attach()
    if self.button then return end
    local bar = HousingControlsFrame and HousingControlsFrame.OwnerControlFrame
    local exit = bar and bar.ExitButton
    if not exit then return end
    -- The face matches the bar's own 29.5 unit circles, and the gap keeps the ears clear of the exit button.
    local button = CreateFrame("Button", nil, bar)
    button:SetSize(36, 36)
    button:SetPoint("LEFT", exit, "RIGHT", 8, 0)
    -- The face takes 0.6 of each texture's width.
    local size = 29.5 / 0.6
    local shape = button:CreateTexture(nil, "BACKGROUND")
    shape:SetTexture(MEDIA .. "LauncherShape.tga")
    shape:SetSize(size, size)
    shape:SetPoint("CENTER")
    shape:SetVertexColor(0.03, 0.024, 0.027, 0.95)
    local mouse = button:CreateTexture(nil, "OVERLAY")
    mouse:SetTexture(MEDIA .. "LauncherMouse.tga")
    mouse:SetSize(size, size)
    mouse:SetPoint("CENTER")
    -- Cream and lighter at the top, like the bar's own icons.
    local function tint(lift)
        mouse:SetGradient("VERTICAL", CreateColor(0.69 + lift, 0.62 + lift, 0.52 + lift, 1),
            CreateColor(0.90 + lift, 0.85 + lift, 0.75 + lift, 1))
    end
    tint(0)
    button:SetScript("OnEnter", function() tint(0.1) end)
    button:SetScript("OnLeave", function() tint(0) end)
    local function press(y)
        shape:SetPoint("CENTER", 0, y)
        mouse:SetPoint("CENTER", 0, y)
    end
    button:SetScript("OnMouseDown", function() press(-1) end)
    button:SetScript("OnMouseUp", function() press(0) end)
    button:SetScript("OnClick", function() self.window:Toggle() end)
    MHT.UI.Tooltip(button, "Mouse Housing Tools")
    self.button = button
    button:SetShown(MHT.preferences.showLauncher)
end

function EditorControls:SetHousingParent(parent)
    parent = parent or UIParent
    if parent == self.currentParent then return end
    self.currentParent = parent
    self.window:SetHousingParent(parent)
end

function EditorControls:ApplyState(active)
    self:SetHousingParent(active and housingParent() or UIParent)
    if active and HouseEditorFrame and HouseEditorFrame:IsShown() then
        self.window:ReopenInEditor()
    elseif not active then
        self.window.reopenInEditor = nil
    end
    if self.button then self.button:SetShown(MHT.preferences.showLauncher) end
end

function EditorControls:Sync(leavingWorld)
    if leavingWorld then
        self:ApplyState(false)
        return
    end

    self:ApplyState(editorIsActive())

    C_Timer.After(0, function()
        if MHT.editorControls == self then
            self:ApplyState(editorIsActive())
        end
    end)
end
