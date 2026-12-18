local _, MHT = ...
local Preview = {}
Preview.__index = Preview
MHT.Preview = Preview

-- Draws a plan's items as outlines (or points) in a turnable 3D view.

local SOURCE_OPACITY, SEAM_OPACITY = 0.12, 0.3
local PILE_DOT = 10
local MIN_ZOOM, MAX_ZOOM = 0.2, 8
-- Past this many outline edges, outlines redraw at most this often (seconds).
local BUSY_EDGES, BUSY_INTERVAL = 180, 0.15
-- A draw slower than this, in milliseconds, makes the preview draw less.
local SLOW_DRAW = 30
-- Big shapes stop hiding lines, then only draw points.
local HIDDEN_EDGES, OUTLINE_EDGES = 600, 1800
local HIDDEN_PREVIEW_LINES, PREVIEW_LINES = 3000, 6000
-- Milliseconds of drawing per frame. Longer draws go on in the next frame.
local FRAME_WORK = 12
local LEVELS = { full = "hidden", simplified = "outlines", points = "points" }
local WORK = { hidden = 3, outlines = 2, points = 1 }
local PREVIEW_LINE = {}
local NO_EDGES = {}
-- The cone for the camera guidance
local CONE_LINE = { color = "gold", opacity = 0.9, thickness = 2 }
local CONE_SPREAD, CONE_STEPS = math.rad(25), 8
local PLAYER_DOT = 9

-- Each kind of plan starts from its own angle.
local VIEWS = {
    stairs = { yaw = -0.80, pitch = 0.25, coverage = 0.65, x = 0.50, y = 0.45 },
    curveRight = { yaw = -0.15, pitch = 0.30, coverage = 0.65, x = 0.50, y = 0.45 },
    curveLeft = { yaw = 0.15, pitch = 0.30, coverage = 0.65, x = 0.50, y = 0.45 },
    circle = { yaw = 0, pitch = 0.45, coverage = 0.52, x = 0.50, y = 0.42 },
    vertical = { yaw = -0.20, pitch = 0.30, coverage = 0.65, x = 0.50, y = 0.42 },
    arch = { yaw = -0.20, pitch = 0.25, coverage = 0.65, x = 0.50, y = 0.45 },
    dome = { yaw = -0.50, pitch = 0.45, coverage = 0.60, x = 0.50, y = 0.45 },
    cone = { yaw = -0.50, pitch = 0.25, coverage = 0.70, x = 0.50, y = 0.45 },
    tree = { yaw = -0.50, pitch = 0.20, coverage = 0.70, x = 0.50, y = 0.45 },
    spiral = { yaw = -0.50, pitch = 0.20, coverage = 0.70, x = 0.50, y = 0.45 },
    star = { yaw = -0.20, pitch = 0.20, coverage = 0.65, x = 0.50, y = 0.45 },
    snowflake = { yaw = -0.20, pitch = 0.20, coverage = 0.65, x = 0.50, y = 0.45 },
    model = { yaw = -0.60, pitch = 0.55, coverage = 0.72, x = 0.50, y = 0.50 },
}
VIEWS.sketch, VIEWS.sculpt = VIEWS.model, VIEWS.model

local ROOM_LINES = {
    outline = { room = true, opacity = 0.22 },
    grid = { room = true, opacity = 0.07 },
    wall = { room = true, opacity = 0.16 },
    arrow = { room = true, opacity = 0.22 },
}

-- How previews look during the build
local ITEM_LOOKS = {
    placing = { color = "placing", thickness = 2.5, opacity = 1, seams = 1, dot = 8 },
    built = { color = "preview", thickness = 1.5, opacity = 1, seams = SEAM_OPACITY, dot = 6 },
    waiting = { color = "preview", thickness = 1, opacity = 0.55, seams = SEAM_OPACITY, dot = 5 },
}

