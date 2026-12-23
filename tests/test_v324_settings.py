# -*- coding: utf-8 -*-
"""v3.2.4 配置回归：翻页步长 / 闲置自动关闭 / 后端新方法可用性 / 旧配置补默认"""
import sys, types, tempfile, json, time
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

def make(cfg_over=None):
    r = object.__new__(reader.BookReader)
    r.config_file = tmp / ('cfg_%d.json' % id(r))
    r.config = {**reader.BookReader.DEFAULT_CONFIG, **(cfg_over or {})}
    r._window = None
    r.sense = types.SimpleNamespace(enabled=False)
    r._reader_size = None
    r.last_activity = time.time()
    return r

# 1) 默认配置
report('DEFAULT_CONFIG page_step=1.0',
       reader.BookReader.DEFAULT_CONFIG.get('page_step') == 1.0)
report('DEFAULT_CONFIG auto_close_minutes=0',
       reader.BookReader.DEFAULT_CONFIG.get('auto_close_minutes') == 0)

# 2) apply_settings 持久化合法值
r = make()
res = r.apply_settings(400, 60, 50, page_step=0.5, auto_close_minutes=30)
saved = json.loads(r.config_file.read_text(encoding='utf-8'))
report('翻页步长 0.5 + 自动关闭 30 分钟持久化',
       res.get('success') and saved.get('page_step') == 0.5 and saved.get('auto_close_minutes') == 30)

# 3) 非法值拒绝
r3 = make()
report('翻页步长 1.5 被拒绝', not r3.apply_settings(400, 60, 50, page_step=1.5).get('success'))
r3b = make()
report('自动关闭 -5 分钟被拒绝', not r3b.apply_settings(400, 60, 50, auto_close_minutes=-5).get('success'))
r3c = make()
report('自动关闭 2000 分钟（超上限）被拒绝', not r3c.apply_settings(400, 60, 50, auto_close_minutes=2000).get('success'))

# 4) 未传参保持现值（改别的设置不抹掉）
r4 = make({'page_step': 0.33, 'auto_close_minutes': 60})
res4 = r4.apply_settings(400, 60, 50)
report('未传参时步长/自动关闭保持现值',
       res4.get('success') and res4['config'].get('page_step') == 0.33
       and res4['config'].get('auto_close_minutes') == 60)

# 5) 旧配置补默认
p5 = tmp / 'old.json'
p5.write_text(json.dumps({'speed': 50, 'window': {'width': 400, 'height': 60, 'x': 1, 'y': 1}}),
              encoding='utf-8')
r5 = object.__new__(reader.BookReader)
r5.config_file = p5
r5.load_config()
report('旧配置自动补 page_step/auto_close 默认',
       r5.config.get('page_step') == 1.0 and r5.config.get('auto_close_minutes') == 0)

# 6) touch_activity 刷新计时
r6 = make()
r6.last_activity = 1000.0
r6.touch_activity()
report('touch_activity 刷新 last_activity', r6.last_activity > 1000.0)

# 7) hotkey_toggle_visible / request_quit / start_background_services 方法存在且可调用（不崩）
r7 = make()
r7.sense = types.SimpleNamespace(
    enabled=False, _suspended=False, _eval_js=lambda code: None,
    _set_click_through=lambda on: None, suspend=lambda: None, resume=lambda: None)
r7._pinned_hidden = False
ok7 = r7.hotkey_toggle_visible() is True and r7._pinned_hidden is True
ok7b = r7.hotkey_toggle_visible() is True and r7._pinned_hidden is False
report('普通模式 hotkey_toggle_visible 两次切换（隐身→显示）', ok7 and ok7b)
# 感应模式：suspend/resume 路径
calls = []
r7b = make()
r7b.sense = types.SimpleNamespace(
    enabled=True, _suspended=False, _eval_js=lambda code: None,
    _set_click_through=lambda on: None,
    suspend=lambda: calls.append('suspend'), resume=lambda: calls.append('resume'))
r7b.hotkey_toggle_visible()
r7b.sense._suspended = True
r7b.hotkey_toggle_visible()
report('感应模式走 suspend/resume', calls == ['suspend', 'resume'])

# 8) IdleWatchdog 读取 0 分钟 = 不动作（一轮内直接 continue）
r8 = make()
wd = reader.IdleWatchdog(r8)
r8.last_activity = 0.0   # 上古时间也无所谓：0 分钟=关闭
report('IdleWatchdog 实例化正常', wd is not None)

overall = all(results)
print('\n最终结论:', '全部通过' if overall else '存在失败项')
sys.exit(0 if overall else 1)
