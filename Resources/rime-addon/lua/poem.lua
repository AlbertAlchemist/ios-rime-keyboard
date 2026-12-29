-- 诗词：lua/poem.txt 每行 "句\t标点＋下一句\t级"，级 1 = 名篇，2 = 元曲、古文（只供整句匹配）
-- lua/poem_py.txt（1 级）、poem_py2.txt（2 级）每行 "拼音\t句"，poem_ab.txt 每行 "声母缩写\t句"。都按字节序。
-- 文件不读进内存，每次二分查找只读几小块。
local M = { files = {} }

local function open(name)
    local f = M.files[name]
    if f == nil then
        f = io.open(rime_api.get_user_data_dir() .. "/lua/" .. name, "rb") or false
        if f then f = { h = f, size = f:seek("end") } end
        M.files[name] = f
    end
    return f
end

local function read(f, at, n)
    if not f.h:seek("set", at) then return "" end
    return f.h:read(n) or ""
end

-- 键以 key 开头的行，最多 n 行；exact 时键须完全相同
local function scan(name, key, n, exact)
    local f, out = open(name), {}
    if not f or key == "" then return out end
    local lo, hi = 0, f.size                 -- lo 总是行首，且它前面的行都 < key
    while hi - lo > 512 do
        local mid = (lo + hi) // 2
        local s = read(f, mid, 512)
        local nl = s:find("\n", 1, true)
        local k = nl and s:match("^([^\t\n]*)\t", nl + 1)
        if k and k < key then lo = mid + nl else hi = mid end
    end
    local s = read(f, lo, 3072)
    if lo + #s < f.size then s = s:match("^(.*\n)") or "" end   -- 去掉读了一半的行
    for line in s:gmatch("[^\n]+") do
        local k, v = line:match("^([^\t]*)\t(.*)$")
        if k and k >= key then
            if (exact and k ~= key) or k:sub(1, #key) ~= key then break end
            out[#out + 1] = { k, v }
            if #out >= n then break end
        end
    end
    return out
end

-- 按拼音找整句：返回 列表, 应插在第几位
function M.by_pinyin(input)
    local s = input:gsub("[' ]", "")
    local out = {}
    local function take(rows) for _, r in ipairs(rows) do out[#out + 1] = r[2] end end
    if #s >= 10 then
        take(scan("poem_py.txt", s, 3, true))
        if #out > 0 then return out, 1 end
        take(scan("poem_py2.txt", s, 2, true))
        if #out > 0 then return out, 2 end
        take(scan("poem_py.txt", s, 2))
        return out, 3
    elseif #s >= 5 and not s:find("[aeiouv]") then
        take(scan("poem_ab.txt", s, 2, true))
    end
    return out, 2
end

-- clause：标点之后打的内容。返回 标点＋下一句（或这一句剩下的部分）, 是否整句, 应插在第几位
function M.after(clause)
    local n = utf8.len(clause) or 0
    if n < 4 then return nil end
    local row = scan("poem.txt", clause, 1, true)[1]
    if row then
        local nxt, tier = row[2]:match("^([^\t]*)\t(%d)$")
        if not nxt or nxt == "" then return nil end
        return nxt, true, (tier == "1" and n >= 5) and 1 or 3
    end
    if n > 11 then return nil end
    local rows = scan("poem.txt", clause, 2)
    if #rows == 1 and rows[1][2]:sub(-1) == "1" and utf8.len(rows[1][1]) >= 5 then
        return rows[1][1]:sub(#clause + 1), false, n >= 5 and 1 or 3
    end
end

return M
