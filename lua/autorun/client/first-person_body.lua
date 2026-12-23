if not CLIENT then return end

local HOOK_PREFIX = "FirstPersonBody."

-- Composition root: the only place that knows both the Body and Camera submodules.
-- Lua refresh leaves the previous application instance and its clientside body alive.
local previous = _G.FirstPersonBody
if previous and previous.Shutdown then
    previous:Shutdown()
end

local ConfigClass = include("first_person_body/client/config.lua")
local BodyClass = include("first_person_body/client/body/body.lua")
local HandsClass = include("first_person_body/client/hands/hands.lua")
local EyeOriginClass = include("first_person_body/client/camera/eye_origin.lua")
local CalcViewClass = include("first_person_body/client/camera/calc_view.lua")
local ViewModelViewClass = include("first_person_body/client/camera/view_model_view.lua")
local FovSyncClass = include("first_person_body/client/camera/fov_sync.lua")
local AimCompensationClass = include("first_person_body/client/camera/aim_compensation.lua")

---@class FirstPersonBody
---@field Config FirstPersonBodyConfig
---@field private _body Body
---@field private _hands Hands
---@field private _calcView CalcView
---@field private _viewModelView ViewModelView
---@field private _fovSync FovSync
---@field private _aimCompensation AimCompensation
local App = {}
App.__index = App

---@return FirstPersonBody
function App.new()
    local config = ConfigClass.new()
    local eyeOrigin = EyeOriginClass.new(config.Camera)
    local aimCompensation = AimCompensationClass.new()

    return setmetatable({
        Config = config,
        _body = BodyClass.new(config.Body),
        _hands = HandsClass.new(),
        _calcView = CalcViewClass.new(eyeOrigin, aimCompensation),
        _viewModelView = ViewModelViewClass.new(eyeOrigin),
        _fovSync = FovSyncClass.new(),
        _aimCompensation = aimCompensation,
    }, App)
end

---@return Entity|nil
function App:GetBody()
    return self._body:Get()
end

---@return Entity|nil
function App:GetHands()
    return self._hands:Get()
end

function App:ClearBody()
    self._body:Clear()
end

function App:ClearHands()
    self._hands:Clear()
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

function App:EnsureHands()
    if not self.Config.Enabled then
        self._hands:Clear()
        return
    end

    local ply = LocalPlayer()
    if not IsValid(ply) then
        self._hands:Clear()
        return
    end

    self._hands:Ensure(ply)
end

---@param origin Vector
---@param angles Angle
function App:SyncBody(origin, angles)
    if not self.Config.Enabled then return end
    self._body:SetTransform(origin, angles.y)
end

function App:SyncHands()
    if not self.Config.Enabled then return end

    local ply = LocalPlayer()
    if not IsValid(ply) then return end

    self._hands:SetTransformFromSource(ply)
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

---@param cmd CUserCmd
function App:CreateMove(cmd)
    if not self.Config.Enabled then
        self._aimCompensation:Reset()
        return
    end

    self._aimCompensation:OnCreateMove(cmd)
end

function App:Shutdown()
    hook.Remove("Think", HOOK_PREFIX .. "EnsureBody")
    hook.Remove("Think", HOOK_PREFIX .. "EnsureHands")
    hook.Remove("RenderScene", HOOK_PREFIX .. "SyncBody")
    hook.Remove("RenderScene", HOOK_PREFIX .. "SyncHands")
    hook.Remove("CalcView", HOOK_PREFIX .. "CalcView")
    hook.Remove("CalcViewModelView", HOOK_PREFIX .. "CalcViewModelView")
    hook.Remove("CreateMove", HOOK_PREFIX .. "CreateMove")
    self._body:Clear()
    self._hands:Clear()
    self._fovSync:Stop()
    self._aimCompensation:Reset()

    if _G.FirstPersonBody == self then
        _G.FirstPersonBody = nil
    end
end

local app = App.new()
_G.FirstPersonBody = app
app._fovSync:Start()

hook.Add("Think", HOOK_PREFIX .. "EnsureBody", function()
    app:EnsureBody()
end)

hook.Add("Think", HOOK_PREFIX .. "EnsureHands", function()
    app:EnsureHands()
end)

hook.Add("RenderScene", HOOK_PREFIX .. "SyncBody", function(origin, angles)
    app:SyncBody(origin, angles)
end)

hook.Add("RenderScene", HOOK_PREFIX .. "SyncHands", function()
    app:SyncHands()
end)

hook.Add("CalcView", HOOK_PREFIX .. "CalcView", function(ply, origin, angles, fov, znear, zfar)
    return app:CalcView(ply, origin, angles, fov, znear, zfar)
end)

hook.Add("CalcViewModelView", HOOK_PREFIX .. "CalcViewModelView", function(wep, vm, oldEyePos, oldEyeAng, eyePos, eyeAng)
    return app:CalcViewModelView(wep, vm, oldEyePos, oldEyeAng, eyePos, eyeAng)
end)

hook.Add("CreateMove", HOOK_PREFIX .. "CreateMove", function(cmd)
    app:CreateMove(cmd)
end)
