if not CLIENT then return end

local HOOK_PREFIX = "FirstPersonBody."
local DISABLED_CONVAR_NAME = "fpb_disabled"
local DISABLED_CONVAR_CALLBACK = "FirstPersonBody.DisabledSwitch"

local FpbConfigClass = include("first_person_body/client/fpb_config.lua")
local disabledConVar = FpbConfigClass.GetConVar(DISABLED_CONVAR_NAME)

local function RemoveHooks()
    hook.Remove("Think", HOOK_PREFIX .. "EnsureBody")
    hook.Remove("Think", HOOK_PREFIX .. "EnsureHands")
    hook.Remove("RenderScene", HOOK_PREFIX .. "SyncBody")
    hook.Remove("RenderScene", HOOK_PREFIX .. "SyncHands")
    hook.Remove("PostDrawPlayerHands", HOOK_PREFIX .. "DrawHandsAfterPlayerHands")
    hook.Remove("PreDrawPlayerHands", HOOK_PREFIX .. "HideNativeHands")
    hook.Remove("CalcView", HOOK_PREFIX .. "CalcView")
    hook.Remove("CalcViewModelView", HOOK_PREFIX .. "CalcViewModelView")
    hook.Remove("CreateMove", HOOK_PREFIX .. "CreateMove")
end

-- Lua refresh leaves the previous application instance and its clientside body alive.
local previous = _G.FirstPersonBody
if previous then
    RemoveHooks()
    if previous._Shutdown then
        previous:_Shutdown()
    elseif previous.Shutdown then
        previous:Shutdown()
    end
end

local AppClass
local app = nil

--- Defers all runtime module includes (and their convars) while fpb_disabled is
--- on, so a disabled startup behaves like an uninstalled addon. Only
--- fpb_config.lua (pure definitions) and the fpb_disabled ConVar are loaded at
--- startup. Includes are also re-run when a Lua refresh reloads this file,
--- which is safe because every class module is a plain table definition.
local function LoadModules()
    if AppClass then return end

    local log = include("first_person_body/client/charlene_log.lua")
    local logLevelConVar = FpbConfigClass.GetConVar("fpb_log_level")
    local function ApplyLogLevel()
        local levelName = string.upper(logLevelConVar:GetString())
        log.CurrentLevel = log.Level[levelName] or log.Level.WARN
    end
    ApplyLogLevel()
    cvars.AddChangeCallback("fpb_log_level", ApplyLogLevel, "FirstPersonBody.LogLevel")

    AppClass = include("first_person_body/client/fpb_app.lua")
end

local function StartFirstPersonBody()
    if app then return end

    LoadModules()
    local instance = AppClass.new()
    app = instance
    _G.FirstPersonBody = instance
    instance:_StartFovSync()

    hook.Add("Think", HOOK_PREFIX .. "EnsureBody", function()
        instance:_EnsureBody()
    end)

    hook.Add("Think", HOOK_PREFIX .. "EnsureHands", function()
        instance:_EnsureHands()
    end)

    hook.Add("RenderScene", HOOK_PREFIX .. "SyncBody", function(origin, angles)
        instance:_SyncBody(origin, angles)
    end)

    hook.Add("RenderScene", HOOK_PREFIX .. "SyncHands", function()
        instance:_SyncHands()
    end)

    hook.Add("PostDrawPlayerHands", HOOK_PREFIX .. "DrawHandsAfterPlayerHands",
        function(hands, vm, ply, weapon, flags)
            instance:_DrawHandsAfterPlayerHands(hands, vm, ply, weapon, flags)
        end)

    hook.Add("PreDrawPlayerHands", HOOK_PREFIX .. "HideNativeHands", function(hands, _, ply)
        if instance:ShouldHideNativeHands(hands, ply) then return true end
    end)

    hook.Add("CalcView", HOOK_PREFIX .. "CalcView", function(ply, origin, angles, fov, znear, zfar)
        return instance:_CalcView(ply, origin, angles, fov, znear, zfar)
    end)

    hook.Add("CalcViewModelView", HOOK_PREFIX .. "CalcViewModelView",
        function(wep, vm, oldEyePos, oldEyeAng, eyePos, eyeAng)
            return instance:_CalcViewModelView(wep, vm, oldEyePos, oldEyeAng, eyePos, eyeAng)
        end)

    hook.Add("CreateMove", HOOK_PREFIX .. "CreateMove", function(cmd)
        instance:_CreateMove(cmd)
    end)
end

local function StopFirstPersonBody()
    if not app then return end

    local instance = app
    app = nil
    RemoveHooks()
    instance:_Shutdown()
end

local function ApplyDisabledSwitch()
    if disabledConVar and disabledConVar:GetBool() then
        StopFirstPersonBody()
        return
    end

    StartFirstPersonBody()
end

cvars.AddChangeCallback(DISABLED_CONVAR_NAME, function()
    ApplyDisabledSwitch()
end, DISABLED_CONVAR_CALLBACK)

ApplyDisabledSwitch()
