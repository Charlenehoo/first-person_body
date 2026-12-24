---@class FpbRepresentation
---@field private _body FpbBody
---@field private _hands FpbHands
---@field private _handBoneSet FpbHandBoneSet
---@field private _eyeOrigin FpbCameraOrigin
---@field private _handBonesHidden boolean|nil
---@field private _firstPersonActive boolean|nil
---@field private _ownShadowConVar ConVar|nil
---@field private _ownShadowOriginal integer|nil
---@field private _ownShadowApplied boolean
local FpbRepresentation = {}
FpbRepresentation.__index = FpbRepresentation

local log = include("first_person_body/client/charlene_log.lua")

local FpbConfig = include("first_person_body/client/fpb_config.lua")
local bodyShadowConVar = FpbConfig.GetConVar("fpb_body_shadow")
local ownShadowConVar = GetConVar("cl_drawownshadow")

local HAND_BONE_VISIBILITY_EVENT = "FirstPersonBody.HandBoneVisibilityChanged"
local FIRST_PERSON_ACTIVE_EVENT = "FirstPersonBody.FirstPersonActiveChanged"

---@param body FpbBody
---@param hands FpbHands
---@param handBoneSet FpbHandBoneSet
---@param eyeOrigin FpbCameraOrigin
---@return FpbRepresentation
function FpbRepresentation.new(body, hands, handBoneSet, eyeOrigin)
    return setmetatable({
        _body = body,
        _hands = hands,
        _handBoneSet = handBoneSet,
        _eyeOrigin = eyeOrigin,
        _handBonesHidden = nil,
        _firstPersonActive = nil,
        _ownShadowConVar = ownShadowConVar,
        _ownShadowOriginal = nil,
        _ownShadowApplied = false,
    }, FpbRepresentation)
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
function FpbRepresentation:IsFirstPersonActive(ply)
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
function FpbRepresentation:SetOwnShadowActive(active)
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
function FpbRepresentation:UpdateRepresentation(ply)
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

--- Feeds the live FpbHands skeleton into the topology resolver and returns the
--- Hands entity unchanged.
---@param hands Entity|nil
---@return Entity|nil
function FpbRepresentation:CacheHandsTopology(hands)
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
function FpbRepresentation:EnsureActiveHands(ply)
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

function FpbRepresentation:EnsureBody()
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

function FpbRepresentation:EnsureHands()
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
function FpbRepresentation:SyncBody(origin, angles)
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

function FpbRepresentation:SyncHands()
    local ply = LocalPlayer()
    local hands = self._hands:Get()
    local active = self:IsFirstPersonActive(ply) and not ply:InVehicle()
    self._hands:SetDrawEnabled(active and hands ~= nil)

    if not active then
        if hands and hands:IsValid() then hands:SetNoDraw(true) end
        return
    end

    -- FpbHands is drawn manually after the native hands pass; NoDraw stays on
    -- so the DrawWorld pass cannot cache a pose that predates GCAL overrides.
    if hands and hands:IsValid() then hands:SetNoDraw(true) end

    self._hands:SetTransformFromSource(ply)
end


return FpbRepresentation
