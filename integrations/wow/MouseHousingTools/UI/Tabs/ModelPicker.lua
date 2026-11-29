local _, MHT = ...
local ModelPicker = {}
ModelPicker.__index = ModelPicker
MHT.ModelPicker = ModelPicker

-- Choosing a model on the 3D tabs: a card per library model, or an import code

local Library = MHT.ModelLibrary
local IMPORT_LATER = "Import codes are coming soon. Choose Library to use a saved model."

function ModelPicker.New(window, parent, width, options)
    local self = setmetatable({ window = window, container = options.container, selection = window.modelSettings,
        details = options.details, cards = {} }, ModelPicker)
    local UI, track = MHT.UI, options.track

    UI.Heading(parent, "Model", 0, 0, width)
    if options.onReset then
        UI.Tooltip(track(UI.ResetButton(parent, width - 24, 0, options.onReset)), "Reset model and sizes")
    end
    self.libraryButton = track(UI.Button(parent, "Library", 0, 28, 160, function() self:SetSource("library") end, nil, 30))
    self.importButton = track(UI.Button(parent, "Import Code", 168, 28, 160, function() self:SetSource("import") end, nil, 30))

    self.catalog = CreateFrame("Frame", nil, parent)
    self.catalog:SetAllPoints(parent)
    for i, entry in ipairs(Library.Entries) do
        local card = track(UI.Button(self.catalog, "", 0, 68 + (i - 1) * 104, width, function()
            self.selection.id = entry.id
            window:Refresh()
        end, nil, 94))
        card.label:Hide()
        local thumbnail = MHT.Preview.New(card, true)
        thumbnail.frame:SetPoint("TOPLEFT", 12, -12)
        thumbnail.frame:SetSize(68, 68)
        thumbnail:SetPlan((Library.Build(entry.id, 1, (MHT.ItemProfiles.Dimensions(entry.decorID)))))
        local name = UI.Text(card, entry.name, 94, self.details and 26 or 39, 190)
        local detail = UI.Muted(card, string.format("%d points", entry.count), 94, 48, 190)
        detail:SetShown(self.details == true)
        self.cards[#self.cards + 1] = { id = entry.id, button = card, name = name }
    end
    self.bottom = 78 + #Library.Entries * 104

    self.importFields = CreateFrame("Frame", nil, parent)
    self.importFields:SetAllPoints(parent)
    local soon = UI.Heading(self.importFields, "Coming soon!", 0, 68, width)
    soon:SetJustifyH("CENTER")
    -- Centered under the buttons in the visible part of the column, kept on whole pixels so the text stays sharp.
    local scroll = self.container.scroll
    local function place()
        local top = 58
        local y = top + math.floor((scroll:GetHeight() - top - soon:GetStringHeight()) / 2)
        soon:SetPoint("TOPLEFT", 0, -math.max(68, y))
    end
    scroll:HookScript("OnSizeChanged", place)
    place()
    return self
end

function ModelPicker:Entry()
    if self.selection.source ~= "library" then return nil, IMPORT_LATER end
    return Library.Get(self.selection.id)
end

function ModelPicker:SetSource(source)
    self.selection.source = source
    self.container:ScrollToTop()
    self.window:Refresh()
end

function ModelPicker:Reset()
    self.selection.id, self.selection.source = Library.Entries[1].id, "library"
end

function ModelPicker:Refresh()
    local library = self.selection.source == "library"
    self.catalog:SetShown(library)
    self.importFields:SetShown(not library)
end

function ModelPicker:UpdateControls()
    self.libraryButton:SetSelected(self.selection.source == "library")
    self.importButton:SetSelected(self.selection.source == "import")
    for _, card in ipairs(self.cards) do
        card.button:SetSelected(card.id == self.selection.id)
    end
end
