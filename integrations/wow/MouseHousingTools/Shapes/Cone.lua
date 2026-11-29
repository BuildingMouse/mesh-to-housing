local _, MHT = ...
local Cone = { id = "cone", name = "Cone" }
MHT.Cone = Cone
local Layout, Plan, Rotation = MHT.Layout, MHT.Plan, MHT.Rotation

-- Items lie flat on the side of a cone in rings, laid out like the dome's, so
-- higher rings hold fewer items. Every other ring is shifted half a step.

Cone.Defaults = { count = 50, scale = 0.7, radius = 4, height = 6 }

Cone.Ranges = { radius = { 0.05, 100 }, height = { 0.05, 100 } }

function Cone.Placements(values)
    local radius, height = values.radius, values.height
    local slant = math.sqrt(radius * radius + height * height)
    local function area(from, to) return math.pi * radius / slant * (to * to - from * from) end
    local placements = {}
    for index, ring in ipairs(Layout.Rings(slant, area, values.count)) do
        local across = radius * ring.at / slant
        for j = 0, ring.items - 1 do
            local turn = (j + (index % 2) * 0.5) * 2 * math.pi / ring.items - math.pi / 2
            local c, s = math.cos(turn), math.sin(turn)
            local out = { x = c * height / slant, y = s * height / slant, z = radius / slant }
            local upward = { x = -c * radius / slant, y = -s * radius / slant, z = height / slant }
            placements[#placements + 1] = Plan.Placement(across * c, across * s, height * (1 - ring.at / slant),
                Rotation.Facing(upward, out), values.scale)
        end
    end
    return placements
end

Cone.Offset = Layout.Ahead

Layout.AddShape(Cone)
