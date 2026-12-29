#!/usr/bin/env python3
# 看四家收费服务商的官方价格页，各挑出最便宜里最新的文字模型，写进 models.json 的 recommended。
# 哪一家没看明白就不动哪一家，并以失败结束，好让人知道。
# 用法：python3 scripts/recommended-models.py [放着 openai.md、claude.md、claude-models.md、gemini.md、deepseek.md 的文件夹]
import json, pathlib, re, sys, urllib.request
PAGES = {
    'openai': 'https://developers.openai.com/api/docs/pricing.md',
    'claude': 'https://platform.claude.com/docs/en/about-claude/pricing.md',
    'claude-models': 'https://platform.claude.com/docs/en/about-claude/models/overview.md',
    'gemini': 'https://ai.google.dev/gemini-api/docs/pricing.md.txt',
    'deepseek': 'https://api-docs.deepseek.com/quick_start/pricing.md',
}

def page(name):
    if len(sys.argv) > 1:
        return (pathlib.Path(sys.argv[1]) / f'{name}.md').read_text(encoding='utf-8')
    request = urllib.request.Request(PAGES[name], headers={'User-Agent': 'Mozilla/5.0'})
    return urllib.request.urlopen(request, timeout=60).read().decode()

def section(text, start, end):
    found = re.search(rf'^{start}[^\n]*\n(.*?)(?=^{end}|\Z)', text, re.M | re.S)
    if not found: raise ValueError(f'没有「{start}」这一节')
    return found[1]

def rows(text):
    return [[cell.strip() for cell in line.strip().strip('|').split('|')] for line in text.splitlines() if line.lstrip().startswith('|')]

def price(cell):
    # 限时优惠按优惠过后的算；一格里分文字和音频的，文字在最前面
    amounts = [float(x) for x in re.findall(r'\$(\d+(?:\.\d+)?)', cell)]
    return (amounts[-1] if 'starting' in cell else amounts[0]) if amounts else None

def column(header, *names):
    return next(i for i, name in enumerate(header) if name.lower() in names)

# 每家返回 {模型: (输入价, 输出价)}

def openai():
    prices, header = {}, None
    for row in rows(section(page('openai'), '### Standard pricing data', '### ')):
        if row[0] == 'Model': header = row
        name = re.match(r'gpt-[\w.-]+', row[0])
        if name:
            prices[name[0]] = (price(row[column(header, 'input', 'short context input')]), price(row[column(header, 'output', 'short context output')]))
    return prices

def claude():
    prices, known = {}, page('claude-models')
    table = rows(section(page('claude'), '## Model pricing', '## '))
    for row in table[1:]:
        name = re.match(r'Claude [A-Z]\w+ [\d.]+', row[0])
        # 同一个模型长文另有一档价，用短文的
        if not name or re.search(r'retired|limited|prompts over', row[0]): continue
        model = re.sub(r'[ .]', '-', name[0].lower())
        # 价格页只写名称，编号要在模型页的网址里对得上
        if f'/{model[7:]}/overview' not in known: raise ValueError(f'模型页上没有 {model}')
        prices[model] = (price(row[column(table[0], 'base input tokens')]), price(row[column(table[0], 'output tokens')]))
    return prices

def gemini():
    prices = {}
    for part in re.split(r'^## ', page('gemini'), flags=re.M)[1:]:
        name = re.search(r'^\*\[?`(gemini-[\w.-]+)`', part, re.M)
        if not name or re.search(r'live|tts|image|banana|audio|transcribe|translate|omni|robotics|embedding|decision|preview', name[1]): continue
        cells = {}
        for row in re.findall(r'<tr>(.*?)</tr>', re.split(r'^(?:Batch|Flex|Priority)\s*$', part, flags=re.M)[0], re.S):
            row = [' '.join(re.sub(r'<[^>]+>', '', cell).split()) for cell in re.findall(r'<t[hd][^>]*>(.*?)</t[hd]>', row, re.S)]
            if row: cells[row[0].split(' price')[0]] = price(row[-1])
        prices[name[1]] = (cells.get('Input'), cells.get('Output'))
    return prices

def deepseek():
    # 模型是一列一个，高峰价是平时的两倍，比平时的就行
    names, given, made = [], [], []
    for row in rows(page('deepseek')):
        text = ' '.join(row)
        if row[0] == 'MODEL': names = row
        elif 'PEAK' in row and 'OFF-PEAK' not in row: continue
        elif 'CACHE MISS' in text: given = row
        elif '1M OUTPUT TOKENS' in text: made = row
    return {name[0]: (price(given[i]), price(made[i])) for i, cell in enumerate(names) if (name := re.match(r'deepseek-[a-z\d.-]+', cell))}

def pick(prices, current):
    if len(prices) < 2 or not all(a and b for a, b in prices.values()): raise ValueError(f'价格没认全：{prices}')
    # 原来推荐的不见了，没法比，可能要换成更贵的，由人来定
    if current not in prices: raise ValueError(f'价格页上没有 {current} 了，现在有：{prices}')
    lowest = min(map(sum, prices.values()))
    version = lambda name: [int(x) for x in re.findall(r'\d+', name)]
    # 差不到一成算一样便宜
    return max((name for name in prices if sum(prices[name]) <= lowest * 1.1), key=version)

with open('models.json', encoding='utf-8') as f: models = json.load(f)
problems = []
for provider, current in models['recommended'].items():
    try:
        prices = {'openai': openai, 'claude': claude, 'gemini': gemini, 'deepseek': deepseek}[provider]()
        new = pick(prices, current)
        print(f'{provider}：{current} → {new}，每百万词元 {prices[new]} 美元' if new != current else f'{provider}：仍是 {current}，每百万词元 {prices[new]} 美元')
        models['recommended'][provider] = new
    except Exception as error:
        problems.append(f'{provider} 没看明白，不改：{error!r}')
with open('models.json', 'w', encoding='utf-8', newline='\n') as f:
    json.dump(models, f, ensure_ascii=False, indent=2)
    f.write('\n')
if problems: sys.exit('\n'.join(problems))
