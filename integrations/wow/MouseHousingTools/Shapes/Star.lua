local _, MHT = ...
local Star = { id = "star", name = "Star", tab = "christmas" }
MHT.Star = Star
local Layout, Plan, Rotation = MHT.Layout, MHT.Plan, MHT.Rotation

-- Items around a small upright ring, tops pointing out, make the star's points.
-- The first one is at the top.

-- The radius is half a column, so the columns meet in the middle.
Star.Defaults = { count = 5, scale = 1, radius = 0.9 }

Star.Ranges = { radius = { 0, 100 } }

Star.Item = 23558

function Star.Placements(values)
    local placements = {}
    for i = 0, values.count - 1 do
        local angle = i * 2 * math.pi / values.count
        placements[#placements + 1] = Plan.Placement(values.radius * math.sin(angle), 0,
            values.radius * math.cos(angle), Rotation.About("y", angle), values.scale)
    end
    return placements
end

Star.Offset = Layout.Ahead

Layout.AddShape(Star)
