local _, MHT = ...
local Motion, API, Placement = MHT.Motion, MHT.Housing, MHT.Placement

local KEEP = 8000
local SLOW_FRAME, FAR_PAST = 0.1, 0.05
local TAIL = 4
local SPEED = { Right = "right", Left = "right", Forward = "forward", Back = "forward", Up = "up", Down = "up",
    ScaleUp = "grow", ScaleDown = "shrink", RotateLeft = "rotate", RotateRight = "rotate" }
local UNIT = { right = "u", forward = "u", up = "u", grow = "scale", shrink = "scale", rotate = "deg" }
local SUBMODE = { right = "Translate", forward = "Translate", up = "Translate", grow = "Scale", shrink = "Scale",
    rotate = "Rotate" }
local OPPOSITE = { Right = "Left", Left = "Right", Forward = "Back", Back = "Forward", Up = "Down", Down = "Up",
    ScaleUp = "ScaleDown", ScaleDown = "ScaleUp", RotateLeft = "RotateRight", RotateRight = "RotateLeft" }
local SAVE_TIMEOUT, SAVE_GAP = 3, 1

local on = false
local held = setmetatable({}, { __mode = "k" })
local frame = CreateFrame("Frame")

-- Recording

local function now()
    return GetTimePreciseSec and GetTimePreciseSec() or GetTime()
end

local function plain(value, depth)
    local kind = type(value)
    if kind == "number" or kind == "string" or kind == "boolean" or kind == "nil" then return value end
    if kind == "table" and (depth or 0) < 2 then
        local result = {}
        for k, v in pairs(value) do
            if type(k) == "string" or type(k) == "number" then result[k] = plain(v, (depth or 0) + 1) end
        end
        return result
    end
    return tostring(value)
end

local function selectedInfo()
    local ok, info = pcall(API.Selected, API)
    return ok and plain(info) or nil
end

