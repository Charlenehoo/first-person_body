-- Experimental manual movement-hull offset.
--
-- The three offset ConVars are client ConVars with the userinfo flag, so the
-- server can read the same per-player values with Player:GetInfoNum(). Every
-- realm applies the offsets to its own Player entity: the client to
-- LocalPlayer(), the server to each player. Both standing and duck hulls are
-- shifted by the same offset on the SetHull mins/maxs axes.
local FpbConfig = include("first_person_body/client/fpb_config.lua")

local FpbHullOffsets = {}

local HULL_CONVARS = FpbConfig.HullOffsetConVars

local BASE_STANDING_MIN = "fpbHullOffsetBaseStandingMin"
local BASE_STANDING_MAX = "fpbHullOffsetBaseStandingMax"
local BASE_DUCK_MIN = "fpbHullOffsetBaseDuckMin"
local BASE_DUCK_MAX = "fpbHullOffsetBaseDuckMax"

local function RoundHullValue(value)
    return math.Round(value, 2)
end

local function VectorsEqual(a, b)
    return a ~= nil and b ~= nil and a:IsEqualTol(b, 0.01)
end

---@return boolean
function FpbHullOffsets.IsDisabledForPlayer(ply)
    if CLIENT then
        local convar = GetConVar("fpb_disabled")
        return convar ~= nil and convar:GetBool()
    end

    return ply:GetInfoNum("fpb_disabled", 0) ~= 0
end

---@return Vector|nil
local function GetClientOffsets()
    local x = GetConVar(HULL_CONVARS.x)
    local y = GetConVar(HULL_CONVARS.y)
    local z = GetConVar(HULL_CONVARS.z)
    if not x or not y or not z then return nil end

    return Vector(x:GetFloat(), y:GetFloat(), z:GetFloat())
end

---@param ply Player
---@return Vector
local function GetServerOffsets(ply)
    return Vector(
        ply:GetInfoNum(HULL_CONVARS.x, 0),
        ply:GetInfoNum(HULL_CONVARS.y, 0),
        ply:GetInfoNum(HULL_CONVARS.z, 0)
    )
end

---@param ply Player
---@param plyTable table
---@return boolean
local function CaptureBaseHull(ply, plyTable)
    local standingMin, standingMax = ply:GetHull()
    local duckMin, duckMax = ply:GetHullDuck()
    if not standingMin or not standingMax or not duckMin or not duckMax then return false end

    -- A not-yet-spawned player can still report the default hull; guard against
    -- an empty/zero hull ever being stored as the restore baseline.
    if standingMax.z <= 0 or duckMax.z <= 0 then return false end

    plyTable[BASE_STANDING_MIN] = Vector(standingMin)
    plyTable[BASE_STANDING_MAX] = Vector(standingMax)
    plyTable[BASE_DUCK_MIN] = Vector(duckMin)
    plyTable[BASE_DUCK_MAX] = Vector(duckMax)
    return true
end

---@param ply Player
---@param plyTable table
local function RestoreBaseHull(ply, plyTable)
    local standingMin = plyTable[BASE_STANDING_MIN]
    local standingMax = plyTable[BASE_STANDING_MAX]
    local duckMin = plyTable[BASE_DUCK_MIN]
    local duckMax = plyTable[BASE_DUCK_MAX]

    plyTable[BASE_STANDING_MIN] = nil
    plyTable[BASE_STANDING_MAX] = nil
    plyTable[BASE_DUCK_MIN] = nil
    plyTable[BASE_DUCK_MAX] = nil

    if not standingMin or not standingMax or not duckMin or not duckMax then return end

    local currentStandingMin, currentStandingMax = ply:GetHull()
    if not VectorsEqual(currentStandingMin, standingMin) or not VectorsEqual(currentStandingMax, standingMax) then
        ply:SetHull(Vector(standingMin), Vector(standingMax))
    end

    local currentDuckMin, currentDuckMax = ply:GetHullDuck()
    if not VectorsEqual(currentDuckMin, duckMin) or not VectorsEqual(currentDuckMax, duckMax) then
        ply:SetHullDuck(Vector(duckMin), Vector(duckMax))
    end
end

---@param base Vector
---@param offsets Vector
---@return Vector
local function ShiftHullVector(base, offsets)
    return Vector(
        RoundHullValue(base.x + offsets.x),
        RoundHullValue(base.y + offsets.y),
        RoundHullValue(base.z + offsets.z)
    )
end

---@param ply Player
---@param offsets Vector|nil nil or zero restores the captured baseline
local function ApplyToPlayer(ply, offsets)
    if not IsValid(ply) then return end

    local plyTable = ply:GetTable()
    local active = offsets ~= nil and (offsets.x ~= 0 or offsets.y ~= 0 or offsets.z ~= 0)

    if not active then
        if plyTable[BASE_STANDING_MIN] ~= nil then
            RestoreBaseHull(ply, plyTable)
        end
        return
    end

    if plyTable[BASE_STANDING_MIN] == nil and not CaptureBaseHull(ply, plyTable) then
        return
    end

    local standingMin = ShiftHullVector(plyTable[BASE_STANDING_MIN], offsets)
    local standingMax = ShiftHullVector(plyTable[BASE_STANDING_MAX], offsets)
    local duckMin = ShiftHullVector(plyTable[BASE_DUCK_MIN], offsets)
    local duckMax = ShiftHullVector(plyTable[BASE_DUCK_MAX], offsets)

    local currentStandingMin, currentStandingMax = ply:GetHull()
    if not VectorsEqual(currentStandingMin, standingMin) or not VectorsEqual(currentStandingMax, standingMax) then
        ply:SetHull(standingMin, standingMax)
    end

    local currentDuckMin, currentDuckMax = ply:GetHullDuck()
    if not VectorsEqual(currentDuckMin, duckMin) or not VectorsEqual(currentDuckMax, duckMax) then
        ply:SetHullDuck(duckMin, duckMax)
    end
end

local function EnsureClientHullConVars()
    FpbConfig.GetConVar(HULL_CONVARS.x)
    FpbConfig.GetConVar(HULL_CONVARS.y)
    FpbConfig.GetConVar(HULL_CONVARS.z)
end

local function ApplyHullOffsets()
    if CLIENT then
        local ply = LocalPlayer()
        if not IsValid(ply) then return end

        if not ply:Alive() or FpbHullOffsets.IsDisabledForPlayer(ply) then
            ApplyToPlayer(ply, nil)
            return
        end

        -- Hull ConVars are created lazily so a startup with fpb_disabled=1 does
        -- not create any FPB ConVar beyond fpb_disabled itself.
        EnsureClientHullConVars()
        ApplyToPlayer(ply, GetClientOffsets())
        return
    end

    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) then
            if not ply:Alive() or FpbHullOffsets.IsDisabledForPlayer(ply) then
                ApplyToPlayer(ply, nil)
            else
                ApplyToPlayer(ply, GetServerOffsets(ply))
            end
        end
    end
end

hook.Add("Think", "FirstPersonBody.HullOffsets", ApplyHullOffsets)

return FpbHullOffsets
