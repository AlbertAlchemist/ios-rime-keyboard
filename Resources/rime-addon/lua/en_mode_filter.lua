-- 英文状态下只留英文候选（去掉日期、农历等触发词的结果）
return function(input, env)
    local only = env.engine.context:get_option("ascii_mode")
    for cand in input:iter() do
        if not only or cand.type == "en_word" then yield(cand) end
    end
end
