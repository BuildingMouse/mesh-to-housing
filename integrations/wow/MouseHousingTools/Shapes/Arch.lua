local _, MHT = ...
local Arch = { id = "arch", name = "Arch" }
MHT.Arch = Arch
local Layout, Plan, Rotation = MHT.Layout, MHT.Plan, MHT.Rotation

-- Two straight legs joined by a curve. Items run along the path with their
-- tops pointing along it.
Arch.Presets = {
    rounded = { count = 14, scale = 1, width = 5.84, legHeight = 7.08, rise = 3.19 },
    pointed = { count = 14, scale = 1, width = 5.84, legHeight = 5.16, rise = 5.4 },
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

function Arch.Placements(values, size)
    local points = curve(values)
    local leg, arc = values.legHeight, points[#points].at
    local count = (values.count - values.count % 2) / 2
    local thickness = size[1] * values.scale
    -- The legs get their share of items by length, rounded down so the curve
    -- keeps enough to look round. Each part spreads its own items evenly.
    local legItems = math.min(math.floor(count * leg / (leg + arc)), count - 1)
    local curveItems = count - legItems
    -- A point on the outside edge of the arch.
    local function outside(distance)
        local x, z, dx, dz = along(values, points, distance)
        return x - dz * thickness / 2, z + dx * thickness / 2
    end
    local placements = {}
    for i = 0, count - 1 do
        local x, z, dx, dz
        if i < legItems then
            x, z, dx, dz = along(values, points, (i + 0.5) * leg / legItems)
        else
            -- Curve items lie along the outside edge, so their outer corners meet and
            -- none sticks out past the leg below.
            local ax, az = outside(leg + (i - legItems) * arc / curveItems)
            local bx, bz = outside(leg + (i - legItems + 1) * arc / curveItems)
            local length = math.max(math.sqrt((bx - ax) ^ 2 + (bz - az) ^ 2), 1e-12)
            dx, dz = (bx - ax) / length, (bz - az) / length
            x, z = (ax + bx) / 2 + dz * thickness / 2, (az + bz) / 2 - dx * thickness / 2
        end
        -- Both halves face the same way and only tilt toward the middle.
        local left = Rotation.Facing({ x = 0, y = 1, z = 0 }, { x = dx, y = 0, z = dz })
        local right = Rotation.Facing({ x = 0, y = 1, z = 0 }, { x = -dx, y = 0, z = dz })
        placements[#placements + 1] = Plan.Placement(x, 0, z, left, values.scale)
        placements[#placements + 1] = Plan.Placement(-x, 0, z, right, values.scale)
    end
    return placements
end

Arch.Offset = Layout.Ahead

Layout.AddShape(Arch)
