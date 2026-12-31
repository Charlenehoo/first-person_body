local FpbConfigClass = include("first_person_body/client/fpb_config.lua")
local FpbHandBoneSetClass = include("first_person_body/client/body/fpb_hand_bones.lua")
local FpbBodyClass = include("first_person_body/client/body/fpb_body.lua")
local FpbHandsClass = include("first_person_body/client/hands/fpb_hands.lua")
local FpbCameraOriginClass = include("first_person_body/client/camera/fpb_camera_origin.lua")
local FpbCalcViewClass = include("first_person_body/client/camera/fpb_calc_view.lua")
local FpbViewModelViewClass = include("first_person_body/client/camera/fpb_view_model_view.lua")
local FpbFovSyncClass = include("first_person_body/client/camera/fpb_fov_sync.lua")
local FpbAimCompensationClass = include("first_person_body/client/camera/fpb_aim_compensation.lua")
local FpbRawViewPreprocessorClass = include("first_person_body/client/camera/fpb_raw_view_preprocessor.lua")
local FpbViewStateClass = include("first_person_body/client/camera/fpb_view_state.lua")
local FpbRepresentationClass = include("first_person_body/client/fpb_representation.lua")

local hideNativeHandsConVar = FpbConfigClass.GetConVar("fpb_hide_native_hands")

---@class FirstPersonBody
---@field private _handBoneSet FpbHandBoneSet
---@field private _body FpbBody
---@field private _hands FpbHands
---@field private _calcView FpbCalcView
---@field private _viewModelView FpbViewModelView
---@field private _fovSync FpbFovSync
---@field private _aimCompensation FpbAimCompensation
---@field private _rawViewPreprocessor FpbRawViewPreprocessor
---@field private _viewState FpbViewState
---@field private _representation FpbRepresentation
local App = {}
App.__index = App

---@return FirstPersonBody
function App.new()
    local config = FpbConfigClass.new()
    local viewState = FpbViewStateClass.new()
    local handBoneSet = FpbHandBoneSetClass.new()
    local eyeOrigin = FpbCameraOriginClass.new(config.Camera)
    local aimCompensation = FpbAimCompensationClass.new(viewState)
    local rawViewPreprocessor = FpbRawViewPreprocessorClass.new()
    local body = FpbBodyClass.new(config.Body, handBoneSet, viewState)
    local hands = FpbHandsClass.new(viewState)

    return setmetatable({
        _handBoneSet = handBoneSet,
        _body = body,
        _hands = hands,
        _calcView = FpbCalcViewClass.new(eyeOrigin, aimCompensation, viewState),
        _viewModelView = FpbViewModelViewClass.new(eyeOrigin, viewState),
        _fovSync = FpbFovSyncClass.new(viewState),
        _aimCompensation = aimCompensation,
        _rawViewPreprocessor = rawViewPreprocessor,
        _viewState = viewState,
        _representation = FpbRepresentationClass.new(body, hands, handBoneSet),
    }, App)
end

---@return Entity|nil
function App:GetBody()
    return self._body:Get()
end

---@return Entity|nil
function App:GetHands()
    return self._hands:Get()
end

---@param ply Player|nil
---@return boolean
function App:IsFirstPersonActive(ply)
    return self._representation:IsFirstPersonActive(ply)
end

--- Whether GMod's native hands draw should be skipped for this player. Only
--- the default hands render call is suppressed; the gmod_hands entity remains
--- alive, keeps receiving viewmodel updates and remains the pose source for
--- FpbHands. PostDrawPlayerHands still runs, so GCAL/FPB late refreshes and
--- other post-hands consumers are preserved.
---@param hands Entity|nil
---@param ply Player|nil
---@return boolean
function App:ShouldHideNativeHands(hands, ply)
    if not hideNativeHandsConVar:GetBool() then return false end
    if not ply or ply ~= LocalPlayer() then return false end
    if not self:IsFirstPersonActive(ply) or ply:InVehicle() then return false end

    local fpbHands = self._hands:Get()
    if not fpbHands or not hands or not hands:IsValid() then return false end

    local source = self._hands:GetSource(ply)
    if not source or source ~= hands then return false end

    return fpbHands:GetModel() == hands:GetModel()
end

--- Returns the full hand/body mapping record, including an invalid result and
--- its reason, for diagnostics. Normal queries use the IsHandBoneMappable* APIs.
---@param bodyEnt Entity
---@return FpbHandBoneMapping|nil
function App:_GetMappingInfo(bodyEnt)
    return self._handBoneSet:GetMappingInfo(bodyEnt)
end

