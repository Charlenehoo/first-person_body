---@class Pose
---@field _config FirstPersonBodyConfig
---@field _bones Bones
local Pose = {}
Pose.__index = Pose

---@param config FirstPersonBodyConfig
---@param bones Bones
---@return Pose
function Pose.new(config, bones)
    return setmetatable({
        _config = config,
        _bones = bones,
    }, Pose)
end

---@param ply Player
---@return Vector
function Pose:GetForward(ply)
    local eyeAngles = ply:EyeAngles()
    eyeAngles.p = 0

    local forward = eyeAngles:Forward() * self._config.ForwardDistance
    if self._config.SideOffset ~= 0 then
        forward = forward - eyeAngles:Right() * self._config.SideOffset
    end

    return forward
end

---@param body Entity
---@param boneCount integer
function Pose:BuildBonePositions(body, boneCount)
    local ply = LocalPlayer()
    if not IsValid(ply) then return end

    -- The player's matrices must be up to date before they are copied.
    -- This is not called on the body, so the body callback cannot recurse.
    ply:SetupBones()

    local boneMap = self._bones:GetMap(body, ply)
    if not boneMap then return end

    local forward = self:GetForward(ply)

    for i = 0, boneCount - 1 do
        local playerBone = boneMap[i]
        if playerBone then
            local bodyMatrix = body:GetBoneMatrix(i)
            local playerMatrix = ply:GetBoneMatrix(playerBone)

            if bodyMatrix and playerMatrix then
                local translation = playerMatrix:GetTranslation()
                translation:Sub(forward)

                bodyMatrix:SetTranslation(translation)
                bodyMatrix:SetAngles(playerMatrix:GetAngles())
                body:SetBoneMatrix(i, bodyMatrix)
            end
        end
    end
end

---@param body Entity
function Pose:Attach(body)
    body.FirstPersonBodyCallback = body:AddCallback("BuildBonePositions", function(ent, boneCount)
        self:BuildBonePositions(ent, boneCount)
    end)
end

return Pose
