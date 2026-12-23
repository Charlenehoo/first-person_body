---@class FpbFovSync
---@field private _fovDesired ConVar|nil
---@field private _viewmodelFov ConVar|nil
---@field private _started boolean
---@field private _applying boolean
local FpbFovSync = {}
FpbFovSync.__index = FpbFovSync

local FOV_DESIRED_NAME = "fov_desired"
local VIEWMODEL_FOV_NAME = "viewmodel_fov"
local FOV_DESIRED_IDENTIFIER = "FirstPersonBody.FpbFovSync.fov_desired"
local VIEWMODEL_FOV_IDENTIFIER = "FirstPersonBody.FpbFovSync.viewmodel_fov"

---@return FpbFovSync
function FpbFovSync.new()
    return setmetatable({
        _fovDesired = nil,
        _viewmodelFov = nil,
        _started = false,
        _applying = false,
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

function FpbFovSync:Stop()
    if not self._started then return end

    self._started = false
    cvars.RemoveChangeCallback(FOV_DESIRED_NAME, FOV_DESIRED_IDENTIFIER)
    cvars.RemoveChangeCallback(VIEWMODEL_FOV_NAME, VIEWMODEL_FOV_IDENTIFIER)
end

return FpbFovSync
