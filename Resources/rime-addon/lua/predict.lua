-- 上屏后的联想词：上屏后放一个空的输入段，菜单里是联想词。
-- 输入区（preedit）必须是空的：仓输入法据此认出「联想状态」，回车才会照 App 的意思发送或换行；
-- 有任何占位字符，内嵌模式下 App 都会以为还在打字，回车就只换行。
-- 其余照官方 librime-predict 的样子做（App 内置的是它）：prediction 开关打开、标签相同、
-- 第一个候选就是第一个联想词，不放空白占位。
-- 数据：lua/zh_next.txt 每行 "前文\t词 词 词 ..."，按字节序；英文用 en_bigrams.txt
local en = require("en_mode")
local habit = require("habit")
local poem = require("poem")
local M = { data = {}, recent = "", english = "", pending = nil, on = false, space = false }
local MAX = 8

-- 标点后面常接的词
local AFTER = {
    ["。"] = "。 我 你 那 不过 但是 这个 今天 然后", ["！"] = "我 你 那 谢谢 今天 希望 祝 太",
    ["？"] = "我 你 如果 还是 那 要不要 是不是 好的", ["，"] = "但是 所以 我 你 然后 不过 因为 就",
    ["；"] = "但是 而且 我 所以 同时 另外 不过 如果", ["…"] = "不过 我 但是 那 你 算了 感觉 好吧",
    ["."] = "I The It We But This You Thanks", ["!"] = "I We It This You Thanks The Let's",
    ["?"] = "I If Or Do Can It Thanks You", [","] = "and but so I the which then it",
    [";"] = "but and however I it the so then",
}

