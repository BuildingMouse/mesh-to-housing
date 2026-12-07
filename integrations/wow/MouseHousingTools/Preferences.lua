local _, MHT = ...
local Preferences = {}
MHT.Preferences = Preferences

Preferences.StorageChoices = {
    { id = "same", name = "Same color", note = "Only copies dyed like the item you copy from." },
    { id = "none", name = "No color", note = "Only undyed copies." },
    { id = "any", name = "Any color", note = "Copies with any dyes." },
}

function Preferences.Load(db)
    local options = type(db.options) == "table" and db.options or {}
    db.options = options
    if options.storageColor ~= "same" and options.storageColor ~= "none" and options.storageColor ~= "any" then
        options.storageColor = "same"
    end
    if type(options.showLauncher) ~= "boolean" then options.showLauncher = true end
    if type(options.showMinimap) ~= "boolean" then options.showMinimap = true end
    if not MHT.Sounds.IsClickSound(options.clickSound) then options.clickSound = "off" end
    if type(options.minimapAngle) ~= "number" then options.minimapAngle = 225 end
    if type(options.showTutorial) ~= "boolean" then
        local tutorial = type(db.ui) == "table" and db.ui.tutorial
        options.showTutorial = not (type(tutorial) == "table"
            and (tutorial.off or type(tutorial.seen) == "table" and next(tutorial.seen)))
    end
    MHT.preferences = options
    return options
end

function Preferences.TutorialPending(pending)
    MHT.preferences.showTutorial = pending
end
