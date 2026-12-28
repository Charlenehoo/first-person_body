local pending = false
local pendingCompare = false

local function FormatVector(vec)
    if not vec then return "nil" end
    return string.format("(%.3f, %.3f, %.3f)", vec.x, vec.y, vec.z)
end

local function FormatAngle(ang)
    if not ang then return "nil" end
    return string.format("(p=%.3f, y=%.3f, r=%.3f)", ang.p, ang.y, ang.r)
end

local function FormatDistance(vecA, vecB)
    if not vecA or not vecB then return "nil" end
    return string.format("%.3f", vecA:Distance(vecB))
end

local function FormatMaxAngleDelta(angA, angB)
    if not angA or not angB then return "nil" end

    local function normalizeDelta(delta)
        delta = (delta + 180) % 360 - 180
        return math.abs(delta)
    end

    return string.format(
        "%.3f",
        math.max(
            normalizeDelta(angA.p - angB.p),
            normalizeDelta(angA.y - angB.y),
            normalizeDelta(angA.r - angB.r)
        )
    )
end

local function FormatNameSet(set)
    if not set then return "nil" end
    local names = {}
    for name in pairs(set) do names[#names + 1] = name end
    table.sort(names)
    return table.concat(names, ",")
end

concommand.Add("fpb_debug_hand_boundary", function()
    local fpb = FirstPersonBody
    local ply = LocalPlayer()
    if not (fpb and fpb._GetMappingInfo and IsValid(ply)) then
        print("[FPB][HandBoundary] unavailable")
        return
    end

    local info = fpb:_GetMappingInfo(ply)
    if not info then
        print("[FPB][HandBoundary] no mapping info")
        return
    end

    print(string.format(
        "[FPB][HandBoundary] valid=%s reason=%s handsModel=%s bodyModel=%s topologyMatches=%s",
        tostring(info.valid),
        tostring(info.reason),
        tostring(info.handsModel),
        tostring(info.bodyModel),
        tostring(info.topologyMatches)
    ))
    if not info.valid then return end

    local sizes = info.branchSizes or {}
    print(string.format(
        "[FPB][HandBoundary] branches=%d left=%s right=%s hidden=%d region=%d mappable=%d bodyExclusive=%d handsExclusive=%d",
        #(info.branches or {}),
        tostring(sizes[1]),
        tostring(sizes[2]),
        table.Count and table.Count(info.hiddenSet or {}) or 0,
        table.Count and table.Count(info.regionNames or {}) or 0,
        table.Count and table.Count(info.mappableNames or {}) or 0,
        table.Count and table.Count(info.bodyExclusiveNames or {}) or 0,
        table.Count and table.Count(info.handsExclusiveNames or {}) or 0
    ))

    for i, branch in ipairs(info.branches or {}) do
        print(string.format(
            "[FPB][HandBoundary] branch%d root=%s size=%d boundaries=%s",
            i,
            tostring(branch.rootName),
            branch.size or 0,
            table.concat(branch.boundaryNames or {}, ",")
        ))
    end

    print("[FPB][HandBoundary] mappable=" .. FormatNameSet(info.mappableNames))
    print("[FPB][HandBoundary] bodyExclusive=" .. FormatNameSet(info.bodyExclusiveNames))
    print("[FPB][HandBoundary] handsExclusive=" .. FormatNameSet(info.handsExclusiveNames))
end)

concommand.Add("fpb_debug_hand_bones", function()
    pending = true
    print("[FPB][debug] hand bone dump queued; it will print on the next PostDrawPlayerHands call")
end)

concommand.Add("fpb_debug_hands_compare", function()
    pendingCompare = true
    print("[FPB][debug] GetHands comparison queued; it will print on the next PostDrawPlayerHands call")
end)

hook.Add("PostDrawPlayerHands", "FirstPersonBody.DebugHandBones", function(hands, _, ply, wep, _)
    if not pending then return end
    if not IsValid(hands) or not IsValid(ply) then return end

    pending = false

    hands:SetupBones()
    ply:SetupBones()

    local boneCount = hands:GetBoneCount()
    print(string.format(
        "[FPB][HandBones] weapon=%s handsModel=%s boneCount=%d",
        IsValid(wep) and wep:GetClass() or "nil",
        hands:GetModel(),
        boneCount
    ))

    for i = 0, boneCount - 1 do
        local name = hands:GetBoneName(i)
        local handPos, handAng = hands:GetBonePosition(i)
        local playerBone = ply:LookupBone(name)
        local playerPos, playerAng

        if playerBone then
            playerPos, playerAng = ply:GetBonePosition(playerBone)
        end

        print(string.format(
            "[FPB][HandBone] id=%d name=%s handPos=%s handAng=%s playerId=%s playerPos=%s playerAng=%s usedAny=%s hitbox=%s attachment=%s vertex=%s merge=%s procedural=%s",
            i,
            name,
            FormatVector(handPos),
            FormatAngle(handAng),
            playerBone ~= nil and tostring(playerBone) or "nil",
            FormatVector(playerPos),
            FormatAngle(playerAng),
            tostring(hands:BoneHasFlag(i, BONE_USED_BY_ANYTHING)),
            tostring(hands:BoneHasFlag(i, BONE_USED_BY_HITBOX)),
            tostring(hands:BoneHasFlag(i, BONE_USED_BY_ATTACHMENT)),
            tostring(hands:BoneHasFlag(i, BONE_USED_BY_VERTEX_MASK)),
            tostring(hands:BoneHasFlag(i, BONE_USED_BY_BONE_MERGE)),
            tostring(hands:BoneHasFlag(i, BONE_ALWAYS_PROCEDURAL))
        ))
    end
end)

hook.Add("PostDrawPlayerHands", "FirstPersonBody.DebugHandsCompare", function(hookHands, _, ply, _, _)
    if not pendingCompare then return end
    if not IsValid(hookHands) or not IsValid(ply) then return end

    pendingCompare = false

    local apiHands = ply:GetHands()
    if not IsValid(apiHands) then
        print("[FPB][HandsCompare] hookHands valid, but Player:GetHands() returned an invalid entity")
        return
    end

    hookHands:SetupBones()
    if apiHands ~= hookHands then
        apiHands:SetupBones()
    end

    local hookModel, apiModel = hookHands:GetModel(), apiHands:GetModel()
    local sameEntity = apiHands == hookHands

    print(string.format(
        "[FPB][HandsCompare] sameEntity=%s sameEntIndex=%s sameCreationID=%s hookEntIndex=%d apiEntIndex=%d hookCreationID=%s apiCreationID=%s hookModel=%s apiModel=%s sameModel=%s",
        tostring(sameEntity),
        tostring(hookHands:EntIndex() == apiHands:EntIndex()),
        tostring(hookHands:GetCreationID() == apiHands:GetCreationID()),
        hookHands:EntIndex(),
        apiHands:EntIndex(),
        tostring(hookHands:GetCreationID()),
        tostring(apiHands:GetCreationID()),
        hookModel,
        apiModel,
        tostring(hookModel == apiModel)
    ))

    local boneCount = hookHands:GetBoneCount()
    local apiBoneCount = apiHands:GetBoneCount()
    print(string.format(
        "[FPB][HandsCompare] hookBoneCount=%d apiBoneCount=%d sameBoneCount=%s",
        boneCount,
        apiBoneCount,
        tostring(boneCount == apiBoneCount)
    ))

    for i = 0, boneCount - 1 do
        local name = hookHands:GetBoneName(i)
        local hookPos, hookAng = hookHands:GetBonePosition(i)
        local apiBone = apiHands:LookupBone(name)
        local apiPos, apiAng

        if apiBone then
            apiPos, apiAng = apiHands:GetBonePosition(apiBone)
        end

        print(string.format(
            "[FPB][HandsCompareBone] name=%s hookBoneId=%d apiBoneId=%s sameBoneId=%s hookPos=%s apiPos=%s posDistance=%s hookAng=%s apiAng=%s angleMaxDelta=%s",
            name,
            i,
            apiBone ~= nil and tostring(apiBone) or "nil",
            tostring(apiBone == i),
            FormatVector(hookPos),
            FormatVector(apiPos),
            FormatDistance(hookPos, apiPos),
            FormatAngle(hookAng),
            FormatAngle(apiAng),
            FormatMaxAngleDelta(hookAng, apiAng)
        ))
    end
end)
