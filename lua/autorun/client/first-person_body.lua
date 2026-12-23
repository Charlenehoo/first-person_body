if not CLIENT then return end

local HOOK_PREFIX = "FirstPersonBody."
local HAND_BONE_VISIBILITY_EVENT = "FirstPersonBody.HandBoneVisibilityChanged"
local FIRST_PERSON_ACTIVE_EVENT = "FirstPersonBody.FirstPersonActiveChanged"

-- Composition root: the only place that knows both the Body and Camera submodules.
-- Lua refresh leaves the previous application instance and its clientside body alive.
local previous = _G.FirstPersonBody
if previous and previous.Shutdown then
    previous:Shutdown()
end

local FpbConfigClass = include("first_person_body/client/fpb_config.lua")
local FpbHandBoneSetClass = include("first_person_body/client/body/fpb_hand_bones.lua")
local FpbBodyClass = include("first_person_body/client/body/fpb_body.lua")
local FpbHandsClass = include("first_person_body/client/hands/fpb_hands.lua")
local FpbCameraOriginClass = include("first_person_body/client/camera/fpb_camera_origin.lua")
local FpbCalcViewClass = include("first_person_body/client/camera/fpb_calc_view.lua")
local FpbViewModelViewClass = include("first_person_body/client/camera/fpb_view_model_view.lua")
local FpbFovSyncClass = include("first_person_body/client/camera/fpb_fov_sync.lua")
local FpbAimCompensationClass = include("first_person_body/client/camera/fpb_aim_compensation.lua")
local FpbViewStateClass = include("first_person_body/client/camera/fpb_view_state.lua")

---@class FirstPersonBody
---@field Config FpbConfig
---@field private _handBoneSet FpbHandBoneSet
---@field private _body FpbBody
---@field private _hands FpbHands
---@field private _calcView FpbCalcView
---@field private _viewModelView FpbViewModelView
---@field private _fovSync FpbFovSync
---@field private _aimCompensation FpbAimCompensation
---@field private _viewState FpbViewState
---@field private _handBonesHidden boolean|nil
---@field private _firstPersonActive boolean|nil
local App = {}
App.__index = App

---@return FirstPersonBody
function App.new()
    local config = FpbConfigClass.new()
    local viewState = FpbViewStateClass.new()
    local handBoneSet = FpbHandBoneSetClass.new()
    local eyeOrigin = FpbCameraOriginClass.new(config.Camera)
    local aimCompensation = FpbAimCompensationClass.new(viewState)

    return setmetatable({
        Config = config,
        _handBoneSet = handBoneSet,
        _body = FpbBodyClass.new(config.Body, handBoneSet),
        _hands = FpbHandsClass.new(),
        _calcView = FpbCalcViewClass.new(eyeOrigin, aimCompensation, viewState),
        _viewModelView = FpbViewModelViewClass.new(eyeOrigin, viewState),
        _fovSync = FpbFovSyncClass.new(viewState),
        _aimCompensation = aimCompensation,
        _viewState = viewState,
        _handBonesHidden = nil,
        _firstPersonActive = nil,
    }, App)
end

---@class FpbHandBoneVisibilityChange
---@field player Player Local player whose hand representation changed.
---@field hidden boolean New state of the Body's hand/arm bone visibility.
---@field previousHidden boolean Previous state of the Body's hand/arm bone visibility.
---@field body Entity|nil Current FpbBody entity.
---@field hands Entity|nil Active FpbHands entity in the new state, if any.
---@field previousHands Entity|nil Previous FpbHands entity; still valid during the callback on vehicle entry.
---@field source Entity|nil Entity whose hand wounds should be remapped away from.
---@field target Entity|nil Entity that now owns the visible hand representation.

