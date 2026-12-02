local _, MHT = ...
local CursorMarker = {}
CursorMarker.__index = CursorMarker
MHT.CursorMarker = CursorMarker

-- A cross that marks where the cursor has to go back to while copies are made.

function CursorMarker.New()
    local self = setmetatable({}, CursorMarker)
    local marker = CreateFrame("Frame", nil, UIParent)
    marker:SetSize(24, 24)
    marker:EnableMouse(false)
    marker.icon = MHT.Theme.Icon(marker, "close", 18)
    marker:Hide()
    self.marker = marker
    self:SetParent(UIParent)
    return self
end

-- The cross turns green once the cursor is back, while the player holds it still.
function CursorMarker:Show(spot, holding)
    local marker = self.marker
    if not spot then
        marker:Hide()
        return
    end
    -- The cursor spot is in screen pixels. UIParent covers the screen even while the editor hides it.
    local scale = marker:GetEffectiveScale()
    marker:ClearAllPoints()
    marker:SetPoint("CENTER", UIParent, "BOTTOMLEFT", spot.x / scale, spot.y / scale)
    marker.icon:SetVertexColor(unpack(MHT.Theme.Colors[holding and "ready" or "gold"]))
    marker:Show()
end

function CursorMarker:SetParent(parent)
    self.marker:SetParent(parent)
    self.marker:SetFrameStrata("TOOLTIP")
end
