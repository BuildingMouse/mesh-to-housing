local _, MHT = ...
local ShapePanel = {}
ShapePanel.__index = ShapePanel
MHT.ShapePanel = ShapePanel

-- Settings for the Shapes tab. Each shape has a section of rows, with buttons
-- above sliders. Rows that don't apply are hidden and the rest close up.

local SECTION_TOP, FIRST_ROW, CHOICE_HEIGHT, SLIDER_HEIGHT = 244, 282, 38, 34
local COUNT_LABELS = { arch = "Item count (even)", grid = "Columns x rows" }
local NO_COUNT = { grid = true, snowflake = true }

local function tidy(number)
    return tonumber(string.format("%.6g", number))
end

function ShapePanel.New(window, container, parent, tab)
    local self = setmetatable({ window = window, container = container, controls = {}, inputs = {}, sections = {},
        key = MHT.Layout.Tabs[tab].key }, ShapePanel)
    local UI, settings, width, key = MHT.UI, window.settings, container.width, self.key
    if window.uiState.shapeItemID ~= nil and not MHT.ItemProfiles.Dimensions(window.uiState.shapeItemID) then
        window.uiState.shapeItemID = nil
    end
    local function current() return settings[settings[key]] end
    local function changed() window:Refresh() end
    local function track(control, key)
        self.controls[#self.controls + 1] = control
        if key then self.inputs[key] = control end
        return control
    end
    local function range(parent, key, label, y, minimum, maximum, step, onChange, limits)
        return track(UI.Range(parent, label, 0, y, width, minimum, maximum, step, 0, onChange, limits), key)
    end

    local frame = CreateFrame("Frame", nil, parent)
    frame:SetAllPoints(parent)
    self.frame = frame
    UI.Heading(frame, "Shape", 0, 0, width)
    UI.Tooltip(track(UI.ResetButton(frame, width - 24, 0, function() self:Reset() end)), "Reset this shape")
    local shapes = {}
    for _, id in ipairs(MHT.Layout.Tabs[tab].order) do
        shapes[#shapes + 1] = { id = id, name = MHT.Layout.Shapes[id].name }
    end
    self.shapePicker = track(UI.Dropdown(frame, 0, 28, width, shapes, settings[key], function(id)
        settings[key] = id
        if window.tutorial then window.tutorial:ShapePicked() end
        container:ScrollToTop()
        changed()
    end))
    frame = CreateFrame("Frame", nil, frame)
    frame:SetAllPoints(self.frame)
    self.details = frame
    UI.Rule(frame, 74, width)
    UI.Heading(frame, "Items", 0, 88, width)
    self.useSelected = track(UI.Check(frame, "Use selected item", 0, 110, window.uiState.shapeItemID ~= nil, function()
        self:ToggleSelectedItem()
        self.useSelected:SetChecked(window.uiState.shapeItemID ~= nil)
    end))
    self.useSelected:SetLabelWidth(width - 27)
    UI.Tooltip(self.useSelected, "Use selected item",
        "Select an item in Advanced mode to preview its shape and size. This applies to every shape. Turn off to use the default item.")
    self.itemName = UI.Muted(frame, "", 27, 136, width - 27)
    self.itemName:SetHeight(28)
    self.countLabel = UI.Text(frame, "Item count", 0, 174, 200)
    track(UI.NumberBox(frame, width - 72, 166, 72, 0, function(value)
        if settings[key] == "arch" then value = value - value % 2 end
        current().count = value
        if settings[key] == "tree" then current().rings = math.min(current().rings, MHT.Tree.MostRings(value)) end
        changed()
    end, { 2, 300, integer = true }), "count")
    -- The grid asks for columns and rows instead of a count, keeping their product in range.
    local function gridSide(key, other)
        return function(value)
            local grid, most = settings.grid, MHT.Grid.MOST
            grid[key] = math.max(math.min(value, math.floor(most / grid[other])), grid[other] > 1 and 1 or 2)
            changed()
        end
    end
    self.gridSize = CreateFrame("Frame", nil, frame)
    self.gridSize:SetSize(132, 28)
    self.gridSize:SetPoint("TOPLEFT", width - 132, -166)
    track(UI.NumberBox(self.gridSize, 0, 0, 56, 0, gridSide("columns", "rows"), { 1, 300, integer = true }), "columns")
    UI.Text(self.gridSize, "x", 56, 8, 20):SetJustifyH("CENTER")
    track(UI.NumberBox(self.gridSize, 76, 0, 56, 0, gridSide("rows", "columns"), { 1, 300, integer = true }), "rows")
    range(frame, "scale", "Item size (%)", 200, 20, 200, 1, function(value) current().scale = value / 100; changed() end)
    UI.Rule(frame, SECTION_TOP, width)

    local function section(id, title)
        local fields = CreateFrame("Frame", nil, frame)
        fields:SetAllPoints(frame)
        UI.Heading(fields, title, 0, SECTION_TOP + 14, width)
        self.sections[id] = { id = id, frame = fields, rows = {} }
        return self.sections[id]
    end
    -- A label and two buttons that pick a value. Picking can do more than set it.
    local function choice(fields, key, label, options, onPick)
        local row = CreateFrame("Frame", nil, fields.frame)
        row:SetSize(width, 28)
        UI.Text(row, label, 0, 8, 124)
        local buttons = {}
        for i, option in ipairs(options) do
            local value = option[1]
            buttons[i] = track(UI.Button(row, option[2], 136 + (i - 1) * 99, 0, 93, function()
                if onPick then onPick(value) else settings[fields.id][key] = value end
                changed()
            end))
            buttons[i].value = value
        end
        fields.rows[#fields.rows + 1] = { frame = row, height = CHOICE_HEIGHT, key = key, buttons = buttons }
        return buttons
    end
    local function menu(fields, key, label, options)
        local row = CreateFrame("Frame", nil, fields.frame)
        row:SetSize(width, 30)
        UI.Text(row, label, 0, 8, 124)
        local dropdown = track(UI.Dropdown(row, 136, 0, width - 136, options, settings[fields.id][key], function(value)
            settings[fields.id][key] = value
            changed()
        end))
        fields.rows[#fields.rows + 1] = { frame = row, height = CHOICE_HEIGHT, key = key, dropdown = dropdown }
        return dropdown
    end
    local function slider(fields, key, label, minimum, maximum, step, power, shown)
        local limits = MHT.Layout.Shapes[fields.id].Ranges[key]
        local edit = track(UI.Range(fields.frame, label, 0, 0, width, minimum, maximum, step, 0,
            function(value) settings[fields.id][key] = value; changed() end, limits, power), fields.id .. "." .. key)
        fields.rows[#fields.rows + 1] = { frame = edit.row, height = SLIDER_HEIGHT, key = key, edit = edit, shown = shown }
        return edit
    end
    -- Sizes reach two and a half rooms across, with finer steps at small sizes.
    local longest = 2.5 * MHT.Rooms.Get(MHT.Rooms.DEFAULT_ID).height
    local function size(fields, key, label, maximum, shown)
        local minimum = MHT.Layout.Shapes[fields.id].Ranges[key][1]
        return slider(fields, key, label, minimum, maximum, 0.01, 3, shown)
    end
    local function straight(values) return not values.curveEnabled end
    local function curved(values) return values.curveEnabled end

    local build = {}
    function build.stairs()
        local fields = section("stairs", "Stairs")
        choice(fields, "curveEnabled", "Style", { { false, "Straight" }, { true, "Curved" } })
        slider(fields, "spacing", "Forward per step", 0, 3, 0.01, nil, straight)
        local sideways = slider(fields, "stepX", "Sideways per step", -3, 3, 0.01, nil, straight)
        UI.Tooltip(sideways.slider, "Sideways per step", "Negative values go left.")
        slider(fields, "stepZ", "Up per step", 0, 3, 0.01)
        local turn = slider(fields, "curve", "Angle", -1080, 1080, 1, nil, curved)
        UI.Tooltip(turn.slider, "Angle", "How far the stairs turn. Negative angles turn left, and 360° is one full turn.")
        local radius = size(fields, "radius", "Radius", longest / 2, curved)
        UI.Tooltip(radius.slider, "Radius", "How far the steps are from the middle of the turn.")
    end

    function build.arch()
        local fields = section("arch", "Arch")
        local styles = choice(fields, "style", "Style", { { "rounded", "Rounded" }, { "pointed", "Pointed" } },
            function(value)
                for name, preset in pairs(MHT.Arch.Presets[value]) do settings.arch[name] = preset end
                settings.arch.style = value
            end)
        UI.Tooltip(styles[2], "Pointed arch", "Two curves meet in a point.")
        size(fields, "width", "Width", longest)
        local legHeight = size(fields, "legHeight", "Leg height", longest)
        UI.Tooltip(legHeight.slider, "Leg height", "How high the straight sides go before the curve starts.")
        local rise = size(fields, "rise", "Curve height", longest)
        UI.Tooltip(rise.slider, "Curve height",
            "Half the width makes a half circle. A round arch gets flatter below that and taller above it. A pointed arch is never lower than a half circle.")
    end

    function build.circle()
        local fields = section("circle", "Circle")
        local orientations = choice(fields, "orientation", "Orientation",
            { { "horizontal", "Horizontal" }, { "vertical", "Vertical" } })
        UI.Tooltip(orientations[2], "Vertical circle", "Stands the circle and its items upright.")
        size(fields, "radius", "Radius", longest / 2)
        local arc = slider(fields, "arc", "Angle", 1, 360, 1)
        UI.Tooltip(arc.slider, "Angle", "How much of the circle the items go around. 360° is a full circle.")
    end

    function build.dome()
        local fields = section("dome", "Dome and sphere")
        choice(fields, "fullness", "Style", { { 50, "Dome" }, { 100, "Sphere" } })
        size(fields, "radius", "Radius", longest / 2)
        local fullness = slider(fields, "fullness", "Fullness (%)", 5, 100, 1)
        UI.Tooltip(fullness.slider, "Fullness", "How far down the sphere the items go. 50 is half a sphere, 100 a whole one.")
    end

    function build.grid()
        local fields = section("grid", "Grid")
        local gridOrientations = choice(fields, "orientation", "Orientation",
            { { "horizontal", "Horizontal" }, { "vertical", "Vertical" } })
        UI.Tooltip(gridOrientations[2], "Vertical grid", "Stands the grid and its items upright, like a wall.")
        local columnSpacing = size(fields, "columnSpacing", "Column spacing", longest / 2)
        UI.Tooltip(columnSpacing.slider, "Column spacing", "How far apart the items in a row are, from center to center.")
        local rowSpacing = size(fields, "rowSpacing", "Row spacing", longest / 2)
        UI.Tooltip(rowSpacing.slider, "Row spacing", "How far apart the rows are, from center to center.")
        local rowShift = slider(fields, "rowShift", "Row shift (%)", 0, 100, 1)
        UI.Tooltip(rowShift.slider, "Row shift", "Moves every second row sideways. 50 makes a brick pattern.")
    end

    function build.cone()
        local fields = section("cone", "Cone")
        size(fields, "radius", "Radius", longest / 2)
        size(fields, "height", "Height", longest)
    end

    function build.tree()
        local fields = section("tree", "Christmas tree")
        local reach = size(fields, "radius", "Radius", longest / 2)
        UI.Tooltip(reach.slider, "Radius", "How wide the bottom of the tree is, from the trunk to the branch tips.")
        size(fields, "height", "Height", longest)
        local rings = slider(fields, "rings", "Rings", 1, 12, 1)
        UI.Tooltip(rings.slider, "Rings", "How many rings of branches the tree has. Each ring needs at least three items.")
    end

    function build.spiral()
        local fields = section("spiral", "Spiral")
        local reach = size(fields, "radius", "Radius", longest / 2)
        UI.Tooltip(reach.slider, "Radius", "How wide the cone the spiral winds around is at the floor.")
        local tall = size(fields, "height", "Height", longest)
        UI.Tooltip(tall.slider, "Height", "How tall that cone is. Use the tree's height to fit it. The spiral starts a little above the floor and stops short of the tip.")
        local turns = slider(fields, "turns", "Turns", 0.1, 10, 0.05)
        UI.Tooltip(turns.slider, "Turns", "How many times the spiral goes around. Parts of a turn work too.")
    end

    function build.star()
        local fields = section("star", "Star")
        local reach = size(fields, "radius", "Radius", longest / 2)
        UI.Tooltip(reach.slider, "Radius", "How far each item's middle is from the star's middle.")
    end

    function build.snowflake()
        local fields = section("snowflake", "Snowflake")
        local options = {}
        for _, pattern in ipairs(MHT.Snowflake.Patterns) do options[#options + 1] = { id = pattern.id, name = pattern.name } end
        local pattern = menu(fields, "pattern", "Pattern", options)
        UI.Tooltip(pattern, "Pattern", "Made for thin items standing on edge. Item size makes the whole snowflake bigger.")
    end
    for _, id in ipairs(MHT.Layout.Tabs[tab].order) do build[id]() end

    self.advancedHeader = CreateFrame("Frame", nil, frame)
    self.advancedHeader:SetSize(width, 28)
    UI.Rule(self.advancedHeader, 0, width)
    self.advancedButton = UI.Button(self.advancedHeader, "Advanced settings", 0, 4, width, function()
        self.advancedOpen = not self.advancedOpen
        self:Layout()
        if self.advancedOpen then container:Reveal(self.advancedY + 36 + self.advancedFields:GetHeight()) end
    end, "disclosure", 24)
    local disclosure = self.advancedButton.label
    disclosure:ClearAllPoints()
    disclosure:SetPoint("TOPLEFT", self.advancedButton, "TOPLEFT", 26, 0)
    disclosure:SetPoint("BOTTOMRIGHT", self.advancedButton, "BOTTOMRIGHT", 0, 0)
    disclosure:SetJustifyH("LEFT")
    self.advancedButton.icon = MHT.Theme.Icon(self.advancedButton, "right", 10, -width / 2 + 10, 0)
    self.advancedFields = CreateFrame("Frame", nil, frame)
    self.advancedFields:SetSize(width, 128)
    UI.Heading(self.advancedFields, "Item rotation", 0, 2, width - 32)
    UI.Tooltip(track(UI.ResetButton(self.advancedFields, width - 24, 0, function() self:ResetRotations() end)),
        "Reset rotations")
    for index, field in ipairs({ { "itemPitch", "Pitch" }, { "itemYaw", "Yaw" }, { "itemRoll", "Roll" } }) do
        local key = field[1]
        local edit = range(self.advancedFields, key, field[2], 26 + (index - 1) * 34, -180, 180, 1,
            function(value) current()[key] = value; changed() end, { -math.huge, math.huge })
        UI.Tooltip(edit, field[2], "Any angle, including fractions. Relative to the item's starting orientation and the shape's direction.")
        UI.Tooltip(edit.slider, field[2], "Drag or scroll for 1° steps. Type in the field for exact values.")
    end
    return self
end

function ShapePanel:Plan()
    local window = self.window
    if window:ChoosingShape() then return nil, "Choose a shape first." end
    local shape = MHT.Layout.Shapes[window.settings[self.key]]
    local selected = window.uiState.shapeItemID
    return self:PlanFor(selected or shape.Item or MHT.ItemProfiles.DEFAULT_DECOR_ID, selected)
end

function ShapePanel:PlanFor(decorID, required)
    local dimensions, reason = MHT.ItemProfiles.Dimensions(decorID)
    if not dimensions then return nil, reason end
    local plan
    local settings = self.window.settings
    local id = settings[self.key]
    plan, reason = MHT.Layout.Build(id, settings[id], dimensions)
    if plan then plan.decorID, plan.requires = decorID, required end
    return plan, reason
end

function ShapePanel:SelectedItem()
    if MHT.Housing:Active() then return MHT.Housing:Selected() end
end

function ShapePanel:CaptureSelected(item)
    if not item or not item.decorID then return nil, "Select an item in Advanced mode first." end
    local dimensions = MHT.ItemProfiles.Dimensions(item.decorID)
    if not dimensions then return nil, "This item has no known preview size. The preview item has not changed." end
    self.window.uiState.shapeItemID = item.decorID
    return true
end

function ShapePanel:ToggleSelectedItem()
    if self.window:Locked() then return end
    if self.window.uiState.shapeItemID then
        self.window.uiState.shapeItemID = nil
    else
        local ok, reason = self:CaptureSelected(self:SelectedItem())
        if not ok then self.window:SetStatus(reason); return end
    end
    self.window:Refresh()
end

function ShapePanel:WatchSelection()
    local item = self:SelectedItem()
    local decorID = item and item.decorID
    if decorID == self.lastSelectionID then return end
    self.lastSelectionID = decorID
    if not self.window.uiState.shapeItemID or not decorID or decorID == self.window.uiState.shapeItemID then return end
    local ok, reason = self:CaptureSelected(item)
    if ok then self.window:Refresh() else self.window:SetStatus(reason) end
end

function ShapePanel:Reset()
    local settings = self.window.settings
    MHT.Layout.Reset(settings, settings[self.key])
    self.window:Refresh()
end

function ShapePanel:ResetRotations()
    local settings = self.window.settings
    local id = settings[self.key]
    local values, defaults = settings[id], MHT.Layout.Defaults(id)
    values.itemPitch, values.itemYaw, values.itemRoll = defaults.itemPitch, defaults.itemYaw, defaults.itemRoll
    self.window:Refresh()
end

-- Stacks the shown rows, then puts the advanced section below them.
function ShapePanel:Layout()
    local settings = self.window.settings
    local id = settings[self.key]
    local values, y = settings[id], FIRST_ROW
    for _, row in ipairs(self.sections[id].rows) do
        local shown = not row.shown or row.shown(values)
        row.frame:SetShown(shown)
        if shown then
            row.frame:ClearAllPoints()
            row.frame:SetPoint("TOPLEFT", 0, -y)
            y = y + row.height
        end
    end
    local advancedY = y + 8
    self.advancedY = advancedY
    self.advancedHeader:ClearAllPoints()
    self.advancedHeader:SetPoint("TOPLEFT", 0, -advancedY)
    self.advancedFields:ClearAllPoints()
    self.advancedFields:SetPoint("TOPLEFT", 0, -advancedY - 36)
    self.advancedFields:SetShown(self.advancedOpen == true)
    self.advancedButton.icon:SetShape(self.advancedOpen and "down" or "right")
    self.container:SetContentHeight(advancedY + (self.advancedOpen and 172 or 36))
end

function ShapePanel:Refresh()
    local choosing = self.window:ChoosingShape()
    self.details:SetShown(not choosing)
    if choosing then
        self.shapePicker:SetValue(nil)
        self.shapePicker:SetText("Choose a shape")
        self.container:SetContentHeight(74)
        return
    end
    local settings, inputs = self.window.settings, self.inputs
    local id = settings[self.key]
    local values, shape = settings[id], MHT.Layout.Shapes[id]
    local selected = self.window.uiState.shapeItemID
    local decorID = selected or shape.Item or MHT.ItemProfiles.DEFAULT_DECOR_ID
    self.useSelected:SetChecked(selected ~= nil)
    local name = MHT.ItemProfiles.Name(decorID)
    self.itemName:SetText((selected and "" or "Default: ") .. name)
    self.shapePicker:SetValue(id)
    self.countLabel:SetText(COUNT_LABELS[id] or "Item count")
    self.countLabel:SetShown(COUNT_LABELS[id] ~= nil or not NO_COUNT[id])
    inputs.count:SetShown(not NO_COUNT[id])
    self.gridSize:SetShown(id == "grid")
    local rings = inputs["tree.rings"]
    if rings then rings:SetMaximum(MHT.Tree.MostRings(settings.tree.count)) end
    for sectionID, fields in pairs(self.sections) do
        fields.frame:SetShown(sectionID == id)
        for _, row in ipairs(fields.rows) do
            local value = settings[sectionID][row.key]
            if row.edit then row.edit:SetNumber(tidy(value)) end
            if row.dropdown then row.dropdown:SetValue(value) end
            for _, button in ipairs(row.buttons or {}) do button:SetSelected(button.value == value) end
        end
    end
    local numbers = { count = values.count, scale = values.scale * 100, columns = settings.grid.columns,
        rows = settings.grid.rows,
        itemPitch = values.itemPitch, itemYaw = values.itemYaw, itemRoll = values.itemRoll }
    for key, number in pairs(numbers) do inputs[key]:SetNumber(tidy(number)) end
    self:Layout()
end

-- The shape's own settings, for the tutorial to point at
function ShapePanel:KnobFrames()
    local frames = { self.countLabel, self.inputs.scale.row, self.advancedHeader }
    local settings = self.window.settings
    for _, row in ipairs(self.sections[settings[self.key]].rows) do frames[#frames + 1] = row.frame end
    return frames
end

function ShapePanel:UpdateControls(busy)
    self.advancedButton:SetEnabled(not busy)
end
