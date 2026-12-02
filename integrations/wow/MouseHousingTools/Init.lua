local addonName, MHT = ...

-- Shows the Developer tools button. Release builds drop the block below, so players never see it.
MHT.DEV_MODE = false
--@debug@
MHT.DEV_MODE = true
--@end-debug@

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")

local function stopOnError(action, ...)
    local ok, reason = pcall(action, ...)
    if not ok and MHT.window then
        MHT.window:OnError(MHT.Util.ErrorText(reason))
    end
end

local function initialize()
    MouseHousingToolsDB = MouseHousingToolsDB or {}
    local db = MouseHousingToolsDB

    local hadSettings = db.settings ~= nil
    db.settings = MHT.Layout.Load(db.settings or {})
    db.ui = db.ui or {}

    MHT.EditorChrome.HideHandleTooltips()
    MHT.window = MHT.Window.New(db.settings, db.ui, hadSettings)
    MHT.editorControls = MHT.EditorControls.New(MHT.window)

    SLASH_MOUSEHOUSINGTOOLS1 = "/mht"
    SLASH_MOUSEHOUSINGTOOLS2 = "/mousehousingtools"
    SlashCmdList.MOUSEHOUSINGTOOLS = function(message)
        local command = strtrim(string.lower(message or ""))

        if command == "start" then
            MHT.window:StartPlacement()
        elseif command == "stop" or command == "end" or command == "abort" then
            MHT.window:EndPlacement()
        elseif command == "show" or command == "settings" then
            MHT.editorControls:Show()
            if not MHT.window.frame:IsShown() then MHT.window:Toggle() end
        elseif command == "hide" then
            MHT.window.frame:Hide()
        elseif command == "tips" then
            MHT.window.tutorial:Restart()
            if not MHT.window.frame:IsShown() then MHT.window:Toggle() end
        else
            MHT.editorControls:Show()
            MHT.window:Toggle()
        end

        if not MHT.Housing:Available() then
            MHT.window:SetStatus("Preview is available. Placement needs Retail housing with catalog variants (12.0.5+).")
        end
    end

    for _, event in ipairs({
        "HOUSE_EDITOR_MODE_CHANGE_FAILURE",
        "HOUSING_DECOR_PLACE_FAILURE",
        "HOUSING_DECOR_PLACE_SUCCESS",
        "PLAYER_REGEN_DISABLED",
        "PLAYER_LEAVING_WORLD",
        "HOUSE_EDITOR_MODE_CHANGED",
        "PLAYER_ENTERING_WORLD",
        "PLAYER_REGEN_ENABLED",
        "UPDATE_BINDINGS",
        "HOUSING_DECOR_PRECISION_SUBMODE_CHANGED",
        "HOUSING_EXPERT_MODE_SELECTED_TARGET_CHANGED",
    }) do
        events:RegisterEvent(event)
    end

    events:SetScript("OnUpdate", function(_, elapsed)
        stopOnError(MHT.window.Update, MHT.window, elapsed)
    end)

    MHT.editorControls:Sync()
end

events:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
        if (...) == addonName then
            initialize()
            events:UnregisterEvent("ADDON_LOADED")
        end
        return
    end

    if not MHT.window then return end

    stopOnError(MHT.window.OnEvent, MHT.window, event, ...)

    if event == "HOUSE_EDITOR_MODE_CHANGED"
        or event == "PLAYER_ENTERING_WORLD"
        or event == "PLAYER_LEAVING_WORLD"
        or event == "PLAYER_REGEN_DISABLED"
        or event == "PLAYER_REGEN_ENABLED" then
        stopOnError(
            MHT.editorControls.Sync,
            MHT.editorControls,
            event == "PLAYER_LEAVING_WORLD"
        )
    end
end)
