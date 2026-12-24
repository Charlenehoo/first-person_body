-- Hand-region derivation from the two real skeletons.
--
-- A static list of "park" bones is intentionally not used here. The reference
-- MOD needed such a list because it never inspected the engine hands model.
-- This project reads both the Body model and the Hands model and derives:
--
--   * two bilateral arm branches from the Hands skeleton,
--   * one same-named boundary bone per branch (topmost common name),
--   * the closed Body subtree hidden while Hands is active,
--   * the same-name intersection that can safely be remapped to Hands.
--
-- Everything is cached per (Hands model, Body model) pair. The returned sets
-- are read-only views owned by this class; callers must not mutate them.

local log = include("first_person_body/client/charlene_log.lua")

-- ValveBiped 标准动画骨；对称性比较时只统计这些骨。
-- 模型可以带有额外的辅助骨（例如单侧的 L_Ulna），它们不参与左右形状比较。
local VALVE_STANDARD_CENTER_BONES = {
    "Pelvis", "Spine", "Spine1", "Spine2", "Spine4", "Neck1", "Head1",
}
local VALVE_STANDARD_SIDE_BONES = {
    "Clavicle", "UpperArm", "Forearm", "Hand",
    "Finger0", "Finger01", "Finger02",
    "Finger1", "Finger11", "Finger12",
    "Finger2", "Finger21", "Finger22",
    "Finger3", "Finger31", "Finger32",
    "Finger4", "Finger41", "Finger42",
    "Thigh", "Calf", "Foot", "Toe0",
}
local VALVE_STANDARD_BONE_NAMES = {}
for _, bone in ipairs(VALVE_STANDARD_CENTER_BONES) do
    VALVE_STANDARD_BONE_NAMES["ValveBiped.Bip01_" .. bone] = true
end
for _, side in ipairs({ "L", "R" }) do
    for _, bone in ipairs(VALVE_STANDARD_SIDE_BONES) do
        VALVE_STANDARD_BONE_NAMES["ValveBiped.Bip01_" .. side .. "_" .. bone] = true
    end
end

---@class FpbHandTopology
---@field model string
---@field boneCount integer
---@field names table<integer, string>
---@field parents table<integer, integer>
---@field children table<integer, integer[]>
---@field roots integer[]
---@field nameToBone table<string, integer>

---@class FpbHandBoundaryBranch
---@field rootName string|nil
---@field boundaryNames string[]
---@field size integer

---@class FpbHandBoneMapping
---@field valid boolean
---@field reason string|nil
---@field handsModel string|nil
---@field bodyModel string|nil
---@field branches FpbHandBoundaryBranch[]|nil
---@field branchSizes integer[]|nil
---@field topologyMatches boolean|nil
---@field hiddenSet table<integer, boolean>|nil
---@field regionNames table<string, boolean>|nil
---@field bodySubtreeNames table<string, boolean>|nil
---@field handsBranchNames table<string, boolean>|nil
---@field handsSubtreeNames table<string, boolean>|nil
---@field mappableNames table<string, boolean>|nil
---@field bodyExclusiveNames table<string, boolean>|nil
---@field handsExclusiveNames table<string, boolean>|nil

---@class FpbHandBoneSet
---@field private _handsModel string|nil
---@field private _topologies table<string, FpbHandTopology>
---@field private _topologyErrors table<string, string>
---@field private _mappings table<string, table<string, FpbHandBoneMapping>>
local FpbHandBoneSet = {}
FpbHandBoneSet.__index = FpbHandBoneSet

local INVALID_BONE_NAME = "__INVALIDBONE__"

---@param ent any
---@return boolean
local function IsValidEntity(ent)
    if ent == nil then return false end
    local ok, valid = pcall(IsValid, ent)
    return ok and valid == true
end

---@param name any
---@return boolean
local function IsValidBoneName(name)
    return type(name) == "string" and name ~= "" and name ~= INVALID_BONE_NAME
end

