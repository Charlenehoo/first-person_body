---@class FpbCameraOrigin
---@field private _config FpbCameraConfig
---@field private _model string|nil
---@field private _attachmentId integer|nil
local FpbCameraOrigin = {}
FpbCameraOrigin.__index = FpbCameraOrigin

local DEFAULT_FORWARD_OFFSET = 0
local MAX_FORWARD_OFFSET = 16
local MIN_FORWARD_OFFSET = -MAX_FORWARD_OFFSET

local forwardOffsetConVar = GetConVar("fpb_eye_origin_forward_offset") or CreateClientConVar(
    "fpb_eye_origin_forward_offset",
    tostring(DEFAULT_FORWARD_OFFSET),
    true,
    false,
    "Offset in units from the eyes attachment along the camera angle (negative moves backward)",
    MIN_FORWARD_OFFSET,
    MAX_FORWARD_OFFSET
)

local debugNativeOriginConVar = GetConVar("fpb_debug_native_camera_origin") or CreateClientConVar(
    "fpb_debug_native_camera_origin",
    "0",
    false,
    false,
    "Debug: use ply:EyePos() instead of the eyes attachment position",
    0,
    1
)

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
    return math.Clamp(forwardOffsetConVar:GetFloat(), MIN_FORWARD_OFFSET, MAX_FORWARD_OFFSET)
end

--- Returns the current `eyes` attachment position. The attachment lookup is
--- cached per player model so changing the playermodel refreshes it.
---@param ply Player
---@param cameraAngles Angle
---@return Vector|nil
function FpbCameraOrigin:Get(ply, cameraAngles)
    if debugNativeOriginConVar:GetBool() then
        return ply:EyePos()
    end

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

    local attachment = ply:GetAttachment(attachmentId)
    if not attachment or not attachment.Pos then return nil end

    local origin = Vector(attachment.Pos)
    local forwardOffset = self:GetForwardOffset()
    if forwardOffset ~= 0 and cameraAngles then
        origin:Add(cameraAngles:Forward() * forwardOffset)
    end

    return origin
end

return FpbCameraOrigin
