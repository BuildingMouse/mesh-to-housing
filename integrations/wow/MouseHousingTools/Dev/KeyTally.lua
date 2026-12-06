local _, MHT = ...
local Motion = MHT.Motion
local KeyTally = {}
MHT.KeyTally = KeyTally

-- Counts what each key a Motion holds really does. Keys only let go on a frame, so the frames decide the
-- amount, and it can differ a little from the plan.

local SPEED = { Right = "right", Left = "right", Forward = "forward", Back = "forward", Up = "up", Down = "up",
    ScaleUp = "grow", ScaleDown = "shrink", RotateRight = "rotate", RotateLeft = "rotate" }
local UNIT = { right = " u", forward = " u", up = " u", grow = "%", shrink = "%", rotate = "°" }
local PERCENT = { grow = 100, shrink = 100 }

local watched = setmetatable({}, { __mode = "k" })

function KeyTally.Watch(motion, onKey)
    watched[motion] = onKey and { onKey = onKey, keys = {} } or nil
end

local update = Motion.Update
function Motion:Update(elapsed)
    local tally = watched[self]
    if not tally then return update(self, elapsed) end
    local before = {}
    for name, remaining in pairs(self.active) do before[name] = remaining end
    local shift = IsShiftKeyDown() and true or false
    update(self, elapsed)
    for name in pairs(before) do
        local key = tally.keys[name]
        if key then
            key.frames, key.held = key.frames + 1, key.held + elapsed
            key.counted = key.counted + elapsed * self:Speed(name, shift)
            key.shiftFrames = key.shiftFrames + (shift and 1 or 0)
            if self.active[name] == nil then
                tally.keys[name] = nil
                tally.onKey(name, key)
            end
        end
    end
    for name, remaining in pairs(self.active) do
        if before[name] == nil then
            tally.keys[name] = { planned = remaining, counted = 0, held = 0, frames = 0, shiftFrames = 0 }
        end
    end
end

-- Planned and counted amounts in units, degrees or percent of the item's size.
function KeyTally.Amounts(name, key)
    local speed = SPEED[name]
    local factor = Motion.StandardProfile[speed] * (PERCENT[speed] or 1)
    return key.planned * factor, key.counted * factor, UNIT[speed]
end

function KeyTally.FPS(key)
    return key.held > 0 and key.frames / key.held or 0
end