---@param topology FpbHandTopology
---@param root integer
---@return integer[] nodes
---@return table<integer, boolean> nodeSet
local function CollectSubtree(topology, root)
    local nodes = {}
    local nodeSet = {}
    local stack = { root }

    while #stack > 0 do
        local node = table.remove(stack)
        if not nodeSet[node] then
            nodeSet[node] = true
            nodes[#nodes + 1] = node
            local children = topology.children[node]
            if children then
                for _, child in ipairs(children) do
                    stack[#stack + 1] = child
                end
            end
        end
    end

    return nodes, nodeSet
end

local GetStandardSubtreeShape

--- Collects standard-bone children, treating non-standard nodes as
--- transparent so their standard descendants attach to the nearest standard
--- ancestor.
---@param topology FpbHandTopology
---@param node integer
---@param childShapes string[]
local function CollectStandardChildShapes(topology, node, childShapes)
    local children = topology.children[node]
    if not children then return end

    for _, child in ipairs(children) do
        if VALVE_STANDARD_BONE_NAMES[topology.names[child]] then
            childShapes[#childShapes + 1] = GetStandardSubtreeShape(topology, child)
        else
            CollectStandardChildShapes(topology, child, childShapes)
        end
    end
end

--- Canonical rooted-tree shape over Valve standard animation bones only,
--- ignoring bone names and transforms.
---@param topology FpbHandTopology
---@param node integer
---@return string
GetStandardSubtreeShape = function(topology, node)
    local childShapes = {}
    CollectStandardChildShapes(topology, node, childShapes)
    table.sort(childShapes)
    return "(" .. table.concat(childShapes, ",") .. ")"
end

---@param topology FpbHandTopology
---@param node integer
---@return integer
local function CountStandardSubtree(topology, node)
    local count = VALVE_STANDARD_BONE_NAMES[topology.names[node]] and 1 or 0
    local children = topology.children[node]
    if children then
        for _, child in ipairs(children) do
            count = count + CountStandardSubtree(topology, child)
        end
    end
    return count
end

---@param topology FpbHandTopology
---@return integer[]|nil branches
---@return string|nil reason
---@return string|nil splitReason
local function FindBranches(topology)
    local roots = topology.roots

    if #roots == 2 then
        return { roots[1], roots[2] }, nil, "two_roots"
    end

    if #roots ~= 1 then
        return nil, string.format("expected one or two roots, got %d", #roots), nil
    end

    local current = roots[1]
    while true do
        local children = topology.children[current]
        local childCount = children and #children or 0

        if childCount == 1 then
            current = children[1]
        elseif childCount == 2 then
            return { children[1], children[2] }, nil, "first_bifurcation"
        else
            return nil, string.format(
                "expected first bifurcation into two branches at %s, got %d children",
                topology.names[current] or tostring(current),
                childCount
            ), nil
        end
    end
end

--- Finds all topmost same-named nodes in one Hands branch. The whole depth
--- layer is inspected so a branch that splits before reaching a shared name
--- contributes all of its topmost shared roots.
---@param handsTopology FpbHandTopology
---@param branchRoot integer
---@param bodyNameToBone table<string, integer>
---@return integer[]|nil
local function FindBranchBoundaries(handsTopology, branchRoot, bodyNameToBone)
    local layer = { branchRoot }

    while #layer > 0 do
        local found = {}
        local nextLayer = {}

        for _, node in ipairs(layer) do
            local name = handsTopology.names[node]
            if name and bodyNameToBone[name] ~= nil then
                found[#found + 1] = node
            else
                local children = handsTopology.children[node]
                if children then
                    for _, child in ipairs(children) do
                        nextLayer[#nextLayer + 1] = child
                    end
                end
            end
        end

        if #found > 0 then return found end
        layer = nextLayer
    end

    return nil
end

---@param ent Entity
---@param model string
---@return FpbHandTopology|nil
---@return string|nil reason
local function BuildBoneTopology(ent, model)
    -- GetBoneParent returns -1 for clientside props until SetupBones has run.
    pcall(ent.SetupBones, ent)

    local boneCount = ent:GetBoneCount()
    if type(boneCount) ~= "number" or boneCount <= 0 then
        return nil, "model_has_no_bones"
    end

    local names = {}
    local parents = {}
    local children = {}
    local nameToBone = {}
    local valid = {}

    for i = 0, boneCount - 1 do
        local name = ent:GetBoneName(i)
        if IsValidBoneName(name) then
            if nameToBone[name] ~= nil then
                return nil, string.format("duplicate_bone_name:%s", name)
            end
            names[i] = name
            nameToBone[name] = i
            valid[i] = true
            children[i] = {}
        end
    end

    for i = 0, boneCount - 1 do
        if valid[i] then
            local parent = ent:GetBoneParent(i)
            if type(parent) == "number" and parent >= 0 and parent < boneCount and valid[parent] then
                parents[i] = parent
                children[parent][#children[parent] + 1] = i
            else
                parents[i] = -1
            end
        end
    end

    local roots = {}
    for i = 0, boneCount - 1 do
        if valid[i] and parents[i] == -1 then
            roots[#roots + 1] = i
        end
    end

    return {
        model = model,
        boneCount = boneCount,
        names = names,
        parents = parents,
        children = children,
        roots = roots,
        nameToBone = nameToBone,
    }
end

---@param handsModel string|nil
---@return FpbHandBoneSet
function FpbHandBoneSet.new(handsModel)
    return setmetatable({
        _handsModel = handsModel,
        _topologies = {},
        _topologyErrors = {},
        _mappings = {},
    }, FpbHandBoneSet)
end

--- Returns the cached skeleton topology for `ent`'s model.
---@param ent Entity
---@return FpbHandTopology|nil
function FpbHandBoneSet:GetTopology(ent)
    if not IsValidEntity(ent) then return nil end

    local model = ent:GetModel()
    if type(model) ~= "string" or model == "" then return nil end

    local cached = self._topologies[model]
    if cached then return cached end
    if self._topologyErrors[model] then return nil end

    local topology, reason = BuildBoneTopology(ent, model)
    if not topology then
        self._topologyErrors[model] = reason or "unknown_topology_error"
        return nil
    end

    self._topologies[model] = topology
    return topology
end

---@return string|nil
function FpbHandBoneSet:GetHandsModel()
    return self._handsModel
end

--- Makes a live FpbHands entity the authority for the Hands-side topology.
--- The topology survives FpbHands:Clear(), so static queries keep working in
--- vehicles even though the visible Hands prop is gone.
---@param ent Entity
---@return FpbHandTopology|nil
function FpbHandBoneSet:RegisterHandsEntity(ent)
    if not IsValidEntity(ent) then return nil end

    local model = ent:GetModel()
    if type(model) ~= "string" or model == "" then return nil end

    local previousModel = self._handsModel
    local wasKnown = self._topologies[model] ~= nil
    self._handsModel = model
    local topology = self:GetTopology(ent)

    if previousModel ~= model then
        log.Info(string.format(
            "[FPB][HandsDebug] RegisterHandsEntity: handsModel %s -> %s topology=%s error=%s",
            tostring(previousModel),
            model,
            tostring(topology ~= nil),
            tostring(self._topologyErrors[model])
        ))
    end

    if topology and not wasKnown then
        -- Any earlier mapping for this Hands model failed only because its
        -- topology was unavailable; rebuild it now.
        self._mappings[model] = {}
    end

    return topology
end

---@param ent Entity
---@param bone integer|string
---@return string|nil
function FpbHandBoneSet:ResolveBoneName(ent, bone)
    if not IsValidEntity(ent) then return nil end

    if type(bone) == "string" then
        local ok, resolved = pcall(ent.LookupBone, ent, bone)
        if not ok or resolved == nil then return nil end
        bone = resolved
    end

    if type(bone) ~= "number" or bone % 1 ~= 0 then return nil end

    local boneCount = ent:GetBoneCount()
    if type(boneCount) ~= "number" or bone < 0 or bone >= boneCount then
        return nil
    end

    local name = ent:GetBoneName(bone)
    if not IsValidBoneName(name) then return nil end
    return name
end

---@param ent Entity
---@param bone integer|string
---@param names table<string, boolean>|nil
---@return boolean
function FpbHandBoneSet:IsNameInSet(ent, bone, names)
    if not names then return false end
    local name = self:ResolveBoneName(ent, bone)
    return name ~= nil and names[name] == true
end

---@param bodyTopology FpbHandTopology
---@param handsTopology FpbHandTopology
---@return FpbHandBoneMapping
local function BuildMapping(bodyTopology, handsTopology)
    local mapping = {
        valid = false,
        handsModel = handsTopology.model,
        bodyModel = bodyTopology.model,
    }

    local branches, branchError, splitReason = FindBranches(handsTopology)
    if not branches then
        mapping.reason = branchError
        return mapping
    end

    local branchLeftNodes = CollectSubtree(handsTopology, branches[1])
    local branchRightNodes = CollectSubtree(handsTopology, branches[2])
    local leftSize = CountStandardSubtree(handsTopology, branches[1])
    local rightSize = CountStandardSubtree(handsTopology, branches[2])

    mapping.branchSizes = { leftSize, rightSize, splitReason = splitReason }
    mapping.topologyMatches =
        leftSize == rightSize
        and GetStandardSubtreeShape(handsTopology, branches[1])
            == GetStandardSubtreeShape(handsTopology, branches[2])

    if leftSize ~= rightSize then
        mapping.reason = string.format(
            "branch_size_mismatch:left=%d,right=%d",
            leftSize,
            rightSize
        )
        return mapping
    end

    if not mapping.topologyMatches then
        mapping.reason = "branch_topology_mismatch"
        return mapping
    end

    local bodyNameToBone = bodyTopology.nameToBone
    local bodySubtreeNodes = {}
    local bodySubtreeNames = {}
    local handsBranchNames = {}
    local handsSubtreeNames = {}
    local branchInfo = {}

    for branchIndex, branchRoot in ipairs(branches) do
        local branchNodes = branchIndex == 1 and branchLeftNodes or branchRightNodes
        for _, node in ipairs(branchNodes) do
            local name = handsTopology.names[node]
            if name then handsBranchNames[name] = true end
        end

        local boundaryHandsNodes = FindBranchBoundaries(handsTopology, branchRoot, bodyNameToBone)
        if not boundaryHandsNodes then
            mapping.reason = string.format(
                "no_shared_bone_in_branch:%s",
                handsTopology.names[branchRoot] or tostring(branchRoot)
            )
            return mapping
        end

        local boundaryNames = {}
        for _, handsNode in ipairs(boundaryHandsNodes) do
            local boundaryName = handsTopology.names[handsNode]
            local bodyBone = bodyNameToBone[boundaryName]
            if bodyBone ~= nil then
                boundaryNames[#boundaryNames + 1] = boundaryName

                local handsSubtreeNodes = CollectSubtree(handsTopology, handsNode)
                for _, node in ipairs(handsSubtreeNodes) do
                    local name = handsTopology.names[node]
                    if name then handsSubtreeNames[name] = true end
                end

                local bodySubtree = CollectSubtree(bodyTopology, bodyBone)
                for _, node in ipairs(bodySubtree) do
                    bodySubtreeNodes[node] = true
                    local name = bodyTopology.names[node]
                    if name then bodySubtreeNames[name] = true end
                end
            end
        end

        branchInfo[#branchInfo + 1] = {
            rootName = handsTopology.names[branchRoot],
            boundaryNames = boundaryNames,
            size = #branchNodes,
        }
    end

    local mappableNames = {}
    for name in pairs(handsSubtreeNames) do
        if bodySubtreeNames[name] then
            mappableNames[name] = true
        end
    end

    local bodyExclusiveNames = {}
    for name in pairs(bodySubtreeNames) do
        if not handsBranchNames[name] then
            bodyExclusiveNames[name] = true
        end
    end

    local handsExclusiveNames = {}
    for name in pairs(handsBranchNames) do
        if not bodySubtreeNames[name] then
            handsExclusiveNames[name] = true
        end
    end

    local regionNames = {}
    for name in pairs(bodySubtreeNames) do regionNames[name] = true end
    for name in pairs(handsBranchNames) do regionNames[name] = true end

    mapping.valid = true
    mapping.branches = branchInfo
    mapping.hiddenSet = bodySubtreeNodes
    mapping.regionNames = regionNames
    mapping.bodySubtreeNames = bodySubtreeNames
    mapping.handsBranchNames = handsBranchNames
    mapping.handsSubtreeNames = handsSubtreeNames
    mapping.mappableNames = mappableNames
    mapping.bodyExclusiveNames = bodyExclusiveNames
    mapping.handsExclusiveNames = handsExclusiveNames
    return mapping
end

--- Returns the full mapping record, including an invalid result with its
--- reason, for diagnostics. Use GetMapping() when only a usable mapping is
--- wanted.
---@param bodyEnt Entity
---@return FpbHandBoneMapping|nil
function FpbHandBoneSet:GetMappingInfo(bodyEnt)
    if not IsValidEntity(bodyEnt) then return nil end

    local handsModel = self._handsModel
    if not handsModel then
        return {
            valid = false,
            reason = "hands_model_unavailable",
            bodyModel = bodyEnt:GetModel(),
        }
    end

    local bodyModel = bodyEnt:GetModel()
    if type(bodyModel) ~= "string" or bodyModel == "" then return nil end

    local handsTopology = self._topologies[handsModel]
    if not handsTopology then
        return {
            valid = false,
            reason = "hands_topology_unavailable",
            handsModel = handsModel,
            bodyModel = bodyModel,
        }
    end

    local byBody = self._mappings[handsModel]
    if not byBody then
        byBody = {}
        self._mappings[handsModel] = byBody
    end

    local cached = byBody[bodyModel]
    if cached then return cached end

    local bodyTopology = self:GetTopology(bodyEnt)
    if not bodyTopology then
        local err = {
            valid = false,
            reason = self._topologyErrors[bodyModel] or "body_topology_unavailable",
            handsModel = handsModel,
            bodyModel = bodyModel,
        }
        byBody[bodyModel] = err
        return err
    end

    local mapping = BuildMapping(bodyTopology, handsTopology)
    log.Info(string.format(
        "[FPB][HandsDebug] Mapping build: handsModel=%s bodyModel=%s valid=%s reason=%s hidden=%s mappable=%s branches=%s",
        handsModel,
        bodyModel,
        tostring(mapping.valid),
        tostring(mapping.reason),
        tostring(mapping.hiddenSet and table.Count(mapping.hiddenSet)),
        tostring(mapping.mappableNames and table.Count(mapping.mappableNames)),
        tostring(mapping.branches and #mapping.branches)
    ))
    byBody[bodyModel] = mapping
    return mapping
end

---@param bodyEnt Entity
---@return FpbHandBoneMapping|nil
function FpbHandBoneSet:GetMapping(bodyEnt)
    local mapping = self:GetMappingInfo(bodyEnt)
    if mapping and mapping.valid then return mapping end
    return nil
end

--- Returns the Body index set whose scales must be hidden while the Hands
--- representation is active. This is the closed Body subtree (including
--- BodyExclusive bones), not just the remappable name intersection.
---@param bodyEnt Entity
---@return table<integer, boolean>|nil
function FpbHandBoneSet:GetHiddenBoneSet(bodyEnt)
    local mapping = self:GetMapping(bodyEnt)
    if not mapping then return nil end
    return mapping.hiddenSet
end

return FpbHandBoneSet
