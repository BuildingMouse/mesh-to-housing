local _, MHT = ...
local Grid = { id = "grid", name = "Grid" }
MHT.Grid = Grid
local Layout, Plan, Rotation = MHT.Layout, MHT.Plan, MHT.Rotation

-- Rows of items on the floor, or stacked up like a wall. Every second row can
-- be shifted sideways.

Grid.Defaults = { columns = 5, rows = 4, columnSpacing = 2.5, rowSpacing = 2.5, rowShift = 0,
    orientation = "horizontal" }

Grid.Ranges = { columns = { 1, 300 }, rows = { 1, 300 }, columnSpacing = { 0.05, 100 }, rowSpacing = { 0.05, 100 },
    rowShift = { 0, 100 } }

Grid.Choices = { orientation = { horizontal = true, vertical = true } }

Grid.MOST = 300

function Grid.Check(values)
    if values.columns % 1 ~= 0 or values.rows % 1 ~= 0 then return nil, "Columns and rows must be whole numbers." end
    local count = values.columns * values.rows
    if count < 2 or count > Grid.MOST then return nil, "A grid needs 2 to " .. Grid.MOST .. " items." end
    return true
end

function Grid.Placements(values)
    local vertical = values.orientation == "vertical"
    local spacing = values.columnSpacing
    local shift = values.rows > 1 and spacing * values.rowShift / 100 or 0
    local start = -((values.columns - 1) * spacing + shift) / 2
    local placements = {}
    for row = 0, values.rows - 1 do
        local along = row * values.rowSpacing
        for column = 0, values.columns - 1 do
            local x = start + column * spacing + (row % 2) * shift
            local turn = vertical
                and Rotation.FromAxes({ x = 1, y = 0, z = 0 }, { x = 0, y = 0, z = 1 }, { x = 0, y = -1, z = 0 })
                or Rotation.Identity()
            placements[#placements + 1] = Plan.Placement(x, vertical and 0 or along, vertical and along or 0, turn,
                values.scale)
        end
    end
    return placements
end

Grid.Offset = Layout.Ahead

Layout.AddShape(Grid)
