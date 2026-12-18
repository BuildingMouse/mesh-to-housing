local _, MHT = ...
local Spiral = { id = "spiral", name = "Spiral", tab = "christmas" }
MHT.Spiral = Spiral
local Layout, Plan, Rotation = MHT.Layout, MHT.Plan, MHT.Rotation

-- A garland that winds up a cone, like the one the tree's branch tips sit on.
-- Items stay level and face along the path, so the item rotations turn them all alike.

-- Chambersticks with the handle up and the candle toward the tree.
Spiral.Defaults = { count = 28, scale = 0.8, radius = 4.06, height = 10, turns = 2.5, itemRoll = -90 }

Spiral.Ranges = { radius = { 0.05, 100 }, height = { 0.05, 100 }, turns = { 0.1, 20 } }

Spiral.Item = 1996

-- Where the spiral starts and stops, as parts of the cone's height.
local START, STOP = 0.15, 0.9
-- Steps used to measure the curve's length.
local STEPS = 400

function Spiral.Placements(values)
    local count = values.count
    local radius, shrink = values.radius * (1 - START), values.radius * (STOP - START)
    local bottom, rise = values.height * START, values.height * (STOP - START)
    local spin = 2 * math.pi * values.turns
    local function point(t)
        local r, angle = radius - shrink * t, spin * t - math.pi / 2
        return r * math.cos(angle), r * math.sin(angle), bottom + rise * t
    end
    -- How far along the curve each step is, to space the items evenly.
    local lengths, x0, y0, z0 = { [0] = 0 }, point(0)
    for i = 1, STEPS do
        local x, y, z = point(i / STEPS)
        lengths[i] = lengths[i - 1] + math.sqrt((x - x0) ^ 2 + (y - y0) ^ 2 + (z - z0) ^ 2)
        x0, y0, z0 = x, y, z
    end
    local placements, step = {}, 1
    for j = 0, count - 1 do
        local goal = lengths[STEPS] * (j + 0.5) / count
        while lengths[step] < goal do step = step + 1 end
        local t = (step - 1 + (goal - lengths[step - 1]) / (lengths[step] - lengths[step - 1])) / STEPS
        local angle = spin * t - math.pi / 2
        local along = { x = -math.sin(angle), y = math.cos(angle), z = 0 }
        local x, y, z = point(t)
        placements[#placements + 1] = Plan.Placement(x, y, z, Rotation.Facing(along, { x = 0, y = 0, z = 1 }), values.scale)
    end
    return placements
end

-- Heights count from the floor, not from the lowest item.
function Spiral.Offset(items, values, dimensions)
    local forward = Layout.Ahead(items, values, dimensions)
    return forward, -dimensions[3] / 2
end

Layout.AddShape(Spiral)