local function outlines(plan, item)
    local logged = MHT.ItemProfiles.Logged(item.item or plan.decorID or plan.requires)
    return MHT.ItemProfiles.Outlines({ dimensions = MHT.Plan.Box(plan, item), shape = logged.shape, geometry = logged.geometry })
end

local function styleLine(line, segment)
    local colors = MHT.Theme.Colors
    local owner, look = segment.owner, segment.owner.look
    local color = owner.color and colors[owner.color] or owner.room and colors.room or look and colors[look.color]
        or colors.preview
    local opacity = (owner.room or owner.color) and owner.opacity or owner.source and SOURCE_OPACITY
        or look and look.opacity or 1
    if segment.seam then opacity = opacity * (look and look.seams or SEAM_OPACITY) end
    line:SetThickness(owner.thickness or look and look.thickness or (owner.room or segment.seam) and 0.75 or 1)
    line:SetColorTexture(color[1], color[2], color[3], color[4] * opacity)
end

local function stylePoint(point, drawn)
    local look = drawn.look
    local color = look and MHT.Theme.Colors[look.color] or MHT.Theme.Colors.preview
    local opacity = drawn.source and SOURCE_OPACITY or look and look.opacity or 1
    -- Item size shows gently on points; placement still uses the exact scale.
    local factor = math.max(0.6, math.min(1.5, 1 + (drawn.scale - 1) * 0.5))
    local size = drawn.source and PILE_DOT or (look and look.dot or 5) * factor
    point:SetSize(size, size)
    point:SetColorTexture(color[1], color[2], color[3], color[4] * opacity)
end

