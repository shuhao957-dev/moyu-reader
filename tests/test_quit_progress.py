# -*- coding: utf-8 -*-
"""v3.2.4 修复回归：退出路径进度保存 + 死锁根除

背景：closing 钩子在 GUI 线程上下文调 evaluate_js（Invoke 排队等自己返回）→
死锁挂死（"没有回应"弹窗），进程不退、进度丢失、os._exit 兜底永远执行不到。
修复：closing 只做纯 Python flush；sync 快照限时 1.5s；Timer(2.5) 必退看门狗。
"""
import sys, types, tempfile, json, time, threading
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

class StubWindow:
    """evaluate_js 按预设行为响应；destroy 记录调用"""
    def __init__(self, js_result=None, hang=False, hang_seconds=10):
        self.js_result = js_result
        self.hang = hang
        self.hang_seconds = hang_seconds
        self.destroyed = False
    def evaluate_js(self, code):
        if self.hang:
            time.sleep(self.hang_seconds)   # 模拟 GUI 线程死锁：永不来结果
        return self.js_result
    def destroy(self):
        self.destroyed = True

def make(win=None):
    r = object.__new__(reader.BookReader)
    r.config_file = tmp / ('cfg_%d.json' % id(r))
    r.config = {**reader.BookReader.DEFAULT_CONFIG}
    r.progress_file = tmp / ('prog_%d.json' % id(r))
    r.progress = {}
    r._window = win
    r.sense = types.SimpleNamespace(enabled=False)
    r.last_activity = time.time()
    return r

SNAP = '{"f": "D:\\\\books\\\\test.txt", "p": {"version": 2, "offset": 12345}}'

# 1) flush_progress：纯 Python 落盘（closing 钩子用的正是它）
r1 = make()
r1.progress = {'D:\\books\\a.txt': {'version': 2, 'offset': 42}}
r1.flush_progress()
saved = json.loads(r1.progress_file.read_text(encoding='utf-8'))
report('flush_progress 纯 Python 落盘（closing 场景零 JS 依赖）',
       saved.get('D:\\books\\a.txt') == {'version': 2, 'offset': 42})

# 2) flush_progress 进度缓存为空/损坏路径不炸
r1b = make()
try:
    r1b.flush_progress()
    ok = True
except Exception:
    ok = False
report('flush_progress 空缓存静默', ok)

# 3) sync_save_progress 正常：限时取到快照写盘
r3 = make(StubWindow(SNAP))
r3.sync_save_progress()
saved3 = json.loads(r3.progress_file.read_text(encoding='utf-8'))
report('sync 快照写盘（version 2 原样入库）',
       saved3.get('D:\\books\\test.txt') == {'version': 2, 'offset': 12345})

# 4) sync_save_progress：evaluate_js 挂死（GUI 死锁模拟）→ 1.5s 内放弃，不永久阻塞
r4 = make(StubWindow(hang=True, hang_seconds=10))
t0 = time.time()
r4.sync_save_progress()
elapsed = time.time() - t0
report('evaluate_js 挂死时 1.5s 限时放弃（不卡退出路径）',
       elapsed < 3.0)

# 5) request_quit 全链：sync 挂死也要「进度兜底落盘 + destroy + 必退」
exit_calls = []
real_exit = reader.os._exit
reader.os._exit = lambda code=0: exit_calls.append(code)
try:
    # 预置内存进度（翻页 RPC 平时已写入，模拟已存在）
    r5 = make(StubWindow(hang=True, hang_seconds=10))
    r5.progress = {'D:\\books\\b.txt': {'version': 2, 'offset': 777}}
    t0 = time.time()
    r5.request_quit()
    # sync 放弃(≤1.5s) + 0.2s + destroy + Timer 2.5s 看门狗 → exit
    deadline = time.time() + 8
    while time.time() < deadline and not exit_calls:
        time.sleep(0.1)
        # 模拟真实 pywebview：destroy → FormClosing → closing 钩子 flush
        if r5._window.destroyed and not r5.progress_file.exists():
            r5.flush_progress()   # 即 reader.py 里 _on_closing 的行为
    took = time.time() - t0
    saved5 = json.loads(r5.progress_file.read_text(encoding='utf-8')) \
        if r5.progress_file.exists() else {}
    report('挂死场景：request_quit 仍兜底落盘内存进度（closing flush）',
           saved5.get('D:\\books\\b.txt') == {'version': 2, 'offset': 777})
    report('挂死场景：窗口被 destroy', r5._window.destroyed)
    report('挂死场景：看门狗必退（≤4.5s 且 os._exit 被调）',
           bool(exit_calls) and took < 6.0)
finally:
    reader.os._exit = real_exit

# 6) sync 快照返回 dict（异常防御）/带引号/没开书/None 窗口 —— 静默不炸
for label, win in (
        ('返回 dict 时静默跳过', StubWindow({'f': 'x'})),
        ('带外层引号仍解析', StubWindow('"' + SNAP + '"')),
        ('没开书（f=null）静默', StubWindow('{"f": null, "p": null}')),
        ('窗口为 None 静默', None)):
    r6 = make(win)
    try:
        r6.sync_save_progress()
        report(f'防御分支：{label}', True)
    except Exception:
        report(f'防御分支：{label}', False)

print()
print('全部通过' if all(results) else '存在失败项', f'({sum(results)}/{len(results)})')
sys.exit(0 if all(results) else 1)
