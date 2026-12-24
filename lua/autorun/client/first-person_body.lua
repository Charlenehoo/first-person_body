if not CLIENT then return end

local HOOK_PREFIX = "FirstPersonBody."
local HAND_BONE_VISIBILITY_EVENT = "FirstPersonBody.HandBoneVisibilityChanged"
local FIRST_PERSON_ACTIVE_EVENT = "FirstPersonBody.FirstPersonActiveChanged"
local DISABLED_CONVAR_NAME = "fpb_disabled"
local DISABLED_CONVAR_CALLBACK = "FirstPersonBody.DisabledSwitch"

local FpbConfigClass = include("first_person_body/client/fpb_config.lua")
local disabledConVar = FpbConfigClass.GetConVar(DISABLED_CONVAR_NAME)

local log
local bodyShadowConVar
local ownShadowConVar

-- Composition root: the only place that knows both the Body and Camera submodules.
-- Lua refresh leaves the previous application instance and its clientside body alive.
local previous = _G.FirstPersonBody
if previous and previous.Shutdown then
    previous:Shutdown()
end

local FpbHandBoneSetClass
local FpbBodyClass
local FpbHandsClass
local FpbCameraOriginClass
local FpbCalcViewClass
local FpbViewModelViewClass
local FpbFovSyncClass
local FpbAimCompensationClass
local FpbRawViewPreprocessorClass
local FpbViewStateClass

--- Defers all runtime module includes (and their convars) while fpb_disabled is
--- on, so a disabled startup behaves like an uninstalled addon. Only
--- fpb_config.lua (pure definitions) and the fpb_disabled ConVar are loaded at
--- startup. Includes are also re-run when a Lua refresh reloads this file,
--- which is safe because every class module is a plain table definition.
local function LoadModules()
    if FpbBodyClass then return end

    log = include("first_person_body/client/charlene_log.lua")
    local logLevelConVar = FpbConfigClass.GetConVar("fpb_log_level")
    local function ApplyLogLevel()
        local levelName = string.upper(logLevelConVar:GetString())
        log.CurrentLevel = log.Level[levelName] or log.Level.WARN
    end
    ApplyLogLevel()
    cvars.AddChangeCallback("fpb_log_level", ApplyLogLevel, "FirstPersonBody.LogLevel")

    bodyShadowConVar = FpbConfigClass.GetConVar("fpb_body_shadow")
    ownShadowConVar = GetConVar("cl_drawownshadow")

    FpbHandBoneSetClass = include("first_person_body/client/body/fpb_hand_bones.lua")
    FpbBodyClass = include("first_person_body/client/body/fpb_body.lua")
    FpbHandsClass = include("first_person_body/client/hands/fpb_hands.lua")
    FpbCameraOriginClass = include("first_person_body/client/camera/fpb_camera_origin.lua")
    FpbCalcViewClass = include("first_person_body/client/camera/fpb_calc_view.lua")
    FpbViewModelViewClass = include("first_person_body/client/camera/fpb_view_model_view.lua")
    FpbFovSyncClass = include("first_person_body/client/camera/fpb_fov_sync.lua")
    FpbAimCompensationClass = include("first_person_body/client/camera/fpb_aim_compensation.lua")
    FpbRawViewPreprocessorClass = include("first_person_body/client/camera/fpb_raw_view_preprocessor.lua")
    FpbViewStateClass = include("first_person_body/client/camera/fpb_view_state.lua")
end

