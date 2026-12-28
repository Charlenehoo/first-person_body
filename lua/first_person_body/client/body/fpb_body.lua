---@class FpbBody
---@field _config FpbBodyConfig
---@field _entity Entity|nil
---@field _model string|nil
---@field _callbackId integer|nil
---@field _handBoneSet FpbHandBoneSet
---@field _viewState FpbViewState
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
---@field private _hiddenHeadBones table<integer, boolean>|nil
local FpbBody = {}
FpbBody.__index = FpbBody

local log = include("first_person_body/client/charlene_log.lua")

local FpbConfig = include("first_person_body/client/fpb_config.lua")
local debugAngularVelocityConVar = FpbConfig.GetConVar("fpb_debug_body_angular_velocity")

local HEAD_HIDE_BONE_NAME = "ValveBiped.Bip01_Neck1"

---@param ent Entity
---@param root integer
---@return table<integer, boolean>|nil
local function CollectBoneSubtree(ent, root)
    local boneCount = ent:GetBoneCount()
    if root < 0 or root >= boneCount then return nil end

    local children = {}
    for i = 0, boneCount - 1 do
        local parent = ent:GetBoneParent(i)
        if type(parent) == "number" and parent >= 0 then
            local siblings = children[parent]
            if not siblings then
                siblings = {}
                children[parent] = siblings
            end
            siblings[#siblings + 1] = i
        end
    end

    local nodes = {}
    local stack = { root }
    while #stack > 0 do
        local node = table.remove(stack)
        if not nodes[node] then
            nodes[node] = true
            local siblings = children[node]
            if siblings then
                for _, child in ipairs(siblings) do
                    stack[#stack + 1] = child
                end
            end
        end
    end
    return nodes
end

---@param config FpbBodyConfig
---@param handBoneSet FpbHandBoneSet
---@param viewState FpbViewState
---@return FpbBody
function FpbBody.new(config, handBoneSet, viewState)
    return setmetatable({
        _config = config,
        _entity = nil,
        _model = nil,
        _callbackId = nil,
        _handBoneSet = handBoneSet,
        _viewState = viewState,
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
        _hiddenHeadBones = nil,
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

--- Selects the fixed `ValveBiped.Bip01_Neck1` subtree as the Body head hide
--- set. These bones keep syncing the Player's current pose and are written
--- with zero scale in _BuildBonePositions.
function FpbBody:SetHiddenHeadBone()
    local body = self:Get()
    if not body then
        self._hiddenHeadBones = nil
        return
    end

    if self._hiddenHeadBones ~= nil then return end

    local root = body:LookupBone(HEAD_HIDE_BONE_NAME)
    if type(root) ~= "number" or root < 0 then return end
    local headBones = CollectBoneSubtree(body, root)
    if not headBones then return end

    self._hiddenHeadBones = headBones

    log.Info(string.format(
        "[FPB][HeadDebug] hide head: bodyModel=%s headHideRoot=%d(%s) hidden=%d",
        tostring(body:GetModel()),
        root,
        tostring(body:GetBoneName(root)),
        table.Count(headBones)
    ))
end

--- Returns true when `bone` is part of the currently applied Body hide set
--- (the union of all shrink rules). Both `ent` and `bone` are resolved by name,
--- so callers can pass either the Player or the FpbBody.
---@param ent Entity
---@param bone integer|string
---@return boolean
function FpbBody:IsBoneHidden(ent, bone)
    local body = self:Get()
    if not body then return false end

    local name = self._handBoneSet:ResolveBoneName(ent, bone)
    if not name then return false end

    for hiddenIndex in pairs(self._manipulatedHandBones or {}) do
        if body:GetBoneName(hiddenIndex) == name then return true end
    end
    for hiddenIndex in pairs(self._hiddenHeadBones or {}) do
        if body:GetBoneName(hiddenIndex) == name then return true end
    end
    return false
end

--- Returns true when `bone` belongs to the model-static Body hide set for the
--- current Player/Body model, independent of active state, vehicles or whether
--- the Body entity currently exists.
---@param ent Entity
---@param bone integer|string
---@return boolean
function FpbBody:IsBoneHiddenStatic(ent, bone)
    local ply = LocalPlayer()
    if not IsValid(ply) then return false end

    local name = self._handBoneSet:ResolveBoneName(ent, bone)
    if not name then return false end

    local handBones = self._handBoneSet:GetHiddenBoneSet(ply)
    if handBones then
        for hiddenIndex in pairs(handBones) do
            if ply:GetBoneName(hiddenIndex) == name then return true end
        end
    end

    local root = ply:LookupBone(HEAD_HIDE_BONE_NAME)
    if type(root) ~= "number" or root < 0 then return false end
    local headBones = CollectBoneSubtree(ply, root)
    if headBones then
        for hiddenIndex in pairs(headBones) do
            if ply:GetBoneName(hiddenIndex) == name then return true end
        end
    end

    return false
end

--- Some exported player models contain merge-only helper bones that still
--- return a matrix from GetBoneMatrix but are rejected by SetBoneMatrix.
--- Only bones that participate in rendering/attachment are copied.
---@param ent Entity
---@param bone integer
---@return boolean
local function IsBoneCopyable(ent, bone)
    if not ent:BoneHasFlag(bone, BONE_USED_BY_ANYTHING) then return false end

    return ent:BoneHasFlag(bone, BONE_USED_BY_HITBOX)
        or ent:BoneHasFlag(bone, BONE_USED_BY_ATTACHMENT)
        or ent:BoneHasFlag(bone, BONE_USED_BY_VERTEX_MASK)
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
    local headBones = self._hiddenHeadBones
    if not updateIndices then
        -- Hands use a persistent NaN manipulation and are skipped. Head bones
        -- stay in this list: they need the Player's pose before zeroing scale.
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

    -- Head bones are copied from the Player's current pose and then written
    -- with zero scale, so their hidden state follows the Body's pose every pass.
    for _, i in ipairs(updateIndices) do
        local bodyBoneMatrix = IsBoneCopyable(body, i) and body:GetBoneMatrix(i)
        if bodyBoneMatrix then
            ply:CopyBoneMatrix(i, playerBoneMatrix)
            bodyBoneMatrix:SetTranslation(playerBoneMatrix:GetTranslation())
            bodyBoneMatrix:SetAngles(playerBoneMatrix:GetAngles())
            if headBones and headBones[i] then
                bodyBoneMatrix:SetScale(Vector(0, 0, 0))
            else
                bodyBoneMatrix:SetScale(Vector(1, 1, 1))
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
    self._syncBoneIndices = nil
    self._manipulatedHandBones = nil
    self._hiddenHeadBones = nil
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
    ---@cast body FpbRenderEntity

    body:SetModel(model)
    body:DestroyShadow()
    body:SetIK(false)
    body:PhysicsDestroy()
    body:SetParent(ply)
    body:SetRenderBounds(self._config.RenderBoundsMin, self._config.RenderBoundsMax)

    -- DestroyShadow does not affect flashlight/projected texture shadow maps.
    -- FpbBody is only the Player's visual duplicate and must not cast those
    -- shadows a second time. Also skip auxiliary camera views, where the local
    -- Player world model is drawn instead of FPB's first-person duplicates.
    body.RenderOverride = function(ent, flags)
        if flags and bit.band(flags, STUDIO_SHADOWDEPTHTEXTURE) ~= 0 then return end
        if self._viewState:ShouldSkipFirstPersonVisual(ply) then return end
        if flags then
            ent:DrawModel(flags)
        else
            ent:DrawModel()
        end
    end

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
