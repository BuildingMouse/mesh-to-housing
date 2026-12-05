local _, MHT = ...
local Util = {}
MHT.Util = Util

function Util.Copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, entry in pairs(value) do result[key] = Util.Copy(entry) end
    return result
end

function Util.Same(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for key, entry in pairs(a) do
        if not Util.Same(entry, b[key]) then return false end
    end
    for key in pairs(b) do
        if a[key] == nil then return false end
    end
    return true
end

function Util.Finite(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

function Util.WithShift(key)
    if key:find("SHIFT%-") then return nil end
    local prefix = ""
    for _, modifier in ipairs({ "ALT-", "CTRL-" }) do
        if key:sub(1, #modifier) == modifier then
            prefix, key = prefix .. modifier, key:sub(#modifier + 1)
        end
    end
    return prefix .. "SHIFT-" .. key
end

-- Drops the "File.lua:12: " prefix Lua adds to error messages.
function Util.ErrorText(reason)
    return (tostring(reason):gsub("^[^\n]-%.lua:%d+: ", ""))
end