local function row(file, ctx_text)
    M.data[file] = M.data[file] or en.read(file)
    local s = M.data[file]
    local p = en.lower_bound(s, ctx_text)
    if s:sub(p, p + #ctx_text) ~= ctx_text .. "\t" then return nil end
    return s:sub(p + #ctx_text + 1, (s:find("\n", p, true) or #s + 1) - 1)
end

local function tail(text, n)
    local len = utf8.len(text)
    if not len then return "" end
    if n >= len then return text end
    return text:sub(utf8.offset(text, -n))
end

local function is_han(text)
    if text == "" or not utf8.len(text) then return false end
    for _, c in utf8.codes(text) do
        if c < 0x3400 or c > 0x9fff then return false end
    end
    return true
end

local function chinese(last)
    local out, seen = {}, {}
    local n, len = utf8.len(last) or 0, utf8.len(M.recent) or 0
    for k = math.min(4, len), 1, -1 do
        -- 比刚上屏的词更短的前文，只在前面都没有结果时才用，而且至少两个字
        if k < n and (#out > 0 or k < 2) then break end
        for w in (row("zh_next.txt", tail(M.recent, k)) or ""):gmatch("%S+") do
            if not seen[w] then seen[w] = true; out[#out + 1] = w end
        end
    end
    return out
end

local function put(list, at, items)
    at = math.min(at, #list + 1, MAX + 1)
    for i, w in ipairs(items) do table.insert(list, at + i - 1, w) end
end

-- 这句话该不该结束：n-gram 里「在此结束」的概率 + 已经打了多长 + 是否语气词收尾。
-- 权重由带标点的例句调出；分数越高标点越靠前。
local ENDING = {}
for _, c in utf8.codes("了吧吗呢啊呀哦啦嘛") do ENDING[utf8.char(c)] = true end
local ASK = { "什么", "哪", "谁", "怎么", "几点", "多少", "为何", "几个", "要不要", "是不是", "能不能", "可不可以", "有没有" }

local function chinese_marks(list)
    local clause, len = M.recent, utf8.len(M.recent) or 0
    local lp = math.log(0.002)
    for k = math.min(4, len), 1, -1 do
        local v = tonumber(row("zh_end.txt", tail(clause, k)) or "")
        if v then lp = v / 100; break end
    end
    local last = tail(clause, 1)
    local score = 0.3 * lp + math.min(len, 10) + (ENDING[last] and 9 or 0)
    local ask = last == "吗" or last == "呢"
    for _, w in ipairs(ASK) do ask = ask or clause:find(w, 1, true) ~= nil end
    if last == "吧" or last == "了" then ask = false end
    put(list, score >= 6 and 1 or score >= 2 and 3 or MAX - 1, { ask and "？" or "。", "，" })
end

local NOT_END = {}
for w in ("the a an to of and or but in on at for with from my your his her our their this that these i we they he she is are was were be been very so as by if when because which who than i'm it's you're we're they're don't can't"):gmatch("%S+") do NOT_END[w] = true end
local ASKS = {}
for w in ("what how why when where who which do does did can could would will is are am have has should may"):gmatch("%S+") do ASKS[w] = true end

local function english_marks(list, text)
    -- 后面已经有空格时不给标点，不然会成为 "word ."
    if text:find("%s$") or not en.prev or NOT_END[en.prev] then return end
    local clause = M.english:match("([^.!?\n]*)$")
    local _, words = clause:gsub("[%a']+", "")
    local ask = ASKS[(clause:match("[%a']+") or ""):lower()]
    put(list, words >= 5 and 3 or MAX - 1, { ask and "?" or ".", "," })
end

-- 记下刚上屏的文字，等这次输入清空后再弹出联想
-- tapped：点候选上屏的英文，接着打字母时要先补一个空格
function M.committed(text, ascii, tapped)
    M.on, M.space = false, false
    if text == "" then return M.forget() end
    M.pending = { text = text, ascii = ascii, space = ascii and tapped and not text:find("%s$") }
end

function M.forget()
    M.on, M.space, M.pending = false, false, nil
    M.recent, M.english, en.prev = "", "", nil
    M.keys, M.line, M.prev_en = nil, nil, nil
end

local function english_words(text, again)
    M.english = (M.english .. text):sub(-120)
    local word = text:match("^%s*([%a']+)%s*$")
    if word and M.prev_en and not again then habit.learn({ "en:" .. M.prev_en }, word) end
    en.remember(text)
    M.prev_en = en.prev
    local out = {}
    local mark = text:match("(.)%s*$")
    if en.prev then
        out = en.next_words(en.prev, MAX)
    elseif AFTER[mark] then
        for w in AFTER[mark]:gmatch("%S+") do out[#out + 1] = w end
    end
    local lead = text:find(" $") and "" or " "
    for i, w in ipairs(out) do out[i] = lead .. w end
    english_marks(out, text)
    if en.prev then habit.apply({ "en:" .. en.prev }, out, lead) end
    return out
end

local function learn(word)
    if M.keys and utf8.len(word) <= 8 then habit.learn(M.keys, word) end
end

-- again：前面的内容已经记过，只是接着判断
-- 中文前文在这里断开（空格、数字、退格）
function M.cut()
    M.recent, M.keys, M.line = "", nil, nil
end

function M.words(text, ascii, again)
    if ascii then
        M.keys, M.line = nil, nil
        return english_words(text, again)
    end
    M.prev_en = nil
    -- 拆成 开头的标点（联想给的「，下一句」）+ 汉字 + 结尾的标点
    local body, mark = text, nil
    local last = tail(text, 1)
    if AFTER[last] and #last > 1 then mark, body = last, text:sub(1, -#last - 1) end
    local first = body:match("^[\194-\244][\128-\191]*")
    local led = first and AFTER[first]
    if led then
        body = body:sub(#first + 1)
        M.recent, M.keys = "", nil
    end
    if body ~= "" then
        if not is_han(body) then
            M.recent, M.keys, M.line = "", nil, nil
            local out = {}
            for w in (AFTER[mark or last] or ""):gmatch("%S+") do out[#out + 1] = w end
            return out
        end
        learn(body)
        M.recent = tail(M.recent .. body, 24)
        local long = tail(M.recent, 4)
        M.keys = { long }
        if body ~= long and #body > 3 and utf8.len(body) <= 4 then M.keys[2] = body end
        M.line = nil
    end
    if mark then
        learn(mark)
        local clause = M.recent ~= "" and M.recent or M.line or ""
        M.recent, M.keys, M.line = "", { mark }, clause
        local out = {}
        for w in AFTER[mark]:gmatch("%S+") do out[#out + 1] = w end
        habit.apply(M.keys, out, "")
        local line, whole, at = poem.after(clause)
        if line and whole then
            table.insert(out, math.min(at, #out + 1), (line:gsub("^[\194-\244][\128-\191]*", "", 1)))
        end
        return out
    end
    local out = chinese(body)
    chinese_marks(out)
    habit.apply(M.keys, out, "")
    local line, whole, at = poem.after(M.recent)
    if not line then                          -- 「他说忍看朋辈成新鬼」：只看最后七个、五个字
        for _, k in ipairs({ 7, 5 }) do
            if not line and (utf8.len(M.recent) or 0) > k then
                line, whole, at = poem.after(tail(M.recent, k))
                if not whole or at ~= 1 then line = nil end
            end
        end
    end
    if line then table.insert(out, math.min(at, #out + 1), line) end
    return out
end

function M.show(ctx)
    local job = M.pending
    if not ctx.composition:empty() then return end
    -- 联想被仓输入法自己清掉了（打了符号、发送了消息）：前文已经断开
    if not job then
        if M.on then M.forget() end
        return
    end
    M.pending = nil
    local words = M.words(job.text, job.ascii, job.again)
    if #words == 0 then return end
    local menu = Menu()
    menu:add_translation(Translation(function()
        for i = 1, math.min(MAX + 2, #words) do yield(Candidate("prediction", 0, 0, words[i], "")) end
    end))
    local seg = Segment(0, 0)
    seg.tags = Set({ "prediction", "placeholder" })
    seg.menu = menu
    ctx.composition:push_back(seg)
    ctx.composition:back().selected_index = 0
    M.on, M.space = true, job.space
end

-- 英文里单独打的空格、标点：连着前面的内容一起判断
function M.english_key(ctx, ch)
    local before = M.english
    M.english = ""
    M.committed(before .. ch, true)
    M.pending.again = true
    M.show(ctx)
end

-- App 里点了候选词的减号：联想词忘掉「前文 → 词」，正在打的英文忘掉词频
function M.unlearn(ctx, word)
    word = word:match("^%s*(.-)%s*$")
    if word == "" then return end
    if M.on then
        local keys = M.keys or (en.prev and { "en:" .. en.prev })
        if keys then habit.forget(keys, word) end
    elseif word:find("^%a[%a']*$") then
        require("en_user").forget(word)
        ctx:refresh_non_confirmed_composition()
    end
end

function M.close(ctx)
    M.on, M.space, M.pending = false, false, nil
    ctx:clear()
end

return M
