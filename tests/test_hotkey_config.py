# -*- coding: utf-8 -*-
"""v3.2.6 自定义快捷键：解析/校验/保存 + RegisterHotKey 真实注册集成
（集成用冷门 Ctrl+Alt+F 区组合，避开正在运行的阅读器默认键 Ctrl+Alt+M/Q）"""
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

HK = reader.HotkeyController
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

# ---- 1) parse_hotkey 合法组合 ----
p = HK.parse_hotkey('ctrl+alt+m')
report("parse 'ctrl+alt+m' = ctrl+alt+0x4D", p == (HK.MOD_CONTROL | HK.MOD_ALT, 0x4D))
p = HK.parse_hotkey('m')
report("parse 'm' = 无修饰+0x4D", p == (0, 0x4D))
p = HK.parse_hotkey('ctrl+shift+f1')
report("parse 'ctrl+shift+f1' = ctrl+shift+0x70", p == (HK.MOD_CONTROL | HK.MOD_SHIFT, 0x70))
p = HK.parse_hotkey('win+space')
report("parse 'win+space' = win+0x20", p == (HK.MOD_WIN, 0x20))
p = HK.parse_hotkey('ctrl+,')
report("parse 'ctrl+,'（符号走 VkKeyScanW）", p is not None and p[0] == HK.MOD_CONTROL)
p = HK.parse_hotkey('CTRL+ALT+M')
report('大写自动归一', p == (HK.MOD_CONTROL | HK.MOD_ALT, 0x4D))

# ---- 2) parse_hotkey 非法拒绝 ----
for bad in ['', 'ctrl+', '++', 'ctrl+xyzzy', 'ctrl+中文', 'alt', None, 123]:
    report(f'reject {bad!r}', HK.parse_hotkey(bad) is None)

# ---- 3) apply_settings 校验与保存 ----
r = make()
res = r.apply_settings(400, 60, 50, hotkeys={'global_quit': 'x'})
report('全局热键无 Ctrl/Alt 被拒', not res.get('success'))

r = make()
res = r.apply_settings(400, 60, 50, hotkeys={'search': 'ctrl+f', 'toc': 'ctrl+f'})
report('两功能同组合被拒', not res.get('success'))

r = make()
res = r.apply_settings(400, 60, 50, hotkeys={'search': 'zzz'})
report('无效组合被拒', not res.get('success'))

r = make()
res = r.apply_settings(400, 60, 50, hotkeys={'search': 'ctrl+g', 'unknown_field': 'ctrl+z'})
saved = json.loads(r.config_file.read_text(encoding='utf-8'))
report('合法改键保存+未知字段忽略',
       res.get('success') and saved['hotkeys']['search'] == 'ctrl+g'
       and 'unknown_field' not in saved['hotkeys']
       and saved['hotkeys']['toc'] == 'ctrl+t')

r = make()
r.apply_settings(400, 60, 50, hotkeys={'sense': 'ctrl+j'})
res = r.apply_settings(400, 60, 50)
report('未传 hotkeys 不清空已存组合',
       res.get('success') and res['config']['hotkeys']['sense'] == 'ctrl+j')

r = make()
res = r.apply_settings(400, 60, 50, hotkeys={'mode': 'z'})
report('mode 改成单键 z 合法（取代 m）',
       res.get('success') and res['config']['hotkeys']['mode'] == 'z')

# ---- 4) hotkey_capture_begin/end API 路由 ----
calls = []
r = make()
r.hotkeys = types.SimpleNamespace(
    suspend=lambda: calls.append('s'), resume=lambda: calls.append('r'))
r.hotkey_capture_begin()
r.hotkey_capture_end()
report('capture_begin/end 挂起→恢复成对', calls == ['s', 'r'])

# ---- 5) RegisterHotKey 真实注册集成 ----
if sys.platform == 'win32':
    import ctypes
    user32 = ctypes.windll.user32
    MOD = 0x1 | 0x2 | 0x4000   # ALT | CONTROL | NOREPEAT
    VK_F7, VK_F9, VK_F10, VK_F11 = 0x76, 0x78, 0x79, 0x7A

    stub = types.SimpleNamespace(
        config={'hotkeys': {'global_show': 'ctrl+alt+f7', 'global_quit': 'ctrl+alt+f8'}},
        hotkey_toggle_visible=lambda: None,
        request_quit=lambda: None)
    ctl = reader.HotkeyController(stub)
    ctl.start()
    _t0 = time.time()
    while ctl._tid is None and time.time() - _t0 < 2:
        time.sleep(0.02)
    report('热键线程启动（_tid 就位）', ctl._tid is not None)
    time.sleep(0.1)   # 等初始注册完成

    # 改键 f7/f8 → f9/f10：事务式重注册
    stub.config = {'hotkeys': {'global_show': 'ctrl+alt+f9', 'global_quit': 'ctrl+alt+f10'}}
    res = ctl.reconfigure()
    report('reconfigure 到新组合成功', res.get('ok') and ctl._desired[0][3] == 'ctrl+alt+f9')

    # 旧组合已注销：测试线程能抢注 f7（改键没留"半新半旧"中间态）
    got_old = bool(user32.RegisterHotKey(None, 77, MOD, VK_F7))
    if got_old:
        user32.UnregisterHotKey(None, 77)
    report('改键后旧组合 f7 已释放', got_old)

    # 撞车回滚：测试线程先占用 f11 → reconfigure 到 f11 必须失败并整体回滚
    user32.RegisterHotKey(None, 88, MOD, VK_F11)
    stub.config = {'hotkeys': {'global_show': 'ctrl+alt+f9', 'global_quit': 'ctrl+alt+f11'}}
    res = ctl.reconfigure()
    user32.UnregisterHotKey(None, 88)
    report('被占用组合触发整体回滚',
           not res.get('ok') and res.get('rolled_back')
           and 'ctrl+alt+f11' in res.get('failed', []))
    # 回滚后旧组合 f10 仍被阅读器占着（测试线程抢注失败才算数）
    got_f10 = bool(user32.RegisterHotKey(None, 99, MOD, VK_F10))
    if got_f10:
        user32.UnregisterHotKey(None, 99)
    report('回滚后旧组合 f10 仍生效', not got_f10)

    # suspend/resume：挂起后可被抢注，恢复后阅读器拿回
    res = ctl.suspend()
    got_f9 = bool(user32.RegisterHotKey(None, 66, MOD, VK_F9))
    if got_f9:
        user32.UnregisterHotKey(None, 66)
    report('suspend 后组合可被他人抢注', res.get('ok') and got_f9)
    res = ctl.resume()
    got_f9b = bool(user32.RegisterHotKey(None, 66, MOD, VK_F9))
    if got_f9b:
        user32.UnregisterHotKey(None, 66)
    report('resume 后阅读器拿回组合', res.get('ok') and not got_f9b)

    # 命令通道二次收发（幂等性）
    report('命令通道二次收发正常', ctl.suspend().get('ok') and ctl.resume().get('ok'))
else:
    print('SKIP  非 win32 平台跳过注册集成')

overall = all(results)
print(f'\n共 {len(results)} 项')
print('最终结论:', '全部通过' if overall else '存在失败项')
sys.exit(0 if overall else 1)
