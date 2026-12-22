---@class FirstPersonBodyConfig
---@field Enabled boolean
---@field ForwardDistance number
---@field SideOffset number
---@field ViewForwardOffset number
---@field ViewUpOffset number
---@field EyeAttachment string
---@field RenderBoundsMin Vector
---@field RenderBoundsMax Vector
local Config = {}
Config.__index = Config

---@return FirstPersonBodyConfig
function Config.new()
    return setmetatable({
        Enabled = true,

        -- The same values as the reference First Person Body.
        -- Visible body bones are shifted by this camera-yaw-space vector so the
        -- camera does not sit exactly inside the copied player skeleton.
        ForwardDistance = 14,
        SideOffset = 0,

        -- A generous fixed render box keeps the clientside prop from being culled
        -- while its bone matrices are placed independently of its entity origin.
        ViewForwardOffset = 40,
        ViewUpOffset = 24,
        EyeAttachment = "eyes",
        RenderBoundsMin = Vector(-1024, -1024, -1024),
        RenderBoundsMax = Vector(1024, 1024, 1024),
    }, Config)
end

return Config
