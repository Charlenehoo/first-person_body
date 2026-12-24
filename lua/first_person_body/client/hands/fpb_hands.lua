---@class FpbHands
---@field private _entity Entity|nil
---@field private _callbackId integer|nil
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

---@param prop Entity
---@param boneCount integer
function FpbHands:_BuildBonePositions(prop, boneCount)
    local ply = LocalPlayer()
    local source, model = GetSourceHands(ply)
    if not source or not model or model ~= prop:GetModel() then return end

    -- Timing note: this callback is not synchronized with
    -- PostDrawPlayerHands; source hands may still expose an earlier pose here.
    source:SetupBones()

    local sourceBoneCount = source:GetBoneCount()
    local count = math.min(boneCount, sourceBoneCount)

    for i = 0, count - 1 do
        local propMatrix = prop:GetBoneMatrix(i)
        local sourceMatrix = source:GetBoneMatrix(i)

        if propMatrix and sourceMatrix then
            propMatrix:SetTranslation(sourceMatrix:GetTranslation())
            propMatrix:SetAngles(sourceMatrix:GetAngles())
            prop:SetBoneMatrix(i, propMatrix)
        end
    end
end

---@param ply Player
---@return Entity|nil
function FpbHands:GetSource(ply)
    local source = GetSourceHands(ply)
    return source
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
