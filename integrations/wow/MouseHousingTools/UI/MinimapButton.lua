local _, MHT = ...
local MinimapButton = {}
MinimapButton.__index = MinimapButton
MHT.MinimapButton = MinimapButton

-- A round button on the edge of the minimap that opens the window. Drag it to move it around the map.
function MinimapButton.New(window)
    local self = setmetatable({ window = window }, MinimapButton)
    local button = CreateFrame("Button", "MouseHousingToolsMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("AnyUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local background = button:CreateTexture(nil, "BACKGROUND")
    background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    background:SetSize(24, 24)
    background:SetPoint("CENTER")
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetTexture("Interface\\AddOns\\MouseHousingTools\\Media\\Logo.tga")
    icon:SetSize(22, 22)
    icon:SetPoint("CENTER")
    -- The ring texture has its circle in the top left corner. At this size it's centered on the button.
    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(50, 50)
    border:SetPoint("TOPLEFT")

    button:SetScript("OnMouseDown", function() icon:SetPoint("CENTER", 1, -1) end)
    button:SetScript("OnMouseUp", function() icon:SetPoint("CENTER") end)
    button:SetScript("OnClick", function() self.window:Toggle() end)
    button:SetScript("OnDragStart", function()
        button:SetScript("OnUpdate", function() self:FollowCursor() end)
    end)
    button:SetScript("OnDragStop", function()
        button:SetScript("OnUpdate", nil)
        icon:SetPoint("CENTER")
    end)
    MHT.UI.Tooltip(button, "Mouse Housing Tools", "Click to open. Drag to move.")

    self.button = button
    self:Place()
    self:Sync()
    return self
end

function MinimapButton:FollowCursor()
    local mx, my = Minimap:GetCenter()
    local x, y = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    MHT.preferences.minimapAngle = math.deg(math.atan2(y / scale - my, x / scale - mx)) % 360
    self:Place()
end

function MinimapButton:Place()
    local angle = math.rad(MHT.preferences.minimapAngle)
    local radius = Minimap:GetWidth() / 2 + 5
    self.button:ClearAllPoints()
    self.button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

function MinimapButton:Sync()
    self.button:SetShown(MHT.preferences.showMinimap)
end
