-- 放在所有 processor 之后：联想刚关掉时，若这个字符没有人处理，由这里上屏，好让候选栏刷新
local predict = require("predict")
return function(key, env)
    local c = key.keycode
    if key:release() or predict.passed ~= c or c < 0x20 or c > 0x7e then return 2 end
    predict.passed = nil
    env.engine:commit_text(string.char(c))
    return 1
end
