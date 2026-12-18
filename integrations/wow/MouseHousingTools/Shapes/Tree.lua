local _, MHT = ...
local Tree = { id = "tree", name = "Christmas tree", tab = "christmas" }
MHT.Tree = Tree
local Layout, Plan, Rotation = MHT.Layout, MHT.Plan, MHT.Rotation

-- Rings of branches with their tips on a cone, each ring turned to cover the
-- gaps below it. One upright item sits on top.

Tree.Defaults = { count = 24, scale = 1.3, radius = 5, height = 10, rings = 5, itemPitch = 15 }

Tree.Ranges = { radius = { 0.05, 100 }, height = { 0.05, 100 }, rings = { 1, 100 } }

Tree.Item = 773

-- How wide the top ring is next to the bottom one.
local TOP = 0.35

-- Each ring is the same fraction smaller, so the gaps shrink going up.
local function width(k, layers)
    return layers == 1 and 1 or TOP ^ ((k - 1) / (layers - 1))
end

function Tree.Check(values)
    if values.rings % 1 ~= 0 then return nil, "Rings must be a whole number." end
    return true
end

-- Every ring needs three branches, and one item goes on top.
function Tree.MostRings(count)
    return math.max(1, math.floor((count - 1) / 3))
end

-- Each ring gets three branches, and the rest are shared by width.
local function layerSizes(count, rings)
    local layers = math.max(1, math.min(rings, math.floor(count / 3)))
    if layers == 1 then return { count } end
    local left, total, given, sizes, order = count - 3 * layers, 0, 0, {}, {}
    for k = 1, layers do total = total + width(k, layers) end
    for k = 1, layers do
        local exact = left * width(k, layers) / total
        sizes[k] = 3 + math.floor(exact)
        given = given + math.floor(exact)
        order[k] = { k = k, rest = exact - math.floor(exact) }
    end
    table.sort(order, function(a, b) return a.rest > b.rest end)
    for i = 1, left - given do sizes[order[i].k] = sizes[order[i].k] + 1 end
    return sizes
end

function Tree.Placements(values, size, dimensions)
    local scale, radius = values.scale, values.radius
    local sizes = layerSizes(values.count - 1, values.rings)
    local layers = #sizes
    local function itemScale(across) return math.max(0.2, scale * across) end
    -- The top item sinks halfway into the top ring.
    local topScale = itemScale(width(layers, layers))
    local bottom = size[2] * itemScale(1) / 2
    local highest = values.height - dimensions[3] * topScale
    local placements, start = {}, -math.pi / 2
    for k, branches in ipairs(sizes) do
        local across = width(k, layers)
        local length = size[3] * itemScale(across)
        local z = layers == 1 and bottom or bottom + (highest - bottom) * (1 - across) / (1 - TOP)
        -- A branch longer than its ring is wide reaches across the trunk.
        local middle = math.max(0, radius * across - length / 2)
        for j = 0, branches - 1 do
            local turn = start + j * 2 * math.pi / branches
            local c, s = math.cos(turn), math.sin(turn)
            placements[#placements + 1] = Plan.Placement(c * middle, s * middle, z,
                Rotation.Facing({ x = 0, y = 0, z = 1 }, { x = c, y = s, z = 0 }), itemScale(across))
        end
        start = start + math.pi / branches
    end
    local top = Plan.Placement(0, 0, highest + dimensions[3] * topScale / 2,
        Rotation.Identity(), topScale)
    top.upright = true
    placements[#placements + 1] = top
    return placements
end

Tree.Offset = Layout.Ahead

Layout.AddShape(Tree)
