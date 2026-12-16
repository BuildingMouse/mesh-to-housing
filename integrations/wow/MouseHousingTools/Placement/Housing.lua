local _, MHT = ...
local API = {}
MHT.Housing = API

function API:Available()
    return C_HousingBasicMode and C_HousingExpertMode and C_HouseEditor
        and C_HousingCatalog and C_HousingCatalog.GetAllVariantInfosForEntry
end

function API:Active()
    return self:Available() and C_HouseEditor.IsHouseEditorActive() and not InCombatLockdown()
end

function API:Mode()
    return C_HouseEditor.GetActiveHouseEditorMode()
end

function API:Switch(mode)
    local result = C_HouseEditor.ActivateHouseEditorMode(Enum.HouseEditorMode[mode])
    if result ~= Enum.HousingResult.Success then
        error("Cannot change housing mode (" .. tostring(result) .. ").")
    end
end

function API:Hovered()
    return C_HousingDecor.GetHoveredDecorInfo()
end

function API:Selected()
    return C_HousingExpertMode.GetSelectedDecorInfo()
end

function API:IsSelected()
    return C_HousingDecor.IsDecorSelected()
end

function API:PendingInfo()
    return C_HousingBasicMode.GetSelectedDecorInfo()
end

-- The game's name for a decor item, in the player's language, once the game has it.
function API:ItemName(decorID)
    if not self:Available() then return end
    local entry = C_HousingCatalog.GetCatalogEntryInfo({ entryType = Enum.HousingCatalogEntryType.Decor, recordID = decorID })
    return entry and entry.name
end

