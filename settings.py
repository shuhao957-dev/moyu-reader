"""Settings panel embedded in the reader's existing WebView window."""


def get_settings_html():
    return """
<style>
    body.settings-open #container { visibility: hidden; }
    body.settings-open #controls { display: none; }
    #moyu-settings[hidden] { display: none; }
    #moyu-settings, #moyu-settings * { box-sizing: border-box; }
    #moyu-settings {
        position: fixed;
        inset: 0;
        z-index: 2000;
        overflow: auto;
        padding: 12px;
        color: #333;
        background: #f7f7f8;
        -webkit-app-region: no-drag;
    }
    #moyu-settings .settings-card {
        max-width: 380px;
        margin: 0 auto;
        padding: 14px 16px;
        background: white;
        border: 1px solid #e3e3e6;
        border-radius: 8px;
        box-shadow: 0 4px 14px rgba(0,0,0,0.08);
    }
    #moyu-settings h1 { font-size: 16px; margin: 0 0 8px; }
    #moyu-settings label { display: block; font-weight: normal; font-size: 13px; margin: 8px 0 3px; }
    #moyu-settings .check-row {
        display: flex; align-items: center; gap: 8px;
        font-weight: normal; font-size: 13px; margin: 10px 0 2px; cursor: pointer;
    }
    #moyu-settings .check-row input { width: auto; flex: none; }
    #moyu-settings .check-hint { color: #888; font-size: 11px; margin: 2px 0 0 26px; }
    #moyu-settings .mini-hint { color: #888; font-size: 11px; margin: 2px 0 0; }
    #moyu-settings input {
        width: 100%; padding: 5px 7px; font-size: 13px;
        border: 1px solid #ccc; border-radius: 5px;
        user-select: text;
    }
    #moyu-settings input[type="color"] { padding: 2px; height: 30px; flex: 1; }
    #moyu-settings input[type="range"] { padding: 0; accent-color: #666; }
    #moyu-settings select {
        width: 100%; padding: 5px 7px; font-size: 13px;
        border: 1px solid #ccc; border-radius: 5px; background: white;
    }
    #moyu-settings .presets { display: flex; gap: 6px; margin-top: 5px; }
    #moyu-settings button {
        margin: 0; padding: 5px 9px; font-size: 12px;
        border: 1px solid #ddd; border-radius: 5px; cursor: pointer;
        background: #f3f4f8; color: #333;
    }
    #moyu-settings .presets button { flex: 1; }
    #moyu-settings .inline-row { display: flex; gap: 6px; align-items: center; }
    #moyu-settings .swatch {
        width: 24px; height: 24px; padding: 0; flex: none;
        border-radius: 5px; border: 1px solid #bbb;
    }
    #moyu-settings .opacity-row { display: flex; align-items: center; gap: 8px; }
    #moyu-settings .opacity-row input { flex: 1; }
    #moyu-settings .opacity-val { width: 42px; text-align: right; font-size: 12px; color: #555; flex: none; }
    #moyu-settings .actions { display: flex; gap: 8px; margin-top: 12px; }
    #moyu-settings .actions button { flex: 1; }
    #moyu-settings #settings-save { background: #555b66; border-color: #555b66; color: white; }
    #moyu-settings .hint { margin-top: 8px; color: #888; font-size: 11px; }
    #moyu-settings #settings-error { color: #b42318; margin-top: 8px; font-size: 12px; }
    #moyu-settings details.hotkeys { margin-top: 10px; font-size: 12px; }
    #moyu-settings details.hotkeys summary { cursor: pointer; color: #555; }
    #moyu-settings .hk-row { display: flex; align-items: center; gap: 6px; margin: 6px 0 0; }
    #moyu-settings .hk-row span { flex: 1; font-size: 12px; color: #444; }
    #moyu-settings .hk-row input {
        width: 110px; flex: none; padding: 4px 6px; font-size: 12px;
        text-align: center; cursor: pointer;
    }
    #moyu-settings .hk-row input.armed {
        border-color: #4a7fd4; background: #eef3fc; color: #4a7fd4;
    }
    #moyu-settings .hk-row button { flex: none; padding: 4px 8px; }
    #moyu-settings .hk-reset { margin-top: 8px; }
    #moyu-settings kbd {
        background: #eee; border: 1px solid #ccc; border-radius: 3px;
        padding: 0 4px; font-size: 11px;
    }
</style>
<section id="moyu-settings" hidden aria-label="阅读设置">
    <form class="settings-card" id="settings-form">
        <h1>阅读设置</h1>
        <label for="settings-width">窗口宽度（px）</label>
        <input id="settings-width" type="number" min="150" max="1200" step="1" required>
        <div class="presets">
            <button type="button" onclick="setSetting('width', 200)">窄 · 200</button>
            <button type="button" onclick="setSetting('width', 400)">中 · 400</button>
            <button type="button" onclick="setSetting('width', 600)">宽 · 600</button>
        </div>
        <label for="settings-height">窗口高度（px）</label>
        <input id="settings-height" type="number" min="20" max="600" step="1" required>
        <div class="presets">
            <button type="button" onclick="setSetting('height', 30)">一行 · 30</button>
            <button type="button" onclick="setSetting('height', 60)">两行 · 60</button>
            <button type="button" onclick="setSetting('height', 120)">多行 · 120</button>
        </div>
        <label for="settings-speed">滚动速度</label>
        <input id="settings-speed" type="number" min="10" max="200" step="1" required>
        <label for="settings-page-step">手动翻页步长</label>
        <select id="settings-page-step">
            <option value="1">整页（默认）</option>
            <option value="0.5">半页</option>
            <option value="0.33">约三分之一页</option>
        </select>
        <p class="mini-hint">手动模式下一次按键翻多少：想"细嚼慢咽"就选半页。自动滚动不受影响。</p>
        <label for="settings-font-size">文字字号（px）</label>
        <input id="settings-font-size" type="number" min="10" max="48" step="1" required>
        <div class="presets">
            <button type="button" onclick="setSetting('font-size', 12)">小 · 12</button>
            <button type="button" onclick="setSetting('font-size', 16)">中 · 16</button>
            <button type="button" onclick="setSetting('font-size', 22)">大 · 22</button>
        </div>
        <label for="settings-color">文字颜色</label>
        <div class="inline-row">
            <input id="settings-color" type="color" value="#333333">
            <button type="button" class="swatch" style="background:#333333" title="深灰" onclick="setColor('#333333')"></button>
            <button type="button" class="swatch" style="background:#000000" title="纯黑" onclick="setColor('#000000')"></button>
            <button type="button" class="swatch" style="background:#1a5fb4" title="藏蓝" onclick="setColor('#1a5fb4')"></button>
            <button type="button" class="swatch" style="background:#b33a3a" title="暗红" onclick="setColor('#b33a3a')"></button>
        </div>
        <label for="settings-opacity">文字不透明度（%）</label>
        <div class="opacity-row">
            <input id="settings-opacity" type="range" min="20" max="100" step="5" value="100"
                   oninput="document.getElementById('settings-opacity-val').textContent = this.value + '%'">
            <span class="opacity-val" id="settings-opacity-val">100%</span>
        </div>
        <p class="mini-hint">调低后文字变淡，可透出后面的工作内容。</p>
        <label for="settings-bg-preset">背景</label>
        <div class="inline-row">
            <select id="settings-bg-preset">
                <option value="transparent">透明（默认）</option>
                <option value="#FFFFFF">纯白</option>
                <option value="#C7EDCC">护眼绿</option>
                <option value="#D9D9D9">浅灰</option>
                <option value="custom">自定义…</option>
            </select>
            <input id="settings-bg-custom" type="color" value="#FFFFFF" title="自定义背景色（先在下拉选『自定义…』）">
        </div>
        <p class="mini-hint">Word 风格预设：护眼豆沙绿、页面外浅灰；选"自定义…"后用取色器任选。</p>
        <label class="check-row" for="settings-mouse-sense">
            <input id="settings-mouse-sense" type="checkbox">
            鼠标感应模式
        </label>
        <p class="check-hint">开启后：鼠标离开窗口一段时间后自动隐藏并暂停滚动，点击可穿透到下层窗口；鼠标移回即恢复。Ctrl+H 可随时开关。</p>
        <label for="settings-hide-delay">离开后隐藏延迟（秒，0=立刻）</label>
        <input id="settings-hide-delay" type="number" min="0" max="5" step="0.1" value="0.5">
        <div class="presets">
            <button type="button" onclick="setSetting('hide-delay', 0)">立刻 · 0</button>
            <button type="button" onclick="setSetting('hide-delay', 0.5)">默认 · 0.5</button>
            <button type="button" onclick="setSetting('hide-delay', 2)">宽松 · 2</button>
        </div>
        <p class="mini-hint">环境越"水深火热"调越小，老板路过鼠标一走开就瞬隐。</p>
        <label for="settings-auto-close">闲置自动关闭（分钟，0=不自动关闭）</label>
        <input id="settings-auto-close" type="number" min="0" max="1440" step="1" value="0" required>
        <div class="presets">
            <button type="button" onclick="setSetting('auto-close', 0)">不关闭 · 0</button>
            <button type="button" onclick="setSetting('auto-close', 30)">半小时 · 30</button>
            <button type="button" onclick="setSetting('auto-close', 60)">一小时 · 60</button>
        </div>
        <p class="mini-hint">无翻页、鼠标也不在窗口上持续这么久后，自动保存进度并退出——下班忘关的保险丝。翻页或鼠标回到窗口会重置计时。</p>
        <label class="check-row" for="settings-progress-bar">
            <input id="settings-progress-bar" type="checkbox">
            显示底部进度条
        </label>
        <p class="check-hint">底部 3px 半透明细条，显示当前阅读位置，点击条上任意位置可跳转。</p>
        <label for="settings-jump-pct">跳转到（全书百分比）</label>
        <div class="inline-row">
            <input id="settings-jump-pct" type="number" min="0" max="100" step="1" placeholder="0 – 100">
            <button type="button" id="settings-jump-btn" onclick="doPercentJump()">跳转</button>
        </div>
        <p class="mini-hint">百分比按全书高度估算，配合底部进度条使用更直观。</p>
        <details class="hotkeys" id="hotkey-editor">
            <summary>快捷键自定义（点开修改）</summary>
            <div id="hk-grid"></div>
            <p class="mini-hint" id="hk-hint">点「改」后按下新组合；Esc 取消。窗口内快捷键任意组合均可；全局热键需含 Ctrl 或 Alt（防误触）。</p>
            <p class="mini-hint">固定键（不可改）：<kbd>空格</kbd>/<kbd>Enter</kbd> 翻页·暂停 · <kbd>任意字母</kbd>/<kbd>方向键</kbd> 手动翻页 · <kbd>Esc</kbd> 关面板/退出。改完全局热键请记住新组合——隐身时靠它召回。</p>
            <button type="button" class="hk-reset" onclick="hkResetDefaults()">全部恢复默认</button>
        </details>
        <p class="mini-hint" id="settings-record-info">阅读记录：— 本书</p>
        <p id="settings-error" role="alert"></p>
        <div class="actions">
            <button type="button" id="settings-cancel" onclick="closeSettings()">取消</button>
            <button type="submit" id="settings-save">保存并返回</button>
        </div>
        <p class="hint">保存后立即生效。Esc 或点击空白处返回阅读，Ctrl+H 切换鼠标感应模式。</p>
    </form>
</section>
<script>
    let settingsOpen = false;
    let settingsBusy = false;
    let settingsWasPaused = false;

    // Keep pywebview's easy-drag handler from moving the window while editing.
    document.getElementById('moyu-settings').addEventListener('mousedown', (event) => {
        event.stopPropagation();
    });
    // Escape hatch: clicking the blank area around the card closes settings.
    document.getElementById('moyu-settings').addEventListener('click', (event) => {
        if (event.target === document.getElementById('moyu-settings')) closeSettings();
    });

    function setSetting(name, value) {
        document.getElementById('settings-' + name).value = value;
    }

    function setColor(color) {
        document.getElementById('settings-color').value = color;
    }

    // --- v3.2.6 自定义快捷键：捕获输入 + 暂存修改（保存时随表单提交） ---
    const HK_FIELDS = [
        ['global_show', '召唤/隐藏窗口（全局）'],
        ['global_quit', '保存并退出（全局）'],
        ['search', '搜索全书'],
        ['toc', '打开目录'],
        ['settings', '打开设置'],
        ['sense', '鼠标感应开关'],
        ['panel', '隐藏按键面板'],
        ['mode', '自动/手动切换']
    ];
    const HK_DEFAULTS = {
        global_show: 'ctrl+alt+m', global_quit: 'ctrl+alt+q', search: 'ctrl+f',
        toc: 'ctrl+t', settings: 'ctrl+,', sense: 'ctrl+h', panel: 'ctrl+b', mode: 'm'
    };
    let hkCurrent = {};      // 打开面板时的已保存值
    let hkPending = {};      // 本轮修改（保存提交；取消丢弃）
    let hkArmedField = null; // 正在捕获输入的字段
    let hkGlobalsSuspended = false;  // 捕获全局键期间后端热键已挂起

    function hkVal(f) {
        return (f in hkPending) ? hkPending[f]
             : (hkCurrent[f] || HK_DEFAULTS[f]);
    }

    function hkRender() {
        const grid = document.getElementById('hk-grid');
        grid.innerHTML = '';
        HK_FIELDS.forEach(pair => {
            const f = pair[0], label = pair[1];
            const row = document.createElement('div');
            row.className = 'hk-row';
            const name = document.createElement('span');
            name.textContent = label;
            const inp = document.createElement('input');
            inp.id = 'hk-input-' + f;
            inp.readOnly = true;
            inp.value = hkVal(f);
            inp.title = '点右侧「改」后按下新组合';
            inp.addEventListener('keydown', ev => hkOnKey(ev, f));
            inp.addEventListener('blur', () => { if (hkArmedField === f) hkDisarm(); });
            const btn = document.createElement('button');
            btn.type = 'button';
            btn.textContent = '改';
            btn.addEventListener('click', () => hkArm(f));
            row.append(name, inp, btn);
            grid.append(row);
        });
    }

    function hkArm(f) {
        hkDisarm();
        hkArmedField = f;
        const inp = document.getElementById('hk-input-' + f);
        inp.value = '';
        inp.placeholder = '按下新组合…';
        inp.classList.add('armed');
        // 捕获全局键前挂起后端热键：防"想输入旧退出组合、旧键当场把程序退了"
        if (f.indexOf('global_') === 0) {
            pywebview.api.hotkey_capture_begin().then(() => {
                hkGlobalsSuspended = true;
            }).catch(() => {});
        }
        inp.focus();
    }

    async function hkDisarm() {
        const f = hkArmedField;
        if (!f) return;
        hkArmedField = null;
        const inp = document.getElementById('hk-input-' + f);
        if (inp) {
            inp.value = hkVal(f);
            inp.placeholder = '';
            inp.classList.remove('armed');
        }
        if (hkGlobalsSuspended) {
            hkGlobalsSuspended = false;
            try { await pywebview.api.hotkey_capture_end(); } catch (e) {}
        }
    }

    function hkOnKey(ev, f) {
        if (hkArmedField !== f) return;   // 未在捕获状态：放行（Esc 等交给主处理）
        ev.preventDefault();
        ev.stopPropagation();            // 捕获期间别让阅读器翻页/开面板
        if (ev.key === 'Escape') { hkDisarm(); return; }
        const combo = window.moyuComboFromEvent(ev);
        if (!combo) return;               // 纯修饰键 / 不可用键：继续等
        const mods = combo.split('+').slice(0, -1);
        if (f.indexOf('global_') === 0
                && mods.indexOf('ctrl') < 0 && mods.indexOf('alt') < 0 && mods.indexOf('win') < 0) {
            document.getElementById('hk-hint').textContent =
                '全局热键需含 Ctrl 或 Alt（单键/纯 Shift 太易误触）——请重按';
            return;
        }
        hkPending[f] = combo;
        document.getElementById('hk-hint').textContent =
            '已记录「' + combo.toUpperCase() + '」，保存后生效。继续点「改」可改其他的。';
        hkDisarm();
    }

    function hkResetDefaults() {
        hkPending = Object.assign({}, HK_DEFAULTS);
        hkRender();
        document.getElementById('hk-hint').textContent =
            '已重置为默认组合，保存后生效（不保存则维持原样）。';
    }

    async function openSettings() {
        if (settingsOpen || settingsBusy) return;
        // 先关掉搜索条/目录（各自恢复暂停与窗口状态），避免两套记账打架；
        // closeToc 涉及窗口恢复必须 await 完，否则撑窗尺寸互相踩
        if (typeof closeSearch === 'function') closeSearch();
        if (typeof closeToc === 'function') { try { await closeToc(); } catch (e) {} }
        settingsBusy = true;
        settingsOpen = true;
        settingsWasPaused = isPaused;
        if (!isPaused) togglePause();
        try {
            const config = await pywebview.api.open_settings();
            setSetting('width', config.window.width);
            setSetting('height', config.window.height);
            setSetting('speed', scrollSpeed);
            setSetting('font-size', config.font_size || 14);
            document.getElementById('settings-color').value = config.text_color || '#333333';
            document.getElementById('settings-opacity').value = config.text_opacity || 100;
            document.getElementById('settings-opacity-val').textContent = (config.text_opacity || 100) + '%';
            document.getElementById('settings-mouse-sense').checked = !!config.mouse_sense;
            setSetting('hide-delay', config.hide_delay != null ? config.hide_delay : 0.5);
            setSetting('page-step', String(config.page_step != null ? config.page_step : 1));
            setSetting('auto-close', config.auto_close_minutes != null ? config.auto_close_minutes : 0);
            document.getElementById('settings-progress-bar').checked = !!config.progress_bar;
            // 背景色回填：预设值直选中；历史自定义色选中"自定义…"并带进取色器
            {
                const bg = (config.bg_color || 'transparent').toLowerCase();
                const sel = document.getElementById('settings-bg-preset');
                const has = Array.from(sel.options).some(o => o.value === bg);
                sel.value = has ? bg : 'custom';
                if (/^#[0-9a-f]{6}$/.test(bg)) {
                    document.getElementById('settings-bg-custom').value = bg;
                }
            }
            document.getElementById('settings-record-info').textContent =
                '阅读记录：' + (config.progress_count != null ? config.progress_count : '—') + ' 本书' +
                (config.progress_count === 0 ? '（还没看过书）' : '');
            // v3.2.6：快捷键编辑器——回填当前值，清空本轮暂存
            hkCurrent = Object.assign({}, config.hotkeys || {});
            hkPending = {};
            hkRender();
            document.getElementById('settings-error').textContent = '';
            document.body.classList.add('settings-open');
            document.getElementById('moyu-settings').hidden = false;
            document.getElementById('settings-width').focus();
        } catch (error) {
            settingsOpen = false;
            if (!settingsWasPaused && isPaused) togglePause();
            alert('打开设置失败：' + error);
        } finally {
            settingsBusy = false;
        }
    }

    async function finishSettings() {
        await hkDisarm();   // v3.2.6：还在捕获输入时关面板 → 恢复后端全局热键
        await pywebview.api.close_settings();
        document.getElementById('moyu-settings').hidden = true;
        document.body.classList.remove('settings-open');
        settingsOpen = false;
        if (!isAutoMode && content) {
            // 字号可能已改（行高变了），页首重新对齐行边界。
            // v2.1.7 分页重写删掉了 updatePageInfo，这里的旧调用其实是潜伏的
            // ReferenceError，一直靠外层 catch 吞掉才没露馅——现在改为显式对齐
            currentPosition = lineFloor(currentPosition);
            updatePagePosition();
            updateProgressBar();
        }
        if (!settingsWasPaused && isPaused) togglePause();
    }

    // 百分比跳转：关面板 → 回到阅读窗 → 跳（jumpToPercent 由主脚本提供）
    async function doPercentJump() {
        if (settingsBusy) return;
        if (!content) {
            document.getElementById('settings-error').textContent = '还没有打开电子书，跳不了。';
            return;
        }
        const raw = document.getElementById('settings-jump-pct').value;
        const v = Number(raw);
        if (raw === '' || !(v >= 0 && v <= 100)) {
            document.getElementById('settings-error').textContent = '百分比须为 0–100。';
            document.getElementById('settings-jump-pct').focus();
            return;
        }
        document.getElementById('settings-error').textContent = '';
        await closeSettings();
        jumpToPercent(v);
    }
    // 输入框里按回车 = 跳转（拦截隐式表单提交，防误触"保存并返回"）
    document.getElementById('settings-jump-pct').addEventListener('keydown', (event) => {
        if (event.key === 'Enter') {
            event.preventDefault();
            doPercentJump();
        }
    });

    async function closeSettings() {
        if (!settingsOpen || settingsBusy) return;
        settingsBusy = true;
        try {
            await finishSettings();
        } catch (error) {
            document.getElementById('settings-error').textContent = '返回阅读失败：' + error;
        } finally {
            settingsBusy = false;
        }
    }

    document.getElementById('settings-form').addEventListener('submit', async (event) => {
        event.preventDefault();
        if (settingsBusy) return;
        settingsBusy = true;
        try {
            const result = await pywebview.api.apply_settings(
                Number(document.getElementById('settings-width').value),
                Number(document.getElementById('settings-height').value),
                Number(document.getElementById('settings-speed').value),
                document.getElementById('settings-mouse-sense').checked,
                Number(document.getElementById('settings-font-size').value),
                document.getElementById('settings-color').value,
                Number(document.getElementById('settings-opacity').value),
                document.getElementById('settings-progress-bar').checked,
                Number(document.getElementById('settings-hide-delay').value),
                (() => {
                    const sel = document.getElementById('settings-bg-preset').value;
                    return sel === 'custom'
                        ? document.getElementById('settings-bg-custom').value
                        : sel;
                })(),
                Number(document.getElementById('settings-page-step').value),
                Number(document.getElementById('settings-auto-close').value),
                (() => {
                    // v3.2.6：快捷键暂存（含未改动字段，后端做合并与校验）
                    const hk = {};
                    HK_FIELDS.forEach(pair => { hk[pair[0]] = hkVal(pair[0]); });
                    return hk;
                })()
            );
            if (!result.success) {
                document.getElementById('settings-error').textContent = result.message;
                return;
            }
            hkCurrent = Object.assign({}, result.config.hotkeys || {});
            hkPending = {};
            changeSpeed(result.config.speed);
            setProgressBarVisible(!!result.config.progress_bar);
            await finishSettings();
        } catch (error) {
            document.getElementById('settings-error').textContent = '保存失败：' + error;
        } finally {
            settingsBusy = false;
        }
    });

    window.addEventListener('pywebviewready', async () => {
        const config = await pywebview.api.get_config();
        changeSpeed(config.speed);
        applyFontStyle(config.font_size || 14, config.text_color || '#333333', config.text_opacity || 100);
        applyBgColor(config.bg_color || 'transparent');
        applyPageStep(config.page_step || 1);
        setProgressBarVisible(!!config.progress_bar);
        // v3.2.6：启动即套用自定义快捷键（主脚本的 moyuKeys）
        if (typeof applyKeys === 'function') applyKeys(config.hotkeys || {});
    });
</script>
    """
