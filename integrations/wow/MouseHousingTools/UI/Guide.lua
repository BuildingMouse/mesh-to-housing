local _, MHT = ...
local Guide = {}
Guide.__index = Guide
MHT.Guide = Guide


local Theme = MHT.Theme
local INK = { 0.024, 0.149, 0.251, 1 }
local SOFT_INK = { 0.36, 0.43, 0.50, 1 }
local MOUSE, BUBBLE_X, BUBBLE_Y = 120, 81, 107
local TAIL, TAIL_X, TAIL_RISE = 32, 14, 24
local PAD_SIDE, PAD_TOP, PAD_BOTTOM = 16, 13, 15
local SHADOW = 1
local BADGE, BADGE_INSET = 24, 5
local MAX_TEXT, MIN_TEXT, SKIP_HEIGHT, SKIP_GAP = 250, 60, 20, 4
local HIGHLIGHT_PAD = 5
local RING = 32
local CORNER_X, CORNER_Y = 40, 140

local function textButton(parent, text, onClick)
    local button = CreateFrame("Button", nil, parent)
    local label = button:CreateFontString(nil, "OVERLAY")
    Theme.Font(label, "bubbleSmall")
    label:SetPoint("LEFT", 0, 0)
    label:SetText(text)
    label:SetTextColor(unpack(SOFT_INK))
    button:SetSize(label:GetStringWidth() + 4, SKIP_HEIGHT)
    button:SetScript("OnEnter", function() label:SetTextColor(unpack(INK)) end)
    button:SetScript("OnLeave", function() label:SetTextColor(unpack(SOFT_INK)) end)
    button:SetScript("OnClick", onClick)
    return button
end

local function pulse(frame)
    local time = 0
    frame:SetScript("OnUpdate", function(_, elapsed)
        time = time + elapsed
        frame:SetAlpha(0.6 + 0.4 * math.sin(time * 4))
    end)
end

-- The guide lives beside the window, so warnings can show while it's closed.
function Guide.New(parent, window, onClose, onSkip)
    local self = setmetatable({}, Guide)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetFrameStrata("TOOLTIP")
    holder:SetFixedFrameStrata(true)
    holder:SetClampedToScreen(true)
    holder:EnableMouse(false)
    holder:Hide()
    self.frame = holder

    local bubble = CreateFrame("Frame", nil, holder)
    bubble:EnableMouse(false)
    Theme.Skin(bubble, "bubble")
    self.bubble = bubble
    local tail = bubble:CreateTexture(nil, "ARTWORK")
    tail:SetTexture(Theme.BUBBLE_TAIL)
    tail:SetSize(TAIL, TAIL)
    Theme.Unsnapped(tail)
    self.tail = tail

    local mouse = CreateFrame("Frame", nil, holder)
    mouse:SetSize(MOUSE, MOUSE)
    mouse:EnableMouse(false)
    self.face = Theme.Logo(mouse, 0, 0, MOUSE)
    self.mouse = mouse

    local text = bubble:CreateFontString(nil, "OVERLAY")
    Theme.Font(text, "bubble")
    text:SetTextColor(unpack(INK))
    text:SetShadowColor(unpack(INK))
    text:SetShadowOffset(SHADOW, 0)
    text:SetJustifyH("LEFT")
    text:SetJustifyV("TOP")
    text:SetSpacing(3)
    text:SetPoint("TOPLEFT", PAD_SIDE, -PAD_TOP)
    self.text = text

    local close = CreateFrame("Button", nil, bubble)
    close:SetSize(BADGE, BADGE)
    local badge = close:CreateTexture(nil, "ARTWORK")
    badge:SetTexture(Theme.BUBBLE_CLOSE)
    badge:SetAllPoints(close)
    Theme.Unsnapped(badge)
    local cross = Theme.Icon(close, "closeBold", 12)
    cross:SetVertexColor(unpack(INK))
    close:SetScript("OnEnter", function() cross:SetVertexColor(unpack(Theme.Colors.gold)) end)
    close:SetScript("OnLeave", function() cross:SetVertexColor(unpack(INK)) end)
    close:SetScript("OnClick", onClose)
    self.close = close
    local closeGlow = CreateFrame("Frame", nil, close)
    closeGlow:SetSize(RING, RING)
    closeGlow:SetPoint("CENTER")
    closeGlow:EnableMouse(false)
    local ring = closeGlow:CreateTexture(nil, "OVERLAY")
    ring:SetTexture(Theme.HIGHLIGHT_RING)
    ring:SetAllPoints(closeGlow)
    Theme.Unsnapped(ring)
    closeGlow:Hide()
    pulse(closeGlow)
    self.closeGlow = closeGlow
    self.skip = textButton(bubble, "Skip tips", onSkip)

    local highlight = CreateFrame("Frame", nil, window)
    highlight:SetFrameStrata("FULLSCREEN_DIALOG")
    highlight:SetFixedFrameStrata(true)
    highlight:EnableMouse(false)
    Theme.Skin(highlight, "highlight")
    highlight:Hide()
    pulse(highlight)
    self.highlight = highlight
    return self
end

