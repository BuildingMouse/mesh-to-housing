local _, MHT = ...
local AddonSettings = {}
MHT.AddonSettings = AddonSettings

-- The Options > AddOns entry only links to the window's settings page.

local function openWindowSettings()
    HideUIPanel(SettingsPanel)
    MHT.window:OpenOptions()
end

function AddonSettings.Register()
    if AddonSettings.category then return end
    local category, layout = Settings.RegisterVerticalLayoutCategory("Mouse Housing Tools")
    layout:AddInitializer(CreateSettingsButtonInitializer("Mouse Housing Tools", "Open settings", openWindowSettings,
        "Opens the settings in the Mouse Housing Tools window. The gear button and /mht settings open them too.", true))
    Settings.RegisterAddOnCategory(category)
    AddonSettings.category = category
end
