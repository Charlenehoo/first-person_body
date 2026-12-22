---@class EyeOrigin
---@field private _config FirstPersonBodyConfig
---@field private _model string|nil
---@field private _attachmentId integer|nil
local EyeOrigin = {}
EyeOrigin.__index = EyeOrigin

---@param config FirstPersonBodyConfig
---@return EyeOrigin
function EyeOrigin.new(config)
    return setmetatable({
        _config = config,
        _model = nil,
        _attachmentId = nil,
    }, EyeOrigin)
end

--- Returns the current `eyes` attachment position. The attachment lookup is
--- cached per player model so changing the playermodel refreshes it.
---@param ply Player
---@return Vector|nil
function EyeOrigin:Get(ply)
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
    return attachment and attachment.Pos or nil
end

return EyeOrigin
