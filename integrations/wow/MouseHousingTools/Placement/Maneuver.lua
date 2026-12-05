local _, MHT = ...
local Maneuver = {}
MHT.Maneuver = Maneuver
local Rotation = MHT.Rotation

-- Turns a plan item into editor moves for a fresh copy of the source.
-- Rings and resizing turn around item pivots, not the center, so the move
-- also cancels the shift if they cause it.

local RINGS = { "x", "y", "z" }
local ORDERS = { { "x", "y", "z" }, { "y", "z", "x" }, { "z", "x", "y" }, { "x", "z", "y" }, { "y", "x", "z" },
    { "z", "y", "x" } }

function Maneuver.Turned(turns, axes, last, order)
    local result = Rotation.Identity()
    for _, ring in ipairs(order or RINGS) do
        local spec = axes[ring]
        result = Rotation.Multiply(result, Rotation.About(spec.axis, math.rad(turns[ring] * spec.sign)))
        if ring == last then break end
    end
    return result
end

local function degrees(radians)
    local value = (math.deg(radians) + 180) % 360 - 180
    return math.abs(value) < 1e-7 and 0 or value
end

local function clamp(value) return math.max(-1, math.min(1, value)) end

local function total(angles) return math.abs(angles[1]) + math.abs(angles[2]) + math.abs(angles[3]) end

local function ringTurns(rotation, axes, order)
    local specs = { axes[order[1]], axes[order[2]], axes[order[3]] }
    local itemAxes = { specs[1].axis, specs[2].axis, specs[3].axis }
    local function m(row, column) return Rotation.Get(rotation, itemAxes[row], itemAxes[column]) end
    local handedness = ({ xyz = 1, yzx = 1, zxy = 1 })[table.concat(itemAxes)] or -1
    local angles
    local middle = math.asin(clamp(m(1, 3)))
    if math.abs(math.cos(middle)) > 1e-7 then
        local first, last = math.atan2(-m(2, 3), m(3, 3)), math.atan2(-m(1, 2), m(1, 1))
        angles = { degrees(first), degrees(middle), degrees(last) }
        -- Turning the first and last rings 180 further and the middle one to 180 minus its turn ends the
        -- same way. The rings turn one after another, so the smaller total is faster.
        local other = { degrees(first + math.pi), degrees(math.pi - middle), degrees(last + math.pi) }
        if total(other) < total(angles) - 1e-6 then angles = other end
    else
        angles = { degrees(math.atan2(m(3, 2), m(2, 2))), degrees(middle), 0 }
    end
    local turns = {}
    for i = 1, 3 do turns[order[i]] = angles[i] * handedness * specs[i].sign end
    return turns
end

local function scaled(v, factor) return { x = v.x * factor, y = v.y * factor, z = v.z * factor } end

function Maneuver.For(target, item)
    local axes = item.axes
    -- Some rotations need less turning when the rings go in another order.
    local turns, order, least
    for _, candidate in ipairs(ORDERS) do
        local option = ringTurns(target.rotation, axes, candidate)
        local amount = total({ option.x, option.y, option.z })
        if not least or amount < least - 1e-6 then turns, order, least = option, candidate, amount end
    end
    local shift = { x = target.x, y = target.y, z = target.z }
    local function add(vector, factor)
        for _, axis in ipairs(RINGS) do shift[axis] = shift[axis] + vector[axis] * factor end
    end
    add(item.resizePivot, target.scale - 1)
    local before = Rotation.Identity()
    for _, ring in ipairs(order) do
        local after = Maneuver.Turned(turns, axes, ring, order)
        local pivot = scaled(item.pivots[ring], target.scale)
        add(Rotation.Apply(after, pivot), 1)
        add(Rotation.Apply(before, pivot), -1)
        before = after
    end
    for _, axis in ipairs(RINGS) do
        if math.abs(shift[axis]) < 1e-9 then shift[axis] = 0 end
    end
    return { x = shift.x, y = shift.y, z = shift.z, scale = target.scale ~= 1 and target.scale or nil, turns = turns,
        order = order }
end
