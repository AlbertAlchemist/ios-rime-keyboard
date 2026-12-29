#!/usr/bin/env python3
# 从硅基流动的价格页找出免费的翻译和语音识别模型，写进 models.json。App 每月读一次，只在这份名单里自动换。
# 用法：python3 scripts/free-models.py [已保存的网页]
import datetime, html, json, re, sys, urllib.request
URL = 'https://siliconflow.cn/pricing'
if len(sys.argv) > 1:
    page = open(sys.argv[1], encoding='utf-8').read()
else:
    page = urllib.request.urlopen(urllib.request.Request(URL, headers={'User-Agent': 'Mozilla/5.0'}), timeout=60).read().decode()

free = {}
for row in re.split(r'(?=<div id="pricing-row-\w+-\d+")', page)[1:]:
    kind = re.match(r'<div id="pricing-row-(\w+)-', row)[1]
    # 一行到下一个分区标题为止
    row = re.split(r'<(?:section|h[1-6])\b', row)[0]
    name = re.search(r'title="([^"]+/[^"]+)"', row)
    text = html.unescape(re.sub(r'<[^>]+>', ' ', row))
    # 这一行所有价格都是免费才算
    if name and '免费' in text and not re.search(r'[¥￥]\s*\d', text):
        free.setdefault(kind, []).append(html.unescape(name[1]))
names = [n for v in free.values() for n in v]

def newest(pattern):
    found = {n for n in names if re.search(pattern, n, re.I) and not re.search(r'TTS|CosyVoice', n, re.I)}
    version = lambda n: [float(x) for x in re.findall(r'\d+(?:\.\d+)?', n.split('/')[-1])]
    return sorted(found, key=lambda n: (version(n), n), reverse=True)

result = {'translate': newest(r'\bMT\b|translat'), 'speech': newest(r'SenseVoice|ASR|whisper|paraformer|TeleSpeech|speech')}
print(json.dumps({'全部免费': free, **result}, ensure_ascii=False, indent=1))
# 网页改版后认不出来时宁可不动
if not all(result.values()):
    sys.exit('没有认出免费模型，models.json 不改')
result['checked'] = datetime.date.today().isoformat()
# 收费几家的推荐由 recommended-models.py 管，这里原样留着
with open('models.json', encoding='utf-8') as f: models = json.load(f)
with open('models.json', 'w', encoding='utf-8', newline='\n') as f:
    json.dump({**models, **result}, f, ensure_ascii=False, indent=2)
    f.write('\n')
