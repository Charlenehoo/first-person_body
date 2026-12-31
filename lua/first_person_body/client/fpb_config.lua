---@class FpbBodyConfig
---@field RenderBoundsMin Vector
---@field RenderBoundsMax Vector

---@class FpbCameraConfig
---@field EyeAttachment string

---@class FpbConVarDefinition
---@field default string
---@field save boolean
---@field userinfo boolean|nil
---@field help string
---@field min number|nil
---@field max number|nil

---@class FpbConfig
---@field Body FpbBodyConfig
---@field Camera FpbCameraConfig
local FpbConfig = {}
FpbConfig.__index = FpbConfig

-- Single source of truth for FPB's client ConVars: name, default, archiving,
-- help text and numeric range. Modules look their ConVars up through
-- FpbConfig.GetConVar(name) instead of repeating any of these values.
---@type table<string, FpbConVarDefinition>
FpbConfig.ConVars = {
    fpb_disabled = {
        default = "0",
        save = true,
        userinfo = true,
        help = "Set to 1 to completely disable First Person Body (no hooks, entities or overrides). Set to 0 to enable it.",
        min = 0,
        max = 1,
    },
    fpb_body_shadow = {
        default = "1",
        save = true,
        help = "Let the local player cast its own first-person shadow via cl_drawownshadow",
        min = 0,
        max = 1,
    },
    fpb_hide_native_hands = {
        default = "1",
        save = true,
        help = "Hide GMod's native gmod_hands rendering via a temporary RenderOverride while FPB renders FpbHands; the native hands entity, hooks and animation stay alive for pose reference (0 shows both hands for comparison)",
        min = 0,
        max = 1,
    },
    fpb_log_level = {
        default = "warn",
        save = true,
        help = "FPB log print level: trace, debug, info, warn, error",
    },
    fpb_eye_origin_forward_offset = {
        default = "0",
        save = true,
        help = "Offset in units along the camera forward axis from the active camera base (eyes attachment, or ply:EyePos when fpb_debug_native_camera_origin is 1); negative moves backward",
        min = -32,
        max = 32,
    },
    fpb_debug_native_camera_origin = {
        default = "0",
        save = false,
        help = "Debug: use ply:EyePos() as the camera base instead of the eyes attachment; fpb_eye_origin_forward_offset still applies along the view axis",
        min = 0,
        max = 1,
    },
    fpb_aim_smoothing_tau = {
        default = "0.1",
        save = true,
        help = "Experimental: first-order smoothing time constant in seconds for aim angles written to cmd (0 keeps exact compensation; larger reduces aim jitter but delays the shot direction during fast turns)",
        min = 0,
        max = 0.25,
    },
    fpb_aux_view_cull_distance = {
        default = "32",
        save = true,
        help = "Distance in units from the final main-view camera beyond which FpbBody and FpbHands are not drawn in auxiliary views such as mirrors and render-target cameras (0 culls any differing camera position)",
        min = 0,
        max = 4096,
    },
    fpb_max_pitch_up = {
        default = "80",
        save = true,
        help = "Maximum upward first-person camera pitch in degrees for First Person Body",
        min = 0,
        max = 89,
    },
    fpb_max_pitch_down = {
        default = "70",
        save = true,
        help = "Maximum downward first-person camera pitch in degrees for First Person Body",
        min = 0,
        max = 89,
    },
    fpb_crouch_max_pitch_up = {
        default = "80",
        save = true,
        help = "Maximum upward first-person camera pitch in degrees while crouched",
        min = 0,
        max = 89,
    },
    fpb_crouch_max_pitch_down = {
        default = "35",
        save = true,
        help = "Maximum downward first-person camera pitch in degrees while crouched",
        min = 0,
        max = 89,
    },
    fpb_vehicle_yawlock = {
        default = "1",
        save = true,
        help = "Restrict view yaw in vehicles to keep the first-person body from twisting into the camera",
        min = 0,
        max = 1,
    },
    fpb_vehicle_yawlock_max = {
        default = "65",
        save = true,
        help = "Maximum vehicle view yaw in degrees away from the rendered body center",
        min = 5,
        max = 180,
    },
    fpb_camera_znear = {
        default = "0",
        save = true,
        help = "Override CalcView znear (0 keeps the incoming znear)",
        min = 0,
        max = 64,
    },
    fpb_camera_zfar = {
        default = "0",
        save = true,
        help = "Override CalcView zfar (0 keeps the incoming zfar)",
        min = 0,
        max = 65536,
    },
    fpb_debug_viewmodel_state = {
        default = "0",
        save = false,
        help = "Debug: log main/viewmodel FOV and eye input state",
        min = 0,
        max = 1,
    },
    fpb_debug_body_angular_velocity = {
        default = "0",
        save = false,
        help = "Debug: log FpbBody view angular velocity once per frame",
        min = 0,
        max = 1,
    },
    fpb_hull_offset_x = {
        default = "0",
        save = true,
        userinfo = true,
        help = "Move the player movement hull by this many units on the SetHull X axis (added to mins.x and maxs.x)",
        min = -64,
        max = 64,
    },
    fpb_hull_offset_y = {
        default = "0",
        save = true,
        userinfo = true,
        help = "Move the player movement hull by this many units on the SetHull Y axis (added to mins.y and maxs.y)",
        min = -64,
        max = 64,
    },
    fpb_hull_offset_z = {
        default = "0",
        save = true,
        userinfo = true,
        help = "Move the player movement hull by this many units on the SetHull Z axis (added to mins.z and maxs.z)",
        min = -64,
        max = 64,
    },
}

-- The hull axes are the player-origin mins/maxs axes consumed by Player:SetHull;
-- they are shifted directly rather than rotated by view/yaw.
FpbConfig.HullOffsetConVars = {
    x = "fpb_hull_offset_x",
    y = "fpb_hull_offset_y",
    z = "fpb_hull_offset_z",
}

--- Returns an existing ConVar, or creates it from FpbConfig.ConVars.
---@param name string
---@return ConVar|nil
function FpbConfig.GetConVar(name)
    local convar = GetConVar(name)
    if convar then return convar end

    local definition = FpbConfig.ConVars[name]
    if not definition then
        error("FpbConfig.GetConVar: no definition for '" .. tostring(name) .. "'", 2)
    end

    return CreateClientConVar(
        name,
        definition.default,
        definition.save,
        definition.userinfo == true,
        definition.help,
        definition.min,
        definition.max
    )
end

---@return FpbConfig
function FpbConfig.new()
    return setmetatable({
        -- A generous fixed render box keeps the clientside prop from being culled
        -- while its bone matrices are placed independently of its entity origin.
        Body = {
            RenderBoundsMin = Vector(-1024, -1024, -1024),
            RenderBoundsMax = Vector(1024, 1024, 1024),
        },
        Camera = {
            EyeAttachment = "eyes",
        },
    }, FpbConfig)
end

return FpbConfig
