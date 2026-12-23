function hook.RemoveFuture(eventName, identifier, timeout, onFound)
    local workingHookID = "HookUtils_" .. eventName .. "_" .. tostring(identifier)
    local deadline = CurTime() + (timeout or 10)

    -- 已存在 → 立即处理
    local tbl = hook.GetTable()[eventName]
    if tbl and tbl[identifier] then
        local fn = tbl[identifier]
        hook.Remove(eventName, identifier)
        if onFound then onFound(fn) end
        return
    end

    -- 不存在 → 轮询等待
    hook.Add("Tick", workingHookID, function()
        local t = hook.GetTable()[eventName]
        if t and t[identifier] then
            hook.Remove("Tick", workingHookID)
            local fn = t[identifier]
            hook.Remove(eventName, identifier)
            if onFound then onFound(fn) end
        elseif CurTime() > deadline then
            hook.Remove("Tick", workingHookID) -- ★ 超时放弃，避免永久占 Tick
        end
    end)
end

-- 用法
hook.RemoveFuture("CalcView", "ARC9.CalcView", 10, function(fn)
    print("captured ARC9.CalcView:", fn)
end)
