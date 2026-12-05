local _, MHT = ...

BINDING_HEADER_MOUSEHOUSINGTOOLS = "Mouse Housing Tools"
BINDING_NAME_MOUSEHOUSINGTOOLS_TOGGLE = "Open / close the window"
BINDING_NAME_MOUSEHOUSINGTOOLS_START = "Prepare / Continue / Build"
BINDING_NAME_MOUSEHOUSINGTOOLS_MOVE = "Move item (Move tab)"
BINDING_NAME_MOUSEHOUSINGTOOLS_STOP_MOVE = "Stop move (Move tab)"
BINDING_NAME_MOUSEHOUSINGTOOLS_CAPTURE = "Start / stop capture (Move tab)"
BINDING_NAME_MOUSEHOUSINGTOOLS_COPY = "Copy hovered item"
BINDING_NAME_MOUSEHOUSINGTOOLS_COPY_PLACE = "Copy and place hovered item"

-- In the order the settings page lists them.
MHT.BindingActions = { "MOUSEHOUSINGTOOLS_TOGGLE", "MOUSEHOUSINGTOOLS_START", "MOUSEHOUSINGTOOLS_MOVE", "MOUSEHOUSINGTOOLS_STOP_MOVE",
    "MOUSEHOUSINGTOOLS_CAPTURE", "MOUSEHOUSINGTOOLS_COPY", "MOUSEHOUSINGTOOLS_COPY_PLACE" }

function MouseHousingTools_RunBinding(action)
    local window = MHT.window
    if not window then return end
    local focus = GetCurrentKeyBoardFocus()
    if focus then return end
    local ok, reason = pcall(function()
        if action == "toggle" then window:Toggle(); return end
        if action == "start" then
            if window.mode ~= "move" then window:StartPlacement() end
            return
        end
        if not MHT.Housing:Active() then return end
        if action == "stopMove" then window:StopMove(); return end
        if action == "copy" or action == "copyPlace" then
            if window:Locked() then return end
            local started, message = window.hoverCopy:Start(action == "copyPlace")
            if not started then window:SetStatus(message) end
        elseif action == "move" or action == "capture" then
            if window.mode ~= "move" then
                if window:Locked() then return end
                window:SelectMode("move")
            end
            local opened = not window.frame:IsShown()
            if opened then window:Toggle() end
            if action == "move" then window:MoveItem() else window:ToggleCapture(opened) end
        end
    end)
    if not ok then window:OnError(MHT.Util.ErrorText(reason)) end
end
