local FpbStamina = FpbStamina or {}

local enabledConVar = GetConVar("fpb_stamina_enabled")
local maxStaminaConVar = GetConVar("fpb_stamina_max")

---@param ply Player
---@return boolean
local function IsDisabledForPlayer(ply)
    if CLIENT then
        local disabled = GetConVar("fpb_disabled")
        return disabled ~= nil and disabled:GetBool()
    end

    return ply:GetInfoNum("fpb_disabled", 0) ~= 0
end

---@param ply Player|nil
---@return boolean
function FpbStamina.IsEnabledFor(ply)
    if not ply or not ply:IsValid() then return false end
    if not enabledConVar or not enabledConVar:GetBool() then return false end
    return not IsDisabledForPlayer(ply)
end

--- Returns the replicated server-authoritative body stamina value.
---@param ply Player|nil
---@return number
function FpbStamina.Get(ply)
    if not ply or not ply:IsValid() then return 0 end
    local fallback = maxStaminaConVar and maxStaminaConVar:GetFloat() or 100
    return ply:GetNW2Float(FpbStamina.VALUE_KEY, fallback)
end

--- Returns the latched exhausted state. While false the resource does not
--- change any player behaviour; while true the client and server only remove
--- IN_SPEED from the command.
---@param ply Player|nil
---@return boolean
function FpbStamina.IsExhausted(ply)
    if not ply or not ply:IsValid() or not FpbStamina.IsEnabledFor(ply) then return false end
    return ply:GetNW2Bool(FpbStamina.EXHAUSTED_KEY, false)
end

-- This hook runs on both realms. The server removes IN_SPEED authoritatively;
-- the client applies the replicated latch to keep prediction in step.
hook.Add("StartCommand", "FirstPersonBody.StaminaSprintGate", function(ply, cmd)
    if not ply or not ply:IsValid() or not cmd then return end
    if not FpbStamina.IsEnabledFor(ply) then return end
    if ply:GetNW2Bool(FpbStamina.EXHAUSTED_KEY, false) then
        cmd:RemoveKey(IN_SPEED)
    end
end)
