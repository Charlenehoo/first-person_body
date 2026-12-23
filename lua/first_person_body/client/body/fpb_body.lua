---@class FpbBody
---@field _config FpbBodyConfig
---@field _entity Entity|nil
---@field _model string|nil
---@field _callbackId integer|nil
---@field _parkPosition Vector|nil
---@field _handBoneSet FpbHandBoneSet
local FpbBody = {}
FpbBody.__index = FpbBody

local PARK_DISTANCE = 32

---@param config FpbBodyConfig
---@param handBoneSet FpbHandBoneSet
---@return FpbBody
function FpbBody.new(config, handBoneSet)
    return setmetatable({
        _config = config,
        _entity = nil,
        _model = nil,
        _callbackId = nil,
        _parkPosition = nil,
        _handBoneSet = handBoneSet,
    }, FpbBody)
end

---@param body Entity
---@param boneCount integer
function FpbBody:_BuildBonePositions(body, boneCount)
    local ply = body:GetParent()
    if not IsValid(ply) then return end

    -- The body is rebuilt with the player's model, so a bone index refers to
    -- the same bone on both entities. No name remap or cache is needed.
    if body:GetModel() ~= ply:GetModel() then return end

    ply:SetupBones()

    local hidePosition = self._parkPosition
    if not hidePosition then
        local eyeAngles = ply:EyeAngles()
        eyeAngles.p = 0
        hidePosition = ply:GetPos() + ply:GetViewOffset() - eyeAngles:Forward() * PARK_DISTANCE
    end
    local handBones = self._handBoneSet:GetBoneSet(body)

    local playerBoneCount = ply:GetBoneCount()
    local count = math.min(boneCount, playerBoneCount)

    for i = 0, count - 1 do
        local bodyMatrix = body:GetBoneMatrix(i)
        local playerMatrix = ply:GetBoneMatrix(i)

        if bodyMatrix and playerMatrix then
            if handBones and handBones[i] then
                bodyMatrix:SetTranslation(hidePosition)
            else
                bodyMatrix:SetTranslation(playerMatrix:GetTranslation())
                bodyMatrix:SetAngles(playerMatrix:GetAngles())
            end
            body:SetBoneMatrix(i, bodyMatrix)
        end
    end
end

function FpbBody:_Destroy()
    if IsValid(self._entity) then
        self._entity:Remove()
    end

    self._entity = nil
    self._model = nil
    self._callbackId = nil
    self._parkPosition = nil
end

---@param ply Player
---@param model string
---@return Entity|nil
function FpbBody:_Create(ply, model)
    local body = ents.CreateClientProp(model)
    if not IsValid(body) then return nil end

    body:SetModel(model)
    body:DestroyShadow()
    body:SetIK(false)
    body:PhysicsDestroy()
    body:SetParent(ply)
    body:SetRenderBounds(self._config.RenderBoundsMin, self._config.RenderBoundsMax)

    -- Clientside props report zero bones until SetupBones has run once.
    -- Attach the skeleton synchronization callback only after this initial setup.
    body:SetupBones()
    self._callbackId = body:AddCallback("BuildBonePositions", function(ent, boneCount)
        self:_BuildBonePositions(ent, boneCount)
    end)

    return body
end

---@param ply Player
---@return Entity|nil
function FpbBody:Ensure(ply)
    local model = ply:GetModel()

    if IsValid(self._entity)
        and self._model == model
        and self._entity:GetModel() == model
        and self._entity:GetParent() == ply then
        return self._entity
    end

    self:_Destroy()

    if not model or model == "" then return nil end

    self._entity = self:_Create(ply, model)
    self._model = self._entity and model or nil

    return self._entity
end

---@return Entity|nil
function FpbBody:Get()
    return IsValid(self._entity) and self._entity or nil
end

function FpbBody:Clear()
    self:_Destroy()
end

---@param origin Vector
---@param angles Angle
function FpbBody:SetTransform(origin, angles)
    local entity = self:Get()
    if not entity then return end

    entity:SetPos(origin)
    entity:SetAngles(Angle(0, angles.y, 0))

    -- Park the FpbBody's arm/hand bones behind the actual rendered camera, not
    -- behind the player's original eye position.
    self._parkPosition = origin - angles:Forward() * PARK_DISTANCE
end

return FpbBody
