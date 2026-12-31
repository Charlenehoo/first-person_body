---@class FpbHands
---@field private _entity Entity|nil
---@field private _callbackId integer|nil
---@field private _skipSourceSetup boolean
---@field private _manualDrawFrame integer|nil
---@field private _lastPlayerHandsFrame integer|nil
---@field private _lastPlayerHandsWeapon string|nil
---@field private _viewState FpbViewState
---@field private _renderOverrideSource Entity|nil
local FpbHands = {}
FpbHands.__index = FpbHands

local log = include("first_person_body/client/charlene_log.lua")
local FpbConfig = include("first_person_body/client/fpb_config.lua")
local hideNativeHandsConVar = FpbConfig.GetConVar("fpb_hide_native_hands")

local RENDER_BOUNDS_MIN = Vector(-1024, -1024, -1024)
local RENDER_BOUNDS_MAX = Vector(1024, 1024, 1024)

-- Weak-key registry of the native gmod_hands RenderOverride values displaced
-- by FPB. The override stays on the entity while FpbHands is active so the
-- native hands keep their animation and callbacks, but no draw is emitted.
local displacedSourceOverrides = setmetatable({}, { __mode = "k" })

local function SuppressNativeHandsRender() end

---@param source Entity
local function InstallSourceRenderOverride(source)
    if not IsValid(source) then return end
    ---@cast source FpbRenderEntity
    if source.RenderOverride == SuppressNativeHandsRender then return end

    displacedSourceOverrides[source] = { override = source.RenderOverride }
    source.RenderOverride = SuppressNativeHandsRender
end

---@param source Entity|nil
local function RestoreSourceRenderOverride(source)
    if not source or not IsValid(source) then return end
    ---@cast source FpbRenderEntity
    local saved = displacedSourceOverrides[source]
    if not saved then return end

    if source.RenderOverride == SuppressNativeHandsRender then
        source.RenderOverride = saved.override
    end
    displacedSourceOverrides[source] = nil
end

---@param viewState FpbViewState
---@return FpbHands
function FpbHands.new(viewState)
    return setmetatable({
        _entity = nil,
        _callbackId = nil,
        _skipSourceSetup = false,
        _manualDrawFrame = nil,
        _lastPlayerHandsFrame = nil,
        _lastPlayerHandsWeapon = nil,
        _viewState = viewState,
        _renderOverrideSource = nil,
    }, FpbHands)
end

---@param ply Player
---@return Entity|nil source
---@return string|nil model
local function GetSourceHands(ply)
    if not ply or not ply:IsValid() then return nil, nil end

    -- Without an active weapon GMod keeps returning a valid gmod_hands entity,
    -- but its transform and pose stop updating at the last weapon position.
    -- Treat that frozen entity as unavailable so the normal Body-arms fallback
    -- takes over instead of copying and drawing the stale pose.
    local weapon = ply:GetActiveWeapon()
    if not weapon or not weapon:IsValid() then return nil, nil end

    local source = ply:GetHands()
    if not source or not source:IsValid() then return nil, nil end

    local model = source:GetModel()
    if type(model) ~= "string" or model == "" then return nil, nil end

    return source, model
end

---@return boolean
local function IsGCALDrivingHands()
    local gcal = rawget(_G, "GCAL")
    if type(gcal) ~= "table" then return false end

    local tracks = gcal.ActiveTracks
    if type(tracks) ~= "table" then return false end

    for trackID in pairs(tracks) do
        if trackID ~= "legs" then return true end
    end
    return false
end

---@param weapon Entity|nil
---@return boolean
function FpbHands:_HasRecentPlayerHandsPath(weapon)
    if not weapon or not weapon:IsValid() then return false end

    local lastFrame = self._lastPlayerHandsFrame
    return lastFrame ~= nil
        and lastFrame >= FrameNumber() - 1
        and self._lastPlayerHandsWeapon == weapon:GetClass()
end