---@class FpbFirstPersonActiveChange
---@field player Player|nil Local player for the state transition.
---@field active boolean New first-person active state.
---@field previousActive boolean Previous first-person active state.
---@field body Entity|nil New FpbBody when active; nil on deactivation.
---@field hands Entity|nil New FpbHands when active; nil on deactivation.
---@field previousBody Entity|nil Old FpbBody, still valid during the callback.
---@field previousHands Entity|nil Old FpbHands, still valid during the callback.
---@field target Entity|nil Primary new target: player on deactivation, Body on activation.

--- Returns true when the local player should render and control the
--- first-person Body/Hands. Death, observer mode, ragdolls and third-person
--- views all suppress the first-person additions.
---@param ply Player|nil
---@return boolean
function App:IsFirstPersonActive(ply)
    if not self.Config.Enabled then return false end
    if not IsValid(ply) then return false end
    if not ply:Alive() then return false end
    if ply:ShouldDrawLocalPlayer() then return false end

    if ply.GetObserverMode then
        local observerMode = ply:GetObserverMode()
        if observerMode ~= nil and observerMode ~= 0 then return false end
    end

    if ply.GetRagdollEntity and IsValid(ply:GetRagdollEntity()) then
        return false
    end

    return true
end

--- Handles first-person activity transitions and vehicle-driven hand-bone
--- visibility changes. Deactivation emits FirstPersonBody.FirstPersonActiveChanged
--- before old Body/Hands are cleared; activation prepares new Body/Hands before
--- emitting. Vehicle hand visibility changes emit
--- FirstPersonBody.HandBoneVisibilityChanged with the same "old entities remain
--- valid during the callback" guarantee.
---@param ply Player|nil
function App:UpdateRepresentation(ply)
    if not IsValid(ply) then
        self._firstPersonActive = nil
        self._handBonesHidden = nil
        return
    end

    local active = self:IsFirstPersonActive(ply)
    local previousActive = self._firstPersonActive
    self._firstPersonActive = active

    if not active then
        self._handBonesHidden = nil

        if previousActive == true then
            local previousBody = self._body:Get()
            local previousHands = self._hands:Get()
            if IsValid(previousBody) then previousBody:SetNoDraw(true) end
            if IsValid(previousHands) then previousHands:SetNoDraw(true) end

            hook.Run(FIRST_PERSON_ACTIVE_EVENT, ply, {
                player = ply,
                active = false,
                previousActive = true,
                body = nil,
                hands = nil,
                previousBody = previousBody,
                previousHands = previousHands,
                target = ply,
            })
        end

        -- Deactivation cleanup happens only after the event callback returns.
        self._body:Clear()
        self._hands:Clear()
        return
    end

    if previousActive ~= true then
        -- Activation: prepare the new Body/Hands before notifying consumers.
        self._handBonesHidden = nil
        local hidden = not ply:InVehicle()
        self._body:SetHideHandBones(hidden)
        self._handBonesHidden = hidden

        local body = self._body:Ensure(ply)
        local hands = nil
        if hidden then
            hands = self._hands:Ensure(ply)
        else
            self._hands:Clear()
        end

        if previousActive ~= nil then
            hook.Run(FIRST_PERSON_ACTIVE_EVENT, ply, {
                player = ply,
                active = true,
                previousActive = false,
                body = body,
                hands = hands,
                previousBody = nil,
                previousHands = nil,
                target = body,
            })
        end
        return
    end

    local hidden = not ply:InVehicle()
    local previousHidden = self._handBonesHidden
    self._handBonesHidden = hidden

    if previousHidden == nil or previousHidden == hidden then
        self._body:SetHideHandBones(hidden)
        return
    end

    local body = self._body:Get()

    if hidden then
        -- Leaving a vehicle: recreate FpbHands first so the event target exists.
        local hands = self._hands:Ensure(ply)
        self._body:SetHideHandBones(true)
        hook.Run(HAND_BONE_VISIBILITY_EVENT, ply, {
            player = ply,
            hidden = true,
            previousHidden = false,
            body = body,
            hands = hands,
            previousHands = nil,
            source = body,
            target = hands,
        })
        return
    end

    -- Entering a vehicle: Body arms become visible; keep the old FpbHands alive
    -- during the callback so consumers can move wounds off it before Clear().
    local previousHands = self._hands:Get()
    self._body:SetHideHandBones(false)
    hook.Run(HAND_BONE_VISIBILITY_EVENT, ply, {
        player = ply,
        hidden = false,
        previousHidden = true,
        body = body,
        hands = nil,
        previousHands = previousHands,
        source = previousHands,
        target = body,
    })
    self._hands:Clear()
