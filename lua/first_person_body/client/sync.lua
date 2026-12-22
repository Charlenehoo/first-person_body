---@class Sync
---@field _config FirstPersonBodyConfig
local Sync = {}
Sync.__index = Sync

---@param config FirstPersonBodyConfig
---@return Sync
function Sync.new(config)
    return setmetatable({
        _config = config,
    }, Sync)
end

---@param ply Player
---@param body Entity
---@param origin Vector
---@param angles Angle
function Sync:Apply(ply, body, origin, angles)
    body:SetParent(ply)

    local position = origin
        + angles:Forward() * self._config.ViewForwardOffset
        + angles:Up() * self._config.ViewUpOffset

    body:SetPos(position)
    body:SetAngles(Angle(0, angles.y, 0))
end

return Sync
