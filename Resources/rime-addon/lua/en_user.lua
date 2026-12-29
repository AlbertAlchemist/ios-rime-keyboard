-- 英文的个人词频：打过的词在补全里排前面，词表里没有的词（人名、术语）打过两次后也会出现。
-- 只存在 lua/en_habit.txt，每行 "日期序号\t词\t次数"；删掉这个文件就清空。
local M = { map = nil, lines = 0 }
local HALF = 60          -- 60 天没再用，分量减半
local LIMIT = 4000       -- 行数超过就合并
M.OFTEN = 1.5            -- 最近用过约两次，才算常用

local function path() return rime_api.get_user_data_dir() .. "/lua/en_habit.txt" end
local function today() return os.time() // 86400 end
local function key_of(word) return (word:lower():gsub("'", "")) end
local function fade(e, day) return e.n * 0.5 ^ (math.max(day - e.day, 0) / HALF) end

local function add(day, word, n)
    local key = key_of(word)
    if key == "" then return end
    local head = key:sub(1, 1)
    local row = M.map[head]
    if not row then row = {}; M.map[head] = row end
    local e = row[word]
    if e then
        e.n, e.day = fade(e, day) + n, math.max(day, e.day)
    else
        row[word] = { key = key, n = n, day = day }
    end
end

local function save_all()
    local list, now = {}, today()
    for _, row in pairs(M.map) do
        for word, e in pairs(row) do
            local n = fade(e, now)
            if n >= 0.3 then list[#list + 1] = { word = word, n = n } end
        end
    end
    -- 太多时丢掉用得最少的
    table.sort(list, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.word < b.word end)
    for i = #list, LIMIT // 2 + 1, -1 do list[i] = nil end
    local out = {}
    for i, e in ipairs(list) do out[i] = string.format("%d\t%s\t%.2f\n", now, e.word, e.n) end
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
        local day, word, n = line:match("^(%d+)\t(%a[%a']*)\t([%d.]+)$")
        if day and tonumber(n) then add(tonumber(day), word, tonumber(n)) end
        M.lines = M.lines + 1
    end
    f:close()
    if M.lines > LIMIT then save_all() end
end

function M.learn(word)
    if #word < 2 or #word > 30 then return end
    load()
    local day = today()
    add(day, word, 1)
    local f = io.open(path(), "a")
    if f then f:write(string.format("%d\t%s\t1\n", day, word)); f:close(); M.lines = M.lines + 1 end
end

-- 忘掉一个词，大小写不同的写法一起忘
function M.forget(word)
    load()
    local key, found = key_of(word), false
    local row = M.map[key:sub(1, 1)] or {}
    for w, e in pairs(row) do
        if e.key == key then row[w] = nil; found = true end
    end
    if found then save_all() end
end

-- 对以 key 开头的、用过的词调用 fn(词, 键, 分量)
function M.each(key, fn)
    load()
    local now = today()
    for word, e in pairs(M.map[key:sub(1, 1)] or {}) do
        if e.key:sub(1, #key) == key then fn(word, e.key, fade(e, now)) end
    end
end

return M
