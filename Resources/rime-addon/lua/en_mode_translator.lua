local en = require("en_mode")
return function(input, seg, env)
    if not seg:has_tag("en_word") then return end
    for i, text in ipairs(en.lookup(input, en.prev)) do
        local cand = Candidate("en_word", seg.start, seg._end, text, "")
        cand.quality = 1000 - i
        yield(cand)
    end
end
