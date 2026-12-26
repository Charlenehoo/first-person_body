-- Read-only snapshot of the poses involved in GCAL hand animation. The snapshot
-- is taken from PostDrawPlayerHands, after GCAL has applied its arm overrides.
if not CLIENT then return end

local MAX_LISTED_NAMES = 16
local pending = false
local pendingAfterRender = false

local CORE_PROBES = {
    "ValveBiped.Bip01_L_UpperArm",
    "ValveBiped.Bip01_L_Forearm",
    "ValveBiped.Bip01_L_Hand",
    "ValveBiped.Bip01_L_Wrist",
    "ValveBiped.Bip01_L_Ulna",
    "ValveBiped.Bip01_L_Finger0",
    "ValveBiped.Bip01_L_Finger1",
    "ValveBiped.Bip01_R_Hand",
}

---@class FpbDebugGCALBone
---@field index integer
---@field parent string

---@class FpbDebugGCALBoneSet
---@field count integer
---@field names string[]
---@field byName table<string, FpbDebugGCALBone>
---@field duplicates integer

---@param value number|nil
---@return string
local function FormatNumber(value)
    return value ~= nil and string.format("%.5f", value) or "nil"
end

---@param delta number
---@return number
local function AbsAngleDelta(delta)
    return math.abs((delta + 180) % 360 - 180)
end

---@param a VMatrix|nil
---@param b VMatrix|nil
---@return string
local function FormatMatrixDelta(a, b)
    if not a or not b then return "nilMatrix" end

    local posA, posB = a:GetTranslation(), b:GetTranslation()
    local angA, angB = a:GetAngles(), b:GetAngles()
    local maxFieldDelta = 0
    for row = 1, 4 do
        for column = 1, 4 do
            local delta = math.abs(a:GetField(row, column) - b:GetField(row, column))
            if delta > maxFieldDelta then maxFieldDelta = delta end
        end
    end

    local maxAngleDelta = 0
    if angA and angB then
        maxAngleDelta = math.max(
            AbsAngleDelta(angA.p - angB.p),
            AbsAngleDelta(angA.y - angB.y),
            AbsAngleDelta(angA.r - angB.r)
        )
    end

    return string.format(
        "pos=%s angle=%s field=%s",
        posA and posB and FormatNumber(posA:Distance(posB)) or "nil",
        angA and angB and FormatNumber(maxAngleDelta) or "nil",
        string.format("%.7g", maxFieldDelta)
    )
end

