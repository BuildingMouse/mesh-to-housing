local addonName, MHT = ...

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

local function showHelp()
    local version = C_AddOns.GetAddOnMetadata(addonName, "Version")
    if not version or version == "" or version:find("@", 1, true) then version = "development" end
    DEFAULT_CHAT_FRAME:AddMessage("|cffffd100Mouse Housing Tools|r (" .. version .. ")")
    for _, line in ipairs({
        "/mht - Open or close the window.",
        "/mht prepare - Prepare items or continue. Same as the main footer button.",
        "/mht settings - Open the settings.",
        "/mht resetwindow - Center the window, reset its size and all shape settings, and end any build.",
        "/mht tips - Restart the tutorial.",
        "/mht help - Show these commands. /mousehousingtools also works.",
        "Set keys in the settings (gear button) or in Options > Key Bindings.",
    }) do
        DEFAULT_CHAT_FRAME:AddMessage(line)
    end
end

local function initialize()
    if type(MouseHousingToolsDB) ~= "table" then MouseHousingToolsDB = {} end
    local db = MouseHousingToolsDB

    MHT.Preferences.Load(db)
    MHT.Housing:Load(db)
    local hadSettings = db.settings ~= nil
    db.settings = MHT.Layout.Load(db.settings or {})
    db.ui = db.ui or {}

    MHT.EditorChrome.HideHandleTooltips()
    MHT.window = MHT.Window.New(db.settings, db.ui, hadSettings)
    MHT.editorControls = MHT.EditorControls.New(MHT.window)
    MHT.minimapButton = MHT.MinimapButton.New(MHT.window)

    SLASH_MOUSEHOUSINGTOOLS1 = "/mht"
    SLASH_MOUSEHOUSINGTOOLS2 = "/mousehousingtools"
    SlashCmdList.MOUSEHOUSINGTOOLS = function(message)
        local command = strtrim(string.lower(message or ""))

        if command == "help" or command == "?" then
            showHelp()
            return
        elseif command == "resetwindow" then
            MHT.window:ResetWindow()
            DEFAULT_CHAT_FRAME:AddMessage("Mouse Housing Tools: window, shape settings and build reset.")
            return
        elseif command == "prepare" or command == "continue" then
            if MHT.window.mode ~= "move" then MHT.window:StartPlacement() end
        elseif command == "settings" then
            MHT.window:OpenOptions()
        elseif command == "tips" then
            MHT.window.tutorial:Restart()
            if not MHT.window.frame:IsShown() then MHT.window:Toggle() end
        elseif command == "" then
            MHT.window:Toggle()
        else
            DEFAULT_CHAT_FRAME:AddMessage("Mouse Housing Tools: unknown command. Type /mht help for commands.")
            return
        end

        if not MHT.Housing:Available() then
            MHT.window:SetStatus("Preview is available. Placement needs Retail housing with catalog variants (12.0.5+).")
        end
    end

    for _, event in ipairs({
        "HOUSE_EDITOR_MODE_CHANGE_FAILURE",
        "HOUSING_DECOR_PLACE_FAILURE",
        "HOUSING_DECOR_PLACE_SUCCESS",
        "HOUSING_STORAGE_UPDATED",
        "HOUSING_NUM_DECOR_PLACED_CHANGED",
        "PLAYER_REGEN_DISABLED",
        "PLAYER_LEAVING_WORLD",
        "HOUSE_EDITOR_MODE_CHANGED",
        "PLAYER_ENTERING_WORLD",
        "PLAYER_REGEN_ENABLED",
        "UPDATE_BINDINGS",
        "HOUSING_DECOR_PRECISION_SUBMODE_CHANGED",
        "HOUSING_EXPERT_MODE_SELECTED_TARGET_CHANGED",
        "HOUSING_DECOR_SELECT_RESPONSE",
        "PLAYER_LOGIN",
    }) do
        events:RegisterEvent(event)
    end

    events:SetScript("OnUpdate", function(_, elapsed)
        stopOnError(MHT.window.Update, MHT.window, elapsed)
    end)

    MHT.editorControls:Sync()
    if IsLoggedIn() then MHT.AddonSettings.Register() end
end

events:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
        if (...) == addonName then
            initialize()
        elseif (...) == "Blizzard_HousingControls" and MHT.editorControls then
            MHT.editorControls:Attach()
            events:UnregisterEvent("ADDON_LOADED")
        end
        return
    end

    if not MHT.window then return end

    if event == "PLAYER_LOGIN" then
        MHT.AddonSettings.Register()
        events:UnregisterEvent("PLAYER_LOGIN")
        return
    end

    MHT.Motion.NoteSelection(event, ...)
    stopOnError(MHT.window.OnEvent, MHT.window, event, ...)

    local placement = MHT.window.placement
    if (event == "HOUSE_EDITOR_MODE_CHANGED" or event == "PLAYER_ENTERING_WORLD") and not placement:Busy() then
        pcall(MHT.Housing.RestoreLeftover, MHT.Housing, placement:HasSession())
    end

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