-- The cone's outline on the floor.
local function coneOutline(plan, pointMode)
    local d = plan.dimensions
    local reach = math.max(d[1], d[2], 1)
    local front = pointMode and 0 or -d[2] / 2 - reach * 0.1
    local length = reach * 2.5
    local apex = { 0, front - length }
    local outline = { apex }
    for step = 0, CONE_STEPS do
        local angle = -CONE_SPREAD + 2 * CONE_SPREAD * step / CONE_STEPS
        outline[#outline + 1] = { math.sin(angle) * length, apex[2] + math.cos(angle) * length }
    end
    outline[#outline + 1] = apex
    return outline
end

local function roomPlace(plan, room, cone)
    local d = plan.dimensions or { 1, 1, 1 }
    local source = plan.source or { x = 0, y = 0, z = 0 }
    local front = source.y - d[2] / 2 - math.min(d[1], d[2]) * 0.45 * 1.25 - 1
    if cone then front = math.min(front, source.y + cone[1][2] - 0.5) end
    return { middle = { source.x, front + room.depth / 2 }, floor = source.z - d[3] / 2 }
end

function Preview.New(parent, compact)
    local self = setmetatable({ lines = {}, points = {}, compact = compact, quality = "full" }, Preview)
    self.frame = MHT.UI.Surface(parent, 490, 390, "window")
    self.frame:SetClipsChildren(true)
    self.originDot = self.frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    MHT.Theme.Font(self.originDot, "title")
    self.originDot:SetText("●")
    self.originDot:SetTextColor(unpack(MHT.Theme.Colors.muted))
    local gold = MHT.Theme.Colors.gold
    self.playerDot = self.frame:CreateTexture(nil, "OVERLAY")
    self.playerDot:SetSize(PLAYER_DOT, PLAYER_DOT)
    self.playerDot:SetColorTexture(gold[1], gold[2], gold[3], gold[4])
    self.playerLabel = self.frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    MHT.Theme.Font(self.playerLabel, "label")
    self.playerLabel:SetText("You")
    self.playerLabel:SetTextColor(gold[1], gold[2], gold[3], gold[4])
    self.offText = MHT.UI.Muted(self.frame, "The preview is off.", 12, 12)
    self.offText:Hide()
    self.detailNote = MHT.UI.Muted(self.frame, "", 12, 12)
    self.detailNote:Hide()
    self.frame:SetScript("OnSizeChanged", function() self.framing = nil; self:Draw() end)
    self:ResetView()
    if compact then
        self.frame:EnableMouse(false)
        return self
    end
    self.frame:EnableMouse(true)
    self.frame:EnableMouseWheel(true)
    self.frame:SetScript("OnMouseWheel", function(_, delta) self:Zoom(delta > 0 and 1.1 or 1 / 1.1) end)
    self.frame:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" and button ~= "RightButton" then return end
        local x, y = GetCursorPosition()
        self.drag = { x = x, y = y, yaw = self.yaw, pitch = self.pitch, panX = self.panX, panY = self.panY,
            pan = button == "RightButton" }
        self.lastX, self.lastY = x, y
    end)
    self.frame:SetScript("OnMouseUp", function() self.drag = nil end)
    self.frame:SetScript("OnHide", function() self.drag = nil end)
    self.frame:SetScript("OnUpdate", function()
        self:FollowDrag()
        if self.job then
            self:Resume()
        elseif self.pending and GetTime() >= (self.nextDraw or 0) and not self:WaitingForRelease() then
            self:Render()
        end
    end)
    return self
end

function Preview:FollowDrag()
    local drag = self.drag
    if not drag then return end
    local x, y = GetCursorPosition()
    if self.lastX == x and self.lastY == y then return end
    self.lastX, self.lastY = x, y
    if drag.pan then
        local scale = self.frame:GetEffectiveScale()
        self.panX, self.panY = drag.panX + (x - drag.x) / scale, drag.panY + (y - drag.y) / scale
    else
        self.yaw = drag.yaw + (x - drag.x) / 180
        self.pitch = math.max(0.15, math.min(1.4, drag.pitch + (y - drag.y) / 180))
    end
    self:Draw()
end

-- Plans from copy strings can bring their own lines.
function Preview:PreviewLines()
    local plan = self.plan
    -- During a build, item outlines show the progress.
    if plan and plan.preview and not self.pointMode and #(self.itemLooks or NO_EDGES) == 0 then
        return plan.preview.lines
    end
end

-- "hidden" outlines, plain "outlines" where items show through each other, or "points".
-- Big or slow shapes draw less, unless the player picked the level for this shape.
function Preview:Detail()
    if self.pointMode then return "points" end
    local asked = LEVELS[self.quality] or "hidden"
    if self.held then return asked end
    local count, lines = self:EdgeCount(), self:PreviewLines()
    local slow = self.slowFrom and self.slowFrom.view == self.view and count >= self.slowFrom.count
    local auto = "hidden"
    if count > (lines and PREVIEW_LINES or OUTLINE_EDGES) then
        auto = "points"
    elseif slow or count > (lines and HIDDEN_PREVIEW_LINES or HIDDEN_EDGES) then
        auto = "outlines"
    end
    return WORK[auto] < WORK[asked] and auto or asked
end

-- Each item's outline parts, kept until the plan changes.
function Preview:Outlines(item)
    local plan = self.plan
    if self.outlinePlan ~= plan then self.outlinePlan, self.outlineCache, self.edgeCount = plan, {}, nil end
    local key = item.item or false
    if not self.outlineCache[key] then self.outlineCache[key] = outlines(plan, item) end
    return self.outlineCache[key]
end

-- Drawing time follows the number of edges more than the number of items.
function Preview:EdgeCount()
    local plan = self.plan
    if not plan then return 0 end
    local lines = self:PreviewLines()
    if lines then return #lines end
    if self.outlinePlan == plan and self.edgeCount then return self.edgeCount end
    local count, perItem = 0, {}
    for _, item in ipairs(plan.items) do
        local key = item.item or false
        if not perItem[key] then
            perItem[key] = 0
            for _, part in ipairs(self:Outlines(item)) do perItem[key] = perItem[key] + #part.edges end
        end
        count = count + perItem[key]
    end
    self.edgeCount = count
    return count
end

-- Big plans redraw on a later frame, so changes that come quickly get drawn together.
function Preview:Draw()
    local plan = self.plan
    local light = self:Detail() == "points" or self.quality == "off" or not plan or self:EdgeCount() < BUSY_EDGES
    if self.compact or light and not self.slow then
        self:Render()
    else
        self.pending = true
    end
end

-- When drawing is slow, dragging a slider or the view only redraws once the mouse is let go.
function Preview:WaitingForRelease()
    return self.slow and (IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton"))
end

-- The big preview can draw over several frames, so it never freezes the game.
function Preview:Render()
    self.pending = nil
    if self.compact then
        self.job = nil
        self:Paint()
        return
    end
    self.job, self.work, self.jobDetail = coroutine.create(function() self:Paint() end), 0, self:Detail()
    self:Resume()
end

function Preview:Resume()
    local job = self.job
    self.sliceStart = debugprofilestop()
    local ok, problem = coroutine.resume(job)
    self.work = self.work + debugprofilestop() - self.sliceStart
    if not ok then
        self.job = nil
        geterrorhandler()(problem)
        return
    end
    if coroutine.status(job) ~= "dead" then
        self.detailNote:SetText("Drawing...")
        self.detailNote:Show()
        return
    end
    self.job = nil
    local cost = self.work
    -- On a slow PC, full outlines become simplified for this shape from this edge count up.
    if self.jobDetail == "hidden" and cost > SLOW_DRAW and self.plan and not self.held then
        self.slowFrom = { view = self.view, count = self:EdgeCount() }
    end
    self.slow = cost > SLOW_DRAW
    -- A slow draw also waits twice as long as it took.
    self.nextDraw = GetTime() + math.max(BUSY_INTERVAL, cost / 500)
end

function Preview:Pause()
    if self.job and coroutine.running() == self.job and debugprofilestop() - self.sliceStart > FRAME_WORK then
        coroutine.yield()
    end
end

function Preview:View()
    return not self.compact and VIEWS[self.view] or VIEWS.model
end

function Preview:Center(w, h)
    if self.compact then return w / 2, h / 2 end
    local view = self:View()
    return w * view.x, h * view.y
end

function Preview:ResetView()
    local view = self:View()
    self.yaw, self.pitch, self.zoom, self.panX, self.panY, self.drag = view.yaw, view.pitch, 1, 0, 0, nil
    self.framing = nil
    self:Draw()
end

-- Zooms toward the cursor.
function Preview:Zoom(factor)
    local previous = self.zoom
    self.zoom = math.max(MIN_ZOOM, math.min(MAX_ZOOM, self.zoom * factor))
    local left, bottom = self.frame:GetLeft(), self.frame:GetBottom()
    if left and bottom then
        local scale = self.frame:GetEffectiveScale()
        local x, y = GetCursorPosition()
        local centerX, centerY = self:Center(self.frame:GetWidth(), self.frame:GetHeight())
        x, y = x / scale - left - centerX, y / scale - bottom - centerY
        local ratio = self.zoom / previous
        self.panX, self.panY = x - (x - self.panX) * ratio, y - (y - self.panY) * ratio
    end
    self:Draw()
end

function Preview:SetPlan(plan, points, view)
    local changed = view ~= self.view
    if (plan and plan.decorID) ~= (self.plan and self.plan.decorID) then self.framing = nil end
    if changed then self.held = nil end
    self.plan, self.pointMode, self.view = plan, points, view
    if changed then self:ResetView() else self:Draw() end
end

function Preview:SetCone(shown)
    shown = shown and true or false
    if shown == (self.cone or false) then return end
    self.cone, self.framing = shown, nil
    self:Draw()
end

function Preview:SetRoom(id)
    self.roomID, self.framing = id, nil
    self:Draw()
end

function Preview:SetItemLooks(looks)
    local previous = self.itemLooks or NO_EDGES
    self.itemLooks = looks
    if #looks ~= #previous then return self:Draw() end
    local changed
    for index, look in ipairs(looks) do
        local item = previous[index] ~= look and self.plan and self.plan.items[index]
        if item then
            changed = changed or {}
            changed[item] = ITEM_LOOKS[look]
        end
    end
    if not changed then return end
    -- A look never moves a line, so a finished drawing only needs the changed items restyled.
    if self.painted == self.plan and not self.job and not self.pending then self:Restyle(changed) else self:Draw() end
end

function Preview:Restyle(changed)
    for index, segment in ipairs(self.segments or NO_EDGES) do
        local look = changed[segment.owner.item]
        if look then
            segment.owner.look = look
            styleLine(self.lines[index], segment)
        end
    end
    for index, drawn in ipairs(self.pointShapes or NO_EDGES) do
        local look = changed[drawn.item]
        if look then
            drawn.look = look
            stylePoint(self.points[index], drawn)
        end
    end
end

-- How much the preview draws, from full outlines down to nothing.
function Preview:SetQuality(quality)
    if quality == self.quality then return end
    self.quality, self.framing, self.slowFrom = quality, nil, nil
    self:Draw()
end

-- A picked level holds for this shape, even when it's big or slow.
function Preview:ChooseQuality(quality)
    self.quality, self.held, self.framing, self.slowFrom = quality, true, nil, nil
    self:Draw()
end

function Preview:Clear()
    self.painted, self.segments, self.pointShapes = nil, nil, nil
    for _, line in ipairs(self.lines) do line:Hide() end
    for _, point in ipairs(self.points) do point:Hide() end
    self.originDot:Hide()
    self.playerDot:Hide()
    self.playerLabel:Hide()
end

function Preview:Paint()
    local plan = self.plan
    self.offText:SetShown(plan ~= nil and self.quality == "off")
    local w, h = self.frame:GetWidth(), self.frame:GetHeight()
    if not plan or self.quality == "off" or w < 32 or h < 32 then
        self.detailNote:Hide()
        self:Clear()
        return
    end
    local detail = self:Detail()
    local pointMode = detail == "points"
    local previewLines = not pointMode and self:PreviewLines()
    local c, s = math.cos(self.yaw), math.sin(self.yaw)
    local cp, sp = math.cos(self.pitch), math.sin(self.pitch)
    -- Screen X and Y, and depth toward the viewer.
    local function project(p)
        local along = s * p[1] + c * p[2]
        return { c * p[1] - s * p[2], sp * along + cp * p[3], -cp * along + sp * p[3] }
    end

    local source = not self.compact and plan.source
    local looks = {}
    for index, look in ipairs(self.itemLooks or {}) do
        if plan.items[index] then looks[plan.items[index]] = ITEM_LOOKS[look] end
    end
    local items, low, high = {}, { math.huge, math.huge }, { -math.huge, -math.huge }
    -- Without a source item, keep the origin in view for its dot.
    if source then items[1] = source else low, high = { 0, 0 }, { 0, 0 } end
    for _, item in ipairs(plan.items) do items[#items + 1] = item end
    local world = { low = { math.huge, math.huge, math.huge }, high = { -math.huge, -math.huge, -math.huge } }
    local span = source and { low = { math.huge, math.huge, math.huge }, high = { -math.huge, -math.huge, -math.huge } }
        or { low = { 0, 0, 0 }, high = { 0, 0, 0 } }
    -- `world` leaves out the source.
    local function include(vertex, p, isSource)
        for a = 1, 2 do low[a], high[a] = math.min(low[a], p[a]), math.max(high[a], p[a]) end
        for a = 1, 3 do
            span.low[a], span.high[a] = math.min(span.low[a], vertex[a]), math.max(span.high[a], vertex[a])
        end
        if isSource then return end
        for a = 1, 3 do
            world.low[a], world.high[a] = math.min(world.low[a], vertex[a]), math.max(world.high[a], vertex[a])
        end
    end
    local shapes, floor = {}, nil
    for _, item in ipairs(items) do
        local center = { item.x, item.y, item.z }
        local projected = project(center)
        include(center, projected, item == source)
        if pointMode then
            shapes[#shapes + 1] = { center = projected, source = item == source, look = looks[item], scale = item.scale,
                item = item }
        else
            for _, part in ipairs(self:Outlines(item)) do
                -- With preview lines, items only hide what's behind them.
                local edges = previewLines and item ~= source and NO_EDGES or part.edges
                local drawn = { center = projected, source = item == source, look = looks[item], scale = item.scale,
                    edges = edges, faces = part.faces, item = item }
                for _, vertex in ipairs(part.vertices) do
                    local offset = MHT.Rotation.Apply(item.rotation,
                        { x = vertex.x * item.scale, y = vertex.y * item.scale, z = vertex.z * item.scale })
                    local point = { item.x + offset.x, item.y + offset.y, item.z + offset.z }
                    local p = project(point)
                    drawn[#drawn + 1] = p
                    include(point, p, drawn.source)
                    if item == source then floor = math.min(floor or math.huge, point[3]) end
                end
                shapes[#shapes + 1] = drawn
            end
        end
    end

    local cone = self.cone and not self.compact and plan.dimensions and coneOutline(plan, pointMode)
    if cone then
        local z = floor or source and source.z or 0
        for _, corner in ipairs(cone) do
            local point = { corner[1], corner[2], z }
            include(point, project(point), true)
        end
    end

    local framing = not self.compact and self.framing
    if not framing then
        local view = self:View()
        local width = self.compact and w - 16 or w * view.coverage
        local height = self.compact and h - 16 or h * view.coverage
        -- Frame the pile and the items, then keep that view while the settings change.
        local center = { (span.low[1] + span.high[1]) / 2, (span.low[2] + span.high[2]) / 2,
            (span.low[3] + span.high[3]) / 2 }
        local projected = project(center)
        framing = { center = center,
            scale = math.min(width / math.max(0.01, high[1] - low[1]), height / math.max(0.01, high[2] - low[2])),
            shift = { (low[1] + high[1]) / 2 - projected[1], (low[2] + high[2]) / 2 - projected[2] },
            floor = floor or source and source.z or world.low[3] }
        if not self.compact then self.framing = framing end
    end
    local scale = framing.scale * self.zoom
    local focus = project(framing.center)
    local centerX, centerY = self:Center(w, h)
    local function screen(p)
        return centerX + (p[1] - focus[1] - framing.shift[1]) * scale + self.panX,
               centerY + (p[2] - focus[2] - framing.shift[2]) * scale + self.panY
    end
    local function toScreen(vertex)
        local p = project(vertex)
        local x, y = screen(p)
        return { x, y, p[3] * scale }
    end

    local extra = {}
    local room = not self.compact and MHT.Rooms.Get(self.roomID)
    floor = framing.floor
    if room then
        local place = roomPlace(plan, room, cone)
        floor = place.floor
        for _, line in ipairs(MHT.Rooms.Lines(room, place.middle, floor, self.yaw)) do
            extra[#extra + 1] = { a = toScreen(line.a), b = toScreen(line.b), owner = ROOM_LINES[line.style] }
        end
    end
    if cone then
        local z = floor + 0.002
        for i = 1, #cone - 1 do
            local a, b = cone[i], cone[i + 1]
            extra[#extra + 1] = { a = toScreen({ a[1], a[2], z }), b = toScreen({ b[1], b[2], z }), owner = CONE_LINE }
        end
    elseif not self.compact and plan.dimensions then
        -- An arrow on the floor in front of the start shows which way is forward.
        local d = plan.dimensions
        local size = math.min(d[1], d[2]) * 0.45
        -- In point mode the arrow's tip touches the pile's point.
        local y = pointMode and -size / 2 or -d[2] / 2 - size * 0.75 - 0.05
        local z = floor + 0.002
        local tail, tip = { 0, y - size / 2, z }, { 0, y + size / 2, z }
        local back = tip[2] - size * 0.22
        for _, line in ipairs({ { tail, tip }, { tip, { -size * 0.18, back, z } }, { tip, { size * 0.18, back, z } } }) do
            extra[#extra + 1] = { a = toScreen(line[1]), b = toScreen(line[2]), owner = ROOM_LINES.arrow }
        end
    end

    for index, line in ipairs(previewLines or NO_EDGES) do
        extra[#extra + 1] = { a = toScreen(line[1]), b = toScreen(line[2]), owner = PREVIEW_LINE }
        if index % 64 == 0 then self:Pause() end
    end

    local outlines = {}
    if not pointMode then
        for _, drawn in ipairs(shapes) do
            if drawn.faces then
                local vertices = {}
                for i, p in ipairs(drawn) do
                    local x, y = screen(p)
                    vertices[i] = { x, y, p[3] * scale }
                end
                outlines[#outlines + 1] = { vertices = vertices, faces = drawn.faces, edges = drawn.edges,
                    source = drawn.source, look = drawn.look, seeThrough = drawn.source, item = drawn.item }
            end
        end
    end
    local segments
    if detail == "outlines" then
        segments = MHT.HiddenLines.FrontEdges(outlines, w, h, extra)
    else
        local margin = previewLines and math.max(1.5, 2 * plan.preview.step * scale)
        segments = MHT.HiddenLines.Visible(outlines, w, h, extra,
            { margin = margin, pause = function() self:Pause() end })
    end

    self:Clear()
    if pointMode then
        for i, drawn in ipairs(shapes) do
            local point = self.points[i]
            if not point then
                point = self.frame:CreateTexture(nil, "ARTWORK")
                self.points[i] = point
            end
            local x, y = screen(drawn.center)
            stylePoint(point, drawn)
            point:ClearAllPoints()
            point:SetPoint("CENTER", self.frame, "BOTTOMLEFT", x, y)
            point:Show()
        end
    end
    if not self.compact and not self.pointMode then
        self.detailNote:SetText(pointMode and "Points, to keep the game fast" or "Simplified, to keep the game fast")
        self.detailNote:SetShown(detail ~= LEVELS[self.quality])
        if self.onDetail then self.onDetail(detail) end
    else
        self.detailNote:Hide()
    end
    for index, segment in ipairs(segments) do
        local line = self.lines[index]
        if not line then
            line = self.frame:CreateLine(nil, "ARTWORK")
            self.lines[index] = line
        end
        line:SetStartPoint("BOTTOMLEFT", self.frame, segment.a[1], segment.a[2])
        line:SetEndPoint("BOTTOMLEFT", self.frame, segment.b[1], segment.b[2])
        styleLine(line, segment)
        line:Show()
    end
    self.painted, self.segments, self.pointShapes = plan, segments, pointMode and shapes or nil
    if cone then
        local x, y = screen(project({ cone[1][1], cone[1][2], floor }))
        self.playerDot:ClearAllPoints()
        self.playerDot:SetPoint("CENTER", self.frame, "BOTTOMLEFT", x, y)
        self.playerDot:Show()
        self.playerLabel:ClearAllPoints()
        self.playerLabel:SetPoint("TOP", self.frame, "BOTTOMLEFT", x, y - PLAYER_DOT)
        self.playerLabel:Show()
    end
    if self.compact or source or room then return end
    local x, y = screen(project({ 0, 0, 0 }))
    self.originDot:ClearAllPoints()
    self.originDot:SetPoint("CENTER", self.frame, "BOTTOMLEFT", x, y)
    self.originDot:Show()
end
