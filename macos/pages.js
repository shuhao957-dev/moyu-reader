// Manual pages store UTF-16 offsets, so rewrapping never loses the reading position.
window.bookPages = (() => {
    const view = document.getElementById('text-display');
    const text = document.getElementById('text-content');
    const progress = document.createElement('span');
    progress.id = 'reading-progress';
    progress.setAttribute('aria-label', '阅读进度');
    view.after(progress);
    text.textContent = '点击这里打开 TXT 或 EPUB';
    view.onclick = () => currentFilePath ? togglePause() : openFile();

    const probe = text.cloneNode(false);
    probe.removeAttribute('id');
    probe.setAttribute('aria-hidden', 'true');
    probe.className = 'page-measure';
    view.append(probe);

    const graphemes = new Intl.Segmenter(undefined, {granularity: 'grapheme'});
    // Include closing quotes and brackets with the sentence that owns them.
    const endings = /(?:[。！？!?…]+|\.(?=\s|$)|\n)[”’」』】）》"'）)\]]*[ \t\n]*/gu;
    let start = 0, end = 0;
    let previous = [], following = [];
    let layout = '';

    function fits(sample) {
        probe.textContent = sample;
        return probe.getBoundingClientRect().height <= view.clientHeight + 0.01;
    }

    function boundary(anchor, backwards) {
        const available = backwards ? anchor : content.length - anchor;
        if (!available) return anchor;
        const sample = count => backwards ? content.slice(anchor - count, anchor)
                                          : content.slice(anchor, anchor + count);
        let low = 0, high = Math.min(128, available);
        while (fits(sample(high))) {
            low = high;
            if (high === available) return backwards ? 0 : content.length;
            high = Math.min(available, high * 2);
        }
        while (high - low > 1) {
            const mid = Math.floor((low + high) / 2);
            if (fits(sample(mid))) low = mid;
            else high = mid;
        }
        // Segment a local window with context on both sides of the tentative break.
        const cut = backwards ? anchor - low : anchor + low;
        const left = Math.max(0, cut - 128), right = Math.min(content.length, cut + 128);
        const part = graphemes.segment(content.slice(left, right)).containing(cut - left);
        let edge = cut;
        if (part && part.index + left < cut) {
            edge = left + part.index + (backwards ? part.segment.length : 0);
        }
        const from = backwards ? edge : anchor, to = backwards ? anchor : edge;
        // Look beyond the candidate so a decimal point or half a closing quote
        // sequence at the right edge does not become a false sentence ending.
        const fragment = content.slice(from, Math.min(content.length, to + 16));
        let preferred = null;
        for (const match of fragment.matchAll(endings)) {
            const pos = from + match.index + match[0].length;
            if (pos > to) break;
            if (backwards && pos === anchor) break;
            preferred = pos;
            if (backwards) break;
        }
        if (preferred !== null) return preferred;
        // A sentence longer than a page continues on the following page.
        if (edge > 0 && edge < content.length && /[a-z0-9]/i.test(content[edge - 1]) &&
            /[a-z0-9]/i.test(content[edge])) {
            const words = content.slice(from, to);
            const space = backwards ? words.search(/\s/u) : words.search(/\s(?=\S*$)/u);
            if (space >= 0 && from + space + 1 < to) edge = from + space + 1;
        }
        return edge;
    }

    function showProgress() {
        let fraction = 0;
        if (content.length) {
            if (isAutoMode) {
                const bottom = Math.max(0, currentPosition) + view.clientHeight;
                fraction = bottom >= text.offsetHeight ? 1 : offsetAtPixel(bottom) / content.length;
            } else {
                fraction = end / content.length;
            }
        }
        const percent = fraction >= 1 ? 100 : Math.min(99.99, fraction * 100);
        const label = currentFilePath ? percent.toFixed(2) + '%' : '';
        if (progress.textContent !== label) progress.textContent = label;
    }

    setInterval(() => {
        if (isAutoMode && !isPaused && content && !settingsOpen) showProgress();
    }, 400);

    function render(limit) {
        end = limit ?? boundary(start, false);
        text.style.transform = 'none';
        text.textContent = content.slice(start, end);
        probe.textContent = '';
        showProgress();
    }

    function reflow(force = false) {
        if (isAutoMode || !content || settingsOpen) return;
        const key = [view.clientWidth, view.clientHeight, getComputedStyle(text).font].join('/');
        if (!force && layout === key) return;
        layout = key;
        previous = [];
        following = [];
        render();
    }

    function turn(down) {
        reflow();
        if (down && end > start && end < content.length) {
            previous.push(start);
            start = end;
            render(following.pop());
        } else if (!down && start > 0) {
            following.push(end);
            const old = start;
            start = previous.pop() ?? boundary(start, true);
            render(old);
        }
    }

    function offsetAtPixel(y) {
        const node = text.firstChild;
        if (!node || y <= 0) return 0;
        const top = text.getBoundingClientRect().top;
        const range = document.createRange();
        let lo = 0, hi = content.length - 1;
        while (lo < hi) {
            const mid = Math.floor((lo + hi) / 2);
            range.setStart(node, mid);
            range.setEnd(node, mid + 1);
            if (range.getBoundingClientRect().bottom - top <= y) lo = mid + 1;
            else hi = mid;
        }
        return lo;
    }

    function enter(offset) {
        if (!content) return;
        start = Number.isInteger(offset) ? Math.max(0, Math.min(content.length - 1, offset))
                                         : offsetAtPixel(currentPosition);
        reflow(true);
    }

    function leave() {
        if (!content) return;
        text.textContent = content;
        const range = document.createRange();
        range.setStart(text.firstChild, start);
        range.setEnd(text.firstChild, Math.min(content.length, start + 1));
        currentPosition = Math.max(0, range.getBoundingClientRect().bottom -
            text.getBoundingClientRect().top - parseFloat(getComputedStyle(text).lineHeight));
        text.style.transform = 'translateY(-' + currentPosition + 'px)';
        showProgress();
    }

    return {enter, leave, turn, reflow, showProgress, get offset() { return start; }};
})();
