-- 拼音对得上整句诗时，把诗句插进候选：名篇打全了放第一，元曲古文和缩写放第二，没打全放第三
local poem = require("poem")
return function(input, env)
    local ctx = env.engine.context
    local code, lines, at = ctx.input, {}, 2
    if not ctx:get_option("ascii_mode") and #code >= 5 and not code:find("[^a-z']") then
        lines, at = poem.by_pinyin(code)
    end
    if #lines == 0 then
        for cand in input:iter() do yield(cand) end
        return
    end
    local i, pre = 0, nil
    local function put(cand)
        for _, text in ipairs(lines) do
            local c = Candidate("poem", 0, #code, text, "")
            c.preedit = cand and cand.preedit or code
            yield(c)
        end
        lines = {}
    end
    for cand in input:iter() do
        i = i + 1
        if i == at then put(pre or cand) end
        pre = pre or cand
        yield(cand)
    end
    if #lines > 0 then put(pre) end
end