local function fitText(text, message)
    text:SetWidth(MAX_TEXT)
    text:SetText(message)
    local natural = text.GetUnboundedStringWidth and text:GetUnboundedStringWidth() or text:GetStringWidth()
    if natural <= MAX_TEXT then
        local width = math.ceil(natural) + 2
        text:SetWidth(width)
        return width
    end
    local lines = text:GetNumLines()
    local width = math.max(MIN_TEXT, math.floor(natural / lines))
    while width < MAX_TEXT do
        text:SetWidth(width)
        if text:GetNumLines() <= lines then return width end
        width = width + 6
    end
    text:SetWidth(MAX_TEXT)
    return MAX_TEXT
end

function Guide:SetMessage(message, skip, closable)
    if self.message ~= message or self.skipShown ~= skip or self.closable ~= closable then
        self.message, self.skipShown, self.closable = message, skip, closable
        local box = fitText(self.text, message)
        local text = self.text
        local letters = text.GetWrappedWidth and text:GetWrappedWidth() or text:GetStringWidth()
        local width = math.min(box, letters) + SHADOW
        local height = text:GetStringHeight()
        self.close:SetShown(closable)
        self.skip:SetShown(skip)
        if skip then
            self.skip:ClearAllPoints()
            self.skip:SetPoint("TOPLEFT", self.text, "BOTTOMLEFT", 0, -SKIP_GAP)
            width = math.max(width, self.skip:GetWidth())
            height = height + SKIP_HEIGHT
        end
        self.bubble:SetSize(math.ceil(width + 2 * PAD_SIDE), math.ceil(height + PAD_TOP + PAD_BOTTOM))
        self.frame:SetSize(BUBBLE_X + self.bubble:GetWidth(), math.max(MOUSE, BUBBLE_Y + self.bubble:GetHeight()))
        self.flipped = nil
    end
    return self.frame:GetWidth(), self.frame:GetHeight(), self.bubble:GetHeight()
end

function Guide:TopFor(y)
    return y + BUBBLE_Y + self.bubble:GetHeight() / 2
end

function Guide:Arrange(flipped)
    if self.flipped == flipped then return end
    self.flipped = flipped
    local corner, sign = flipped and "TOPRIGHT" or "TOPLEFT", flipped and -1 or 1
    self.mouse:ClearAllPoints()
    self.mouse:SetPoint(corner, self.frame, corner, 0, 0)
    self.bubble:ClearAllPoints()
    self.bubble:SetPoint(corner, self.frame, corner, sign * BUBBLE_X, -BUBBLE_Y)
    self.tail:ClearAllPoints()
    self.tail:SetPoint(corner, self.bubble, corner, sign * TAIL_X, TAIL_RISE)
    self.tail:SetTexCoord(flipped and 1 or 0, flipped and 0 or 1, 0, 1)
    self.face:SetTexCoord(flipped and 0 or 1, flipped and 1 or 0, 0, 1)
    self.close:ClearAllPoints()
    self.close:SetPoint("CENTER", self.bubble, flipped and "TOPLEFT" or "TOPRIGHT",
        flipped and BADGE_INSET or -BADGE_INSET, -BADGE_INSET)
end

function Guide:Raise(window)
    local base = window:GetFrameLevel() + 400
    if self.highlight:GetFrameLevel() == base then return end
    self.highlight:SetFrameLevel(base)
    self.frame:SetFrameLevel(base + 10)
    self.bubble:SetFrameLevel(base + 11)
    self.mouse:SetFrameLevel(base + 14)
end

function Guide:Place(anchor, x, top, flipped)
    self:Raise(self.highlight:GetParent())
    self:Arrange(flipped)
    local left, bottom = anchor:GetLeft(), anchor:GetBottom()
    if not left then return end
    local offsetX, offsetY = math.floor(x - left + 0.5), math.floor(top - bottom + 0.5)
    if self.offsetX ~= offsetX or self.offsetY ~= offsetY then
        self.offsetX, self.offsetY = offsetX, offsetY
        self.frame:ClearAllPoints()
        self.frame:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", offsetX, offsetY)
    end
    self.frame:Show()
end

function Guide:PlaceInCorner()
    self:Raise(self.highlight:GetParent())
    self:Arrange(false)
    self.offsetX, self.offsetY = nil, nil
    self.frame:ClearAllPoints()
    self.frame:SetPoint("BOTTOMLEFT", self.frame:GetParent(), "BOTTOMLEFT", CORNER_X, CORNER_Y)
    self.highlight:Hide()
    self.frame:Show()
end

function Guide:SetParent(parent)
    self.frame:SetParent(parent)
end

function Guide:Highlight(anchor, rect)
    local highlight = self.highlight
    local left, bottom = anchor:GetLeft(), anchor:GetBottom()
    if not rect or not left then
        highlight:Hide()
        return
    end
    highlight:ClearAllPoints()
    highlight:SetPoint("BOTTOMLEFT", anchor, "BOTTOMLEFT",
        rect.left - left - HIGHLIGHT_PAD, rect.bottom - bottom - HIGHLIGHT_PAD)
    highlight:SetSize(rect.right - rect.left + 2 * HIGHLIGHT_PAD, rect.top - rect.bottom + 2 * HIGHLIGHT_PAD)
    highlight:Show()
end

function Guide:HighlightClose(on)
    self.closeGlow:SetShown(on)
end

function Guide:Hide()
    self.frame:Hide()
    self.highlight:Hide()
    self.offsetX, self.offsetY = nil, nil
end
