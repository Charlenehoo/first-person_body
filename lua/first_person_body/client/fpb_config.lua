---@class FpbBodyConfig
---@field RenderBoundsMin Vector
---@field RenderBoundsMax Vector

---@class FpbCameraConfig
---@field EyeAttachment string

---@class FpbConfig
---@field Enabled boolean
---@field Body FpbBodyConfig
---@field Camera FpbCameraConfig
local FpbConfig = {}
FpbConfig.__index = FpbConfig

---@return FpbConfig
function FpbConfig.new()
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
    }, FpbConfig)
end

return FpbConfig
