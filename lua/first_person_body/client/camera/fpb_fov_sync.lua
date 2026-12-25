---@class FpbFovSync
---@field private _fovDesired ConVar|nil
---@field private _viewmodelFov ConVar|nil
---@field private _viewState FpbViewState|nil
---@field private _started boolean
---@field private _applying boolean
---@field private _savedViewModelFov string|nil
---@field private _patchedWeapon Weapon|nil
---@field private _patchedWeaponKind "arc9"|"toolgun"|nil
---@field private _originalViewModelFov function|nil
---@field private _originalWeaponViewModelFov number|nil
local FpbFovSync = {}
FpbFovSync.__index = FpbFovSync

local FOV_DESIRED_NAME = "fov_desired"
local VIEWMODEL_FOV_NAME = "viewmodel_fov"
local FOV_DESIRED_IDENTIFIER = "FirstPersonBody.FpbFovSync.fov_desired"
local VIEWMODEL_FOV_IDENTIFIER = "FirstPersonBody.FpbFovSync.viewmodel_fov"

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
        _patchedWeaponKind = nil,
        _originalViewModelFov = nil,
        _originalWeaponViewModelFov = nil,
    }, FpbFovSync)
end

function FpbFovSync:Apply()
    local fovDesired = self._fovDesired
    local viewmodelFov = self._viewmodelFov
    if not fovDesired or not viewmodelFov then return end
    if viewmodelFov:GetFloat() == fovDesired:GetFloat() then return end

    self._applying = true
    RunConsoleCommand(VIEWMODEL_FOV_NAME, fovDesired:GetString())
    self._applying = false
end

function FpbFovSync:Start()
    if self._started then return end

    self._fovDesired = GetConVar(FOV_DESIRED_NAME)
    self._viewmodelFov = GetConVar(VIEWMODEL_FOV_NAME)
    if not self._fovDesired or not self._viewmodelFov then return end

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

    self:Apply()
end

function FpbFovSync:RestorePatchedWeapon()
    local weapon = self._patchedWeapon
    if IsValid(weapon) then
        if self._patchedWeaponKind == "arc9" and self._originalViewModelFov then
            weapon.GetViewModelFOV = self._originalViewModelFov
        elseif self._patchedWeaponKind == "toolgun" then
            weapon.ViewModelFOV = self._originalWeaponViewModelFov
        end
    end

    self._patchedWeapon = nil
    self._patchedWeaponKind = nil
    self._originalViewModelFov = nil
    self._originalWeaponViewModelFov = nil
end

---@return number|nil
function FpbFovSync:GetDesiredFov()
    local fov = self._viewState and self._viewState:GetFov()
    if fov and fov > 0 then return fov end
    return nil
end

--- ARC9 weapons use their own GetViewModelFOV and do not read the viewmodel_fov
--- convar. The Tool Gun inherits weapon_base's SWEP.ViewModelFOV = 62 instead.
--- Keep both viewmodel passes on the same FOV as the final CalcView result so
--- world-rendered FpbHands keep the same projection.
---@param ply Player|nil
---@param enabled boolean
function FpbFovSync:SyncActiveWeapon(ply, enabled)
    local weapon = enabled and ply and ply:IsValid() and ply:GetActiveWeapon() or nil
    if not weapon or not weapon:IsValid() then
        self:RestorePatchedWeapon()
        return
    end

    local weaponKind
    if weapon.ARC9 then
        weaponKind = "arc9"
    elseif weapon:GetClass() == "gmod_tool" then
        weaponKind = "toolgun"
    else
        self:RestorePatchedWeapon()
        return
    end

    if weapon ~= self._patchedWeapon or weaponKind ~= self._patchedWeaponKind then
        self:RestorePatchedWeapon()
        self._patchedWeapon = weapon
        self._patchedWeaponKind = weaponKind

        if weaponKind == "arc9" then
            local original = weapon.GetViewModelFOV
            if type(original) ~= "function" then
                self:RestorePatchedWeapon()
                return
            end
            self._originalViewModelFov = original
            weapon.GetViewModelFOV = function(weaponEntity)
                return self:GetDesiredFov() or original(weaponEntity)
            end
        else
            self._originalWeaponViewModelFov = weapon.ViewModelFOV
        end
    end

    if weaponKind == "toolgun" then
        weapon.ViewModelFOV = self:GetDesiredFov() or self._originalWeaponViewModelFov
    end
end

function FpbFovSync:Stop()
    if not self._started then return end

    self._started = false
    self:RestorePatchedWeapon()
    cvars.RemoveChangeCallback(FOV_DESIRED_NAME, FOV_DESIRED_IDENTIFIER)
    cvars.RemoveChangeCallback(VIEWMODEL_FOV_NAME, VIEWMODEL_FOV_IDENTIFIER)

    local original = self._savedViewModelFov
    self._savedViewModelFov = nil
    if original and original ~= "" then
        self._applying = true
        RunConsoleCommand(VIEWMODEL_FOV_NAME, original)
        self._applying = false
    end
end

return FpbFovSync
