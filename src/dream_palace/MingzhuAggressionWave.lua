local wave = require("MingzhuCombatWave")
local policy = require("MingzhuAggressionPolicy")
local settings = {
    tag = "PBZMingzhuAggression",
    parameters = require("MingzhuAggressionParameters"),
    openSlots = function(pawn, floor) return require("MingzhuMieSlots").new(pawn, floor, policy) end,
}

return {start = function(...) return wave.start(settings, ...) end}
