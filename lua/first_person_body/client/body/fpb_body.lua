---@class FpbBody
---@field _config FpbBodyConfig
---@field _entity Entity|nil
---@field _model string|nil
---@field _callbackId integer|nil
---@field _parkPosition Vector|nil
---@field _handBoneSet FpbHandBoneSet
---@field private _lastTransformAngles Angle|nil
---@field private _lastTransformFrame number|nil
---@field private _lastTransformTime number|nil
---@field private _angularVelocityYaw number
---@field private _angularVelocityPitch number
---@field private _angularVelocityRoll number
---@field private _angularVelocityDirection number
---@field private _playerBoneMatrix VMatrix
local FpbBody = {}
FpbBody.__index = FpbBody

local PARK_DISTANCE = 32

local debugAngularVelocityConVar = GetConVar("fpb_debug_body_angular_velocity") or CreateClientConVar(
    "fpb_debug_body_angular_velocity",
    "0",
    false,
    false,
    "Debug: log FpbBody view angular velocity once per frame",
    0,
    1
)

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
        _lastTransformAngles = nil,
        _lastTransformFrame = nil,
        _lastTransformTime = nil,
        _angularVelocityYaw = 0,
        _angularVelocityPitch = 0,
        _angularVelocityRoll = 0,
        _angularVelocityDirection = 0,
        _playerBoneMatrix = Matrix(),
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

    local playerBoneMatrix = self._playerBoneMatrix

    for i = 0, count - 1 do
        local bodyBoneMatrix = body:GetBoneMatrix(i)
        if bodyBoneMatrix then
            if handBones and handBones[i] then
                bodyBoneMatrix:SetTranslation(hidePosition)
            else
                ply:CopyBoneMatrix(i, playerBoneMatrix)
                bodyBoneMatrix:SetTranslation(playerBoneMatrix:GetTranslation())
                bodyBoneMatrix:SetAngles(playerBoneMatrix:GetAngles())
            end
            body:SetBoneMatrix(i, bodyBoneMatrix)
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
    self._lastTransformAngles = nil
    self._lastTransformFrame = nil
    self._lastTransformTime = nil
    self._angularVelocityYaw = 0
    self._angularVelocityPitch = 0
    self._angularVelocityRoll = 0
    self._angularVelocityDirection = 0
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

--- Samples the rendered view rotation once per frame and stores angular
--- velocities in degrees per second. This is diagnostic data for future Body
--- compensation; it does not alter the view or the body pose.
---@param angles Angle
function FpbBody:_UpdateAngularVelocity(angles)
    local frame = FrameNumber()
    if frame == self._lastTransformFrame then return end

    local now = RealTime()
    local previousAngles = self._lastTransformAngles
    local previousTime = self._lastTransformTime

    self._lastTransformFrame = frame
    self._lastTransformAngles = Angle(angles)
    self._lastTransformTime = now

    if not previousAngles or not previousTime then
        self._angularVelocityYaw = 0
        self._angularVelocityPitch = 0
        self._angularVelocityRoll = 0
        self._angularVelocityDirection = 0
        return
    end

    local dt = now - previousTime
    if dt <= 0 then return end

    local yawDelta = math.AngleDifference(angles.y, previousAngles.y)
    local pitchDelta = math.AngleDifference(angles.p, previousAngles.p)
    local rollDelta = math.AngleDifference(angles.r, previousAngles.r)
    local directionDelta = math.deg(math.acos(math.Clamp(
        previousAngles:Forward():Dot(angles:Forward()),
        -1,
        1
    )))

    self._angularVelocityYaw = yawDelta / dt
    self._angularVelocityPitch = pitchDelta / dt
    self._angularVelocityRoll = rollDelta / dt
    self._angularVelocityDirection = directionDelta / dt

    if debugAngularVelocityConVar:GetBool() then
        print(string.format(
            "[FPB][angvel] frame=%d dt=%.2fms dirDelta=%.3f dirVel=%.1f deg/s (%.2f deg/15ms) yawVel=%.1f pitchVel=%.1f rollVel=%.1f deg/s",
            frame,
            dt * 1000,
            directionDelta,
            self._angularVelocityDirection,
            self._angularVelocityDirection * 0.015,
            self._angularVelocityYaw,
            self._angularVelocityPitch,
            self._angularVelocityRoll
        ))
    end
end

---@param origin Vector
---@param angles Angle
function FpbBody:SetTransform(origin, angles)
    local entity = self:Get()
    if not entity then return end

    self:_UpdateAngularVelocity(angles)

    entity:SetPos(origin)
    entity:SetAngles(Angle(0, angles.y, 0))

    -- Park the FpbBody's arm/hand bones behind the actual rendered camera, not
    -- behind the player's original eye position.
    self._parkPosition = origin - angles:Forward() * PARK_DISTANCE
end

return FpbBody
