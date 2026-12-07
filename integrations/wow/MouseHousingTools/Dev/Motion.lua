local _, MHT = ...
local Motion = MHT.Motion

-- A raw edit; resizing scales from the current size.
function Motion:Apply(edit, profile, guid, done, onPhase)
    self:Begin(Motion.Phases(edit, profile), guid, done, onPhase)
end
