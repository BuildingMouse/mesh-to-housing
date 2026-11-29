local _, MHT = ...
local Dome = { id = "dome", name = "Dome and sphere" }
MHT.Dome = Dome
local Layout, Plan, Rotation = MHT.Layout, MHT.Plan, MHT.Rotation

-- The top part of a sphere, up to a whole one. Fullness is how far down it goes,
-- as a share of the sphere's height. Items lie flat on the surface in rings,
-- and every other ring is shifted half a step.

Dome.Defaults = { count = 30, radius = 4, fullness = 50 }

Dome.Ranges = { radius = { 0.05, 100 }, fullness = { 5, 100 } }

local function area(from, to)
    return 2 * math.pi * (math.cos(from) - math.cos(to))
end

function Dome.Placements(values)
    local radius, placements = values.radius, {}
    local angle = math.acos(math.max(-1, 1 - values.fullness / 50))
    local rings = Layout.Rings(angle, area, values.count, true, values.fullness >= 100)
    for index, ring in ipairs(rings) do
        local s, c = math.sin(ring.at), math.cos(ring.at)
        for j = 0, ring.items - 1 do
            local turn = ring.pole and -math.pi / 2
                or (j + (index % 2) * 0.5) * 2 * math.pi / ring.items - math.pi / 2
            local out = { x = s * math.cos(turn), y = s * math.sin(turn), z = c }
            local upward = { x = -c * math.cos(turn), y = -c * math.sin(turn), z = s }
            placements[#placements + 1] = Plan.Placement(radius * out.x, radius * out.y, radius * out.z,
                Rotation.Facing(upward, out), values.scale)
        end
    end
    return placements
end

Dome.Offset = Layout.Ahead

Layout.AddShape(Dome)
