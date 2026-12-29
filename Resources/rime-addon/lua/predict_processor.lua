-- 联想词显示时的按键处理。须放在所有 processor 之前。
local predict = require("predict")
local P = {}
local kAccepted, kNoop = 1, 2

function P.init(env)
    predict.forget()
    local context = env.engine.context
    env.commit_conn = context.commit_notifier:connect(function(ctx)
        predict.committed(ctx:get_commit_text(), ctx:get_option("ascii_mode"), true)
    end)
    env.update_conn = context.update_notifier:connect(function(ctx) predict.show(ctx) end)
    env.property_conn = context.property_update_notifier:connect(function(ctx, name)
        if name == "forget_word" then predict.unlearn(ctx, ctx:get_property(name)) end
    end)
end

function P.fini(env)
    env.commit_conn:disconnect()
    env.update_conn:disconnect()
    env.property_conn:disconnect()
end

function P.func(key, env)
    predict.passed = nil
    if not predict.on or key:release() then return kNoop end
    local ctx = env.engine.context
    local c, ascii = key.keycode, ctx:get_option("ascii_mode")
    local space = predict.space
    predict.close(ctx)
    if key:ctrl() or key:alt() or key:super() then return kNoop end
    -- 仓输入法只在按键被接受后才刷新候选栏，所以这些键都由这里直接上屏
    if c == 0xff0d or c == 0xff8d then
        predict.forget()                      -- 交还给仓输入法，由它发送或换行
        return kNoop
    elseif c == 0xff1b then                   -- 仓输入法用 Escape 退出联想状态
        predict.forget()
        return kAccepted
    elseif c == 0xff08 then                   -- 第一下退格只关掉联想
        predict.cut(); predict.english = ""
        return kAccepted
    elseif c == 0x20 then
        env.engine:commit_text(" ")
        if ascii then
            predict.english_key(ctx, " ")
        else
            predict.cut()
        end
        return kAccepted
    elseif c > 0x20 and c <= 0x7e and not string.char(c):find("%a")
        and (ascii or string.char(c):find("%d")) then
        env.engine:commit_text(string.char(c)); predict.cut()
        if ascii then predict.english_key(ctx, string.char(c)) end
        return kAccepted
    end
    if space and ascii and c < 0x7f and string.char(c):find("%a") then
        env.engine:commit_text(" ")           -- 字母本身交给 en_mode_processor
        predict.english = predict.english .. " "
    end
    predict.passed = c
    return kNoop
end

return P
