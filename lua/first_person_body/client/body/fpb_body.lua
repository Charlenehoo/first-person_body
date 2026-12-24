---@class FpbBody
---@field _config FpbBodyConfig
---@field _entity Entity|nil
---@field _model string|nil
---@field _callbackId integer|nil
---@field _handBoneSet FpbHandBoneSet
---@field private _lastTransformAngles Angle|nil
---@field private _lastTransformFrame number|nil
---@field private _lastTransformTime number|nil
---@field private _angularVelocityYaw number
---@field private _angularVelocityPitch number
---@field private _angularVelocityRoll number
---@field private _angularVelocityDirection number
---@field private _playerBoneMatrix VMatrix
---@field private _syncBoneIndices integer[]|nil
---@field private _hideHandBones boolean
---@field private _manipulatedHandBones table<integer, boolean>|nil
local FpbBody = {}
FpbBody.__index = FpbBody

local log = include("first_person_body/client/charlene_log.lua")

local FpbConfig = include("first_person_body/client/fpb_config.lua")
local debugAngularVelocityConVar = FpbConfig.GetConVar("fpb_debug_body_angular_velocity")

---@param config FpbBodyConfig
---@param handBoneSet FpbHandBoneSet
---@return FpbBody
function FpbBody.new(config, handBoneSet)
    return setmetatable({
        _config = config,
        _entity = nil,
        _model = nil,
        _callbackId = nil,
        _handBoneSet = handBoneSet,
        _lastTransformAngles = nil,
        _lastTransformFrame = nil,
        _lastTransformTime = nil,
        _angularVelocityYaw = 0,
        _angularVelocityPitch = 0,
        _angularVelocityRoll = 0,
        _angularVelocityDirection = 0,
        _playerBoneMatrix = Matrix(),
        _syncBoneIndices = nil,
        _hideHandBones = true,
        _manipulatedHandBones = nil,
    }, FpbBody)
end

--- Applies the current hand visibility mode to the Body. The hidden set is
--- the closed Body arm subtree derived from the Hands skeleton; when Hands is
--- not active the whole Body arm region is restored and left visible.
---@param body Entity
function FpbBody:_ApplyHandBoneVisibility(body)
    local previous = self._manipulatedHandBones
    local previousCount = previous and table.Count(previous) or 0
    if previous then
        local normal = Vector(1, 1, 1)
        for bone in pairs(previous) do
            body:ManipulateBoneScale(bone, normal)
        end
        self._manipulatedHandBones = nil
    end

    if not self._hideHandBones then
        log.Info(string.format(
            "[FPB][HandsDebug] Body Apply: bodyModel=%s hide=false restored=%d",
            tostring(body:GetModel()),
            previousCount
        ))
        return
    end

    local handBones = self._handBoneSet:GetHiddenBoneSet(body)
    if not handBones then
        local info = self._handBoneSet:GetMappingInfo(body)
        log.Info(string.format(
            "[FPB][HandsDebug] Body Apply: bodyModel=%s hide=true mappingInvalid reason=%s handsModel=%s restored=%d",
            tostring(body:GetModel()),
            tostring(info and info.reason),
            tostring(self._handBoneSet:GetHandsModel()),
            previousCount
        ))
        return
    end

    local nan = 0 / 0
    local nanScale = Vector(nan, nan, nan)
    local applied = {}
    for bone in pairs(handBones) do
        body:ManipulateBoneScale(bone, nanScale)
        applied[bone] = true
    end
    self._manipulatedHandBones = applied
    log.Info(string.format(
        "[FPB][HandsDebug] Body Apply: bodyModel=%s hide=true handsModel=%s hidden=%d restored=%d",
        tostring(body:GetModel()),
        tostring(self._handBoneSet:GetHandsModel()),
        table.Count(applied),
        previousCount
    ))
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

    local count = math.min(boneCount, ply:GetBoneCount())
    local updateIndices = self._syncBoneIndices
    if not updateIndices then
        -- Compute the sync index list for the current mode. Hidden mode skips
        -- the derived Body arm subtree; visible mode includes every bone.
        updateIndices = {}
        local handBones = self._hideHandBones and self._handBoneSet:GetHiddenBoneSet(body) or nil
        for i = 0, count - 1 do
            if not (handBones and handBones[i]) then
                updateIndices[#updateIndices + 1] = i
            end
        end
        self._syncBoneIndices = updateIndices
    end

    local playerBoneMatrix = self._playerBoneMatrix

    for _, i in ipairs(updateIndices) do
        local bodyBoneMatrix = body:GetBoneMatrix(i)
        if bodyBoneMatrix then
            ply:CopyBoneMatrix(i, playerBoneMatrix)
            bodyBoneMatrix:SetTranslation(playerBoneMatrix:GetTranslation())
            bodyBoneMatrix:SetAngles(playerBoneMatrix:GetAngles())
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
    self._syncBoneIndices = nil
    self._manipulatedHandBones = nil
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
    -- Apply the current hand visibility mode before attaching the sync callback.
    body:SetupBones()
    self:_ApplyHandBoneVisibility(body)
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

    log.Info(string.format(
        "[FPB][HandsDebug] Body Ensure: recreate newModel=%s oldModel=%s oldValid=%s oldEntityModel=%s oldParentMatch=%s hide=%s",
        tostring(model),
        tostring(self._model),
        tostring(IsValid(self._entity)),
        tostring(IsValid(self._entity) and self._entity:GetModel() or nil),
        tostring(IsValid(self._entity) and self._entity:GetParent() == ply),
        tostring(self._hideHandBones)
    ))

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

--- Switches hand/arm visibility on the existing Body. Changing the mode
--- invalidates the cached sync index list so the next BuildBonePositions pass
--- either skips hand bones (hidden) or updates all bones (vehicle mode).
---@param hidden boolean
function FpbBody:SetHideHandBones(hidden)
    hidden = hidden == true
    if self._hideHandBones == hidden then return end

    self._hideHandBones = hidden
    self._syncBoneIndices = nil

    local body = self:Get()
    if body then
        self:_ApplyHandBoneVisibility(body)
    end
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
end

return FpbBody
