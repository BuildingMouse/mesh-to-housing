local _, MHT = ...
local Tree = { id = "tree", name = "Christmas tree" }
MHT.Tree = Tree
local Layout, Plan, Rotation = MHT.Layout, MHT.Plan, MHT.Rotation

-- Branches around a trunk, from the bottom up, each turned a golden angle from
-- the last so no two line up. Each branch points out and droops a little, with
-- its middle halfway between the trunk and the edge of a cone. Branches get
-- smaller toward the top, down to the smallest size the editor allows.

Tree.Defaults = { count = 30, radius = 2.5, height = 5, droop = 20, variation = 50 }

Tree.Ranges = { radius = { 0.05, 100 }, height = { 0.05, 100 }, droop = { -80, 80 }, variation = { 0, 100 } }

local GOLDEN = math.pi * (3 - math.sqrt(5))

-- The same small offsets every time, so the tree doesn't change between previews.
local function wobble(i, salt)
    local value = math.sin(i * 12.9898 + salt * 78.233) * 43758.5453
    return (value - math.floor(value)) * 2 - 1
end

function Tree.Placements(values)
    local placements, amount = {}, values.variation / 100
    -- The tree narrows only as far as its branches can shrink, which is to 20%.
    local narrowest = math.min(1, 0.2 / values.scale)
    for i = 0, values.count - 1 do
        local rise = (i + 0.5 + 0.4 * amount * wobble(i, 1)) / values.count
        local fraction = 1 - rise * (1 - narrowest)
        local turn = i * GOLDEN + 0.35 * amount * wobble(i, 2) - math.pi / 2
        local reach = values.radius * fraction * (1 + 0.15 * amount * wobble(i, 3))
        local droop = math.rad(values.droop + 10 * amount * wobble(i, 4))
        local c, s, dc, ds = math.cos(turn), math.sin(turn), math.cos(droop), math.sin(droop)
        local out = { x = c * dc, y = s * dc, z = -ds }
        local up = { x = c * ds, y = s * ds, z = dc }
        local scale = math.max(0.2, values.scale * fraction)
        placements[#placements + 1] = Plan.Placement(c * reach / 2, s * reach / 2,
            values.height * rise - ds / dc * reach / 2, Rotation.Facing(out, up), scale)
    end
    return placements
end

Tree.Offset = Layout.Ahead

Layout.AddShape(Tree)
