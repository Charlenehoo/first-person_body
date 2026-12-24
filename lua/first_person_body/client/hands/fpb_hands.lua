---@class FpbHands
---@field private _entity Entity|nil
---@field private _callbackId integer|nil
---@field private _drawEnabled boolean
---@field private _lastDrawFrame integer|nil
local FpbHands = {}
FpbHands.__index = FpbHands

local log = include("first_person_body/client/charlene_log.lua")

local RENDER_BOUNDS_MIN = Vector(-1024, -1024, -1024)
local RENDER_BOUNDS_MAX = Vector(1024, 1024, 1024)

---@return FpbHands
function FpbHands.new()
    return setmetatable({
        _entity = nil,
        _callbackId = nil,
        _drawEnabled = false,
        _lastDrawFrame = nil,
    }, FpbHands)
end

---@param ply Player
---@return Entity|nil source
---@return string|nil model
local function GetSourceHands(ply)
    if not IsValid(ply) then return nil, nil end

    local source = ply:GetHands()
    if not IsValid(source) then return nil, nil end

    local model = source:GetModel()
    if type(model) ~= "string" or model == "" then return nil, nil end

    return source, model
end

--- GCAL applies its left-hand gesture directly to the source Hands bones while
--- the viewmodel is being drawn. Its RenderTracks path calls source
--- SetupBones() before applying those overrides, so the source pose is already
--- settled and must not be rebuilt again before this frame's FpbHands draw.
---@param ply Player
---@return boolean
local function IsGCALDrivingHands(ply)
    local gcal = rawget(_G, "GCAL")
    if type(gcal) ~= "table" then return false end

    local tracks = gcal.ActiveTracks
    if type(tracks) ~= "table" or next(tracks) == nil then return false end

    local vm = ply:GetViewModel()
    return vm and vm:IsValid() or false
end

---@param prop Entity
---@param boneCount integer
function FpbHands:_BuildBonePositions(prop, boneCount)
    local ply = LocalPlayer()
    local source, model = GetSourceHands(ply)
    if not source or not model or model ~= prop:GetModel() then return end

    local sourceBoneCount = source:GetBoneCount()
    local count = math.min(boneCount, sourceBoneCount)

    for i = 0, count - 1 do
        local sourceMatrix = source:GetBoneMatrix(i)
        if sourceMatrix then prop:SetBoneMatrix(i, sourceMatrix) end
    end
end

---@param ply Player
---@return Entity|nil
function FpbHands:GetSource(ply)
    local source = GetSourceHands(ply)
    return source
end

--- FpbHands is always drawn manually. Keeping the client prop NoDraw prevents
--- DrawWorld from caching a pose before PreDrawPlayerHands hooks (such as
--- GCAL's) have applied their final bone overrides to the source Hands.
---@param enabled boolean
function FpbHands:SetDrawEnabled(enabled)
    self._drawEnabled = enabled == true
end

---@param ply Player
---@param flags integer|nil
---@return boolean
function FpbHands:_Draw(ply, flags)
    local entity = self:Get()
    local source, model = GetSourceHands(ply)
    if not entity or not source or not model or entity:GetModel() ~= model then return false end

    entity:SetupBones()
    if flags then
        entity:DrawModel(flags)
    else
        entity:DrawModel()
    end
    self._lastDrawFrame = FrameNumber()
    return true
end

--- Draws after the engine has drawn the source Hands and after every
--- PreDrawPlayerHands hook has run. This is the normal path for weapons that
--- use GMod's player-hands pipeline, including GCAL hand animations.
---@param hands Entity|nil
---@param vm Entity|nil
---@param ply Player|nil
---@param weapon Weapon|nil
---@param flags integer|nil
function FpbHands:DrawAfterPlayerHands(hands, vm, ply, weapon, flags)
    if not self._drawEnabled then return end
    if not ply or ply ~= LocalPlayer() then return end
    if not vm or not vm:IsValid() then return end
    if not weapon or not weapon:IsValid() then return end

    local source = GetSourceHands(ply)
    if not source or hands ~= source then return end

    local flip = weapon:GetTable().ViewModelFlip == true
    if flip then render.CullMode(MATERIAL_CULLMODE_CW) end
    self:_Draw(ply, flags)
    if flip then render.CullMode(MATERIAL_CULLMODE_CCW) end
end

--- Fallback for weapons that do not run the player-hands draw path. At this
--- point GCAL's PostDrawViewModel pass has already updated the source bones;
--- otherwise source:SetupBones() provides the current pose as before.
---@param ply Player|nil
function FpbHands:DrawFallback(ply)
    if not self._drawEnabled then return end
    if not ply or ply ~= LocalPlayer() then return end
    if self._lastDrawFrame == FrameNumber() then return end

    local entity = self:Get()
    local source, model = GetSourceHands(ply)
    if not entity or not source or not model or entity:GetModel() ~= model then return end

    if not IsGCALDrivingHands(ply) then
        source:SetupBones()
    end
    self:_Draw(ply)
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
        self._entity:SetNoDraw(true)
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

    prop:SetModel(model)
    log.Info(string.format(
        "[FPB][HandsDebug] Hands Ensure: create prop oldModel=%s newModel=%s",
        tostring(oldModel),
        model
    ))
    prop:DestroyShadow()
    prop:SetIK(false)
    prop:PhysicsDestroy()
    prop:SetNoDraw(true)
    prop:SetRenderBounds(RENDER_BOUNDS_MIN, RENDER_BOUNDS_MAX)
    prop:SetPos(source:GetPos())
    prop:SetAngles(source:GetAngles())

    -- Clientside props report zero bones until SetupBones has run once.
    prop:SetupBones()
    self._callbackId = prop:AddCallback("BuildBonePositions", function(ent, boneCount)
        self:_BuildBonePositions(ent, boneCount)
    end)

    self._entity = prop
    return prop
end

---@return Entity|nil
function FpbHands:Get()
    return IsValid(self._entity) and self._entity or nil
end

function FpbHands:Clear()
    if IsValid(self._entity) then
        self._entity:Remove()
    end

    self._entity = nil
    self._callbackId = nil
    self._drawEnabled = false
    self._lastDrawFrame = nil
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
