---@class BodyConfig
---@field RenderBoundsMin Vector
---@field RenderBoundsMax Vector

---@class CameraConfig
---@field EyeAttachment string

---@class FirstPersonBodyConfig
---@field Enabled boolean
---@field Body BodyConfig
---@field Camera CameraConfig
local Config = {}
Config.__index = Config

---@return FirstPersonBodyConfig
function Config.new()
    return setmetatable({
        Enabled = true,

        -- A generous fixed render box keeps the clientside prop from being culled
        -- while its bone matrices are placed independently of its entity origin.
        Body = {
            RenderBoundsMin = Vector(-1024, -1024, -1024),
            RenderBoundsMax = Vector(1024, 1024, 1024),
        },
        Camera = {
            EyeAttachment = "eyes",
        },
    }, Config)
end

return Config
