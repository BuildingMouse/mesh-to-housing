local _, MHT = ...
local Motion = MHT.Motion
local Speeds = {}
MHT.Speeds = Speeds

-- The editor speeds the addon counts with. In dev mode, speeds saved in the Speeds tab replace the shipped ones.

Speeds.Parts = { "move", "turn", "resize" }
-- Forward and up go as fast as right, and shrinking as fast as growing.
local FIELDS = { move = { "right", "forward", "up" }, turn = { "rotate" }, resize = { "grow", "shrink" } }

function Speeds.Current()
    local speeds = {}
    for _, part in ipairs(Speeds.Parts) do
        speeds[part] = { speed = Motion.StandardProfile[FIELDS[part][1]], shift = Motion.ShiftSpeeds[part] }
    end
    return speeds
end

Speeds.Shipped = Speeds.Current()

local function valid(speeds)
    if type(speeds) ~= "table" then return false end
    for _, part in ipairs(Speeds.Parts) do
        local values = speeds[part]
        if type(values) ~= "table" then return false end
        for _, key in ipairs({ "speed", "shift" }) do
            if not MHT.Util.Finite(values[key]) or values[key] <= 0 then return false end
        end
    end
    return true
end

-- Anything missing or broken falls back to the shipped speeds.
function Speeds.Apply(speeds)
    if not valid(speeds) then speeds = Speeds.Shipped end
    for _, part in ipairs(Speeds.Parts) do
        for _, field in ipairs(FIELDS[part]) do Motion.StandardProfile[field] = speeds[part].speed end
        Motion.ShiftSpeeds[part] = speeds[part].shift
    end
end
