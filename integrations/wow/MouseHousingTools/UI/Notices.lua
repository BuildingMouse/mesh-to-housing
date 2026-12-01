local _, MHT = ...
local Notices = {}
Notices.__index = Notices
MHT.Notices = Notices

-- A message across the top of the screen, for things the player shouldn't miss, and a cross
-- that marks where the cursor has to go back to while copies are made.

local SHOW_SECONDS = 10
local CAMERA_RULE = "Don't move the camera while building, and face the same way each time you click an item."
local SHIFT_WARNING = "Please don't press Shift so often while items move. It makes the build less precise."

function Notices.New()
    local UI = MHT.UI
    local self = setmetatable({ left = 0 }, Notices)
    local banner = UI.Surface(UIParent, 640, 44, "panel")
    banner:EnableMouse(false)
    self.text = UI.Text(banner, "", 16, 13, 608)
    self.text:SetJustifyH("CENTER")
    self.text:SetTextColor(unpack(MHT.Theme.Colors.gold))
    banner:Hide()
    self.banner = banner
    local marker = CreateFrame("Frame", nil, UIParent)
    marker:SetSize(24, 24)
    marker:EnableMouse(false)
    marker.icon = MHT.Theme.Icon(marker, "close", 18)
    marker:Hide()
    self.marker = marker
    self:SetParent(UIParent)
    return self
end

-- With keepWhile, the message stays up for as long as it returns true.
function Notices:Show(message, keepWhile)
    self.text:SetText(message)
    self.banner:SetHeight((self.text:GetStringHeight() or 18) + 26)
    self.keepWhile, self.left = keepWhile, SHOW_SECONDS
    self.banner:Show()
end

-- Shown once when the pile is ready, and once when the build starts.
function Notices:ShowCameraRule(stage)
    if stage == self.ruleStage then return end
    self.ruleStage = stage
    if stage == "ready" or stage == "building" then self:Show(CAMERA_RULE) end
end

function Notices:ShowShiftWarning()
    self:Show(SHIFT_WARNING)
end

function Notices:Update(elapsed)
    if not self.banner:IsShown() then return end
    if self.keepWhile then
        if not self.keepWhile() then self.banner:Hide() end
        return
    end
    self.left = self.left - elapsed
    if self.left <= 0 then self.banner:Hide() end
end

-- The cross turns green once the cursor is back, while the player holds it still.
function Notices:ShowCursorSpot(spot, holding)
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

function Notices:SetParent(parent)
    self.marker:SetParent(parent)
    self.marker:SetFrameStrata("TOOLTIP")
    local banner = self.banner
    banner:SetParent(parent)
    banner:SetFrameStrata("FULLSCREEN_DIALOG")
    banner:SetFrameLevel((parent.GetFrameLevel and parent:GetFrameLevel() or 0) + 120)
    banner:ClearAllPoints()
    banner:SetPoint("TOP", parent, "TOP", 0, -120)
end
