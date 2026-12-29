-- 联想的个人习惯：记下「前文 → 接着上屏的词」，常用的排到联想前面。只影响联想的顺序，不影响拼音候选。
-- 只存在 lua/habit.txt，每行 "日期序号\t前文\t词\t次数"；删掉这个文件就清空习惯。
local M = { map = nil, lines = 0 }
local HALF = 30          -- 30 天没再用，分量减半
local LIMIT = 6000       -- 行数超过就合并
local FRONT = 1.5        -- 最近用过约两次才排到最前；只用过一次的放第三位

local function path() return rime_api.get_user_data_dir() .. "/lua/habit.txt" end
local function today() return os.time() // 86400 end

local function add(day, key, word, n)
    local row = M.map[key]
    if not row then row = {}; M.map[key] = row end
    local e = row[word]
    if e then
        e.n = e.n * 0.5 ^ (math.max(day - e.day, 0) / HALF) + n
        e.day = math.max(day, e.day)
    else
        row[word] = { n = n, day = day }
    end
end

local function save_all()
    local out, now = {}, today()
    for key, row in pairs(M.map) do
        for word, e in pairs(row) do
            local n = e.n * 0.5 ^ (math.max(now - e.day, 0) / HALF)
            if n >= 0.4 then out[#out + 1] = string.format("%d\t%s\t%s\t%.2f\n", now, key, word, n) end
        end
    end
    if #out > LIMIT / 2 then                 -- 太多时先丢只用过一次的
        local kept = {}
        for _, l in ipairs(out) do if tonumber(l:match("([%d.]+)\n$")) >= 1.2 then kept[#kept + 1] = l end end
        out = kept
    end
    local tmp = path() .. ".tmp"
    local f = io.open(tmp, "w")
    if not f then return end
    local ok = f:write(table.concat(out))
    f:close()
    if ok then os.remove(path()); os.rename(tmp, path()); M.lines = #out end
end

local function load()
    if M.map then return end
    M.map, M.lines = {}, 0
    local f = io.open(path(), "r")
    if not f then return end
    for line in f:lines() do
        local day, key, word, n = line:match("^(%d+)\t([^\t]+)\t([^\t]+)\t([%d.]+)$")
        if day and tonumber(n) then add(tonumber(day), key, word, tonumber(n)) end
        M.lines = M.lines + 1
    end
    f:close()
    if M.lines > LIMIT then save_all() end
end

function M.learn(keys, word)
    load()
    local day, out = today(), {}
    for _, key in ipairs(keys) do
        add(day, key, word, 1)
        out[#out + 1] = string.format("%d\t%s\t%s\t1\n", day, key, word)
    end
    local f = #out > 0 and io.open(path(), "a")
    if f then f:write(table.concat(out)); f:close(); M.lines = M.lines + #out end
end

-- 忘掉这些前文后面的某个词
function M.forget(keys, word)
    load()
    local found = false
    for _, key in ipairs(keys) do
        local row = M.map[key]
        if row and row[word] then row[word] = nil; found = true end
    end
    if found then save_all() end
end

-- 某个前文后面接过的词和分量
function M.counts(key)
    load()
    local out, now = {}, today()
    for word, e in pairs(M.map[key] or {}) do out[word] = e.n * 0.5 ^ (math.max(now - e.day, 0) / HALF) end
    return out
end

-- 把习惯用的词排进 list（就地修改）。keys 从最长的前文开始
function M.apply(keys, list, prefix)
    load()
    local score, now, words = {}, today(), {}
    for i, key in ipairs(keys) do
        for word, e in pairs(M.map[key] or {}) do
            local s = e.n * 0.5 ^ (math.max(now - e.day, 0) / HALF)
            if i == 1 and #keys > 1 then s = s * 1.01 end
            if not score[word] then words[#words + 1] = word end
            score[word] = math.max(score[word] or 0, s)
        end
    end
    if #words == 0 then return end
    table.sort(words, function(a, b) if score[a] ~= score[b] then return score[a] > score[b] end return a < b end)
    local front, second = {}, {}
    for _, w in ipairs(words) do
        if score[w] >= FRONT and #front < 4 then front[#front + 1] = w
        elseif score[w] >= 0.5 and #second < 2 then second[#second + 1] = w end
    end
    local function place(items, at)
        for i, w in ipairs(items) do
            w = prefix .. w
            local was
            for j, x in ipairs(list) do if x == w or x == items[i] then was = j; break end end
            if was then w = table.remove(list, was) end
            -- 已经排得更靠前的不往后挪
            table.insert(list, math.min(was and math.min(was, at + i - 1) or at + i - 1, #list + 1), w)
        end
    end
    place(second, #front > 0 and 1 or 3)
    place(front, 1)
end

return M
