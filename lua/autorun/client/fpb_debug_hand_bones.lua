local pending = false

local function FormatVector(vec)
    if not vec then return "nil" end
    return string.format("(%.3f, %.3f, %.3f)", vec.x, vec.y, vec.z)
end

local function FormatAngle(ang)
    if not ang then return "nil" end
    return string.format("(p=%.3f, y=%.3f, r=%.3f)", ang.p, ang.y, ang.r)
end

concommand.Add("fpb_debug_hand_bones", function()
    pending = true
    print("[FPB][debug] hand bone dump queued; it will print on the next PostDrawPlayerHands call")
end)

hook.Add("PostDrawPlayerHands", "FirstPersonBody.DebugHandBones", function(hands, vm, ply, wep, flags)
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
            "[FPB][HandBone] id=%d name=%s handPos=%s handAng=%s playerId=%s playerPos=%s playerAng=%s",
            i,
            name,
            FormatVector(handPos),
            FormatAngle(handAng),
            playerBone ~= nil and tostring(playerBone) or "nil",
            FormatVector(playerPos),
            FormatAngle(playerAng)
        ))
    end
end)
