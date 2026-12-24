-- Read-only bounds diagnostics: compares the movement hull with the Player and
-- FpbBody bounding boxes for the wall/camera clipping investigation. This file
-- only queues and prints numbers; it does not alter collision, camera or Body.
local pending = false

local function FormatVector(vec)
    if not vec then return "nil" end
    return string.format("(%.3f, %.3f, %.3f)", vec.x, vec.y, vec.z)
end

local function FormatAngle(ang)
    if not ang then return "nil" end
    return string.format("(p=%.3f, y=%.3f, r=%.3f)", ang.p, ang.y, ang.r)
end

local function PrintBounds(label, mins, maxs)
    if not mins or not maxs then
        print(label .. " unavailable")
        return
    end

    print(string.format(
        "%s min=%s max=%s size=%s",
        label,
        FormatVector(mins),
        FormatVector(maxs),
        FormatVector(maxs - mins)
    ))
end

--- Transforms the eight corners of a local AABB into a world-space AABB.
---@param ent Entity
---@param mins Vector
---@param maxs Vector
---@return Vector|nil
---@return Vector|nil
local function TransformBoundsToWorld(ent, mins, maxs)
    if not mins or not maxs then return nil end

    local worldMin = Vector(math.huge, math.huge, math.huge)
    local worldMax = Vector(-math.huge, -math.huge, -math.huge)

    for i = 0, 7 do
        local corner = Vector(
            (i % 2 == 1) and maxs.x or mins.x,
            (i % 4 >= 2) and maxs.y or mins.y,
            (i >= 4) and maxs.z or mins.z
        )
        local world = ent:LocalToWorld(corner)

        worldMin.x = math.min(worldMin.x, world.x)
        worldMin.y = math.min(worldMin.y, world.y)
        worldMin.z = math.min(worldMin.z, world.z)
        worldMax.x = math.max(worldMax.x, world.x)
        worldMax.y = math.max(worldMax.y, world.y)
        worldMax.z = math.max(worldMax.z, world.z)
    end

    return worldMin, worldMax
end

---@param label string
---@param ent Entity
local function PrintEntityModelBounds(label, ent)
    local modelMin, modelMax = ent:GetModelBounds()
    PrintBounds(label, modelMin, modelMax)

    local worldMin, worldMax = TransformBoundsToWorld(ent, modelMin, modelMax)
    PrintBounds(label .. "World", worldMin, worldMax)
end

---@param ply Player
---@param viewOrigin Vector
---@param viewAngles Angle
local function PrintPlayerBounds(ply, viewOrigin, viewAngles)
    local flags = ply:GetFlags()
    local ducked = bit.band(flags, FL_ANIMDUCKING) ~= 0

    print(string.format(
        "[FPB][Bounds] camera origin=%s angles=%s",
        FormatVector(viewOrigin),
        FormatAngle(viewAngles)
    ))
    print(string.format(
        "[FPB][Bounds] player model=%s pos=%s angles=%s ducked=%s inVehicle=%s eyePos=%s eyeAngles=%s",
        ply:GetModel(),
        FormatVector(ply:GetPos()),
        FormatAngle(ply:GetAngles()),
        tostring(ducked),
        tostring(ply:InVehicle()),
        FormatVector(ply:EyePos()),
        FormatAngle(ply:EyeAngles())
    ))

    local hullMin, hullMax = ply:GetHull()
    PrintBounds("[FPB][Bounds] playerHull", hullMin, hullMax)
    if hullMin and hullMax then
        local pos = ply:GetPos()
        PrintBounds("[FPB][Bounds] playerHullWorld", pos + hullMin, pos + hullMax)
    end
    PrintBounds("[FPB][Bounds] playerHullDuck", ply:GetHullDuck())
    PrintBounds("[FPB][Bounds] playerCollision", ply:GetCollisionBounds())
    PrintBounds("[FPB][Bounds] playerOBB", ply:OBBMins(), ply:OBBMaxs())
    PrintEntityModelBounds("[FPB][Bounds] playerModel", ply)
    PrintBounds("[FPB][Bounds] playerRender", ply:GetRenderBounds())
    PrintBounds("[FPB][Bounds] playerWorldSpaceAABB", ply:WorldSpaceAABB())
end

---@param fpb FirstPersonBody
---@param ply Player
local function PrintBodyBounds(fpb, ply)
    local body = fpb:GetBody()
    if not body or not body:IsValid() then
        print("[FPB][Bounds] body=nil")
        return
    end

    print(string.format(
        "[FPB][Bounds] body model=%s pos=%s angles=%s parent=%s parentIsPlayer=%s",
        body:GetModel(),
        FormatVector(body:GetPos()),
        FormatAngle(body:GetAngles()),
        IsValid(body:GetParent()) and body:GetParent():GetClass() or "nil",
        tostring(body:GetParent() == ply)
    ))

    PrintBounds("[FPB][Bounds] bodyCollision", body:GetCollisionBounds())
    PrintBounds("[FPB][Bounds] bodyOBB", body:OBBMins(), body:OBBMaxs())
    PrintEntityModelBounds("[FPB][Bounds] bodyModel", body)
    PrintBounds("[FPB][Bounds] bodyRender", body:GetRenderBounds())
    PrintBounds("[FPB][Bounds] bodyWorldSpaceAABB", body:WorldSpaceAABB())
end

concommand.Add("fpb_debug_bounds", function()
    if not FirstPersonBody or not IsValid(LocalPlayer()) then
        print("[FPB][Bounds] unavailable (FirstPersonBody or LocalPlayer invalid)")
        return
    end

    pending = true
    print("[FPB][Bounds] snapshot queued; printing on the next RenderScene")
end)

hook.Add("RenderScene", "FirstPersonBody.DebugBounds", function(origin, angles)
    if not pending then return end
    pending = false

    local fpb = FirstPersonBody
    local ply = LocalPlayer()
    if not fpb or not IsValid(ply) then
        print("[FPB][Bounds] unavailable (FirstPersonBody or LocalPlayer invalid)")
        return
    end

    PrintPlayerBounds(ply, origin, angles)
    PrintBodyBounds(fpb, ply)
end)
