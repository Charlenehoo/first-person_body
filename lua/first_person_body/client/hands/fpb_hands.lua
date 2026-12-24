---@class FpbHands
---@field private _entity Entity|nil
---@field private _callbackId integer|nil
local FpbHands = {}
FpbHands.__index = FpbHands

local MODEL = "models/df_hackclaw/df_hackclaw_arms.mdl"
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
---@return Entity|nil
local function GetSourceHands(ply)
    if not IsValid(ply) then return nil end

    local source = ply:GetHands()
    if not IsValid(source) or source:GetModel() ~= MODEL then return nil end

    return source
end

---@param prop Entity
---@param boneCount integer
function FpbHands:_BuildBonePositions(prop, boneCount)
    local ply = LocalPlayer()
    local source = GetSourceHands(ply)
    if not source then return end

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
function FpbHands:Ensure(ply)
    local source = GetSourceHands(ply)
    if not source then
        self:Clear()
        return nil
    end

    if IsValid(self._entity) and self._entity:GetModel() == MODEL then
        return self._entity
    end

    self:Clear()

    local prop = ents.CreateClientProp(MODEL)
    if not IsValid(prop) then return nil end

    prop:SetModel(MODEL)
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
    local source = GetSourceHands(ply)
    if not entity or not source then return end

    entity:SetPos(source:GetPos())
    entity:SetAngles(source:GetAngles())
end

FpbHands.MODEL = MODEL

return FpbHands