---@class FirstPersonBody
---@field Config FpbConfig
---@field private _handBoneSet FpbHandBoneSet
---@field private _body FpbBody
---@field private _hands FpbHands
---@field private _calcView FpbCalcView
---@field private _viewModelView FpbViewModelView
---@field private _eyeOrigin FpbCameraOrigin
---@field private _fovSync FpbFovSync
---@field private _aimCompensation FpbAimCompensation
---@field private _rawViewPreprocessor FpbRawViewPreprocessor
---@field private _viewState FpbViewState
---@field private _handBonesHidden boolean|nil
---@field private _firstPersonActive boolean|nil
---@field private _ownShadowConVar ConVar|nil
---@field private _ownShadowOriginal integer|nil
---@field private _ownShadowApplied boolean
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

    return setmetatable({
        Config = config,
        _handBoneSet = handBoneSet,
        _body = FpbBodyClass.new(config.Body, handBoneSet),
        _hands = FpbHandsClass.new(),
        _calcView = FpbCalcViewClass.new(eyeOrigin, aimCompensation, viewState),
        _viewModelView = FpbViewModelViewClass.new(eyeOrigin, viewState),
        _eyeOrigin = eyeOrigin,
        _fovSync = FpbFovSyncClass.new(viewState),
        _aimCompensation = aimCompensation,
        _rawViewPreprocessor = rawViewPreprocessor,
        _viewState = viewState,
        _handBonesHidden = nil,
        _firstPersonActive = nil,
        _ownShadowConVar = ownShadowConVar,
        _ownShadowOriginal = nil,
        _ownShadowApplied = false,
    }, App)
end

--- Feeds the live FpbHands skeleton into the topology resolver and returns the
--- Hands entity unchanged.
---@param hands Entity|nil
---@return Entity|nil
function App:CacheHandsTopology(hands)
    if hands and hands:IsValid() then
        self._handBoneSet:RegisterHandsEntity(hands)
    end
    return hands
end

--- Ensures a usable Hands provider for the current on-foot first-person state.
--- The returned hidden flag is true only when a valid Body/Hands topology
--- mapping exists. On an unsupported model pair FpbHands is cleared and the
--- Body remains fully visible rather than duplicating the arms.
---@param ply Player
---@return Entity|nil hands
---@return boolean hidden
function App:EnsureActiveHands(ply)
    local source = self._hands:GetSource(ply)
    if not source then
        self._hands:Clear()
        return nil, false
    end

    self._handBoneSet:RegisterHandsEntity(source)
    local mapping = self._handBoneSet:GetMappingInfo(ply)
    if not mapping or not mapping.valid then
        log.Info(string.format(
            "[FPB][HandsDebug] EnsureActiveHands: mapping invalid, skip hands handsModel=%s bodyModel=%s reason=%s",
            tostring(self._handBoneSet:GetHandsModel()),
            tostring(ply:GetModel()),
            tostring(mapping and mapping.reason)
        ))
        self._hands:Clear()
        return nil, false
    end

    local hands = self._hands:Ensure(ply)
    if not hands then return nil, false end

    self:CacheHandsTopology(hands)
    return hands, true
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
    if not ply or not ply:IsValid() then return false end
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

--- To make the Body cast a shadow, the local player itself is enough: Body and
--- Player share the same model, position and pose. GMod exposes that as
--- cl_drawownshadow. FPB enables it while first-person is active and restores
--- the value it observed when first-person becomes inactive or FPB shuts down.
---@param active boolean
function App:SetOwnShadowActive(active)
    local convar = self._ownShadowConVar
    if not convar then return end

    local wantEnabled = active == true and bodyShadowConVar:GetBool()
    if wantEnabled then
        if not self._ownShadowApplied then
            self._ownShadowOriginal = convar:GetInt()
            RunConsoleCommand("cl_drawownshadow", "1")
            self._ownShadowApplied = true
        end
        return
    end

    if self._ownShadowApplied then
        RunConsoleCommand("cl_drawownshadow", tostring(self._ownShadowOriginal or 0))
        self._ownShadowApplied = false
        self._ownShadowOriginal = nil
    end
end

