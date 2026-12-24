---@class FpbFovSync
---@field private _fovDesired ConVar|nil
---@field private _viewmodelFov ConVar|nil
---@field private _viewState FpbViewState|nil
---@field private _started boolean
---@field private _applying boolean
---@field private _savedViewModelFov string|nil
---@field private _patchedWeapon Weapon|nil
---@field private _originalViewModelFov function|nil
local FpbFovSync = {}
FpbFovSync.__index = FpbFovSync

local FpbConfigClass = include("first_person_body/client/fpb_config.lua")

local FOV_DESIRED_NAME = "fov_desired"
local VIEWMODEL_FOV_NAME = "viewmodel_fov"
local INDEPENDENT_VIEWMODEL_FOV_NAME = "fpb_debug_independent_viewmodel_fov"
local FOV_DESIRED_IDENTIFIER = "FirstPersonBody.FpbFovSync.fov_desired"
local VIEWMODEL_FOV_IDENTIFIER = "FirstPersonBody.FpbFovSync.viewmodel_fov"
local INDEPENDENT_VIEWMODEL_FOV_IDENTIFIER =
    "FirstPersonBody.FpbFovSync.independent_viewmodel_fov"

---@return FpbFovSync
function FpbFovSync.new(viewState)
    return setmetatable({
        _fovDesired = nil,
        _viewmodelFov = nil,
        _viewState = viewState,
        _started = false,
        _applying = false,
        _savedViewModelFov = nil,
        _patchedWeapon = nil,
        _originalViewModelFov = nil,
    }, FpbFovSync)
end

function FpbFovSync:Apply()
    local fovDesired = self._fovDesired
    local viewmodelFov = self._viewmodelFov
    if not fovDesired or not viewmodelFov then return end
    local independent = FpbConfigClass.GetConVar(INDEPENDENT_VIEWMODEL_FOV_NAME)
    if independent and independent:GetBool() then return end
    if viewmodelFov:GetFloat() == fovDesired:GetFloat() then return end

    self._applying = true
    RunConsoleCommand(VIEWMODEL_FOV_NAME, fovDesired:GetString())
    self._applying = false
end

function FpbFovSync:RestoreSavedViewModelFov()
    local original = self._savedViewModelFov
    if not original or original == "" then return end

    self._applying = true
    RunConsoleCommand(VIEWMODEL_FOV_NAME, original)
    self._applying = false
end

function FpbFovSync:Start()
    if self._started then return end

    self._fovDesired = GetConVar(FOV_DESIRED_NAME)
    self._viewmodelFov = GetConVar(VIEWMODEL_FOV_NAME)
    if not self._fovDesired or not self._viewmodelFov then return end
    FpbConfigClass.GetConVar(INDEPENDENT_VIEWMODEL_FOV_NAME)

    self._started = true
    self._savedViewModelFov = self._viewmodelFov:GetString()

    cvars.AddChangeCallback(FOV_DESIRED_NAME, function()
        if not self._applying then
            self:Apply()
        end
    end, FOV_DESIRED_IDENTIFIER)

    cvars.AddChangeCallback(VIEWMODEL_FOV_NAME, function()
        if not self._applying then
            self:Apply()
        end
    end, VIEWMODEL_FOV_IDENTIFIER)

    cvars.AddChangeCallback(INDEPENDENT_VIEWMODEL_FOV_NAME, function()
        local independent = FpbConfigClass.GetConVar(INDEPENDENT_VIEWMODEL_FOV_NAME)
        self:RestorePatchedWeapon()
        if independent and independent:GetBool() then
            self:RestoreSavedViewModelFov()
        else
            self:Apply()
        end
    end, INDEPENDENT_VIEWMODEL_FOV_IDENTIFIER)

    self:Apply()
end

function FpbFovSync:RestorePatchedWeapon()
    local weapon = self._patchedWeapon
    if IsValid(weapon) and self._originalViewModelFov then
        weapon.GetViewModelFOV = self._originalViewModelFov
    end

    self._patchedWeapon = nil
    self._originalViewModelFov = nil
end

--- ARC9 weapons use their own GetViewModelFOV and do not read the
--- viewmodel_fov convar. Keep their viewmodel pass on the same FOV as the
--- final CalcView result so world-rendered Hands keep the same projection.
---@param ply Player|nil
---@param enabled boolean
function FpbFovSync:SyncActiveWeapon(ply, enabled)
    local independent = FpbConfigClass.GetConVar(INDEPENDENT_VIEWMODEL_FOV_NAME)
    local weapon = enabled and not (independent and independent:GetBool())
        and ply and ply:IsValid() and ply:GetActiveWeapon() or nil
    if not weapon or not weapon:IsValid() or not weapon.ARC9 then
        self:RestorePatchedWeapon()
        return
    end

    if weapon == self._patchedWeapon then return end
    self:RestorePatchedWeapon()

    local original = weapon and weapon.GetViewModelFOV
    if type(original) ~= "function" then return end

    self._patchedWeapon = weapon
    self._originalViewModelFov = original
    weapon.GetViewModelFOV = function(weaponEntity)
        local fov = self._viewState and self._viewState:GetFov()
        if fov and fov > 0 then
            return fov
        end
        return original(weaponEntity)
    end
end

function FpbFovSync:Stop()
    if not self._started then return end

    self._started = false
    self:RestorePatchedWeapon()
    cvars.RemoveChangeCallback(FOV_DESIRED_NAME, FOV_DESIRED_IDENTIFIER)
    cvars.RemoveChangeCallback(VIEWMODEL_FOV_NAME, VIEWMODEL_FOV_IDENTIFIER)
    cvars.RemoveChangeCallback(INDEPENDENT_VIEWMODEL_FOV_NAME, INDEPENDENT_VIEWMODEL_FOV_IDENTIFIER)

    self:RestoreSavedViewModelFov()
    self._savedViewModelFov = nil
end

return FpbFovSync
