---@class Body
---@field _config BodyConfig
---@field _bones Bones
---@field _entity Entity|nil
---@field _model string|nil
local Body = {}
Body.__index = Body

---@param config BodyConfig
---@param bones Bones
---@return Body
function Body.new(config, bones)
    return setmetatable({
        _config = config,
        _bones = bones,
        _entity = nil,
        _model = nil,
    }, Body)
end

function Body:_Destroy()
    if IsValid(self._entity) then
        self._entity:Remove()
    end

    self._entity = nil
    self._model = nil
end

---@param ply Player
---@param model string
---@return Entity|nil
function Body:_Create(ply, model)
    local body = ents.CreateClientProp(model)
    if not IsValid(body) then return nil end

    body:SetModel(model)
    body:DestroyShadow()
    body:SetIK(false)
    body:PhysicsDestroy()
    body:SetParent(ply)
    body:SetRenderBounds(self._config.RenderBoundsMin, self._config.RenderBoundsMax)

    -- Clientside props report zero bones until SetupBones has run once.
    -- Attach the skeleton synchronization callback only after this initial setup.
    body:SetupBones()
    self._bones:Attach(body)

    return body
end

---@param ply Player
---@return Entity|nil
function Body:Ensure(ply)
    local model = ply:GetModel()

    if IsValid(self._entity)
        and self._model == model
        and self._entity:GetModel() == model
        and self._entity:GetParent() == ply then
        return self._entity
    end

    self:_Destroy()

    if not model or model == "" then return nil end

    self._entity = self:_Create(ply, model)
    self._model = self._entity and model or nil

    return self._entity
end

---@return Entity|nil
function Body:Get()
    return IsValid(self._entity) and self._entity or nil
end

function Body:Clear()
    self:_Destroy()
end

---@param origin Vector
---@param yaw number
function Body:SetTransform(origin, yaw)
    local entity = self:Get()
    if not entity then return end

    entity:SetPos(origin)
    entity:SetAngles(Angle(0, yaw, 0))
end

return Body
