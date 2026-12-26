---@class FpbStaminaConVarDefinition
---@field default string
---@field help string
---@field min number
---@field max number

FpbStamina = FpbStamina or {}

FpbStamina.TICK_INTERVAL = 0.1
FpbStamina.VALUE_KEY = "fpb_stamina"
FpbStamina.EXHAUSTED_KEY = "fpb_stamina_exhausted"

---@type table<string, FpbStaminaConVarDefinition>
FpbStamina.ConVars = {
    fpb_stamina_enabled = {
        default = "1",
        help = "Enable the FPB body-stamina resource and its exhausted-sprint gate",
        min = 0,
        max = 1,
    },
    fpb_stamina_max = {
        default = "100",
        help = "Maximum FPB body stamina",
        min = 10,
        max = 1000,
    },
    fpb_stamina_drain = {
        default = "8",
        help = "FPB body stamina drained per second while actually sprinting",
        min = 0,
        max = 100,
    },
    fpb_stamina_regen = {
        default = "6",
        help = "FPB body stamina restored per second after the regeneration delay",
        min = 0,
        max = 100,
    },
    fpb_stamina_regen_delay = {
        default = "2",
        help = "Seconds after the last stamina drain before regeneration starts",
        min = 0,
        max = 30,
    },
    fpb_stamina_exhaust_at = {
        default = "0",
        help = "Stamina value at or below which the exhausted state latches",
        min = 0,
        max = 99,
    },
    fpb_stamina_resume_at = {
        default = "15",
        help = "Stamina value at or above which the exhausted state clears",
        min = 1,
        max = 100,
    },
}

---@type any
local FLAGS = bit.bor(FCVAR_ARCHIVE, FCVAR_REPLICATED)

for name, definition in pairs(FpbStamina.ConVars) do
    CreateConVar(
        name,
        definition.default,
        FLAGS,
        definition.help,
        definition.min,
        definition.max
    )
end