local function record(kind, fields)
    local entry = fields or {}
    entry.kind, entry.time, entry.clock = kind, now(), GetTime()
    entry.fps = GetFramerate and GetFramerate() or nil
    if GetNetStats then
        local _, _, home, world = GetNetStats()
        entry.latencyHome, entry.latencyWorld = home, world
    end
    MouseHousingToolsDB = MouseHousingToolsDB or {}
    local log = MouseHousingToolsDB.devTimingLog or {}
    MouseHousingToolsDB.devTimingLog = log
    log[#log + 1] = entry
    while #log > KEEP do table.remove(log, 1) end
    return entry
end

local function say(text)
    print("|cffffd200MHT timing|r " .. text)
end

local function buildIndex()
    local placement = MHT.window and MHT.window.placement
    if not placement then return nil end
    local ok, _, index = pcall(placement.Current, placement)
    return ok and index or nil
end

local function source(motion)
    local window = MHT.window
    if not window then return "dev" end
    if window.placement and window.placement.motion == motion then
        return "build " .. tostring(buildIndex() or "?")
    end
    if window.mover and window.mover.motion == motion then return "move tab" end
    return "dev"
end

-- Key presses

local function finish(motion, name, key)
    held[motion][name] = nil
    local speed = SPEED[name]
    -- Time left below zero is how far past its mark the key was counted, in unshifted seconds.
    key.past = -(key.left or 0)
    key.distance = key.past * Motion.StandardProfile[speed]
    key.unit = UNIT[speed]
    local entry = record("key", key)
    local slow = key.longest >= SLOW_FRAME or (key.unit == "u" and math.abs(key.distance) >= FAR_PAST)
    print(string.format("%s %s %s %s: planned %.3fs, held %.3fs in %d frames (first %.3f, last %.3f, longest %.3f), "
        .. "past by %+.3fs = %+.3f %s, %d fps, %d ms%s%s",
        slow and "|cffff8000MHT timing|r" or "|cffffd200MHT timing|r", key.where, key.label or "", name,
        key.planned, key.held, key.frames, key.first or 0, key.last or 0, key.longest,
        key.past, key.distance, key.unit, math.floor(entry.fps or 0), entry.latencyWorld or 0,
        key.shift and ", Shift" or "", key.stopped and ", stopped" or ""))
end

local update = Motion.Update
function Motion:Update(elapsed)
    if not on then return update(self, elapsed) end
    local before = {}
    for name, remaining in pairs(self.active) do before[name] = remaining end
    local phase, waiting = self.phase, self.phase and not self.phase.started
    local still = self.still
    local shift = IsShiftKeyDown() and true or false
    local ok, reason = pcall(update, self, elapsed)

    local keys = held[self] or {}
    held[self] = keys
    for name, remaining in pairs(before) do
        local key = keys[name]
        if key then
            key.frames = key.frames + 1
            key.held = key.held + elapsed
            key.first = key.first or elapsed
            key.last = elapsed
            key.longest = math.max(key.longest, elapsed)
            key.shift = key.shift or shift
            key.tail[#key.tail + 1] = elapsed
            if #key.tail > TAIL then table.remove(key.tail, 1) end
            if self.active[name] == nil then
                key.left = remaining - elapsed * self:Speed(name, shift)
                if not ok then key.stopped = true end
                finish(self, name, key)
            end
        end
    end
    for name, remaining in pairs(self.active) do
        if before[name] == nil then
            keys[name] = { name = name, planned = remaining, frames = 0, held = 0, longest = 0, tail = {},
                pressFrame = elapsed, shiftAtPress = shift, still = still, where = source(self), index = buildIndex(),
                label = phase and phase.label, mode = self.submode, guid = self.guid, pressed = now() }
        end
    end
    -- Keys too short to be worth a frame are left out when the phase starts.
    if waiting and phase.started then
        for _, control in ipairs(phase.controls) do
            if self.active[control.name] == nil and before[control.name] == nil then
                record("skip", { name = control.name, planned = control.duration, pressFrame = elapsed, shift = shift,
                    where = source(self), index = buildIndex(), guid = self.guid })
                say(string.format("%s skipped %s: %.3fs is under half a frame (%.3f)", source(self), control.name,
                    control.duration, elapsed))
            end
        end
    end
    if not ok then error(reason, 0) end
end

local stop = Motion.Stop
function Motion:Stop()
    if on and held[self] then
        for name, key in pairs(held[self]) do
            key.left, key.stopped = self.active[name], true
            finish(self, name, key)
        end
    end
    return stop(self)
end

-- What each move was meant to do

local function wrap(owner, method, before)
    local original = owner[method]
    owner[method] = function(...)
        if on then before(...) end
        return original(...)
    end
end

wrap(Motion, "MoveTo", function(self, target, item, guid)
    local ok, edit = pcall(MHT.Maneuver.For, target, item)
    record("move", { guid = guid, where = source(self), index = buildIndex(), label = target.label,
        target = { x = target.x, y = target.y, z = target.z, scale = target.scale },
        edit = ok and plain(edit) or tostring(edit), info = selectedInfo() })
end)
wrap(Motion, "Resume", function(self, checkpoint, guid)
    record("resume", { guid = guid, where = source(self), index = buildIndex(), checkpoint = plain(checkpoint) })
end)
wrap(Motion, "NoteSaved", function(self, guid)
    record("noted save", { guid = guid, still = self.still, index = buildIndex() })
end)
local function settleOverrides()
    local settle = MouseHousingToolsDB and MouseHousingToolsDB.devSettle
    return type(settle) == "table" and settle or nil
end

local settleTime = Motion.SettleTime
function Motion:SettleTime(own)
    local settle = settleOverrides()
    return settle and settle[own and "own" or "reset"] or settleTime(self, own)
end

-- One record per wait, from when it starts to when the key goes down.
local waitingForSave, saveWaits = Motion.WaitingForSave, setmetatable({}, { __mode = "k" })
function Motion:WaitingForSave(elapsed)
    local waiting = waitingForSave(self, elapsed)
    local wait = saveWaits[self]
    if on and waiting and not wait then
        saveWaits[self] = { started = now(), still = self.still }
    elseif not waiting and wait then
        saveWaits[self] = nil
        if on then
            local entry = record("save wait", { waited = now() - wait.started, stillBefore = wait.still,
                still = self.still, own = self.ownSave, index = buildIndex() })
            say(string.format("waited %.3fs for a save to settle (%s), %d fps", entry.waited,
                self.ownSave and "WoW's own" or "after a reset", math.floor(entry.fps or 0)))
        end
    end
    return waiting
end
wrap(Motion, "Begin", function(self) saveWaits[self] = nil end)
local waitingForSelection, selectionWait = Motion.WaitingForSelection, nil
function Motion.WaitingForSelection()
    local waiting = waitingForSelection()
    if on and waiting and not selectionWait then
        selectionWait = now()
    elseif on and not waiting and selectionWait then
        local entry = record("selection wait", { waited = now() - selectionWait, index = buildIndex() })
        say(string.format("waited %.3fs for the server to answer the selection, %d ms", entry.waited,
            entry.latencyWorld or 0))
        selectionWait = nil
    end
    return waiting
end
wrap(Motion, "Shift", function(self, edit, guid)
    record("nudge", { guid = guid, where = source(self), index = buildIndex(), edit = plain(edit) })
end)

-- Editor calls

wrap(API, "PrepareSubmode", function(_, mode) record("submode request", { mode = mode }) end)
wrap(API, "ResetSubmode", function()
    record("reset", { submode = C_HousingExpertMode.GetPrecisionSubmode(), info = selectedInfo() })
end)
wrap(API, "CycleRotationAxis", function() record("axis") end)
wrap(API, "Cancel", function() record("cancel", { info = selectedInfo() }) end)
wrap(API, "UsePlacementSettings", function() record("settings", { use = "placement" }) end)
wrap(API, "RestoreSettings", function(_, settings) record("settings", { restore = plain(settings) }) end)
wrap(API, "Commit", function()
    local entry = record("commit", { index = buildIndex(), info = selectedInfo() })
    say(string.format("save sent for build %s, %d ms", tostring(entry.index or "-"), entry.latencyWorld or 0))
end)

-- Build steps

wrap(Placement, "SetState", function(self, state, message)
    if self ~= (MHT.window and MHT.window.placement) then return end
    record("state", { from = self.state, to = state, message = message, index = buildIndex() })
end)
wrap(Placement, "SettleSave", function(self, item, outcome, reason)
    local entry = record("settle", { index = buildIndex(), guid = item.guid, outcome = outcome, reason = reason })
    say(string.format("build %s %s%s", tostring(entry.index or "-"), tostring(outcome),
        reason and (" (" .. tostring(reason) .. ")") or ""))
end)
wrap(Placement, "End", function(_, message) record("end", { message = message, info = selectedInfo() }) end)
wrap(Placement, "Abort", function(_, message) record("abort", { message = message }) end)

-- Every housing event, and changes the game makes without an event

-- These fire constantly and say nothing about placing.
local NOISE = { HOUSING_DECOR_CUSTOMIZATION_CHANGED = true, HOUSE_LEVEL_FAVOR_UPDATED = true,
    HOUSING_BASIC_MODE_PLACEMENT_FLAGS_UPDATED = true, HOUSING_EXPERT_MODE_HOVERED_TARGET_CHANGED = true,
    HOUSING_BASIC_MODE_HOVERED_TARGET_CHANGED = true }

local lastEvent, noteSave
frame:SetScript("OnEvent", function(_, event, ...)
    if event == "HOUSING_DECOR_PLACE_SUCCESS" then noteSave(...) end
    if NOISE[event] or not (event:find("HOUS") or event == "MODIFIER_STATE_CHANGED") then return end
    local args = { ... }
    for i = 1, select("#", ...) do args[i] = plain(args[i]) end
    local line = event .. table.concat({ tostringall(...) }, " ")
    -- Hovering fires every frame.
    if line == lastEvent and event == "HOUSING_DECOR_PRECISION_MANIPULATION_EVENT" then return end
    lastEvent = line
    local entry = record("event", { event = event, args = args, count = select("#", ...), index = buildIndex() })
    if event == "HOUSING_DECOR_PLACE_SUCCESS" or event == "HOUSING_DECOR_PLACE_FAILURE" then
        entry.info = selectedInfo()
        say(string.format("%s %s, %d ms", event, table.concat({ tostringall(...) }, " "), entry.latencyWorld or 0))
    end
end)

local watched = {}
local function watch(name, value)
    if watched[name] ~= value then
        record("change", { what = name, from = watched[name], to = value })
        watched[name] = value
    end
end

-- Tap, hold and save delay tests

local test

local function letGo()
    if test and test.down then pcall(API.Increment, API, test.current or test.key, false) end
    test = nil
end

local function median(list)
    table.sort(list)
    local n = #list
    if n == 0 then return 0 end
    return n % 2 == 1 and list[(n + 1) / 2] or (list[n / 2] + list[n / 2 + 1]) / 2
end

local function finishSaveTest()
    local delays, pings = {}, {}
    for i, delay in ipairs(test.delays) do delays[i], pings[i] = delay, test.pings[i] end
    table.sort(delays)
    local missed = test.done - #delays
    if #delays == 0 then
        say(string.format("save test done: WoW didn't save by itself in %d tries.", test.done))
    else
        say(string.format("save test done: %d saves after letting go, shortest %.3fs, median %.3fs, longest %.3fs. "
            .. "Median latency %d ms.%s", #delays, delays[1] or 0, median(delays), delays[#delays] or 0,
            math.floor(median(pings)), missed > 0 and string.format(" %d got no save.", missed) or ""))
    end
    record("test done", { test = "savedelay", name = test.key, count = test.done, hold = test.hold, delays = test.delays,
        pings = test.pings, missed = missed })
    test = nil
end

-- One round holds a key for a few frames, lets go, waits for WoW's own save, then rests before the next round.
local function runSaveTest()
    local selected = API:Selected()
    if not selected or selected.decorGUID ~= test.guid then error("the item is no longer selected") end
    if test.step == "hold" then
        test.frames = test.frames + 1
        if test.frames >= test.hold then
            API:Increment(test.current, false)
            test.down, test.step, test.released, test.waited = false, "wait", now(), 0
        end
    elseif test.step == "wait" then
        test.waited = test.waited + 1
        if now() - test.released > SAVE_TIMEOUT then
            test.done = test.done + 1
            record("save timing", { n = test.done, name = test.current, hold = test.hold, missed = true })
            say(string.format("save %d/%d: no save within %ds", test.done, test.count, SAVE_TIMEOUT))
            test.step, test.rested = "rest", now()
        end
    elseif test.done >= test.count then
        finishSaveTest()
    elseif now() - test.rested < SAVE_GAP then
        return
    elseif not API:InSubmode(test.submode) then
        if not test.asked then API:PrepareSubmode(test.submode) end
        test.asked = true
    else
        test.current = test.done % 2 == 0 and test.key or OPPOSITE[test.key]
        API:Increment(test.current, true)
        test.down, test.step, test.frames, test.asked = true, "hold", 0, nil
    end
end

-- The event comes in between frames, so the time here is when the game handed it over.
function noteSave(guid, _, isNew, isPreview)
    if not (on and test and test.kind == "savedelay" and test.step == "wait") or isNew or isPreview
        or guid ~= test.guid then return end
    local delay = now() - test.released
    test.done = test.done + 1
    local entry = record("save timing", { n = test.done, name = test.current, hold = test.hold, delay = delay,
        frames = test.waited })
    test.delays[#test.delays + 1] = delay
    test.pings[#test.pings + 1] = entry.latencyWorld or 0
    say(string.format("save %d/%d: %.3fs after letting go, %d frames later, %d fps, %d ms", test.done, test.count,
        delay, test.waited, math.floor(entry.fps or 0), entry.latencyWorld or 0))
    test.step, test.rested = "rest", now()
end

local function runTest(elapsed)
    if not test.ready then
        if not API:InSubmode(test.submode) then return end
        test.ready = true
        return
    end
    if test.kind == "savedelay" then return runSaveTest() end
    if test.kind == "tap" then
        API:Increment(test.key, true)
        API:Increment(test.key, false)
        test.done = test.done + 1
        record("tap", { name = test.key, n = test.done, frame = elapsed, shift = IsShiftKeyDown() })
    elseif test.down then
        test.frames, test.time = test.frames + 1, test.time + elapsed
        if test.frames >= test.hold then
            API:Increment(test.key, false)
            test.down, test.done = false, test.done + 1
            record("hold", { name = test.key, n = test.done, frames = test.frames, held = test.time,
                shift = IsShiftKeyDown() })
            test.total = test.total + test.time
        end
    else
        API:Increment(test.key, true)
        test.down, test.frames, test.time = true, 0, 0
    end
    if test.done >= test.count and not test.down then
        local speed = Motion.StandardProfile[SPEED[test.key]]
        if test.kind == "tap" then
            say(string.format("%d taps of %s done. Compare how far the item moved with a hold.", test.count, test.key))
        else
            say(string.format("%d holds of %s done, %.3fs in all. Without Shift that's %.3f %s at the measured speed.",
                test.count, test.key, test.total, test.total * speed, UNIT[SPEED[test.key]]))
        end
        record("test done", { test = test.kind, name = test.key, count = test.count, total = test.total })
        test = nil
    end
end

local function startTest(kind, typed, a, b)
    local key
    for name in pairs(SPEED) do
        if string.lower(name) == string.lower(typed or "") then key = name end
    end
    if not key then return say("Keys: Right Left Forward Back Up Down ScaleUp ScaleDown RotateLeft RotateRight") end
    local selected = API:Selected()
    if not selected then return say("Select an item in Advanced mode first.") end
    local submode = SUBMODE[SPEED[key]]
    test = { kind = kind, key = key, submode = submode, done = 0, total = 0, guid = selected.decorGUID,
        count = math.max(1, tonumber(kind == "tap" and a or b) or (kind == "hold" and 10 or 20)),
        hold = math.max(1, tonumber(kind ~= "tap" and a or nil) or (kind == "savedelay" and 3 or 1)),
        step = "rest", rested = 0, delays = {}, pings = {} }
    record("test start", { test = kind, name = key, count = test.count, hold = test.hold, info = selectedInfo() })
    API:PrepareSubmode(submode)
end

frame:SetScript("OnUpdate", function(_, elapsed)
    if not on then return end
    watch("submode", C_HousingExpertMode and C_HousingExpertMode.GetPrecisionSubmode() or nil)
    watch("editor mode", C_HouseEditor and C_HouseEditor.GetActiveHouseEditorMode() or nil)
    local selected = API:Selected()
    watch("selected", selected and selected.decorGUID or nil)
    if test then
        local ok, reason = pcall(runTest, elapsed)
        if not ok then
            letGo()
            say("test stopped: " .. tostring(reason))
        end
    end
end)

-- Housing API names and console variables

local function saveAPI()
    local names = {}
    for global, value in pairs(_G) do
        if type(global) == "string" and type(value) == "table" and (global:find("^C_Hous") or global:find("^C_Decor")) then
            local list = {}
            for name, fn in pairs(value) do
                if type(fn) == "function" then list[#list + 1] = name end
            end
            table.sort(list)
            names[global] = list
        end
    end
    MouseHousingToolsDB = MouseHousingToolsDB or {}
    MouseHousingToolsDB.devHousingAPI = names
    local count = 0
    for _ in pairs(names) do count = count + 1 end
    say(string.format("saved the functions of %d housing namespaces. /reload to write them.", count))
end

local function saveCVars()
    local all = C_Console and C_Console.GetAllCommands and C_Console.GetAllCommands()
        or ConsoleGetAllCommands and ConsoleGetAllCommands()
    if not all then return say("this client can't list its console variables.") end
    local found, count = {}, 0
    for _, info in ipairs(all) do
        local name = info.command or ""
        local lower = string.lower(name)
        if lower:find("hous") or lower:find("decor") then
            local ok, value = pcall(C_CVar.GetCVar, name)
            found[name] = { value = ok and value or nil, help = info.help, type = info.commandType }
            count = count + 1
        end
    end
    MouseHousingToolsDB = MouseHousingToolsDB or {}
    MouseHousingToolsDB.devHousingCVars = found
    say(string.format("saved %d housing console variables. /reload to write them.", count))
end

local function setSettle(kind, typed)
    MouseHousingToolsDB = MouseHousingToolsDB or {}
    local settle = settleOverrides() or {}
    kind = string.lower(kind or "")
    local seconds = tonumber(typed)
    local off = string.lower(typed or "") == "off"
    if kind ~= "" and (kind ~= "reset" and kind ~= "own" or not (off or seconds and seconds >= 0)) then
        return say("Use /mhttiming settle <reset|own> <seconds|off>.")
    end
    if kind ~= "" then settle[kind] = seconds end
    MouseHousingToolsDB.devSettle = next(settle) and settle or nil
    local function show(name) return settle[name] and string.format("%.2fs", settle[name]) or "normal" end
    say(string.format("wait after a reset's save: %s, after WoW's own save: %s.", show("reset"), show("own")))
end

SLASH_MOUSEHOUSINGTOOLSTIMING1 = "/mhttiming"
SlashCmdList.MOUSEHOUSINGTOOLSTIMING = function(message)
    if not MHT.DEV_MODE then return end
    local command, a, b, c = strsplit(" ", strtrim(message or ""))
    command = string.lower(command or "")
    if command == "functions" then return saveAPI() end
    if command == "cvars" then return saveCVars() end
    if command == "settle" then return setSettle(a, b) end
    if command == "tap" or command == "hold" or command == "savedelay" then
        if not on then return say("Turn the log on first with /mhttiming.") end
        return startTest(command, a, b, c)
    end
    on = not on
    if on then
        held, watched, test = setmetatable({}, { __mode = "k" }), {}, nil
        MouseHousingToolsDB = MouseHousingToolsDB or {}
        MouseHousingToolsDB.devTimingLog = {}
        frame:RegisterAllEvents()
        record("log start", { info = selectedInfo() })
    else
        frame:UnregisterAllEvents()
        letGo()
    end
    print("|cffffd200MHT|r timing log " .. (on and "on (cleared)" or "off"))
end
