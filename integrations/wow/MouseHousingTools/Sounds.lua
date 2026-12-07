local _, MHT = ...
local Sounds = {}
MHT.Sounds = Sounds

-- Sounds from the game, played when the next item is ready to click.
Sounds.ClickChoices = {
    { id = "off", name = "Off" },
    { id = "ping", name = "Sound 1", kit = "MAP_PING" },
    { id = "click", name = "Sound 2", kit = "IG_MAINMENU_OPTION_CHECKBOX_ON" },
    { id = "spelldrop", name = "Sound 3", file = 567524 },
    { id = "housingmenu", name = "Sound 4", file = 6838398 },
    { id = "wood", name = "Sound 5", file = 567566 },
    { id = "ring", name = "Sound 6", file = 567551 },
}

local byId = {}
for _, choice in ipairs(Sounds.ClickChoices) do byId[choice.id] = choice end

function Sounds.IsClickSound(id)
    return byId[id] ~= nil
end

function Sounds.Play(id)
    local choice = byId[id]
    if not choice then return end
    if choice.file then
        PlaySoundFile(choice.file, "Master")
    elseif choice.kit and SOUNDKIT[choice.kit] then
        PlaySound(SOUNDKIT[choice.kit], "Master")
    end
end

function Sounds.ClickCue()
    Sounds.Play(MHT.preferences and MHT.preferences.clickSound)
end
