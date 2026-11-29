local _, MHT = ...
local Arch = { id = "arch", name = "Arch" }
MHT.Arch = Arch
local Layout, Plan, Rotation = MHT.Layout, MHT.Plan, MHT.Rotation

-- Two straight legs joined by a curve. Items are spread evenly along the path
-- with their tops pointing along it, so tall items join up into one band. The
-- two halves mirror each other, so the count is always even.

-- Both styles start with 16 full-size columns, the same width and about the
-- same height, with the legs ending on a joint.
Arch.Presets = {
    rounded = { count = 16, scale = 1, width = 5.84, legHeight = 8, rise = 3.19 },
    pointed = { count = 16, scale = 1, width = 5.84, legHeight = 6.4, rise = 5.4 },
}

Arch.Defaults = MHT.Util.Copy(Arch.Presets.rounded)
Arch.Defaults.style = "rounded"

Arch.Ranges = { width = { 0.1, 100 }, legHeight = { 0, 100 }, rise = { 0.05, 100 } }

Arch.Choices = { style = { rounded = true, pointed = true } }

-- Plans use this item's size, since the real item isn't known until the build.
Arch.Item = 23559

local SAMPLES = 256

-- Points along the left half of the curve, from the top of the leg to the top
-- of the arch, with the distance walked to each. A round arch is half an
-- ellipse. A pointed one is two circle arcs that start straight up.
local function curve(values)
    local half, rise, leg = values.width / 2, values.rise, values.legHeight
    local point
    if values.style == "pointed" then
        rise = math.max(rise, half)
        local cx = (rise * rise - half * half) / (2 * half)
        local radius, last = half + cx, math.atan2(rise, -cx)
        point = function(t)
            local angle = math.pi + t * (last - math.pi)
            return cx + radius * math.cos(angle), leg + radius * math.sin(angle)
        end
    else
        point = function(t)
            local angle = math.pi * (1 - t / 2)
            return half * math.cos(angle), leg + rise * math.sin(angle)
        end
    end
    local points, walked = {}, 0
    local x, z = point(0)
    points[1] = { x = x, z = z, at = 0 }
    for i = 1, SAMPLES do
        local nx, nz = point(i / SAMPLES)
        walked = walked + math.sqrt((nx - x) ^ 2 + (nz - z) ^ 2)
        x, z = nx, nz
        points[i + 1] = { x = x, z = z, at = walked }
    end
    return points
end

-- Where the left half is a distance along the path, and which way it runs there.
local function along(values, points, distance)
    local leg = values.legHeight
    if distance <= leg then return -values.width / 2, distance, 0, 1 end
    distance = distance - leg
    for i = 2, #points do
        local a, b = points[i - 1], points[i]
        if distance <= b.at or i == #points then
            local length = math.max(b.at - a.at, 1e-12)
            local t = math.min(1, (distance - a.at) / length)
            return a.x + (b.x - a.x) * t, a.z + (b.z - a.z) * t, (b.x - a.x) / length, (b.z - a.z) / length
        end
    end
end

function Arch.Placements(values)
    local points = curve(values)
    local half = values.legHeight + points[#points].at
    local count = values.count - values.count % 2
    local placements = {}
    for i = 0, count / 2 - 1 do
        local x, z, dx, dz = along(values, points, (i + 0.5) * 2 * half / count)
        local left = Rotation.Facing({ x = 0, y = 1, z = 0 }, { x = dx, y = 0, z = dz })
        -- The right half rises from its own leg too, turned around to face the other way.
        local right = Rotation.Facing({ x = 0, y = -1, z = 0 }, { x = -dx, y = 0, z = dz })
        placements[#placements + 1] = Plan.Placement(x, 0, z, left, values.scale)
        placements[#placements + 1] = Plan.Placement(-x, 0, z, right, values.scale)
    end
    return placements
end

Arch.Offset = Layout.Ahead

Layout.AddShape(Arch)
