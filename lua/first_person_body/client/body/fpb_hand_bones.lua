---@class FpbHandBoneSet
---@field private _cache table<string, table<integer, boolean>>
local FpbHandBoneSet = {}
FpbHandBoneSet.__index = FpbHandBoneSet

-- SSOT: the arm/hand roots for the FPB hand-bone boundary. Each root and all
-- of its descendants are considered hand bones. Shared by FpbBody's hand-bone
-- visibility pass and the public FirstPersonBody:IsHandBone API.
---
-- Head, neck, hair, torso and leg bones are intentionally absent. In
-- particular, ValveBiped.Bip01_Spine4 is not part of this set.
---@type string[]
local HAND_BONE_ROOT_NAMES = {
    "ValveBiped.Bip01_R_Trapezius", "ValveBiped.Bip01_R_Bicep", "ValveBiped.Bip01_R_Shoulder",
    "ValveBiped.Bip01_R_Elbow", "ValveBiped.Bip01_R_Wrist", "ValveBiped.Bip01_R_Ulna",
    "ValveBiped.Bip01_L_Trapezius", "ValveBiped.Bip01_L_Bicep", "ValveBiped.Bip01_L_Shoulder",
    "ValveBiped.Bip01_L_Elbow", "ValveBiped.Bip01_L_Wrist", "ValveBiped.Bip01_L_Ulna",
    "ValveBiped.Bip01_L_Clavicle", "ValveBiped.Bip01_R_Clavicle", "ValveBiped.Bip01_R_UpperArm",
    "ValveBiped.Bip01_R_Forearm", "ValveBiped.Bip01_R_Hand", "ValveBiped.Bip01_L_UpperArm",
    "ValveBiped.Bip01_L_Forearm", "ValveBiped.Bip01_L_Hand", "ValveBiped.Bip01_L_Finger4",
    "ValveBiped.Bip01_L_Finger41", "ValveBiped.Bip01_L_Finger42", "ValveBiped.Bip01_L_Finger3",
    "ValveBiped.Bip01_L_Finger31", "ValveBiped.Bip01_L_Finger32", "ValveBiped.Bip01_L_Finger2",
    "ValveBiped.Bip01_L_Finger21", "ValveBiped.Bip01_L_Finger22", "ValveBiped.Bip01_L_Finger1",
    "ValveBiped.Bip01_L_Finger11", "ValveBiped.Bip01_L_Finger12", "ValveBiped.Bip01_L_Finger0",
    "ValveBiped.Bip01_L_Finger01", "ValveBiped.Bip01_L_Finger02", "ValveBiped.Bip01_R_Finger4",
    "ValveBiped.Bip01_R_Finger41", "ValveBiped.Bip01_R_Finger42", "ValveBiped.Bip01_R_Finger3",
    "ValveBiped.Bip01_R_Finger31", "ValveBiped.Bip01_R_Finger32", "ValveBiped.Bip01_R_Finger2",
    "ValveBiped.Bip01_R_Finger21", "ValveBiped.Bip01_R_Finger22", "ValveBiped.Bip01_R_Finger1",
    "ValveBiped.Bip01_R_Finger11", "ValveBiped.Bip01_R_Finger12", "ValveBiped.Bip01_R_Finger0",
    "ValveBiped.Bip01_R_Finger01", "ValveBiped.Bip01_R_Finger02",
}

---@param ent any
---@return boolean
local function IsValidEntity(ent)
    if ent == nil then return false end
    local ok, valid = pcall(IsValid, ent)
    return ok and valid == true
end

---@return FpbHandBoneSet
function FpbHandBoneSet.new()
    return setmetatable({
        _cache = {},
    }, FpbHandBoneSet)
end

--- Returns the cached hand-bone index set for `ent`'s model.
--- This is internal to FPB; callers must not mutate the returned table.
---@param ent Entity
---@return table<integer, boolean>|nil
function FpbHandBoneSet:GetBoneSet(ent)
    if not IsValidEntity(ent) then return nil end

    local model = ent:GetModel()
    if type(model) ~= "string" or model == "" then return nil end

    local set = self._cache[model]
    if set then return set end

    set = {}

    local function addWithChildren(bone)
        if set[bone] then return end
        set[bone] = true

        local children = ent:GetChildBones(bone)
        if children then
            for _, child in ipairs(children) do
                addWithChildren(child)
            end
        end
    end

    for _, name in ipairs(HAND_BONE_ROOT_NAMES) do
        local bone = ent:LookupBone(name)
        if bone then
            addWithChildren(bone)
        end
    end

    self._cache[model] = set
    return set
end

--- Returns true when `bone` belongs to the configured arm/hand boundary on
--- `ent`'s own model: a configured root plus every descendant of that root.
--- `bone` may be an integer index or a bone name resolved with LookupBone.
---
--- Invalid entities, entities without a model, non-integer/out-of-range
--- indexes and missing bone names return false without throwing an error.
--- The query does not require a Body or Hands entity and does not modify `ent`.
---
--- Example:
--- ```lua
--- local isHand = FirstPersonBody:IsHandBone(LocalPlayer(), "ValveBiped.Bip01_L_Hand")
--- ```
---@param ent Entity Any valid entity with a skeleton (Player, Body, etc.).
---@param bone integer|string Bone index or bone name.
---@return boolean
function FpbHandBoneSet:IsHandBone(ent, bone)
    local set = self:GetBoneSet(ent)
    if not set then return false end

    if type(bone) == "string" then
        local ok, resolved = pcall(ent.LookupBone, ent, bone)
        if not ok or resolved == nil then return false end
        bone = resolved
    end

    if type(bone) ~= "number" or bone % 1 ~= 0 then return false end

    local boneCount = ent:GetBoneCount()
    if type(boneCount) ~= "number" or bone < 0 or bone >= boneCount then
        return false
    end

    return set[bone] == true
end

return FpbHandBoneSet