--- Whether copying a source matrix to this bone is meaningful and allowed.
--- GMod rejects SetBoneMatrix on bones that do not satisfy the engine's bone
--- usage mask. Some imported hand models contain helper bones that only carry
--- BONE_USED_BY_BONE_MERGE (for example kassar_arms' L_Wrist/R_Wrist), and
--- bones the engine no longer considers used at runtime; those can still
--- return a matrix from GetBoneMatrix but fail when written.
---@param ent Entity
---@param bone integer
---@return boolean
local function IsBoneCopyable(ent, bone)
    if not ent:BoneHasFlag(bone, BONE_USED_BY_ANYTHING) then return false end

    -- BONE_USED_BY_ANYTHING also includes BONE_USED_BY_BONE_MERGE. Merge-only
    -- helper bones are not part of the rendered skeleton and must not be used
    -- to decide whether SetBoneMatrix is safe.
    return ent:BoneHasFlag(bone, BONE_USED_BY_HITBOX)
        or ent:BoneHasFlag(bone, BONE_USED_BY_ATTACHMENT)
        or ent:BoneHasFlag(bone, BONE_USED_BY_VERTEX_MASK)
end

---@param prop Entity
---@param boneCount integer
function FpbHands:_BuildBonePositions(prop, boneCount)
    local ply = LocalPlayer()
    local source, model = GetSourceHands(ply)
    if not source or not model or model ~= prop:GetModel() then return end

    -- Timing note: this callback is not synchronized with
    -- PostDrawPlayerHands; source hands may still expose an earlier pose here.
    -- A post-draw refresh must keep the source pose that GCAL already produced;
    -- rebuilding it here would discard that result.
    if not self._skipSourceSetup then
        source:SetupBones()
    end

    local sourceBoneCount = source:GetBoneCount()
    local count = math.min(boneCount, sourceBoneCount)

    for i = 0, count - 1 do
        local sourceMatrix = source:GetBoneMatrix(i)

        if sourceMatrix and IsBoneCopyable(prop, i) then
            prop:SetBoneMatrix(i, sourceMatrix)
        end
    end
end

--- Selects the normal DrawWorld path unless GCAL is driving this player and
--- the current weapon is known to run the native player-hands draw path.
--- In that case the prop is drawn after the native hands instead, so its pose
--- can be refreshed from the final source skeleton for the same frame.
---@param ply Player
function FpbHands:PrepareDraw(ply)
    local entity = self:Get()
    if not entity then return end

    local weapon = ply:GetActiveWeapon()
    local manual = IsGCALDrivingHands() and self:_HasRecentPlayerHandsPath(weapon)
    if manual then
        self._manualDrawFrame = FrameNumber()
        entity:SetNoDraw(true)
    else
        self._manualDrawFrame = nil
        entity:SetNoDraw(false)
    end
end

--- Called after GMod has drawn the native hands and GCAL has finished its
--- overrides. The source hands now hold this frame's final pose, so refresh
--- the same FpbHands entity from it and draw it once after the native pair.
---@param hands Entity|nil
---@param vm Entity|nil
---@param ply Player|nil
---@param weapon Weapon|nil
---@param flags integer|nil
function FpbHands:DrawAfterPlayerHands(hands, vm, ply, weapon, flags)
    if not ply or ply ~= LocalPlayer() then return end
    if not weapon or not weapon:IsValid() then return end

    self._lastPlayerHandsFrame = FrameNumber()
    self._lastPlayerHandsWeapon = weapon:GetClass()

    if self._manualDrawFrame ~= FrameNumber() then return end
    self._manualDrawFrame = nil

    local entity = self:Get()
    local source, model = GetSourceHands(ply)
    if not entity or not source or not model or entity:GetModel() ~= model then return end
    if not hands or not hands:IsValid() or hands ~= source then return end
    if not vm or not vm:IsValid() then return end

    local flip = weapon:GetTable().ViewModelFlip == true
    if flip then render.CullMode(MATERIAL_CULLMODE_CW) end

    self._skipSourceSetup = true
    local ok, err = pcall(function()
        entity:SetupBones()
        if flags then
            entity:DrawModel(flags)
        else
            entity:DrawModel()
        end
    end)
    self._skipSourceSetup = false

    if flip then render.CullMode(MATERIAL_CULLMODE_CCW) end
    if not ok then error(err, 0) end
end

---@param ply Player
---@return Entity|nil
function FpbHands:GetSource(ply)
    local source = GetSourceHands(ply)
    return source
end

---@param source Entity|nil
---@param hide boolean
function FpbHands:_SyncSourceRenderOverride(source, hide)
    local previous = self._renderOverrideSource
    if previous and previous ~= source then
        RestoreSourceRenderOverride(previous)
        self._renderOverrideSource = nil
    end

    if not hide or not source or not IsValid(source) then
        if self._renderOverrideSource then
            RestoreSourceRenderOverride(self._renderOverrideSource)
            self._renderOverrideSource = nil
        end
        return
    end

    InstallSourceRenderOverride(source)
    self._renderOverrideSource = source
end

---@param ply Player
---@return Entity|nil
function FpbHands:Ensure(ply)
    local source, model = GetSourceHands(ply)
    if not source or not model then
        local oldEntity = self._entity
        if oldEntity and oldEntity:IsValid() then
            log.Info(string.format(
                "[FPB][HandsDebug] Hands Ensure: source unavailable, clear prop model=%s",
                tostring(oldEntity:GetModel())
            ))
        end
        self:Clear()
        return nil
    end

    if IsValid(self._entity) and self._entity:GetModel() == model then
        self:_SyncSourceRenderOverride(source, hideNativeHandsConVar:GetBool())
        return self._entity
    end

    local oldModel = IsValid(self._entity) and self._entity:GetModel() or nil
    self:Clear()

    local prop = ents.CreateClientProp(model)
    if not IsValid(prop) then
        log.Info(string.format(
            "[FPB][HandsDebug] Hands Ensure: CreateClientProp failed oldModel=%s newModel=%s",
            tostring(oldModel),
            model
        ))
        return nil
    end
    ---@cast prop FpbRenderEntity

    prop:SetModel(model)
    log.Info(string.format(
        "[FPB][HandsDebug] Hands Ensure: create prop oldModel=%s newModel=%s",
        tostring(oldModel),
        model
    ))
    prop:DestroyShadow()
    prop:SetIK(false)
    prop:PhysicsDestroy()
    prop:SetRenderBounds(RENDER_BOUNDS_MIN, RENDER_BOUNDS_MAX)
    prop:SetPos(source:GetPos())
    prop:SetAngles(source:GetAngles())

    -- Like FpbBody, FpbHands must stay visible in the main first-person view,
    -- but not write shadow depth again or duplicate the Player world-model
    -- hands in auxiliary camera views.
    prop.RenderOverride = function(ent, flags)
        if flags and bit.band(flags, STUDIO_SHADOWDEPTHTEXTURE) ~= 0 then return end
        if self._viewState:ShouldSkipFirstPersonVisual(ply) then return end
        if flags then
            ent:DrawModel(flags)
        else
            ent:DrawModel()
        end
    end

    -- Clientside props report zero bones until SetupBones has run once.
    prop:SetupBones()
    self._callbackId = prop:AddCallback("BuildBonePositions", function(ent, boneCount)
        self:_BuildBonePositions(ent, boneCount)
    end)

    self._entity = prop
    self:_SyncSourceRenderOverride(source, hideNativeHandsConVar:GetBool())
    return prop
end

---@return Entity|nil
function FpbHands:Get()
    return IsValid(self._entity) and self._entity or nil
end

function FpbHands:Clear()
    if self._renderOverrideSource then
        RestoreSourceRenderOverride(self._renderOverrideSource)
        self._renderOverrideSource = nil
    end
    if IsValid(self._entity) then
        self._entity:Remove()
    end

    self._entity = nil
    self._callbackId = nil
    self._skipSourceSetup = false
    self._manualDrawFrame = nil
    self._lastPlayerHandsFrame = nil
    self._lastPlayerHandsWeapon = nil
end

---@param ply Player
function FpbHands:SetTransformFromSource(ply)
    local entity = self:Get()
    local source, model = GetSourceHands(ply)
    if not entity or not source or not model or entity:GetModel() ~= model then return end

    entity:SetPos(source:GetPos())
    entity:SetAngles(source:GetAngles())
end

return FpbHands
