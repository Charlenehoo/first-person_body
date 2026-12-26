if not SERVER then return end

local FpbStamina = FpbStamina
local TIMER_NAME = "FirstPersonBody.Stamina"

local enabledConVar = GetConVar("fpb_stamina_enabled")
local maxConVar = GetConVar("fpb_stamina_max")
local drainConVar = GetConVar("fpb_stamina_drain")
local regenConVar = GetConVar("fpb_stamina_regen")
local regenDelayConVar = GetConVar("fpb_stamina_regen_delay")
local exhaustAtConVar = GetConVar("fpb_stamina_exhaust_at")
local resumeAtConVar = GetConVar("fpb_stamina_resume_at")

---@return number
local function GetMaxStamina()
    return math.max(1, maxConVar:GetFloat())
end

---@param ply Player
---@return FpbStaminaState
local function ResetStamina(ply)
    local maximum = GetMaxStamina()
    ---@type FpbStaminaState
    local state = {
        value = maximum,
        exhausted = false,
        lastDrainTime = -1e9,
        lastTickTime = CurTime(),
    }

    ply.fpbStamina = state
    ply:SetNW2Float(FpbStamina.VALUE_KEY, maximum)
    ply:SetNW2Bool(FpbStamina.EXHAUSTED_KEY, false)
    return state
end

---@param ply Player
local function ClearStamina(ply)
    ply.fpbStamina = nil
    ply:SetNW2Float(FpbStamina.VALUE_KEY, GetMaxStamina())
    ply:SetNW2Bool(FpbStamina.EXHAUSTED_KEY, false)
end

--- True only while the player is actually moving under sprint input, not
--- merely holding IN_SPEED or standing still.
---@param ply Player
---@return boolean
local function IsSprinting(ply)
    if not ply:Alive() or ply:InVehicle() or ply:GetMoveType() ~= MOVETYPE_WALK then return false end
    if not ply:OnGround() or ply:Crouching() or ply:WaterLevel() >= 2 then return false end
    if not ply:KeyDown(IN_SPEED) then return false end

    local walkSpeed = math.max(ply:GetWalkSpeed(), 1)
    return ply:GetVelocity():Length2D() > walkSpeed * 1.05
end

---@param ply Player
---@param state FpbStaminaState
local function SyncStamina(ply, state)
    if ply:GetNW2Bool(FpbStamina.EXHAUSTED_KEY, false) ~= state.exhausted then
        ply:SetNW2Bool(FpbStamina.EXHAUSTED_KEY, state.exhausted)
    end

    local sent = ply:GetNW2Float(FpbStamina.VALUE_KEY, 0)
    if state.exhausted or math.abs(sent - state.value) >= 0.25 then
        ply:SetNW2Float(FpbStamina.VALUE_KEY, state.value)
    end
end

---@param ply Player
---@param now number
local function TickPlayer(ply, now)
    if not IsValid(ply) or not ply:IsPlayer() then return end

    local enabled = enabledConVar:GetBool() and ply:GetInfoNum("fpb_disabled", 0) == 0
    if not enabled then
        if ply.fpbStamina then ClearStamina(ply) end
        return
    end

    if not ply:Alive() then
        if ply.fpbStamina then ClearStamina(ply) end
        return
    end

    local state = ply.fpbStamina
    if not state then
        state = ResetStamina(ply)
    end

    local maximum = GetMaxStamina()
    local exhaustAt = math.Clamp(exhaustAtConVar:GetFloat(), 0, math.max(0, maximum - 0.1))
    local resumeAt = math.Clamp(resumeAtConVar:GetFloat(), exhaustAt + 0.1, maximum)
    local deltaTime = math.Clamp(now - (state.lastTickTime or now), 0, 0.5)
    state.lastTickTime = now
    state.value = math.min(state.value, maximum)

    if not state.exhausted and IsSprinting(ply) then
        state.value = math.max(0, state.value - drainConVar:GetFloat() * deltaTime)
        state.lastDrainTime = now
    elseif now - state.lastDrainTime >= regenDelayConVar:GetFloat() then
        state.value = math.min(maximum, state.value + regenConVar:GetFloat() * deltaTime)
    end

    if not state.exhausted and state.value <= exhaustAt then
        state.exhausted = true
    elseif state.exhausted and state.value >= resumeAt then
        state.exhausted = false
    end

    SyncStamina(ply, state)
end

timer.Remove(TIMER_NAME)
timer.Create(TIMER_NAME, FpbStamina.TICK_INTERVAL, 0, function()
    local now = CurTime()
    for _, ply in ipairs(player.GetAll()) do
        TickPlayer(ply, now)
    end
end)

hook.Add("PlayerSpawn", "FirstPersonBody.StaminaSpawn", function(ply)
    ResetStamina(ply)
end)

hook.Add("PlayerDeath", "FirstPersonBody.StaminaDeath", function(ply)
    ResetStamina(ply)
end)