end

---@return Entity|nil
function App:GetBody()
    return self._body:Get()
end

---@return Entity|nil
function App:GetHands()
    return self._hands:Get()
end

--- Returns true when `bone` belongs to the currently active first-person hand
--- representation on `ent`'s own model skeleton. The static boundary is defined
--- by FpbHandBoneSet's SSOT root names plus the full subtree of every resolved
--- root, but this public query only returns true while FpbHands is active
--- (first-person alive, not in a vehicle, and the clientside Hands prop exists).
---
--- `bone` may be a bone index or a bone name (resolved via ent:LookupBone).
--- Invalid entities, entities without a model, non-integer/out-of-range bone
--- indexes and missing bone names return false without raising an error.
---
--- This is the query external handlers (for example PhysBlood) should use to
--- decide whether a hit bone maps to FpbHands or to FpbBody. It works for
--- Player, Body, or any other bone-bearing entity, uses that entity's own model
--- skeleton, and does not modify `ent`. It does not read the engine hands entity.
---
--- Example:
--- ```lua
--- local isHand = FirstPersonBody:IsHandBone(LocalPlayer(), "ValveBiped.Bip01_L_Hand")
--- ```
---@param ent Entity Any valid entity with a skeleton (usually LocalPlayer()).
---@param bone integer|string Bone index, or a bone name resolved on `ent`.
---@return boolean
function App:IsHandBone(ent, bone)
    local ply = LocalPlayer()
    if not self:IsFirstPersonActive(ply) then return false end
    if ply:InVehicle() then return false end
    if not self._hands:Get() then return false end
    return self._handBoneSet:IsHandBone(ent, bone)
end

--- Returns true when `bone` belongs to the static FPB arm/hand boundary on
--- `ent`'s own model skeleton, regardless of first-person active state, vehicle
--- state, Config.Enabled, or whether Body/Hands entities exist.
---
--- Use this when recording/filtering impacts on the Body model and a later
--- representation switch may occur. Use IsHandBone for "currently map to
--- FpbHands vs FpbBody" decisions. Invalid inputs return false and the query
--- never exposes the internal cache table.
---
--- Example:
--- ```lua
--- local isHand = FirstPersonBody:IsHandBoneStatic(LocalPlayer(), "ValveBiped.Bip01_L_Hand")
--- ```
---@param ent Entity Any valid entity with a skeleton (usually LocalPlayer()).
---@param bone integer|string Bone index, or a bone name resolved on `ent`.
---@return boolean
function App:IsHandBoneStatic(ent, bone)
    return self._handBoneSet:IsHandBone(ent, bone)
end

function App:ClearBody()
    self._body:Clear()
end

function App:ClearHands()
    self._hands:Clear()
end

function App:EnsureBody()
    local ply = LocalPlayer()
    if not IsValid(ply) then
        self._firstPersonActive = nil
        self._handBonesHidden = nil
        self._body:Clear()
        return
    end

    self:UpdateRepresentation(ply)

    if not self:IsFirstPersonActive(ply) then
        self._body:Clear()
        return
    end

    self._body:Ensure(ply)
end

function App:EnsureHands()
    local ply = LocalPlayer()
    if not IsValid(ply) then
        self._firstPersonActive = nil
        self._handBonesHidden = nil
        self._hands:Clear()
        return
    end

    self:UpdateRepresentation(ply)

    if not self:IsFirstPersonActive(ply) or ply:InVehicle() then
        self._hands:Clear()
        return
    end

    self._hands:Ensure(ply)
