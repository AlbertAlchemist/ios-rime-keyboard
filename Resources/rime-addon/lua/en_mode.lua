-- 英文状态（ascii_mode）的候选词：前缀补全 + 上一个词的 bigram 排序 + 一个字母的纠错
-- 数据：lua/en_words.txt  每行 "键\t单词\t分数"，按键的字节序排列；键 = 小写并去掉撇号
--       lua/en_bigrams.txt 每行 "上一个词\t单词 分数 单词 分数 ..."
-- 分数 = 1000 * log10(概率)，负整数。数据放在长字符串里，不建表，省内存。
local user = require("en_user")
local habit = require("habit")
local M = { prev = nil }

local LIMIT = 24          -- 最多给出的候选数
local W2, W1 = 0.7, 0.3   -- bigram / unigram 的权重
local TYPO = 0.01         -- 纠错候选的概率折扣

function M.read(name)
    local f = io.open(rime_api.get_user_data_dir() .. "/lua/" .. name, "rb")
    if not f then return "\n" end
    local s = f:read("a")
    f:close()
    return "\n" .. s:gsub("\r", "")
end

local function load()
    if not M.words then
        M.words = M.read("en_words.txt")
        M.bigrams = M.read("en_bigrams.txt")
    end
end

-- 第一条键 >= key 的行的起始位置
function M.lower_bound(s, key)
    local lo, hi = 2, #s + 1
    while lo < hi do
        local mid = (lo + hi) // 2
        local b = mid
        while s:byte(b - 1) ~= 10 do b = b - 1 end
        local tab = s:find("\t", b, true)
        if not tab then
            hi = b
        elseif s:sub(b, tab - 1) < key then
            lo = (s:find("\n", tab, true) or #s) + 1
        else
            hi = b
        end
    end
    return lo
end

local function to_key(text) return (text:lower():gsub("'", "")) end
local function prob(score) return 10 ^ (tonumber(score) / 1000) end

-- 语料里没有缩写后面接什么，用展开后的词代替：don't → not、I'm → am
local EXPAND = { ["n't"] = "not", ["'m"] = "am", ["'s"] = "is", ["'re"] = "are",
    ["'ll"] = "will", ["'ve"] = "have", ["'d"] = "would" }

local function followers(prev)
    if not prev or prev == "" then return {} end
    prev = EXPAND[prev:match("n't$") or prev:match("'%a+$")] or prev
    if M.cached_prev == prev then return M.cached end
    local s, t = M.bigrams, {}
    local p = M.lower_bound(s, prev)
    if s:sub(p, p + #prev) == prev .. "\t" then
        local line = s:sub(p + #prev + 1, (s:find("\n", p, true) or #s + 1) - 1)
        for w, n in line:gmatch("(%S+) (%S+)") do t[w] = prob(n) end
    end
    M.cached_prev, M.cached = prev, t
    return t
end

-- 最常接在 prev 后面的 n 个词（联想用）；数据里本来就按概率从高到低排
function M.next_words(prev, n)
    load()
    local list, t = {}, followers(prev)
    for w in pairs(t) do list[#list + 1] = w end
    table.sort(list, function(a, b) if t[a] ~= t[b] then return t[a] > t[b] end return a < b end)
    for i = #list, n + 1, -1 do list[i] = nil end
    return list
end

-- 对键恰好等于 key 的词调用 fn(word, p)
local function exact(key, fn)
    local s, p, hit = M.words, M.lower_bound(M.words, key), false
    while s:sub(p, p + #key) == key .. "\t" do
        local w, n, e = s:match("^[^\t]*\t([^\t\n]*)\t(%-?%d+)()", p)
        if not w then break end
        hit = true
        fn(w, prob(n))
        p = e + 1
    end
    return hit
end

local function edits(key, fn)
    local seen = { [key] = true }
    local function try(k)
        if k ~= "" and not seen[k] then seen[k] = true; fn(k) end
    end
    for i = 1, #key + 1 do
        local a, b = key:sub(1, i - 1), key:sub(i)
        if #b > 1 then try(a .. b:sub(2, 2) .. b:sub(1, 1) .. b:sub(3)) end
        if #b > 0 then try(a .. b:sub(2)) end
        for c = 97, 122 do
            local ch = string.char(c)
            if #b > 0 then try(a .. ch .. b:sub(2)) end
            try(a .. ch .. b)
        end
    end
end

local function apply_case(text, typed)
    if #typed > 1 and typed:find("^%u[%u']+$") then return text:upper() end
    if typed:find("^%u") then return (text:gsub("^%l", string.upper)) end
    return text
end

-- 返回候选列表；第一个永远是原样输入
function M.lookup(typed, prev)
    load()
    local key = to_key(typed)
    if key == "" then return { typed } end
    local next_words, list, best = followers(prev), {}, {}
    local function add(w, p, factor)
        local score = (W1 * p + W2 * (next_words[w] or next_words[w:lower()] or 0)) * factor
        if not best[w] then
            best[w] = score
            list[#list + 1] = w
        elseif score > best[w] then
            best[w] = score
        end
    end
    -- 同键的写法（dont → don't、im → I'm）排在补全前面
    local known = exact(key, function(w, p) add(w, p, 1); if w:lower() ~= typed:lower() then best[w] = best[w] + 1000 end end)
    -- 补全
    local s, p = M.words, M.lower_bound(M.words, key)
    while s:sub(p, p + #key - 1) == key do
        local w, n, e = s:match("^[^\t]*\t([^\t\n]*)\t(%-?%d+)()", p)
        if not w then break end
        add(w, prob(n), 1)
        p = e + 1
    end
    if not known and #key >= 3 then
        edits(key, function(k) exact(k, function(w, q) add(w, q, TYPO) end) end)
    end
    -- 自己用过的词：常用的排到补全最前面，用过一次的只提一提；接在上一个词后面用过的再加分
    local after = prev and prev ~= "" and habit.counts("en:" .. prev) or {}
    user.each(key, function(w, k, n)
        local often = n >= user.OFTEN
        -- 词表里没有又只打过一次的，可能是打错，先不给
        if not often and not best[w] then return end
        local near = 1 + 10 * (next_words[w] or next_words[w:lower()] or 0) + 2 * (after[w] or 0)
        if not best[w] then best[w] = 0; list[#list + 1] = w end
        if k == key then
            best[w] = best[w] + 1000          -- 键完全相同的写法仍排在补全前面
        elseif often then
            best[w] = best[w] + n * near
        else
            best[w] = best[w] * 5 * near
        end
    end)
    table.sort(list, function(a, b)
        if best[a] ~= best[b] then return best[a] > best[b] end
        return a < b
    end)
    local out, seen = { typed }, { [typed] = true }
    for _, w in ipairs(list) do
        local t = apply_case(w, typed)
        if not seen[t] then
            seen[t] = true
            out[#out + 1] = t
            if #out >= LIMIT then break end
        end
    end
    return out
end

-- 句首自动大写的词按词表里的写法记，免得同一个词记成两份
local function plain(word)
    if not word:find("^%u%l*[%l']*$") then return word end
    load()
    local low = word:lower()
    local found = false
    exact(to_key(word), function(w) found = found or w == low end)
    return found and low or word
end

-- 记下上屏的一个单词。含数字、符号或多个词的不记
function M.learn(text)
    local w = text and text:match("^%s*(%a[%a']*)[%s.,?!;:]*$")
    if w then user.learn(plain(w)) end
end

-- 记住刚上屏的最后一个词，给下一个词排序用
function M.remember(text)
    local w = text and text:match("([%a']+)%s*$")
    M.prev = w and w:lower() or nil
end

return M
