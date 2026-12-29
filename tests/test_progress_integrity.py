# -*- coding: utf-8 -*-
"""v3.2.5 进度存储完整性测试。

背景（2026-12 真实事故）：用户磁盘满期间，老版 save_progress open('w') 截断文件后
json.dump 写一半 ENOSPC 被 except:pass 静默吞掉 → 半截文件；次日 load 解析失败被
except: progress={} 静默清零 → 全部书籍"回到开头"，且无现场可查。

修复：① _atomic_write_json（tmp + os.replace 原子写，写一半原文件不伤）
      ② _quarantine_corrupt（损坏改名 .corrupt_日期 保留现场）
覆盖对象：progress 文件与 config 文件（同病灶同修）。
"""
import sys, os, json, tempfile, shutil
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import reader

PASS, FAIL = [], []
def report(name, ok, detail=''):
    (PASS if ok else FAIL).append(name)
    print(('PASS' if ok else 'FAIL'), '', name, ('| ' + detail if detail and not ok else ''))


def make_reader(td):
    return reader.BookReader(data_dir=td)


def main():
    td = Path(tempfile.mkdtemp(prefix='moyu_integrity_'))
    try:
        # ---- 1) 正常往返：原子写产物是合法 JSON ----
        r = make_reader(td)
        r.save_progress('C:\\books\\a.txt', {'version': 2, 'offset': 123})
        data = json.loads(r.progress_file.read_text(encoding='utf-8'))
        ok = data.get('C:\\books\\a.txt', {}).get('offset') == 123
        report('原子写正常往返（save→读回）', ok, str(data))
        ok2 = not Path(str(r.progress_file) + '.tmp').exists()
        report('写完 tmp 已被替换消失', ok2)

        # ---- 2) 写一半失败：原文件毫发无损 + tmp 清理 ----
        r2 = make_reader(td)
        r2.save_progress('C:\\books\\a.txt', {'version': 2, 'offset': 456})
        good_before = r2.progress_file.read_text(encoding='utf-8')
        orig_dumps = json.dumps
        def boom_dumps(*a, **k):
            raise OSError(28, 'No space left on device')   # 模拟磁盘满写一半
        reader.json.dumps = boom_dumps
        try:
            r2.save_progress('C:\\books\\a.txt', {'version': 2, 'offset': 999})
        finally:
            reader.json.dumps = orig_dumps
        ok = r2.progress_file.read_text(encoding='utf-8') == good_before
        report('写一半 ENOSPC：原文件毫发无损', ok)
        ok2 = not Path(str(r2.progress_file) + '.tmp').exists()
        report('写失败后 tmp 被清理', ok2)

        # ---- 3) 损坏隔离：坏 progress 文件改名保留现场，不再静默清零 ----
        r3 = make_reader(td)
        r3.progress_file.write_text('{"C:\\books\\a.txt": {"ver', encoding='utf-8')  # 半截 json
        r3b = make_reader(td)   # 重新加载触发 load_progress
        ok = r3b.progress == {}
        report('损坏 progress：载入为空表不炸', ok)
        leftovers = [p for p in td.iterdir() if '.corrupt_' in p.name and 'progress' in p.name]
        ok2 = bool(leftovers) and not r3b.progress_file.exists()
        report('损坏 progress：现场被改名保留（.corrupt_日期）', ok2, str(list(td.iterdir())))

        # ---- 4) 损坏隔离：config 同病灶同修 ----
        r4 = make_reader(td)
        r4.config_file.write_text('{"window": {"width": 40', encoding='utf-8')  # 半截 json
        r4b = make_reader(td)
        ok = r4b.config.get('font_size') == 14 and r4b.config.get('auto_close_minutes') == 0
        report('损坏 config：回退默认配置可用', ok, str(r4b.config.get('font_size')))
        leftovers_c = [p for p in td.iterdir() if '.corrupt_' in p.name and 'config' in p.name]
        ok2 = bool(leftovers_c)
        report('损坏 config：现场被改名保留', ok2)

        # ---- 5) flush_progress / _save_progress_sync 原子路径也不伤原文件 ----
        r5 = make_reader(td)
        r5.save_progress('C:\\books\\b.txt', {'version': 2, 'offset': 777})
        good5 = r5.progress_file.read_text(encoding='utf-8')
        reader.json.dumps = boom_dumps
        try:
            r5.flush_progress()
            r5._save_progress_sync()
        finally:
            reader.json.dumps = orig_dumps
        ok = r5.progress_file.read_text(encoding='utf-8') == good5
        report('flush/sync 写失败：原文件同样不伤', ok)

        # ---- 6) 隔离文件不误伤正常文件 ----
        r6 = make_reader(td)
        r6.save_progress('C:\\books\\c.txt', {'version': 2, 'offset': 1})
        r6b = make_reader(td)   # 正常 load，不应产生任何 .corrupt_
        before = len([p for p in td.iterdir() if '.corrupt_' in p.name])
        r6b.load_progress(); r6b.load_config()
        after = len([p for p in td.iterdir() if '.corrupt_' in p.name])
        report('正常文件不误判损坏（无新增 .corrupt_）', before == after and before >= 2)

        # ---- 7) 账本合并守卫：内存比磁盘少时，写盘自动捞回（不拒写） ----
        td2 = Path(tempfile.mkdtemp(prefix='moyu_guard_'))
        try:
            g = make_reader(td2)
            for i in range(5):
                g.save_progress(f'C:\\books\\book{i}.txt', {'version': 2, 'offset': 100 * i})
            # 模拟事故：内存被清零后只重新攒回当前书（旧版这就是整表蒸发现场）
            g.progress = {'C:\\books\\current.txt': {'version': 2, 'offset': 42}}
            g.save_progress('C:\\books\\current.txt', {'version': 2, 'offset': 99})
            disk = json.loads(g.progress_file.read_text(encoding='utf-8'))
            ok_all = all(f'C:\\books\\book{i}.txt' in disk for i in range(5))
            report('守卫：磁盘 5 本内存 1 本 → 捞回后 5 本全在', ok_all and len(disk) == 6, str(list(disk)))
            report('守卫：当次新进度照常落盘（不拒写）',
                   disk.get('C:\\books\\current.txt') == {'version': 2, 'offset': 99})

            # ---- 8) 守卫兼容迁移搬家：短名条目值等同新全路径条目，不误伤 ----
            g2 = make_reader(td2)
            g2.progress = {k: v for k, v in g2.progress.items() if k != 'C:\\books\\book0.txt'}
            g2.progress['legacy_book0.txt'] = {'version': 2, 'offset': 0}   # 搬家后的"新键"
            g2.save_progress('legacy_book0.txt', {'version': 2, 'offset': 5})
            disk2 = json.loads(g2.progress_file.read_text(encoding='utf-8'))
            # 守卫会把被删的旧键捞回（值合法），旧键复活成无害孤儿条目：7 = 6 - book0 + legacy + book0捞回
            report('守卫：迁移搬家（删旧键加新键）旧值不丢',
                   'C:\\books\\book0.txt' in disk2 and 'legacy_book0.txt' in disk2 and len(disk2) == 7,
                   f'len={len(disk2)}')

            # ---- 9) 脏条目不捞：磁盘上的怪值（字符串/负数/bool）守卫拒收 ----
            g3 = make_reader(td2)
            g3.progress = {'C:\\books\\only.txt': {'version': 2, 'offset': 7}}
            raw = json.loads(g3.progress_file.read_text(encoding='utf-8'))
            raw['dirty_str'] = 'not a position'
            raw['dirty_neg'] = {'version': 2, 'offset': -99}
            raw['dirty_bool'] = True
            g3.progress_file.write_text(json.dumps(raw, indent=4), encoding='utf-8')
            g3.progress = {'C:\\books\\only.txt': {'version': 2, 'offset': 8}}
            g3.save_progress('C:\\books\\only.txt', {'version': 2, 'offset': 8})
            disk3 = json.loads(g3.progress_file.read_text(encoding='utf-8'))
            ok = ('dirty_str' not in disk3 and 'dirty_neg' not in disk3
                  and 'dirty_bool' not in disk3 and disk3['C:\\books\\only.txt']['offset'] == 8)
            report('守卫：脏条目（字符串/负offset/bool）不捞入账本', ok, str(disk3))

            # ---- 10) 旧格式兼容：纯数字条目（v3.0 前）不误杀 ----
            g4 = make_reader(td2)
            g4.progress = {'C:\\books\\v2book.txt': {'version': 2, 'offset': 3}}
            g4.save_progress('C:\\books\\v2book.txt', {'version': 2, 'offset': 3})
            raw4 = json.loads(g4.progress_file.read_text(encoding='utf-8'))
            raw4['C:\\books\\old.txt'] = 12345   # 旧格式纯数字
            g4.progress_file.write_text(json.dumps(raw4, indent=4), encoding='utf-8')
            g5 = make_reader(td2)   # 重新 load
            ok = g5.progress.get('C:\\books\\old.txt') == 12345
            report('旧格式纯数字条目：load 与守卫都不误杀', ok, str(g5.progress.get('C:\\books\\old.txt')))

            # ---- 11) 自动抢救：半截 json 前半完好 → 救回部分条目 ----
            td3 = Path(tempfile.mkdtemp(prefix='moyu_salvage_'))
            try:
                s = make_reader(td3)
                s.progress = {f'C:\\books\\s{i}.txt': {'version': 2, 'offset': i} for i in range(3)}
                s._atomic_write_json(s.progress_file, s.progress)
                good = s.progress_file.read_text(encoding='utf-8')
                half = good[:good.rfind('}')]   # 砍掉最后一个条目的闭合 → 模拟写一半被杀
                half = half.rstrip().rstrip(',')  # 去尾逗号，让前缀"像"被截断
                # 构造：合法前缀 + 垃圾尾巴（真实截断的形貌）
                s.progress_file.write_text(half + ', "broken": {"ver', encoding='utf-8')
                s2 = make_reader(td3)
                got = {f'C:\\books\\s{i}.txt' for i in range(3)} & set(s2.progress)
                ok = len(got) >= 2   # 至少救回前两本（s2 前缀完整）
                report('自动抢救：半截 json 救回前段条目', ok, str(s2.progress))
                ok2 = bool([p for p in td3.iterdir() if '.corrupt_' in p.name])
                report('自动抢救：原始坏文件隔离保留', ok2)
            finally:
                shutil.rmtree(td3, ignore_errors=True)
        finally:
            shutil.rmtree(td2, ignore_errors=True)
    finally:
        shutil.rmtree(td, ignore_errors=True)

    print()
    print(f'总结: {len(PASS)} 通过, {len(FAIL)} 失败')
    if FAIL:
        print('失败项：', FAIL)
        sys.exit(1)


if __name__ == '__main__':
    main()