end

---@param origin Vector
---@param angles Angle
function App:SyncBody(origin, angles)
    local ply = LocalPlayer()

    if not self:IsFirstPersonActive(ply) then
        local body = self._body:Get()
        if IsValid(body) then
            body:SetNoDraw(true)
        end
        return
    end

    local body = self._body:Get()
    if IsValid(body) then
        body:SetNoDraw(false)
    end
    self._body:SetTransform(origin, angles)
end

function App:SyncHands()
    local ply = LocalPlayer()
    if not self:IsFirstPersonActive(ply) or ply:InVehicle() then
        local hands = self._hands:Get()
        if IsValid(hands) then
            hands:SetNoDraw(true)
        end
        return
    end

    local hands = self._hands:Get()
    if IsValid(hands) then
        hands:SetNoDraw(false)
    end

    self._hands:SetTransformFromSource(ply)
end

---@param ply Player
---@param origin Vector
---@param angles Angle
---@param fov number
---@param znear number
---@param zfar number
---@return CamData|nil
function App:CalcView(ply, origin, angles, fov, znear, zfar)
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
function App:CalcViewModelView(wep, vm, oldEyePos, oldEyeAng, eyePos, eyeAng)
    if not self:IsFirstPersonActive(LocalPlayer()) then return nil end
    return self._viewModelView:Calculate(wep, vm, oldEyePos, oldEyeAng, eyePos, eyeAng)
end

---@param cmd CUserCmd
function App:CreateMove(cmd)
    local ply = LocalPlayer()
    local active = self:IsFirstPersonActive(ply)
    self._fovSync:SyncActiveWeapon(ply, active)

    if not active then
        self._aimCompensation:Reset()
        return
    end

    self._aimCompensation:OnCreateMove(cmd)
end

function App:Shutdown()
    hook.Remove("Think", HOOK_PREFIX .. "EnsureBody")
    hook.Remove("Think", HOOK_PREFIX .. "EnsureHands")
    hook.Remove("RenderScene", HOOK_PREFIX .. "SyncBody")
    hook.Remove("RenderScene", HOOK_PREFIX .. "SyncHands")
    hook.Remove("CalcView", HOOK_PREFIX .. "CalcView")
    hook.Remove("CalcViewModelView", HOOK_PREFIX .. "CalcViewModelView")
    hook.Remove("CreateMove", HOOK_PREFIX .. "CreateMove")
    self._body:Clear()
    self._hands:Clear()
    self._fovSync:Stop()
    self._aimCompensation:Reset()

    if _G.FirstPersonBody == self then
        _G.FirstPersonBody = nil
    end
end

local app = App.new()
_G.FirstPersonBody = app
app._fovSync:Start()

hook.Add("Think", HOOK_PREFIX .. "EnsureBody", function()
    app:EnsureBody()
end)

hook.Add("Think", HOOK_PREFIX .. "EnsureHands", function()
    app:EnsureHands()
end)

hook.Add("RenderScene", HOOK_PREFIX .. "SyncBody", function(origin, angles)
    app:SyncBody(origin, angles)
end)

hook.Add("RenderScene", HOOK_PREFIX .. "SyncHands", function()
    app:SyncHands()
end)

hook.Add("CalcView", HOOK_PREFIX .. "CalcView", function(ply, origin, angles, fov, znear, zfar)
    return app:CalcView(ply, origin, angles, fov, znear, zfar)
end)

hook.Add("CalcViewModelView", HOOK_PREFIX .. "CalcViewModelView", function(wep, vm, oldEyePos, oldEyeAng, eyePos, eyeAng)
    return app:CalcViewModelView(wep, vm, oldEyePos, oldEyeAng, eyePos, eyeAng)
end)

hook.Add("CreateMove", HOOK_PREFIX .. "CreateMove", function(cmd)
    app:CreateMove(cmd)
end)