---@param handBoneSet FpbHandBoneSet
---@return FpbHandBoneMapping|nil
local function GetLocalHandMapping(handBoneSet)
    local ply = LocalPlayer()
    if not IsValid(ply) then return nil end
    return handBoneSet:GetMapping(ply)
end

--- Returns true when `bone` is in the static same-name hand intersection:
--- BodySubtree ∩ HandsSubtree. This is the only set promised to be switchable
--- between Body and FpbHands and remappable by bone name.
---@param ent Entity Any valid entity with a skeleton (usually LocalPlayer()).
---@param bone integer|string Bone index, or a bone name resolved on `ent`.
---@return boolean
function App:IsHandBoneMappableStatic(ent, bone)
    local mapping = GetLocalHandMapping(self._handBoneSet)
    if not mapping then return false end
    return self._handBoneSet:IsNameInSet(ent, bone, mapping.mappableNames)
end

--- Returns true when `bone` can currently be remapped to FpbHands: first-person
--- is active, the player is not in a vehicle, FpbHands exists, and the bone is
--- in the static mappable intersection.
---@param ent Entity Any valid entity with a skeleton (usually LocalPlayer()).
---@param bone integer|string Bone index, or a bone name resolved on `ent`.
---@return boolean
function App:IsHandBoneMappable(ent, bone)
    local ply = LocalPlayer()
    if not self:IsFirstPersonActive(ply) then return false end
    if ply:InVehicle() then return false end
    if not self._hands:Get() then return false end
    return self:IsHandBoneMappableStatic(ent, bone)
end

--- True iff this bone is currently hidden/shrunk on the FpbBody. Includes all
--- hide reasons: hands, head, and any future Body hide rules.
---@param ent Entity Player or FpbBody
---@param bone integer|string
---@return boolean
function App:IsBodyBoneHidden(ent, bone)
    return self._body:IsBoneHidden(ent, bone)
end

--- Model-static "would be hidden on Body when FPB applies its hide rules" for
--- the current Player/Body model, independent of active/vehicle/Body existence.
---@param ent Entity Player or FpbBody
---@param bone integer|string
---@return boolean
function App:IsBodyBoneHiddenStatic(ent, bone)
    local ply = LocalPlayer()
    if not IsValid(ply) then return false end
    return self._body:IsBoneHiddenStatic(ent, bone)
end

function App:_EnsureBody()
    self._representation:EnsureBody()
end

function App:_EnsureHands()
    self._representation:EnsureHands()
end

---@param origin Vector
---@param angles Angle
function App:_SyncBody(origin, angles)
    self._representation:SyncBody(origin, angles)
end

function App:_SyncHands()
    self._representation:SyncHands()
end

---@param hands Entity|nil
---@param vm Entity|nil
---@param ply Player|nil
---@param weapon Weapon|nil
---@param flags integer|nil
function App:_DrawHandsAfterPlayerHands(hands, vm, ply, weapon, flags)
    self._hands:DrawAfterPlayerHands(hands, vm, ply, weapon, flags)
end

---@param ply Player
---@param origin Vector
---@param angles Angle
---@param fov number
---@param znear number
---@param zfar number
---@return CamData|nil
function App:_CalcView(ply, origin, angles, fov, znear, zfar)
    if not self:IsFirstPersonActive(ply) then return nil end
    return self._calcView:Calculate(ply, origin, angles, fov, znear, zfar)
end

---@param wep Weapon
---@param vm Entity
---@param oldEyePos Vector
---@param oldEyeAng Angle
---@param eyePos Vector
---@param eyeAng Angle
---@return Vector|nil
---@return Angle|nil
function App:_CalcViewModelView(wep, vm, oldEyePos, oldEyeAng, eyePos, eyeAng)
    if not self:IsFirstPersonActive(LocalPlayer()) then return nil end
    return self._viewModelView:Calculate(wep, vm, oldEyePos, oldEyeAng, eyePos, eyeAng)
end

---@param cmd CUserCmd
function App:_CreateMove(cmd)
    local ply = LocalPlayer()
    local active = self:IsFirstPersonActive(ply)
    self._fovSync:SyncActiveWeapon(ply, active)

    if not active then
        self._aimCompensation:Reset()
        return
    end

    self._rawViewPreprocessor:Process(cmd, ply)
    self._aimCompensation:OnCreateMove(cmd)
end

function App:_Shutdown()
    self._body:Clear()
    self._hands:Clear()
    self._representation:SetOwnShadowActive(false)
    self._fovSync:Stop()
    self._aimCompensation:Reset()

    if _G.FirstPersonBody == self then
        _G.FirstPersonBody = nil
    end
end

function App:_StartFovSync()
    self._fovSync:Start()
end

return App
