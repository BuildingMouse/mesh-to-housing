local _, MHT = ...
local Snowflake = { id = "snowflake", name = "Snowflake", tab = "christmas" }
MHT.Snowflake = Snowflake
local Layout, Plan, Rotation = MHT.Layout, MHT.Plan, MHT.Rotation

-- An upright snowflake of thin items on edge. Arms use the item's longest side,
-- and branches and rings its middle side, so every item keeps the same size.

-- Positions count in pieces along the parent line. A mirrored pair at 90° is one bar across.
Snowflake.Patterns = {
    { id = "classic", name = "Snowflake 1", branches = { { at = 1 }, { at = 2 } } },
    { id = "crystal", name = "Snowflake 2", rings = { { pieces = 1, long = true } }, branches = { { at = 2 } } },
    { id = "forked", name = "Snowflake 3", branches = { { at = 1.5 }, { at = 3, angle = 30 } } },
    { id = "dendrite", name = "Snowflake 4", branches = {
        { at = 1.5, pieces = 2, branches = { { at = 1, angle = -60, single = true } } }, { at = 2.6 } } },
}

Snowflake.Defaults = { pattern = "classic" }

Snowflake.Choices = { pattern = {} }
for _, pattern in ipairs(Snowflake.Patterns) do
    Snowflake.Choices.pattern[pattern.id] = true
    Snowflake.Patterns[pattern.id] = pattern
end

Snowflake.Item = 5855

local ARM = 3

local function cross(a, b)
    return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] }
end

-- The item's sides from longest to thinnest.
local function sides(size)
    local order = { 1, 2, 3 }
    table.sort(order, function(a, b) return size[a] > size[b] end)
    return order[1], order[2], order[3]
end

-- Lays a side of the item along a line in the upright plane, seen edge on.
local function turn(angle, along, thin)
    -- The pieces look the same end over end, so turn the shorter way.
    if angle > math.pi / 2 + 1e-9 then angle = angle - math.pi end
    if angle <= -math.pi / 2 + 1e-9 then angle = angle + math.pi end
    local c, s = math.cos(angle), math.sin(angle)
    local columns = {}
    columns[along] = { c, 0, s }
    columns[thin] = { -s, 0, c }
    local third = 6 - along - thin
    columns[third] = cross(columns[third % 3 + 1], columns[(third + 1) % 3 + 1])
    local matrix = {}
    for row = 1, 3 do matrix[row] = { columns[1][row], columns[2][row], columns[3][row] } end
    return matrix
end

function Snowflake.Placements(values, size)
    local pattern, scale = Snowflake.Patterns[values.pattern], values.scale
    local long, middle, thin = sides(size)
    local lengths = { [true] = size[long] * scale, [false] = size[middle] * scale }
    local placements = {}
    -- A line of pieces from (u, v), with u across and v up.
    local function line(u, v, angle, count, isLong)
        local piece, c, s = lengths[isLong], math.cos(angle), math.sin(angle)
        local rotation = turn(angle, isLong and long or middle, thin)
        for i = 0, count - 1 do
            local at = (i + 0.5) * piece
            placements[#placements + 1] = Plan.Placement(u + c * at, 0, v + s * at, rotation, scale)
        end
    end
    local arm = ARM * lengths[true]
    for k = 0, 2 do
        local angle = math.rad(90 + 60 * k)
        line(-arm * math.cos(angle), -arm * math.sin(angle), angle, 2 * ARM, true)
    end
    -- Branches along a line that starts at (u, v). Single branches keep to the side their parent took.
    local function grow(u, v, angle, piece, branches, side)
        local c, s = math.cos(angle), math.sin(angle)
        for _, branch in ipairs(branches or {}) do
            local bu, bv = u + c * branch.at * piece, v + s * branch.at * piece
            local count, isLong = branch.pieces or 1, branch.long == true
            local spread = math.rad(branch.angle or 60)
            if branch.angle == 90 and not branch.single then
                local reach = count * lengths[isLong] / 2
                local across = angle + spread
                line(bu - reach * math.cos(across), bv - reach * math.sin(across), across, count, isLong)
            else
                for _, sign in ipairs(branch.single and { side } or { side, -side }) do
                    line(bu, bv, angle + sign * spread, count, isLong)
                    grow(bu, bv, angle + sign * spread, lengths[isLong], branch.branches, sign)
                end
            end
        end
    end
    for a = 0, 5 do
        local angle = math.rad(90 + 60 * a)
        local c, s = math.cos(angle), math.sin(angle)
        grow(0, 0, angle, lengths[true], pattern.branches, 1)
        for _, ring in ipairs(pattern.rings or {}) do
            local side = ring.pieces * lengths[ring.long == true]
            line(c * side, s * side, angle + math.rad(120), ring.pieces, ring.long == true)
        end
    end
    return placements
end

Snowflake.Offset = Layout.Ahead

Layout.AddShape(Snowflake)
