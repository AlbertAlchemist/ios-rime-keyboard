#!/usr/bin/env python3
# 下载官方白霜，加上 Resources/rime-addon，合成方案包。用法：frost-pack.py 输出.zip
import hashlib, io, json, os, sys, urllib.request, zipfile
API = 'https://api.github.com/repos/gaboolic/rime-frost/releases/latest'
addon = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'Resources', 'rime-addon')
get = lambda url: urllib.request.urlopen(urllib.request.Request(url, headers={'User-Agent': 'frost-pack'}), timeout=300).read()
release = json.loads(get(API))
asset = next(a for a in release['assets'] if a['name'] == 'rime-frost-schemas.zip')
data = get(asset['browser_download_url'])
assert 'sha256:' + hashlib.sha256(data).hexdigest() == asset['digest'], '校验值不对'
extra = {'frost.version': release['tag_name'].encode()}
for folder, _, files in os.walk(addon):
    for f in files:
        path = os.path.join(folder, f)
        if f != 'README.md': extra[os.path.relpath(path, addon).replace(os.sep, '/')] = open(path, 'rb').read()
with zipfile.ZipFile(io.BytesIO(data)) as src, zipfile.ZipFile(sys.argv[1], 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as out:
    names = set()
    for i in src.infolist():
        name = i.filename.replace('\\', '/')
        if i.is_dir() or name in extra or name in names: continue
        assert not name.startswith('/') and '..' not in name.split('/'), name
        names.add(name); out.writestr(name, src.read(i))
    for name, body in sorted(extra.items()): out.writestr(name, body)
print('白霜', release['tag_name'], '文件', len(names) + len(extra), 'MB', round(os.path.getsize(sys.argv[1]) / 1e6, 1))
