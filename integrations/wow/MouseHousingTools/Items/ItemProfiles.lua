local _, MHT = ...
local ItemProfiles = {}
MHT.ItemProfiles = ItemProfiles
local finite = MHT.Util.Finite

-- Profiles combine generated geometry with building block measurements.
-- What isn't logged is assumed: the rotation axes meet at the item's center
-- and the rings turn as RotationAxes.DEFAULT.

-- Shape previews use this item's size until the real item is known.
ItemProfiles.DEFAULT_DECOR_ID = 23553

local RINGS = { "x", "y", "z" }
local ORIGIN = { x = 0, y = 0, z = 0 }
local ASIDE_STEP = { x = 1, y = 1, z = 0 }

function ItemProfiles.Logged(decorID)
    return MHT.ItemCatalog[decorID] or {}
end

function ItemProfiles.Name(decorID)
    return ItemProfiles.Logged(decorID).name or ("Decor item " .. decorID)
end

local function point(value)
    if value and finite(value.x) and finite(value.y) and finite(value.z) then
        return { x = value.x, y = value.y, z = value.z }
    end
end

function ItemProfiles.Dimensions(decorID)
    local logged = ItemProfiles.Logged(decorID).dimensions
    local dimensions = {}
    for i = 1, 3 do
        local value = logged and logged[i]
        if not finite(value) or value <= 0 then return nil, "This item has no logged size for all three axes." end
        dimensions[i] = value
    end
    return dimensions
end

function ItemProfiles.PileAside(decorID)
    return ItemProfiles.Logged(decorID).pileAside == true
end

function ItemProfiles.AsideStep(decorID)
    local step = ItemProfiles.Logged(decorID).asideStep or ASIDE_STEP
    return { x = step.x or 0, y = step.y or 0, z = step.z or 0 }
end

-- Where each mode resizes from, as shares of the item's size. The back of an
-- item is its +y side, and its left is -x as seen from the front.
local RESIZE_MODES = {
    floor = { 0, 0, -0.5 },
    wall = { 0, 0.5, 0 },
    ceiling = { 0, 0, 0.5 },
    side = { -0.5, 0, 0 },
    ["top-left"] = { -0.5, 0, 0.5 },
    middle = { 0, 0, 0 },
}

function ItemProfiles.ResizeMode(decorID)
    return MHT.ResizeModes[decorID] or "floor"
end

function ItemProfiles.ResizePivot(decorID)
    local logged = point(ItemProfiles.Logged(decorID).resizePivot)
    if logged then return logged end
    local d = ItemProfiles.Dimensions(decorID)
    if not d then return point(ORIGIN) end
    local mode = ItemProfiles.ResizeMode(decorID)
    local share = RESIZE_MODES[mode] or mode
    return { x = share[1] * d[1], y = share[2] * d[2], z = share[3] * d[3] }
end

-- Everything Maneuver needs to place the item.
function ItemProfiles.Calibration(decorID)
    local logged = ItemProfiles.Logged(decorID)
    local pivots = {}
    for _, ring in ipairs(RINGS) do pivots[ring] = point(logged.pivots and logged.pivots[ring]) or point(ORIGIN) end
    return { pivots = pivots, resizePivot = ItemProfiles.ResizePivot(decorID),
        axes = MHT.Util.Copy(logged.rotationAxes or MHT.RotationAxes.DEFAULT) }
end

local FOOTPRINT = { { "near-left", -1, -1 }, { "far-left", -1, 1 }, { "far-right", 1, 1 }, { "near-right", 1, -1 } }