--- Handles first-person activity transitions and Hands-provider visibility
--- changes (vehicle state, Hands availability, or mapping validity).
--- Deactivation emits FirstPersonBody.FirstPersonActiveChanged before old
--- Body/Hands are cleared; activation prepares new Body/Hands before emitting.
--- Provider changes emit FirstPersonBody.HandBoneVisibilityChanged with the
--- same "old entities remain valid during the callback" guarantee.
---@param ply Player|nil
function App:UpdateRepresentation(ply)
    if not ply or not ply:IsValid() then
        self._firstPersonActive = nil
        self._handBonesHidden = nil
        self:SetOwnShadowActive(false)
        return
    end

    local active = self:IsFirstPersonActive(ply)
    local previousActive = self._firstPersonActive
    self._firstPersonActive = active
    self:SetOwnShadowActive(active)

    if previousActive ~= active then
        log.Info(string.format(
            "[FPB][HandsDebug] UpdateRepresentation: active %s -> %s playerModel=%s inVehicle=%s",
            tostring(previousActive),
            tostring(active),
            tostring(ply:GetModel()),
            tostring(ply:InVehicle())
        ))
    end

    if not active then
        self._handBonesHidden = nil

        if previousActive == true then
            local previousBody = self._body:Get()
            local previousHands = self._hands:Get()
            if previousBody and previousBody:IsValid() then previousBody:SetNoDraw(true) end
            if previousHands and previousHands:IsValid() then previousHands:SetNoDraw(true) end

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

        local hands, hidden
        if ply:InVehicle() then
            self._hands:Clear()
            hands, hidden = nil, false
        else
            hands, hidden = self:EnsureActiveHands(ply)
        end
        self._handBonesHidden = hidden
        self._body:SetHideHandBones(hidden)

        local body = self._body:Ensure(ply)
        self._body:SetHiddenHeadBone(self._eyeOrigin:GetEyeBone(ply))

        log.Info(string.format(
            "[FPB][HandsDebug] UpdateRepresentation: activate handsValid=%s hidden=%s inVehicle=%s handsModel=%s bodyModel=%s",
            tostring(IsValid(hands)),
            tostring(hidden),
            tostring(ply:InVehicle()),
            tostring(self._handBoneSet:GetHandsModel()),
            tostring(ply:GetModel())
        ))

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

    local inVehicle = ply:InVehicle()
    local hands
    local hidden
    if inVehicle then
        hands = self._hands:Get()
        hidden = false
    else
        hands, hidden = self:EnsureActiveHands(ply)
    end

    local previousHidden = self._handBonesHidden
    self._handBonesHidden = hidden

    if previousHidden ~= nil and previousHidden ~= hidden then
        log.Info(string.format(
            "[FPB][HandsDebug] UpdateRepresentation: hidden %s -> %s handsValid=%s handsModel=%s bodyModel=%s",
            tostring(previousHidden),
            tostring(hidden),
            tostring(IsValid(hands)),
            tostring(self._handBoneSet:GetHandsModel()),
            tostring(ply:GetModel())
        ))
    end

    if previousHidden == nil or previousHidden == hidden then
        self._body:SetHideHandBones(hidden)
        return
    end

    local body = self._body:Get()

    if hidden then
        -- Hands became the active provider (vehicle exit or hands appearing).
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

    -- Hands is no longer the provider (vehicle entry or hands disappearing).
    -- Keep the old FpbHands alive during the callback so consumers can move
    -- wounds off it before Clear().
    local previousHands = hands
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

--- Returns the full hand/body mapping record, including an invalid result and
--- its reason, for diagnostics. Normal queries use the IsHandBone* APIs.
---@param bodyEnt Entity
---@return FpbHandBoneMapping|nil
function App:GetMappingInfo(bodyEnt)
    return self._handBoneSet:GetMappingInfo(bodyEnt)
end

---@param handBoneSet FpbHandBoneSet
---@return FpbHandBoneMapping|nil
local function GetLocalHandMapping(handBoneSet)
    local ply = LocalPlayer()
    if not IsValid(ply) then return nil end
    return handBoneSet:GetMapping(ply)
end