function API.DyeKey(slots)
    local values = {}
    for _, slot in ipairs(slots or {}) do
        if slot.dyeColorID and slot.dyeColorID ~= 0 then
            values[#values + 1] = tostring(slot.ID) .. ":" .. tostring(slot.dyeColorID)
        end
    end
    table.sort(values)
    return table.concat(values, ";")
end

local function entryID(decorID)
    return { entryType = Enum.HousingCatalogEntryType.Decor, recordID = decorID }
end

-- The budget one copy uses
function API:PlacementCost(decorID)
    if not self:Available() then return nil end
    local entry = C_HousingCatalog.GetCatalogEntryInfo(entryID(decorID))
    return entry and entry.placementCost
end

-- Copies in storage before the source is picked.
function API:StoredCount(decorID, color)
    if not self:Available() then return nil end
    local entry, stored = self:Stored({ decorID = decorID })
    if not entry then return nil end
    local count = entry.remainingRedeemable or 0
    for _, variant in ipairs(stored) do
        if color ~= "none" or API.DyeKey(variant.dyeSlots) == "" then count = count + variant.numStored end
    end
    return count
end

-- The budget the current house has left.
function API:BudgetLeft()
    if not self:Active() then return nil end
    local maximum, spent = C_HousingDecor.GetMaxPlacementBudget(), C_HousingDecor.GetSpentPlacementBudget()
    if maximum and spent then return maximum - spent end
end

-- The source's decor entry and its variants in storage, in any color.
-- Also gives the undyed variant, which is where unredeemed copies get placed from.
function API:Stored(source)
    local entryID = { entryType = Enum.HousingCatalogEntryType.Decor, recordID = source.decorID }
    local entry = C_HousingCatalog.GetCatalogEntryInfo(entryID)
    if not entry then return nil, "Item information is not ready. Try again." end
    local variants, plain = {}, nil
    for _, variant in ipairs(C_HousingCatalog.GetAllVariantInfosForEntry(entryID)) do
        if variant.numStored > 0 then variants[#variants + 1] = variant end
        if not plain and API.DyeKey(variant.dyeSlots) == "" then plain = variant.entryVariantID end
    end
    plain = plain or { entryType = entryID.entryType, recordID = entryID.recordID, variantIdentifier = 0 }
    return entry, variants, plain
end

function API:Stock(source, color)
    local entry, stored, plain = self:Stored(source)
    if not entry then return nil, stored end
    local signature = API.DyeKey(source.dyeSlots)
    color = color or MHT.preferences and MHT.preferences.storageColor or "any"
    if color == "none" then signature = "" end
    local stock = { count = 0, variants = {}, name = entry.name, cost = entry.placementCost }
    for _, variant in ipairs(stored) do
        if color == "any" or API.DyeKey(variant.dyeSlots) == signature then
            stock.count = stock.count + variant.numStored
            stock.variants[#stock.variants + 1] = variant.entryVariantID
        end
    end
    -- Some copies only become real when first placed. Storage counts them, but no variant does, and they come undyed.
    local redeemable = entry.remainingRedeemable or 0
    if redeemable > 0 and (color == "any" or signature == "") then
        stock.count = stock.count + redeemable
        stock.variants[#stock.variants + 1] = plain
    end
    return stock
end

function API:CheckStock(source, count, color)
    local stock, reason = self:Stock(source, color)
    if not stock then return nil, reason end
    if stock.count < count then
        return nil, string.format("%d matching copies in storage; %d needed.", stock.count, count), "stock"
    end
    local maximum = C_HousingDecor.GetMaxPlacementBudget()
    local spent = C_HousingDecor.GetSpentPlacementBudget()
    if maximum and spent and spent + stock.cost * count > maximum then
        return nil, "Not enough housing placement budget for this shape.", "budget"
    end
    return stock
end

function API:BeginCopy(source, remaining, color)
    local stock, reason = self:CheckStock(source, remaining, color)
    if not stock then error(reason) end
    C_HousingBasicMode.StartPlacingNewDecor(stock.variants[1])
end

function API:HasPendingCopy()
    return C_HousingBasicMode.IsPlacingNewDecor()
end

function API:PlaceCopy()
    C_HousingBasicMode.FinishPlacingNewDecor()
end

function API:Commit()
    C_HousingExpertMode.CommitDecorMovement()
end

function API:Cancel()
    C_HousingDecor.CancelActiveEditing()
end

function API:PrepareSubmode(mode)
    local submode = Enum.HousingPrecisionSubmode[mode]
    if C_HousingExpertMode.GetPrecisionSubmodeRestriction(submode) ~= Enum.HousingExpertSubmodeRestriction.None then
        error("This item cannot use " .. mode:lower() .. " mode.")
    end
    C_HousingExpertMode.SetPrecisionSubmode(submode)
end

function API:InSubmode(mode)
    return C_HousingExpertMode.GetPrecisionSubmode() == Enum.HousingPrecisionSubmode[mode]
end

function API:Increment(name, active)
    C_HousingExpertMode.SetPrecisionIncrementingActive(Enum.HousingIncrementType[name], active)
end

function API:CycleRotationAxis()
    C_HousingExpertMode.SelectNextRotationAxis()
end

function API:PrecisionSubmode()
    return C_HousingExpertMode.GetPrecisionSubmode()
end

function API:IncrementKeys(name)
    local action = "HOUSING_EXPERTDECORINCREMENT_" .. name:upper()
    local keys = { GetBindingKey(action) }
    if #keys == 0 and C_KeyBindings then
        local key = C_KeyBindings.GetBindingByKey(action, Enum.BindingContext.HousingEditorExpertDecorMode)
        if key and key ~= "" then keys[1] = key end
    end
    return keys
end

function API:MovementBindings()
    local bindings = {}
    for _, axis in ipairs(MHT.MovementCapture.Axes) do
        for _, name in ipairs({ axis.positive, axis.negative }) do bindings[name] = self:IncrementKeys(name) end
    end
    return bindings
end

-- Every key that moves, turns or resizes the selected item.
function API:ItemKeys()
    local keys = {}
    for _, name in ipairs({ "Left", "Right", "Forward", "Back", "Up", "Down", "RotateLeft", "RotateRight",
        "ScaleUp", "ScaleDown" }) do
        for _, key in ipairs(self:IncrementKeys(name)) do keys[#keys + 1] = key end
    end
    return keys
end

local EDITOR_ACTIONS = { "HOUSING_EXPERTDECORTRANSLATESUBMODE", "HOUSING_EXPERTDECORROTATESUBMODE",
    "HOUSING_EXPERTDECORSCALESUBMODE", "HOUSING_EXPERTDECORROTATION_NEXTAXIS", "HOUSING_TOGGLEBASICDECORMODE",
    "HOUSING_TOGGLEEXPERTDECORMODE", "HOUSING_TOGGLECUSTOMIZEMODE", "HOUSING_TOGGLECLEANUPMODE" }

-- Keys that switch the editor's mode, its move, rotate or resize mode, or the rotation axis.
function API:EditorKeys()
    local keys = {}
    for _, action in ipairs(EDITOR_ACTIONS) do
        for _, key in ipairs({ GetBindingKey(action) }) do keys[#keys + 1] = key end
    end
    return keys
end

-- Keeps the player's own settings until they're put back
function API:Load(db)
    self.db = db
    self.own = type(db.editorSettings) == "table" and db.editorSettings or nil
    self.grid = type(db.grid) == "table" and type(db.grid.own) == "table" and db.grid or nil
end

function API:SaveSettings()
    if not self.own then
        self.own = {
            free = C_HousingBasicMode.IsFreePlaceEnabled(),
            snap = C_HousingBasicMode.IsGridSnapEnabled(),
        }
        if self.db then self.db.editorSettings = self.own end
    end
    return self.own
end

function API:UsePlacementSettings()
    C_HousingBasicMode.SetFreePlaceEnabled(true)
    C_HousingBasicMode.SetGridSnapEnabled(false)
end

function API:RestoreSettings(settings)
    settings = settings or self.own
    if not settings then return end
    C_HousingBasicMode.SetFreePlaceEnabled(settings.free)
    C_HousingBasicMode.SetGridSnapEnabled(settings.snap)
    self.own = nil
    if self.db then self.db.editorSettings = nil end
end

function API:GridShown()
    if self:Mode() == Enum.HouseEditorMode.ExpertDecor then return C_HousingExpertMode.IsGridVisible() end
    return C_HousingBasicMode.IsGridVisible()
end
local GRID_SETTLE = 0.5

local function gridNow()
    return { basic = C_HousingBasicMode.IsGridVisible(), expert = C_HousingExpertMode.IsGridVisible() }
end

local function applyGrid(api)
    local grid = api.grid
    C_HousingBasicMode.SetGridVisible(grid.want)
    C_HousingExpertMode.SetGridVisible(grid.want)
    grid.mode, grid.at = api:Mode(), GetTime()
end

function API:WantGrid(shown)
    local grid = self.grid
    if not grid then
        grid = { own = gridNow() }
        self.grid = grid
        if self.db then self.db.grid = grid end
    end
    if grid.player then return end
    grid.want = shown
    applyGrid(self)
end

function API:WatchGrid()
    local grid = self.grid
    if not grid or grid.player or grid.want == nil or not self:Active() then return end
    if self:Mode() ~= grid.mode then return applyGrid(self) end
    if self:GridShown() == grid.want then return end
    if GetTime() - grid.at < GRID_SETTLE then
        applyGrid(self)
    else
        grid.player = true
    end
end

function API:GridDone()
    local grid = self.grid
    if not grid then return end
    self.grid = nil
    if self.db then self.db.grid = nil end
    if grid.player or grid.want ~= nil and self:GridShown() ~= grid.want then return end
    C_HousingBasicMode.SetGridVisible(grid.own.basic)
    C_HousingExpertMode.SetGridVisible(grid.own.expert)
end

function API:RestoreLeftover(inSession)
    if not self:Active() then return end
    if self.own then self:RestoreSettings() end
    if not inSession then self:GridDone() end
end