-- The outline of an item with `profile.dimensions` and `profile.shape`, in its
-- own axes at 100% size: vertices, edges as pairs of vertex indices, and faces
-- wound counterclockwise seen from outside. Nil when the size isn't known.
function ItemProfiles.Outline(profile)
    local d = profile and profile.dimensions
    if not d then return nil end
    local shape = profile.shape or {}
    local footprint = {}
    for _, corner in ipairs(FOOTPRINT) do
        if not (shape.kind == "triangle" and shape.cut == corner[1]) then
            footprint[#footprint + 1] = { corner[2] * d[1] / 2, corner[3] * d[2] / 2 }
        end
    end
    local vertices, edges, n = {}, {}, #footprint
    for _, z in ipairs({ -d[3] / 2, d[3] / 2 }) do
        for _, p in ipairs(footprint) do vertices[#vertices + 1] = { x = p[1], y = p[2], z = z } end
    end
    -- The footprint runs clockwise seen from above.
    local bottom, top, faces = {}, {}, {}
    for i = 1, n do
        local j = i % n + 1
        edges[#edges + 1] = { i, j }
        edges[#edges + 1] = { n + i, n + j }
        edges[#edges + 1] = { i, n + i }
        bottom[i], top[i] = i, 2 * n + 1 - i
        faces[#faces + 1] = { i, n + i, n + j, j }
    end
    faces[#faces + 1], faces[#faces + 2] = bottom, top
    return vertices, edges, faces
end

local function numbers(text)
    local list = {}
    for value in text:gmatch("%S+") do list[#list + 1] = tonumber(value) end
    return list
end

-- Turns one packed catalog string back into the item's size and parts. A part with no faces is a box.
function ItemProfiles.Unpack(text)
    local fields = {}
    for field in text:gmatch("[^|]+") do fields[#fields + 1] = field end
    local geometry = { dimensions = numbers(fields[1]), parts = {} }
    for i = 2, #fields do
        local pieces = {}
        for piece in fields[i]:gmatch("[^;]+") do pieces[#pieces + 1] = numbers(piece) end
        local corners = pieces[1]
        if #pieces == 1 then
            geometry.parts[i - 1] = { box = corners }
        else
            local vertices = {}
            for j = 1, #corners, 3 do vertices[#vertices + 1] = { corners[j], corners[j + 1], corners[j + 2] } end
            geometry.parts[i - 1] = { vertices = vertices, faces = { unpack(pieces, 2) } }
        end
    end
    return geometry
end

-- Box parts are stored as their low and high corners and share these faces.
local BOX_FACES = { { 5, 1, 3, 7 }, { 6, 2, 1, 5 }, { 8, 6, 5, 7 }, { 3, 1, 2, 4 }, { 7, 3, 4, 8 }, { 4, 2, 6, 8 } }

local function partPoints(part)
    local box = part.box
    if not box then return part.vertices, part.faces end
    local points = {}
    for i = 0, 7 do
        points[i + 1] = {
            math.floor(i / 4) % 2 == 0 and box[1] or box[4],
            math.floor(i / 2) % 2 == 0 and box[2] or box[5],
            i % 2 == 0 and box[3] or box[6],
        }
    end
    return points, BOX_FACES
end

function ItemProfiles.Outlines(profile)
    local d = profile and profile.dimensions
    if not d then return {} end
    if not profile.geometry then
        local vertices, edges, faces = ItemProfiles.Outline(profile)
        return { { vertices = vertices, edges = edges, faces = faces } }
    end
    local outlines = {}
    for _, part in ipairs(profile.geometry.parts) do
        local vertices, edges, seen = {}, {}, {}
        local points, faces = partPoints(part)
        for _, p in ipairs(points) do
            vertices[#vertices + 1] = { x = p[1] * d[1], y = p[2] * d[2], z = p[3] * d[3] }
        end
        for _, face in ipairs(faces) do
            for i, a in ipairs(face) do
                local b = face[i % #face + 1]
                local key = math.min(a, b) .. ":" .. math.max(a, b)
                if not seen[key] then
                    edges[#edges + 1] = { a, b }
                    seen[key] = true
                end
            end
        end
        outlines[#outlines + 1] = { vertices = vertices, edges = edges, faces = faces }
    end
    return outlines
end
