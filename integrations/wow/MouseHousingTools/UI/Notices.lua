local _, MHT = ...
local Notices = {}
Notices.__index = Notices
MHT.Notices = Notices

-- A message across the top of the screen, for things the player shouldn't miss.

local SHOW_SECONDS = 10
local CAMERA_RULE = "Moves follow your camera. Face the same way for the whole build, and leave the camera "
    .. "alone while an item moves. You can look around between items, but turn back before the next click."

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

function Notices:Update(elapsed)
    if not self.banner:IsShown() then return end
    if self.keepWhile then
        if not self.keepWhile() then self.banner:Hide() end
        return
    end
    self.left = self.left - elapsed
    if self.left <= 0 then self.banner:Hide() end
end

function Notices:SetParent(parent)
    local banner = self.banner
    banner:SetParent(parent)
    banner:SetFrameStrata("FULLSCREEN_DIALOG")
    banner:SetFrameLevel((parent.GetFrameLevel and parent:GetFrameLevel() or 0) + 120)
    banner:ClearAllPoints()
    banner:SetPoint("TOP", parent, "TOP", 0, -120)
end
