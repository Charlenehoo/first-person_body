-- Skeleton synchronization is part of the body submodule.
-- Body bone index -> player bone index. `false` means the player model has
--- no bone with the same name.
---@class BoneRemap
---@field [integer] integer|false

--- Player model path -> bone remap.
---@class BoneRemapByModel
---@field [string] BoneRemap

--- Body model path -> (player model path -> bone remap).
---@class BoneRemapCache
---@field [string] BoneRemapByModel

---@class Bones
---@field _cache BoneRemapCache
local Bones = {}
Bones.__index = Bones

---@return Bones
function Bones.new()
    return setmetatable({
        _cache = {},
    }, Bones)
end

--- Builds (and caches) a body-bone-index -> player-bone-index map for the
--- current pair of models. A missing player bone is stored as `false`.
---@param body Entity
---@param ply Player
---@return BoneRemap|nil
function Bones:GetMap(body, ply)
    local bodyModel, playerModel = body:GetModel(), ply:GetModel()

    ---@type BoneRemapByModel|nil
    local byPlayerModel = self._cache[bodyModel]
    if not byPlayerModel then
        byPlayerModel = {}
        self._cache[bodyModel] = byPlayerModel
    end

    ---@type BoneRemap|nil
    local map = byPlayerModel[playerModel]
    if map then return map end

    local boneCount = body:GetBoneCount()
    if boneCount <= 0 then return nil end

    ---@type BoneRemap
    map = {}
    for i = 0, boneCount - 1 do
        local name = body:GetBoneName(i)
        if name == "__INVALIDBONE__" then
            map[i] = false
        else
            map[i] = ply:LookupBone(name) or false
        end
    end

    byPlayerModel[playerModel] = map
    return map
end

function Bones:ClearCache()
    self._cache = {}
end

--- Copies every matching player bone matrix onto the body without any offset.
---@param body Entity
---@param boneCount integer
function Bones:BuildBonePositions(body, boneCount)
    local ply = LocalPlayer()
    if not IsValid(ply) then return end

    -- The player's matrices must be up to date before they are copied.
    -- This is not called on the body, so the body callback cannot recurse.
    ply:SetupBones()

    local boneMap = self:GetMap(body, ply)
    if not boneMap then return end

    for i = 0, boneCount - 1 do
        local playerBone = boneMap[i]
        if playerBone then
            local bodyMatrix = body:GetBoneMatrix(i)
            local playerMatrix = ply:GetBoneMatrix(playerBone)

            if bodyMatrix and playerMatrix then
                bodyMatrix:SetTranslation(playerMatrix:GetTranslation())
                bodyMatrix:SetAngles(playerMatrix:GetAngles())
                body:SetBoneMatrix(i, bodyMatrix)
            end
        end
    end
end

---@param body Entity
function Bones:Attach(body)
    body.FirstPersonBodyCallback = body:AddCallback("BuildBonePositions", function(ent, boneCount)
        self:BuildBonePositions(ent, boneCount)
    end)
end

return Bones
