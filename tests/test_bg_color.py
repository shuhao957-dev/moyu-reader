# -*- coding: utf-8 -*-
"""背景色配置回归：默认值/合法值持久化/非法值拒绝/旧配置补默认"""
import sys, types, tempfile, json
from pathlib import Path

for name in ('webview', 'ebooklib', 'ebooklib.epub', 'bs4', 'settings'):
    m = types.ModuleType(name)
    sys.modules[name] = m
sys.modules['ebooklib'].epub = sys.modules['ebooklib.epub']
sys.modules['ebooklib.epub'].read_epub = lambda *a, **k: None
sys.modules['bs4'].BeautifulSoup = object
sys.modules['settings'].get_settings_html = lambda: ''

sys.path.insert(0, r'D:\CC研究一下？\摸鱼阅读器')
import reader

results = []
def report(label, ok):
    results.append(ok)
    print(f'{"PASS" if ok else "FAIL"}  {label}')

tmp = Path(tempfile.mkdtemp())

# 1) 默认配置含 bg_color='transparent'
r = object.__new__(reader.BookReader)
report('DEFAULT_CONFIG 含 bg_color=transparent',
       reader.BookReader.DEFAULT_CONFIG.get('bg_color') == 'transparent')

# 2) apply_settings 持久化合法 bg_color（含 evaluate_js 走 _window=None 分支）
r = object.__new__(reader.BookReader)
r.config_file = tmp / 'cfg2.json'
r.config = {**reader.BookReader.DEFAULT_CONFIG}
r._window = None
r.sense = types.SimpleNamespace(enabled=False)
r._reader_size = None
res = r.apply_settings(400, 60, 50, bg_color='#C7EDCC')
saved = json.loads(r.config_file.read_text(encoding='utf-8'))
report('apply_settings 接受护眼绿并持久化',
       res.get('success') and saved.get('bg_color') == '#C7EDCC')

# 3) 非法 bg_color 被拒绝
r3 = object.__new__(reader.BookReader)
r3.config_file = tmp / 'cfg3.json'
r3.config = {**reader.BookReader.DEFAULT_CONFIG}
r3._window = None
r3.sense = types.SimpleNamespace(enabled=False)
r3._reader_size = None
res3 = r3.apply_settings(400, 60, 50, bg_color='javascript:alert(1)')
report('非法背景色被拒绝', not res3.get('success'))

# 4) 旧配置文件（无 bg_color 字段）加载后补默认
p4 = tmp / 'cfg4.json'
p4.write_text(json.dumps({'speed': 50, 'window': {'width': 400, 'height': 60, 'x': 1, 'y': 1}}),
              encoding='utf-8')
r4 = object.__new__(reader.BookReader)
r4.config_file = p4
r4.load_config()
report('旧配置自动补 bg_color 默认', r4.config.get('bg_color') == 'transparent')

# 5) apply_settings 不传 bg_color 时保持现值（自定义背景不被抹掉）
r5 = object.__new__(reader.BookReader)
r5.config_file = tmp / 'cfg5.json'
r5.config = {**reader.BookReader.DEFAULT_CONFIG, 'bg_color': '#D9D9D9'}
r5._window = None
r5.sense = types.SimpleNamespace(enabled=False)
r5._reader_size = None
res5 = r5.apply_settings(400, 60, 50)
report('未传参时背景保持现值',
       res5.get('success') and res5['config'].get('bg_color') == '#D9D9D9')

overall = all(results)
print('\n最终结论:', '全部通过' if overall else '存在失败项')
sys.exit(0 if overall else 1)
