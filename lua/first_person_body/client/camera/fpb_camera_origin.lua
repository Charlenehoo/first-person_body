---@class FpbCameraOrigin
---@field private _config FpbCameraConfig
---@field private _model string|nil
---@field private _attachmentId integer|nil
local FpbCameraOrigin = {}
FpbCameraOrigin.__index = FpbCameraOrigin

local FpbConfig = include("first_person_body/client/fpb_config.lua")
local forwardOffsetConVar = FpbConfig.GetConVar("fpb_eye_origin_forward_offset")
local debugNativeOriginConVar = FpbConfig.GetConVar("fpb_debug_native_camera_origin")

---@param config FpbCameraConfig
---@return FpbCameraOrigin
function FpbCameraOrigin.new(config)
    return setmetatable({
        _config = config,
        _model = nil,
        _attachmentId = nil,
    }, FpbCameraOrigin)
end

---@return number
function FpbCameraOrigin:GetForwardOffset()
    return math.Clamp(forwardOffsetConVar:GetFloat(), forwardOffsetConVar:GetMin(), forwardOffsetConVar:GetMax())
end

--- Returns the active camera base, optionally shifted along the camera forward
--- axis. The normal base is the `eyes` attachment (cached per player model);
--- fpb_debug_native_camera_origin uses ply:EyePos() as the base instead and
--- still applies fpb_eye_origin_forward_offset.
---@param ply Player
---@param cameraAngles Angle
---@return Vector|nil
function FpbCameraOrigin:Get(ply, cameraAngles)
    local origin
    if debugNativeOriginConVar:GetBool() then
        origin = Vector(ply:EyePos())
    else
        local attachment = self:_GetAttachment(ply)
        if not attachment or not attachment.Pos then return nil end
        origin = Vector(attachment.Pos)
    end

    local forwardOffset = self:GetForwardOffset()
    if forwardOffset ~= 0 and cameraAngles then
        origin:Add(cameraAngles:Forward() * forwardOffset)
    end

    return origin
end

--- Caches the attachment id per player model while letting a temporarily
--- missing attachment be retried on later frames.
---@param ply Player
---@return AngPos|nil
function FpbCameraOrigin:_GetAttachment(ply)
    local model = ply:GetModel()
    if model ~= self._model then
        self._model = model
        self._attachmentId = nil
    end

    local attachmentId = self._attachmentId
    if not attachmentId or attachmentId == 0 then
        -- Do not permanently cache a miss: the attachment can become available
        -- a frame after the model is assigned.
        attachmentId = ply:LookupAttachment(self._config.EyeAttachment)
        self._attachmentId = attachmentId
    end
    if not attachmentId or attachmentId == 0 then return nil end

    return ply:GetAttachment(attachmentId)
end

return FpbCameraOrigin
