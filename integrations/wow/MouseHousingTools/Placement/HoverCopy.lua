local _, MHT = ...
local HoverCopy = {}
HoverCopy.__index = HoverCopy
MHT.HoverCopy = HoverCopy

-- To not run into WoW's request limit.
local PLACE_DELAY = 1

function HoverCopy.New(api, notify)
    return setmetatable({ api = api, notify = notify, state = "idle" }, HoverCopy)
end

function HoverCopy:Busy()
    return self.state ~= "idle"
end

function HoverCopy:Start(place)
    if self:Busy() then return nil, "Finish the current copy first." end
    if not self.api:Active() then return nil, "Open the housing editor first." end
    local mode = self.api:Mode()
    if mode ~= Enum.HouseEditorMode.BasicDecor and mode ~= Enum.HouseEditorMode.ExpertDecor then
        return nil, "Switch to Basic or Advanced mode first."
    end
    if self.api:IsSelected() or self.api:HasPendingCopy() then
        return nil, "Finish or cancel the selected item first."
    end
    local source = self.api:Hovered()
    if not source or not source.decorGUID or source.isLocked then return nil, "Hover an unlocked decor item first." end
    local color = MHT.preferences.storageColor
    local stock, reason = self.api:CheckStock(source, 1, color)
    if not stock then return nil, reason end
    self.source, self.color, self.place = source, color, place
    self.x, self.y = GetCursorPosition()
    self.state, self.age, self.ownsCopy = "switching", 0, false
    self.notify("Taking a copy from storage. Keep the cursor still...")
    if mode ~= Enum.HouseEditorMode.BasicDecor then self.api:Switch("BasicDecor") end
    return true
end

function HoverCopy:Finish(message)
    self.state, self.source, self.ownsCopy = "idle", nil, false
    self.notify(message)
end

function HoverCopy:Stop(message)
    if not self:Busy() then return false end
    local cancel = self.ownsCopy and self.api:Available() and self.api:HasPendingCopy()
    local pending = cancel and self.api:PendingInfo()
    cancel = cancel and (not pending or pending.decorID == self.source.decorID)
    self.state = "idle"
    if cancel then pcall(self.api.Cancel, self.api) end
    self:Finish(message or "Copy cancelled.")
    return true
end

function HoverCopy:Update(elapsed)
    if not self:Busy() then return end
    if not self.api:Active() then self:Stop("Copy interrupted."); return end
    self.age = self.age + elapsed
    if self.state ~= "ready" and self.age > 10 then
        self:Stop("WoW did not confirm the copy. Try again.")
        return
    end
    if self.state == "switching" or self.state == "copying" then
        local x, y = GetCursorPosition()
        if math.abs(x - self.x) + math.abs(y - self.y) > 4 then
            self:Stop("Copy cancelled because the cursor moved. Hover the item and try again.")
            return
        end
    end
    if self.state == "switching" then
        if self.api:Mode() ~= Enum.HouseEditorMode.BasicDecor then return end
        if self.api:IsSelected() or self.api:HasPendingCopy() then
            self:Stop("Finish or cancel the selected item first.")
            return
        end
        self.state, self.age, self.ownsCopy = "copying", 0, true
        self.api:BeginCopy(self.source, 1, self.color)
    elseif self.state == "copying" and self.api:HasPendingCopy() then
        local pending = self.api:PendingInfo()
        if not pending then return end
        if pending.decorID ~= self.source.decorID then self:Stop("The selected item changed."); return end
        if self.place then
            if self.age < PLACE_DELAY then return end
            self.state, self.age = "placing", 0
            self.api:PlaceCopy()
        else
            self.state = "ready"
            self.notify("Copy ready. Move the cursor and click to place it, or press Escape to cancel.")
        end
    elseif self.state == "ready" and not self.api:HasPendingCopy() then
        self:Finish("Copy finished.")
    end
end

function HoverCopy:OnEvent(event, ...)
    if not self:Busy() then return end
    if event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_LEAVING_WORLD" then
        self:Stop("Copy interrupted.")
    elseif event == "HOUSE_EDITOR_MODE_CHANGED" and self.state ~= "switching" then
        if self.api:Mode() ~= Enum.HouseEditorMode.BasicDecor then self:Stop("Copy cancelled.") end
    elseif event == "HOUSING_DECOR_PLACE_FAILURE" and self.ownsCopy then
        self:Stop("WoW could not place the copy (" .. tostring((...)) .. ").")
    elseif event == "HOUSING_DECOR_PLACE_SUCCESS" then
        local _, _, isNew, isPreview = ...
        if self.ownsCopy and isNew and not isPreview then self:Finish("Copy placed.") end
    end
end