--- Returns true when `bone` belongs to the static hand region derived from the
--- current Body/Hands model topology. This includes BodyExclusive bones (for
--- example Elbow) and HandsExclusive bones; it is a visual-region query, not a
--- promise that the bone can be remapped to FpbHands.
---
--- It is independent of first-person active state, vehicle state,
--- Config.Enabled, and whether Body/Hands entities currently exist. It depends
--- on the current Player/Body model and the registered FpbHands model. Use
--- IsHandBoneMappableStatic for the same-name remap promise and
--- IsHandBone/IsHandBoneMappable for the active provider state.
---@param ent Entity Any valid entity with a skeleton (usually LocalPlayer()).
---@param bone integer|string Bone index, or a bone name resolved on `ent`.
---@return boolean
function App:IsHandBoneStatic(ent, bone)
    local mapping = GetLocalHandMapping(self._handBoneSet)
    if not mapping then return false end
    return self._handBoneSet:IsNameInSet(ent, bone, mapping.regionNames)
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

--- Returns true when the current FpbHands provider is active for this bone.
--- Kept as the short compatibility name; it is equivalent to
--- IsHandBoneMappable, not to the wider IsHandBoneStatic region.
---@param ent Entity Any valid entity with a skeleton (usually LocalPlayer()).
---@param bone integer|string Bone index, or a bone name resolved on `ent`.
---@return boolean
function App:IsHandBone(ent, bone)
    return self:IsHandBoneMappable(ent, bone)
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
    return self._body:IsBoneHiddenStatic(ent, bone, self._eyeOrigin:GetEyeBone(ply))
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
    self._body:SetHiddenHeadBone(self._eyeOrigin:GetEyeBone(ply))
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

    self:EnsureActiveHands(ply)
end

---@param origin Vector
---@param angles Angle
function App:SyncBody(origin, angles)
    local ply = LocalPlayer()

    if not self:IsFirstPersonActive(ply) then
        local body = self._body:Get()
        if body and body:IsValid() then
            body:SetNoDraw(true)
        end
        return
    end

    local body = self._body:Get()
    if body and body:IsValid() then
        body:SetNoDraw(false)
    end
    self._body:SetTransform(origin, angles)
end

function App:SyncHands()
    local ply = LocalPlayer()
    if not self:IsFirstPersonActive(ply) or ply:InVehicle() then
        local hands = self._hands:Get()
        if hands and hands:IsValid() then
            hands:SetNoDraw(true)
        end
        return
    end

    local hands = self._hands:Get()
    if hands and hands:IsValid() then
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

    self._rawViewPreprocessor:Process(cmd, ply)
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
    self:SetOwnShadowActive(false)
    self._fovSync:Stop()
    self._aimCompensation:Reset()

    if _G.FirstPersonBody == self then
        _G.FirstPersonBody = nil
    end
end

function App:StartFovSync()
    self._fovSync:Start()
end

local app = nil

local function StartFirstPersonBody()
    if app then return end

    LoadModules()
    app = App.new()
    _G.FirstPersonBody = app
    app:StartFovSync()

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

    hook.Add("CalcViewModelView", HOOK_PREFIX .. "CalcViewModelView",
        function(wep, vm, oldEyePos, oldEyeAng, eyePos, eyeAng)
            return app:CalcViewModelView(wep, vm, oldEyePos, oldEyeAng, eyePos, eyeAng)
        end)

    hook.Add("CreateMove", HOOK_PREFIX .. "CreateMove", function(cmd)
        app:CreateMove(cmd)
    end)
end

local function StopFirstPersonBody()
    if not app then return end

    app:Shutdown()
    app = nil
end

local function ApplyDisabledSwitch()
    if disabledConVar and disabledConVar:GetBool() then
        StopFirstPersonBody()
        return
    end

    StartFirstPersonBody()
end

cvars.AddChangeCallback(DISABLED_CONVAR_NAME, function()
    ApplyDisabledSwitch()
end, DISABLED_CONVAR_CALLBACK)

ApplyDisabledSwitch()
