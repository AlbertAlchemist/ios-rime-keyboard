"""做按键纠错用的两张词表：拼音（来自白霜词库）和英文（来自 en_words.txt）。

用法：python key-tables.py <白霜的 cn_dicts 文件夹>
输出：Packages/HamsterKeyboardKit/Sources/Resources/pinyin.trie、english.trie

格式：每个节点 8 字节（小端），按层排列，同一个父节点的孩子挨在一起、按字母排序：
  UInt32  低 24 位是第一个孩子的编号，高 8 位是孩子个数
  UInt8   字母
  UInt8   到这里正好是一个词时的分数，0 表示不是词
  UInt8   从这里往下最好的词的分数
  UInt8   空着
分数 = 1 + (-ln 概率) * 10，越小越常用，最多 255。
"""
import collections, math, re, struct, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "Packages/HamsterKeyboardKit/Sources/Resources"
PINYIN = 60000


def build(words, path):
    total = sum(words.values())
    score = {w: min(255, max(1, round(1 - math.log(n / total) * 10))) for w, n in words.items()}
    tree = [[{}, "", 0, 255]]
    for word, value in score.items():
        node = tree[0]
        node[3] = min(node[3], value)
        for letter in word:
            if letter not in node[0]:
                node[0][letter] = len(tree)
                tree.append([{}, letter, 0, 255])
            node = tree[node[0][letter]]
            node[3] = min(node[3], value)
        node[2] = value
    order, place = [0], 0
    first = {}
    while place < len(order):
        children = tree[order[place]][0]
        first[place] = (len(order), len(children))
        order += [children[c] for c in sorted(children)]
        place += 1
    data = b"".join(
        struct.pack("<I4B", (first[i][0] if first[i][1] else 0) | first[i][1] << 24, ord(tree[n][1] or "\0"), tree[n][2], tree[n][3], 0)
        for i, n in enumerate(order))
    path.write_bytes(data)
    print(path.name, len(words), "个词", len(order), "个节点", len(data) // 1024, "KB")


def pinyin(folder):
    count = collections.Counter()
    for name in ("8105", "base"):
        for line in open(Path(folder) / f"{name}.dict.yaml", encoding="utf8"):
            row = line.rstrip("\n").split("\t")
            if len(row) == 3 and row[2].isdigit() and len(row[0]) <= 4 and re.fullmatch("[a-z ]+", row[1]):
                count[row[1].replace(" ", "")] += int(row[2])
    return {w: n for w, n in count.most_common(PINYIN) if n > 0}


def english():
    count = collections.Counter()
    for line in open(ROOT / "Resources/rime-addon/lua/en_words.txt", encoding="utf8"):
        key, _, score = line.rstrip("\n").split("\t")
        if re.fullmatch("[a-z]+", key):
            count[key] += 10 ** (int(score) / 1000)
    return count


if __name__ == "__main__":
    build(pinyin(sys.argv[1]), OUT / "pinyin.trie")
    build(english(), OUT / "english.trie")
