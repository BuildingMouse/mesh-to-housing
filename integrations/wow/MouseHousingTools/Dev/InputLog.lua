local _, MHT = ...

-- /mhtlog prints the editor's drag events, camera drags and Shift to chat, with what the addon is
-- doing at the time. It's for finding out in game which of them can be trusted.

local EVENTS = { "HOUSING_DECOR_PRECISION_MANIPULATION_EVENT", "HOUSING_DECOR_PRECISION_MANIPULATION_STATUS_CHANGED",
    "PLAYER_STARTED_LOOKING", "PLAYER_STOPPED_LOOKING", "PLAYER_STARTED_TURNING", "PLAYER_STOPPED_TURNING",
    "MODIFIER_STATE_CHANGED" }

local frame = CreateFrame("Frame")
local last

local function manipulation(value)
    for name, number in pairs(Enum.TransformManipulatorEvent or {}) do
        if number == value then return name end
    end
    return tostring(value)
end

local function doing()
    local window = MHT.window
    if not window then return "" end
    local placement, mover = window.placement, window.mover
    local parts = { "build " .. placement.state, "move tab " .. mover.state }
    if placement.motion:IsTranslating() or mover.motion:IsTranslating() then parts[#parts + 1] = "translating" end
    return "(" .. table.concat(parts, ", ") .. ")"
end

frame:SetScript("OnEvent", function(_, event, ...)
    local detail = ""
    if event == "HOUSING_DECOR_PRECISION_MANIPULATION_EVENT" then
        detail = manipulation((...))
    elseif event == "HOUSING_DECOR_PRECISION_MANIPULATION_STATUS_CHANGED" or event == "MODIFIER_STATE_CHANGED" then
        detail = table.concat({ tostringall(...) }, " ")
    end
    local line = event .. " " .. detail
    -- Hovering fires every frame.
    if line == last and detail == "Hover" then return end
    last = line
    print(string.format("|cffffd200MHT %.2f|r %s %s", GetTime(), line, doing()))
end)

SLASH_MOUSEHOUSINGTOOLSLOG1 = "/mhtlog"
SlashCmdList.MOUSEHOUSINGTOOLSLOG = function()
    if not MHT.DEV_MODE then return end
    frame.on = not frame.on
    for _, event in ipairs(EVENTS) do
        if frame.on then frame:RegisterEvent(event) else frame:UnregisterEvent(event) end
    end
    print("|cffffd200MHT|r input log " .. (frame.on and "on" or "off"))
end