---@param names string[]
---@return string
local function FormatNameList(names)
    local shown = {}
    local limit = math.min(#names, MAX_LISTED_NAMES)
    for i = 1, limit do shown[i] = names[i] end

    local suffix = #names > limit and string.format(",...(+%d)", #names - limit) or ""
    return table.concat(shown, ",") .. suffix
end

---@param ent Entity|nil
---@return FpbDebugGCALBoneSet|nil
local function BuildBoneSet(ent)
    if not ent or not ent:IsValid() then return nil end

    ---@type FpbDebugGCALBoneSet
    local set = {
        count = ent:GetBoneCount(),
        names = {},
        byName = {},
        duplicates = 0,
    }

    for i = 0, set.count - 1 do
        local name = ent:GetBoneName(i)
        if type(name) == "string" and name ~= "" then
            if set.byName[name] then
                set.duplicates = set.duplicates + 1
            else
                local parent = ent:GetBoneParent(i)
                local parentName = "<root>"
                if parent ~= nil and parent >= 0 then
                    parentName = ent:GetBoneName(parent) or "<unknown>"
                end

                set.names[#set.names + 1] = name
                set.byName[name] = { index = i, parent = parentName }
            end
        end
    end

    return set
end

---@param setA FpbDebugGCALBoneSet
---@param setB FpbDebugGCALBoneSet
---@return string[], string[], integer
local function CompareBoneSets(setA, setB)
    local onlyA, onlyB = {}, {}
    local common = 0

    for _, name in ipairs(setA.names) do
        if setB.byName[name] then common = common + 1 else onlyA[#onlyA + 1] = name end
    end
    for _, name in ipairs(setB.names) do
        if not setA.byName[name] then onlyB[#onlyB + 1] = name end
    end

    return onlyA, onlyB, common
end

---@param labelA string
---@param setA FpbDebugGCALBoneSet|nil
---@param labelB string
---@param setB FpbDebugGCALBoneSet|nil
local function DumpTopology(labelA, setA, labelB, setB)
    if not setA or not setB then
        print(string.format("[FPB][GCALPose][Topology] %s<->%s unavailable", labelA, labelB))
        return
    end

    local onlyA, onlyB, common = CompareBoneSets(setA, setB)
    ---@type string[]
    local parentMismatches = {}
    for _, name in ipairs(setA.names) do
        local boneA = setA.byName[name]
        local boneB = setB.byName[name]
        if boneB and boneA.parent ~= boneB.parent then
            parentMismatches[#parentMismatches + 1] = string.format(
                "%s[%s!=%s]", name, boneA.parent, boneB.parent
            )
        end
    end

    print(string.format(
        "[FPB][GCALPose][Topology] %s<->%s count=%d/%d common=%d onlyA=%d onlyB=%d parentMismatch=%d duplicates=%d/%d",
        labelA, labelB, setA.count, setB.count, common, #onlyA, #onlyB, #parentMismatches,
        setA.duplicates, setB.duplicates
    ))
    if #onlyA > 0 then
        print(string.format("[FPB][GCALPose][TopologyOnlyA] %s<->%s %s", labelA, labelB, FormatNameList(onlyA)))
    end
    if #onlyB > 0 then
        print(string.format("[FPB][GCALPose][TopologyOnlyB] %s<->%s %s", labelA, labelB, FormatNameList(onlyB)))
    end
    if #parentMismatches > 0 then
        print(string.format(
            "[FPB][GCALPose][TopologyParent] %s<->%s %s",
            labelA, labelB, FormatNameList(parentMismatches)
        ))
    end
end

---@param fromLabel string
---@param fromEnt Entity|nil
---@param toLabel string
---@param toEnt Entity|nil
---@param boneNames string[]
---@param context string
local function DumpPose(fromLabel, fromEnt, toLabel, toEnt, boneNames, context)
    if not fromEnt or not fromEnt:IsValid() or not toEnt or not toEnt:IsValid() or fromEnt == toEnt then return end

    local compared, missingFrom, missingTo, nilMatrices = 0, {}, {}, {}
    local seen = {}

    for _, boneName in ipairs(boneNames) do
        if not seen[boneName] then
            seen[boneName] = true

            local fromIndex = fromEnt:LookupBone(boneName)
            local toIndex = toEnt:LookupBone(boneName)
            if fromIndex == nil or fromIndex < 0 then
                missingFrom[#missingFrom + 1] = boneName
            elseif toIndex == nil or toIndex < 0 then
                missingTo[#missingTo + 1] = boneName
            else
                local fromMatrix = fromEnt:GetBoneMatrix(fromIndex)
                local toMatrix = toEnt:GetBoneMatrix(toIndex)
                if not fromMatrix or not toMatrix then
                    nilMatrices[#nilMatrices + 1] = boneName
                else
                    compared = compared + 1
                    print(string.format(
                        "[FPB][GCALPose][Pose] %s %s->%s bone=%s %s",
                        context, fromLabel, toLabel, boneName, FormatMatrixDelta(fromMatrix, toMatrix)
                    ))
                end
            end
        end
    end

    print(string.format(
        "[FPB][GCALPose][PoseSummary] %s %s->%s compared=%d missingFrom=%d missingTo=%d nilMatrix=%d",
        context, fromLabel, toLabel, compared, #missingFrom, #missingTo, #nilMatrices
    ))
    if #nilMatrices > 0 then
        print(string.format(
            "[FPB][GCALPose][PoseNil] %s %s->%s %s",
            context, fromLabel, toLabel, FormatNameList(nilMatrices)
        ))
    end
end

---@param ent Entity|nil
---@param role string
---@return string
local function DescribeEntity(ent, role)
    if not ent or not ent:IsValid() then return role .. "=invalid" end

    return string.format(
        "%s=idx:%d creation:%s model:%s",
        role, ent:EntIndex(), tostring(ent:GetCreationID()), tostring(ent:GetModel())
    )
end

---@param ent Entity|nil
---@param vm Entity|nil
---@param sourceHands Entity|nil
---@param fpbHands Entity|nil
---@return string
local function RoleOf(ent, vm, sourceHands, fpbHands)
    if not ent or not ent:IsValid() then return "invalid" end
    if ent == vm then return "vm" end
    if ent == sourceHands then return "sourceHands" end
    if ent == fpbHands then return "fpbHands" end
    return "other"
end

---@param ent Entity|nil
---@param group table
---@return integer
local function CountPresentBones(ent, group)
    if not ent or not ent:IsValid() or type(group) ~= "table" then return 0 end
    local count = 0
    for _, boneName in ipairs(group) do
        local index = ent:LookupBone(boneName)
        if index ~= nil and index >= 0 then count = count + 1 end
    end
    return count
end

---@param ent Entity|nil
---@return string
local function GetLowerModel(ent)
    if not ent or not ent:IsValid() then return "" end
    return string.lower(tostring(ent:GetModel() or ""))
end

---@param hands Entity|nil
---@param vm Entity|nil
---@param ply Player|nil
---@param weapon Weapon|nil
---@param flags integer|nil
local function DumpSnapshot(hands, vm, ply, weapon, flags)
    if not vm or not vm:IsValid() or not ply or not ply:IsValid() then return end

    local gcal = rawget(_G, "GCAL")
    ---@type any
    local app = rawget(_G, "FirstPersonBody")
    ---@type Entity|nil
    local fpbHands = app and app.GetHands and app:GetHands() or nil
    local sourceHands = hands and hands:IsValid() and hands or ply:GetHands()

    print(string.format(
        "[FPB][GCALPose] snapshot frame=%d gcaltime=%.3f weapon=%s flags=%s gcal=%s fpb=%s",
        FrameNumber(), CurTime(), weapon and weapon:IsValid() and weapon:GetClass() or "nil", tostring(flags),
        tostring(type(gcal) == "table"), tostring(app ~= nil)
    ))
    print(string.format(
        "[FPB][GCALPose][Entity] %s | %s | %s | %s",
        DescribeEntity(vm, "vm"),
        DescribeEntity(sourceHands, "sourceHands"),
        DescribeEntity(fpbHands, "fpbHands"),
        "plyHandsIsHookHands=" .. tostring(ply:GetHands() == hands)
    ))

    local vmModel = GetLowerModel(vm)
    local sourceModel = GetLowerModel(sourceHands)
    local fpbModel = GetLowerModel(fpbHands)
    print(string.format(
        "[FPB][GCALPose][Models] vmEqSource=%s vmEqFpb=%s sourceEqFpb=%s vmNameContainsHands=%s sourceNameContainsHands=%s",
        tostring(vmModel ~= "" and vmModel == sourceModel),
        tostring(vmModel ~= "" and vmModel == fpbModel),
        tostring(sourceModel ~= "" and sourceModel == fpbModel),
        tostring(string.find(vmModel, "hands", 1, true) ~= nil),
        tostring(string.find(sourceModel, "hands", 1, true) ~= nil)
    ))

    if type(gcal) ~= "table" then
        print("[FPB][GCALPose] GCAL table is unavailable; cannot inspect active tracks")
        return
    end

    local groups = gcal.GROUPS
    if type(groups) == "table" then
        print(string.format(
            "[FPB][GCALPose][ArmBones] vm L/R=%d/%d sourceHands=%d/%d fpbHands=%d/%d",
            CountPresentBones(vm, groups.LEFT_ARM),
            CountPresentBones(vm, groups.RIGHT_ARM),
            CountPresentBones(sourceHands, groups.LEFT_ARM),
            CountPresentBones(sourceHands, groups.RIGHT_ARM),
            CountPresentBones(fpbHands, groups.LEFT_ARM),
            CountPresentBones(fpbHands, groups.RIGHT_ARM)
        ))
    end

    local vmSet, sourceSet, fpbSet = BuildBoneSet(vm), BuildBoneSet(sourceHands), BuildBoneSet(fpbHands)
    DumpTopology("vm", vmSet, "sourceHands", sourceSet)
    DumpTopology("vm", vmSet, "fpbHands", fpbSet)
    DumpTopology("sourceHands", sourceSet, "fpbHands", fpbSet)

    local tracks = gcal.ActiveTracks
    if type(tracks) ~= "table" then
        print("[FPB][GCALPose] GCAL.ActiveTracks is unavailable")
        return
    end

    local trackIDs = {}
    for trackID in pairs(tracks) do trackIDs[#trackIDs + 1] = tostring(trackID) end
    table.sort(trackIDs)
    print(string.format("[FPB][GCALPose] activeTracks=%d ids=%s", #trackIDs, table.concat(trackIDs, ",")))

    for _, trackID in ipairs(trackIDs) do
        local track = tracks[trackID] or tracks[tonumber(trackID)]
        if type(track) == "table" then
            local model = track.model
            if model and not model:IsValid() then model = nil end
            local target = track.debugTargetEntity
            if target and not target:IsValid() then target = nil end
            local targetRole = RoleOf(target, vm, sourceHands, fpbHands)
            local legacy = type(track.data) == "table" and track.data.legacy == true or false
            local context = string.format("track=%s", trackID)

            print(string.format(
                "[FPB][GCALPose][Track] id=%s name=%s legacy=%s model=%s targetRole=%s target=%s debugBoneCount=%s lerpVal=%s lerpCurve=%s",
                trackID, tostring(track.name), tostring(legacy), DescribeEntity(model, "model"),
                targetRole, DescribeEntity(target, "target"), tostring(track.debugBoneCount),
                tostring(track.lerpVal), tostring(track.lerpCurve)
            ))

            if model then
                local probeNames = {}
                for _, boneName in ipairs(CORE_PROBES) do probeNames[#probeNames + 1] = boneName end
                if type(track.bones) == "table" then
                    for _, boneName in ipairs(track.bones) do
                        if type(boneName) == "string" then probeNames[#probeNames + 1] = boneName end
                    end
                end
                if type(track.sourceBones) == "table" then
                    for _, boneName in ipairs(track.sourceBones) do
                        if type(boneName) == "string" then probeNames[#probeNames + 1] = boneName end
                    end
                end

                local modelSet = BuildBoneSet(model)
                DumpTopology("track.model", modelSet, "fpbHands", fpbSet)

                if target then
                    DumpPose("track.model", model, "target:" .. targetRole, target, probeNames, context)
                end
                DumpPose("track.model", model, "sourceHands", sourceHands, CORE_PROBES, context)
                DumpPose("track.model", model, "fpbHands", fpbHands, CORE_PROBES, context)
                if target and target ~= fpbHands then
                    DumpPose("target:" .. targetRole, target, "fpbHands", fpbHands, CORE_PROBES, context)
                end
            end
        end
    end

    DumpPose("sourceHands", sourceHands, "fpbHands", fpbHands, CORE_PROBES, "baseline")
end

concommand.Add("fpb_debug_gcal_pose", function()
    pending = true
    print("[FPB][GCALPose] snapshot queued; it will print on the next PostDrawPlayerHands call")
end)

concommand.Add("fpb_debug_gcal_pose_after", function()
    pendingAfterRender = true
    print("[FPB][GCALPose] post-render snapshot queued; it will print on the next PostRender call")
end)

hook.Add("PostDrawPlayerHands", "FirstPersonBody.DebugGCALPose", function(hands, vm, ply, weapon, flags)
    if not pending then return end
    if not vm or not vm:IsValid() or not ply or not ply:IsValid() then return end

    pending = false
    DumpSnapshot(hands, vm, ply, weapon, flags)
end)

hook.Add("PostRender", "FirstPersonBody.DebugGCALPoseAfter", function()
    if not pendingAfterRender then return end
    pendingAfterRender = false

    local ply = LocalPlayer()
    if not ply or not ply:IsValid() then return end
    DumpSnapshot(ply:GetHands(), ply:GetViewModel(), ply, ply:GetActiveWeapon(), nil)
end)
