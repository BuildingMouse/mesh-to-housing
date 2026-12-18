local _, MHT = ...
local Layout = {}
MHT.Layout = Layout
local Rotation = MHT.Rotation
local Plan = MHT.Plan
local finite = MHT.Util.Finite

-- Turns shape settings into a plan.

Layout.Solids = {}
Layout.Shapes = {}
Layout.Tabs = {
    shapes = { key = "shape", order = {} },
    christmas = { key = "christmasShape", order = {} },
}

-- Values every shape has, on top of its own.
local COMMON = { count = 10, scale = 1, itemPitch = 0, itemYaw = 0, itemRoll = 0 }
local COMMON_RANGES = { count = { 2, 300 }, scale = { 0.2, 2 } }

function Layout.AddShape(shape)
    shape.tab = shape.tab or "shapes"
    Layout.Shapes[shape.id] = shape
    local order = Layout.Tabs[shape.tab].order
    order[#order + 1] = shape.id
end

function Layout.Defaults(id)
    local defaults = MHT.Util.Copy(COMMON)
    for key, value in pairs(Layout.Shapes[id].Defaults) do defaults[key] = value end
    return defaults
end

function Layout.Validate(id, values)
    local shape = Layout.Shapes[id]
    if not shape then return nil, "Choose a shape." end
    if type(values) ~= "table" then return nil, "Shape settings are missing." end
    for key, default in pairs(Layout.Defaults(id)) do
        local value = values[key]
        local range = COMMON_RANGES[key] or shape.Ranges and shape.Ranges[key]
        local choices = shape.Choices and shape.Choices[key]
        if type(value) ~= type(default) then return nil, key .. " is missing." end
        if type(value) == "number" and not finite(value) then return nil, key .. " must be a number." end
        if range and (value < range[1] or value > range[2]) then
            return nil, key .. " must be between " .. range[1] .. " and " .. range[2] .. "."
        end
        if choices and not choices[value] then return nil, "Choose a valid " .. key .. "." end
    end
    if values.count % 1 ~= 0 then return nil, "Item count must be a whole number." end
    if shape.Check then return shape.Check(values) end
    return true
end

function Layout.Reset(settings, id)
    settings[id] = Layout.Defaults(id)
end

-- Fills in missing values and replaces invalid ones with defaults.
function Layout.Load(settings)
    local picks = {}
    for id, tab in pairs(Layout.Tabs) do picks[tab.key] = id end
    for key in pairs(settings) do
        if not picks[key] and not Layout.Shapes[key] then settings[key] = nil end
    end
    for key, id in pairs(picks) do
        local shape = Layout.Shapes[settings[key]]
        if not (shape and shape.tab == id) then settings[key] = Layout.Tabs[id].order[1] end
    end
    for id in pairs(Layout.Shapes) do
        local values = type(settings[id]) == "table" and settings[id] or {}
        settings[id] = values
        for key, value in pairs(Layout.Defaults(id)) do
            if values[key] == nil then values[key] = value end
        end
        if not Layout.Validate(id, values) then Layout.Reset(settings, id) end
    end
    return settings
end

-- How far a placed item's box reaches from its center along a world axis
-- (1 = X, 2 = Y, 3 = Z), given the box's dimensions at 100% size.
function Layout.Reach(item, dimensions, axis)
    local r, total = item.rotation, 0
    for j = 1, 3 do total = total + math.abs(r[axis][j]) * dimensions[j] end
    return item.scale * total / 2
end

function Layout.Lowest(items, dimensions)
    local result = math.huge
    for _, item in ipairs(items) do result = math.min(result, item.z - Layout.Reach(item, dimensions, 3)) end
    return result
end

-- The space left between the source and the shape.
function Layout.Gap(dimensions)
    return math.min(dimensions[1], dimensions[2]) * 0.025
end

function Layout.InFront(items, _, dimensions)
    local first = items[1]
    local front = first.y - Layout.Reach(first, dimensions, 2)
    return dimensions[2] / 2 + Layout.Gap(dimensions) - front, -dimensions[3] / 2 - Layout.Lowest({ first }, dimensions)
end

-- Puts the whole shape in front of the source, standing on the same floor.
function Layout.Ahead(items, _, dimensions)
    local front = math.huge
    for _, item in ipairs(items) do front = math.min(front, item.y - Layout.Reach(item, dimensions, 2)) end
    return dimensions[2] / 2 + Layout.Gap(dimensions) - front, -dimensions[3] / 2 - Layout.Lowest(items, dimensions)
end

-- Rings down a surface that turns around the vertical axis, so each item covers
-- about the same area. `area` gives the area between two distances down. The
-- top and bottom can each be a cap of one item.
function Layout.Rings(length, area, count, top, bottom)
    local step = math.sqrt(area(0, length) / count)
    local ends = (top and 0 or 0.5) + (bottom and 0 or 0.5)
    local rings = math.max(1 + (top and 1 or 0) + (bottom and 1 or 0), math.floor(length / step + 1.5 - ends))
    step = length / (rings - 1 + ends)
    local list = {}
    for k = 0, rings - 1 do
        local center = (top and 0 or step / 2) + k * step
        list[#list + 1] = { at = center, area = area(math.max(0, center - step / 2), math.min(length, center + step / 2)),
            pole = top and k == 0 or bottom and k == rings - 1 }
    end
    -- The rest are shared by area, rounding up the rings that lost the most.
    local left, total = count, 0
    for _, ring in ipairs(list) do
        if ring.pole then ring.items, left = 1, left - 1 else total = total + ring.area end
    end
    local given, order = 0, {}
    for _, ring in ipairs(list) do
        if not ring.pole then
            local share = left * ring.area / total
            ring.items, ring.rest = math.floor(share), share - math.floor(share)
            given = given + ring.items
            order[#order + 1] = ring
        end
    end
    table.sort(order, function(a, b) return a.rest > b.rest end)
    for i = 1, left - given do order[i].items = order[i].items + 1 end
    -- One or two items off the axis look lopsided, so small rings borrow from the biggest.
    for _, ring in ipairs(order) do
        while ring.items < 3 do
            local biggest = ring
            for _, other in ipairs(order) do
                if other.items > biggest.items then biggest = other end
            end
            if biggest.items <= 3 then break end
            ring.items, biggest.items = ring.items + 1, biggest.items - 1
        end
    end
    return list
end

function Layout.Build(id, values, dimensions)
    local valid, reason = Layout.Validate(id, values)
    if not valid then return nil, reason end
    if not dimensions then return nil, "The item's size is unknown." end
    local shape = Layout.Shapes[id]
    local turned = values.itemPitch ~= 0 or values.itemYaw ~= 0 or values.itemRoll ~= 0
    local turn = turned and Rotation.FromPitchRollYaw(values.itemPitch, values.itemRoll, values.itemYaw)
        or Rotation.Identity()
    -- The item's size along each of a placement's own axes, after the item rotations.
    local size = {}
    for axis = 1, 3 do
        size[axis] = 0
        for j = 1, 3 do size[axis] = size[axis] + math.abs(turn[axis][j]) * dimensions[j] end
    end
    local items = shape.Placements(values, size, dimensions)
    -- Upright placements ignore the item rotations.
    if turned then
        for _, item in ipairs(items) do
            if not item.upright then item.rotation = Rotation.Multiply(item.rotation, turn) end
        end
    end
    local forward, lift = (shape.Offset or Layout.InFront)(items, values, dimensions)
    for _, item in ipairs(items) do item.y, item.z = item.y + forward, item.z + lift end
    local plan = Plan.New(items, dimensions)
    plan.source = Plan.Placement(0, 0, 0, Rotation.Identity(), 1)
    return plan
end
