-- 英文状态下接管按键：字母进入候选，其余字符连同当前词一起上屏。须放在 ascii_composer 之前。
local en = require("en_mode")
local predict = require("predict")
local P = {}
local kRejected, kAccepted, kNoop = 0, 1, 2

-- 最近 KEEP 秒内打过英文，重新打开键盘时继续英文；否则按方案的 reset 回到中文。
-- 时间记在文件里，键盘进程被系统结束后也还记得；文件写不了时只在内存里记。
local KEEP = 600
local state = { at = nil, saved = 0 }

local function state_path() return rime_api.get_user_data_dir() .. "/lua/en_mode_state.txt" end

local function save(at, force)
    state.at = at
    if not force and at - state.saved < 30 then return end
    state.saved = at
    local f = io.open(state_path(), "w")
    if f then f:write(tostring(at)); f:close() end
end

local function recent_english()
    -- 每次都读文件：不同 App 里可能是不同的键盘进程
    local f = io.open(state_path(), "r")
    if f then
        state.at = tonumber(f:read("l") or "") or 0
        f:close()
    end
    local gap = os.time() - (state.at or 0)
    return gap >= 0 and gap < KEEP
end

function P.init(env)
    local context = env.engine.context
    env.conn = context.commit_notifier:connect(function(ctx)
        if ctx:get_option("ascii_mode") then
            local text = ctx:get_commit_text()
            en.remember(text)
            en.learn(text)
            save(os.time())
        end
    end)
    -- 方案载入时 reset 会发来一次 ascii_mode = false，那一次不是用户切换的
    env.loading = true
    env.option_conn = context.option_update_notifier:connect(function(ctx, name)
        if name ~= "ascii_mode" or env.restoring then return end
        local on = ctx:get_option("ascii_mode")
        if env.loading then
            if on then return end
            env.loading = false
            if recent_english() then
                env.restoring = true
                ctx:set_option("ascii_mode", true)
                env.restoring = false
            end
        else
            save(on and os.time() or 0, true)
        end
    end)
end

function P.fini(env)
    env.conn:disconnect()
    env.option_conn:disconnect()
end

function P.func(key, env)
    local ctx = env.engine.context
    if key:release() or not ctx:get_option("ascii_mode")
        or key:ctrl() or key:alt() or key:super() then
        return kNoop
    end
    save(os.time())
    local c, composing = key.keycode, ctx:is_composing()
    if composing and (c == 0xff0d or c == 0xff8d) then -- 回车：原样上屏，留在英文状态
        local text = ctx.input
        env.engine:commit_text(text)
        ctx:clear()
        en.remember(text)
        en.learn(text)
        return kAccepted
    end
    if c < 0x20 or c > 0x7e then
        if not composing then en.prev = nil end -- 退格、回车、移动光标之后不再猜上文
        return kNoop
    end
    local ch = string.char(c)
    if ch:find("%a") or (composing and ch == "'") then
        ctx:push_input(ch)
        return kAccepted
    end
    if composing then
        local cand = ctx:get_selected_candidate()
        local text = (cand and not ch:find("%d")) and cand.text or ctx.input
        env.engine:commit_text(text .. ch)
        predict.committed(text .. ch, true)
        ctx:clear()
        en.remember(text .. ch)
        -- 后面紧跟 @ / _ - 等的是网址、邮箱、密码之类，不记
        if ch:find("[%s.,?!;:]") then en.learn(text) end
        return kAccepted
    end
    if ch ~= " " then en.prev = nil end
    if ch:find("[.,?!;]") then                -- 单独打的标点也接着联想
        env.engine:commit_text(ch)
        predict.english_key(ctx, ch)
        return kAccepted
    end
    return kRejected
end

return P
