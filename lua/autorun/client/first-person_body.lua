if not CLIENT then return end

local HOOK_PREFIX = "FirstPersonBody."

-- Lua refresh leaves the previous application instance and its clientside body alive.
local previous = _G.FirstPersonBody
if previous and previous.Shutdown then
    previous:Shutdown()
end

local ConfigClass = include("first_person_body/client/config.lua")
local BonesClass = include("first_person_body/client/bones.lua")
local PoseClass = include("first_person_body/client/pose.lua")
local BodyClass = include("first_person_body/client/body.lua")
local SyncClass = include("first_person_body/client/sync.lua")
local EyeOriginClass = include("first_person_body/client/eye_origin.lua")
local CalcViewClass = include("first_person_body/client/calc_view.lua")
local ViewModelViewClass = include("first_person_body/client/view_model_view.lua")

---@class FirstPersonBody
---@field Config FirstPersonBodyConfig
---@field private _body Body
---@field private _sync Sync
---@field private _calcView CalcView
---@field private _viewModelView ViewModelView
local App = {}
App.__index = App

---@return FirstPersonBody
function App.new()
    local config = ConfigClass.new()
    local bones = BonesClass.new()
    local pose = PoseClass.new(config, bones)
    local eyeOrigin = EyeOriginClass.new(config)

    return setmetatable({
        Config = config,
        _body = BodyClass.new(config, pose),
        _sync = SyncClass.new(config),
        _calcView = CalcViewClass.new(eyeOrigin),
        _viewModelView = ViewModelViewClass.new(eyeOrigin),
    }, App)
end

---@return Entity|nil
function App:GetBody()
    return self._body:Get()
end

function App:ClearBody()
    self._body:Clear()
end

function App:EnsureBody()
    if not self.Config.Enabled then
        self._body:Clear()
        return
    end

    local ply = LocalPlayer()
    if not IsValid(ply) then
        self._body:Clear()
        return
    end

    self._body:Ensure(ply)
end

---@param origin Vector
---@param angles Angle
function App:SyncBody(origin, angles)
    if not self.Config.Enabled then return end

    local ply = LocalPlayer()
    local body = self._body:Get()
    if not IsValid(ply) or not body then return end

    self._sync:Apply(ply, body, origin, angles)
end

---@param ply Player
---@param origin Vector
---@param angles Angle
---@param fov number
---@param znear number
---@param zfar number
---@return CamData|nil
function App:CalcView(ply, origin, angles, fov, znear, zfar)
    if not self.Config.Enabled then return nil end
    return self._calcView:Calculate(ply, origin, angles, fov, znear, zfar)
end

---@param wep Weapon
---@param vm Entity
---@param oldEyePos Vector
---@param oldEyeAng Angle
---@param eyePos Vector
---@param eyeAng Angle
---@return Vector|nil
---@return Angle|nil
function App:CalcViewModelView(wep, vm, oldEyePos, oldEyeAng, eyePos, eyeAng)
    if not self.Config.Enabled then return nil end
    return self._viewModelView:Calculate(wep, vm, oldEyePos, oldEyeAng, eyePos, eyeAng)
end

function App:Shutdown()
    hook.Remove("Think", HOOK_PREFIX .. "EnsureBody")
    hook.Remove("RenderScene", HOOK_PREFIX .. "SyncBody")
    hook.Remove("CalcView", HOOK_PREFIX .. "CalcView")
    hook.Remove("CalcViewModelView", HOOK_PREFIX .. "CalcViewModelView")
    self._body:Clear()

    if _G.FirstPersonBody == self then
        _G.FirstPersonBody = nil
    end
end

local app = App.new()
_G.FirstPersonBody = app

hook.Add("Think", HOOK_PREFIX .. "EnsureBody", function()
    app:EnsureBody()
end)

hook.Add("RenderScene", HOOK_PREFIX .. "SyncBody", function(origin, angles)
    app:SyncBody(origin, angles)
end)

hook.Add("CalcView", HOOK_PREFIX .. "CalcView", function(ply, origin, angles, fov, znear, zfar)
    return app:CalcView(ply, origin, angles, fov, znear, zfar)
end)

hook.Add("CalcViewModelView", HOOK_PREFIX .. "CalcViewModelView", function(wep, vm, oldEyePos, oldEyeAng, eyePos, eyeAng)
    return app:CalcViewModelView(wep, vm, oldEyePos, oldEyeAng, eyePos, eyeAng)
end)
