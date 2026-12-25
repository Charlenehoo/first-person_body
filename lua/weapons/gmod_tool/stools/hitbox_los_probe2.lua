---@diagnostic disable: duplicate-set-field

TOOL.Category = "API Probe"
TOOL.Name = "NPC Bone Mirror Probe"
TOOL.Command = nil
TOOL.ConfigName = ""

if CLIENT then
    TOOL.Information = {
        {name = "left"},
        {name = "right"},
    }
    language.Add("tool.hitbox_los_probe.name", "NPC Bone Mirror Probe")
    language.Add("tool.hitbox_los_probe.desc", "Observer NPC shoots the player bone matching the NPC bone hit by RMB")
    language.Add("tool.hitbox_los_probe.left", "LMB: select observer NPC")
    language.Add("tool.hitbox_los_probe.right", "RMB: hit an NPC bone; observer shoots your matching bone")
end

if SERVER then
    local OBSERVER_KEY = "HitboxLOSProbe_Observer"

    local function getObserver(ply)
        return ply:GetNWEntity(OBSERVER_KEY, NULL)
    end

    local function setObserver(ply, ent)
        ply:SetNWEntity(OBSERVER_KEY, ent)
    end

    local function forceNpcShootAt(observer, aimPoint)
        local wep = observer:GetActiveWeapon()

        if IsValid(wep) then
            if wep.SendWeaponAnim then
                pcall(function() wep:SendWeaponAnim(ACT_VM_PRIMARYATTACK) end)
            end
            if wep.GetClip1 and wep.SetClip1 then
                local clip = wep:GetClip1()
                if clip and clip > 0 then
                    wep:SetClip1(clip - 1)
                end
            end
        end

        local src = observer:GetShootPos()
        observer:FireBullets({
            Num        = 1,
            Src        = src,
            Dir        = (aimPoint - src):GetNormalized(),
            Spread     = Vector(0, 0, 0),
            Tracer     = 1,
            TracerName = "Tracer",
            Attacker   = observer,
            Inflictor  = observer,
            Damage     = 4,
            Force      = 1,
            AmmoType   = "SMG1",
            Sound      = "Weapon_SMG1.Single",
        })
    end

    function TOOL:LeftClick(tr)
        local ply = self:GetOwner()
        local ent = tr.Entity

        if not IsValid(ent) or not ent:IsNPC() then
            ply:PrintMessage(HUD_PRINTCONSOLE, "[Bone Probe] 准星下没有有效 NPC。")
            return false
        end

        setObserver(ply, ent)
        ply:PrintMessage(HUD_PRINTCONSOLE, string.format(
            "[Bone Probe] 观察者 NPC 已选定: %s (%d)",
            ent:GetClass(), ent:EntIndex()))
        return true
    end

    function TOOL:RightClick(tr)
        local ply = self:GetOwner()
        local observer = getObserver(ply)

        if not IsValid(observer) or not observer:IsNPC() then
            ply:PrintMessage(HUD_PRINTCONSOLE, "[Bone Probe] 请先左键选定观察者 NPC。")
            return false
        end
        if not ply:Alive() then
            ply:PrintMessage(HUD_PRINTCONSOLE, "[Bone Probe] 你死了。")
            return false
        end

        local target = tr.Entity
        if not IsValid(target) or not target:IsNPC() then
            ply:PrintMessage(HUD_PRINTCONSOLE, "[Bone Probe] 右键必须命中一个 NPC hitbox。")
            return false
        end

        local hitBone = tr.HitBoxBone
        if type(hitBone) ~= "number" or hitBone < 0 then
            ply:PrintMessage(HUD_PRINTCONSOLE, "[Bone Probe] trace 没有返回 hitbox 骨。")
            return false
        end

        local boneName = target:GetBoneName(hitBone)
        local playerBone = boneName and ply:LookupBone(boneName)
        if not playerBone then
            ply:PrintMessage(HUD_PRINTCONSOLE, string.format(
                "[Bone Probe] 玩家模型没有对应骨: %s", tostring(boneName)))
            return false
        end

        local aimPoint = ply:GetBonePosition(playerBone)
        if not aimPoint then
            ply:PrintMessage(HUD_PRINTCONSOLE, string.format(
                "[Bone Probe] 读取不到玩家骨位置: %s", tostring(boneName)))
            return false
        end

        ply:PrintMessage(HUD_PRINTCONSOLE, string.format(
            "[Bone Probe] %s(%d) hit bone %d(%s) -> observer %s(%d) shoots player bone %d(%s)",
            target:GetClass(), target:EntIndex(), hitBone, tostring(boneName),
            observer:GetClass(), observer:EntIndex(), playerBone, tostring(boneName)))

        forceNpcShootAt(observer, aimPoint)
        return true
    end

    function TOOL:Holster()
        local ply = self:GetOwner()
        setObserver(ply, NULL)
    end
end
