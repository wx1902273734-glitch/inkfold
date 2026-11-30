enum PreviewSelectionScript {
    static let name = "inkfoldSelection"
    static let source = #"""
    (() => {
        const revision = document.querySelector('meta[name="inkfold-selection-revision"]')?.content;
        if (!revision) return;
        const handler = window.webkit.messageHandlers.inkfoldSelection;
        const selector = '[data-source-start]';
        const toolbar = document.createElement('div');
        toolbar.id = 'inkfold-selection-toolbar';
        toolbar.hidden = true;
        toolbar.setAttribute('role', 'toolbar');
        toolbar.setAttribute('aria-label', '选区格式');
        const style = document.createElement('style');
        style.textContent = `
            #inkfold-selection-toolbar {
                position: fixed; z-index: 20; display: flex; padding: 3px; gap: 1px;
                align-items: center; border-radius: 10px; color: #474f4a; background: #fbfbf9f5;
                box-shadow: 0 0 0 .5px #00000024, 0 8px 24px #1e2a2424, 0 1px 3px #0000000f;
                -webkit-backdrop-filter: blur(20px); font: 13px -apple-system, sans-serif; user-select: none;
            }
            #inkfold-selection-toolbar[hidden] { display: none; }
            #inkfold-selection-toolbar button {
                display: grid; place-items: center; flex: none; width: 30px; height: 28px; padding: 0;
                border: 0; border-radius: 7px; background: transparent; color: inherit;
            }
            #inkfold-selection-toolbar button:enabled:hover { background: #00000013; }
            #inkfold-selection-toolbar button:enabled:active { background: #00000024; }
            #inkfold-selection-toolbar button[aria-pressed="true"] { background: #40877024; color: #306659; }
            #inkfold-selection-toolbar button:disabled { opacity: .3; }
            #inkfold-selection-toolbar svg { width: 16px; height: 16px; fill: none; stroke: currentColor;
                stroke-width: 1.55; stroke-linecap: round; stroke-linejoin: round; }
            #inkfold-selection-toolbar .separator { width: 1px; height: 16px; margin: 0 3px; background: #0000001c; }
            #inkfold-selection-toolbar.dark { background: #2c2f2bf5; color: #c9d4cc;
                box-shadow: 0 0 0 .5px #ffffff24, 0 8px 24px #00000066; }
            #inkfold-selection-toolbar.dark button:enabled:hover { background: #ffffff1f; }
            #inkfold-selection-toolbar.dark button:enabled:active { background: #ffffff33; }
            #inkfold-selection-toolbar.dark button[aria-pressed="true"] { background: #40877052; color: #a3d9c7; }
            #inkfold-selection-toolbar.dark .separator { background: #ffffff24; }
        `;
        document.head.append(style);
        document.body.append(toolbar);
        // Follow the rendered page theme rather than the system appearance.
        toolbar.classList.toggle('dark', getComputedStyle(document.documentElement).colorScheme.includes('dark'));

        const icons = [
            ['bold', '加粗', 'M7 5h5.5a3.5 3.5 0 0 1 0 7H7zm0 7h6.5a3.5 3.5 0 0 1 0 7H7z'],
            ['italic', '斜体', 'M11 5h7M6 19h7m2-14L9 19'],
            ['strike', '删除线', 'M7.5 8c0-1.7 1.8-3 4.5-3 2.4 0 4.2 1.1 4.2 2.8M7.5 16c.4 1.9 2.5 3 5 3 2.8 0 4.4-1.2 4.4-3.2M4 12h16'],
            ['code', '行内代码', 'm8.5 7-5 5 5 5m7-10 5 5-5 5M13.5 6l-3 12'],
            ['unordered', '无序列表', 'M9 6.3h11M9 12h11M9 17.7h11M4 6.3h1M4 12h1M4 17.7h1'],
            ['ordered', '有序列表', 'M11 7h9m-9 10h9m-16-11 2-1v5m-2 5c0-2 4-2 4 0 0 1-4 4-4 4h4']
        ];
        // Paint the selection with a highlight so the colour stays on the glyphs; native multi-line
        // selection fills line-end gaps out to the window edge.
        const paint = window.CSS?.highlights && window.Highlight ? CSS.highlights : null;
        if (paint) document.documentElement.classList.add('inkfold-highlight');
        let current = null;
        let scheduled = false;
        let dragging = false;
        for (const [key, label, path] of icons) {
            if (key === 'unordered') {
                const separator = document.createElement('span');
                separator.className = 'separator';
                toolbar.append(separator);
            }
            const button = document.createElement('button');
            button.type = 'button';
            button.dataset.action = key;
            button.title = label;
            button.setAttribute('aria-label', label);
            button.innerHTML = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="' + path + '"/></svg>';
            button.addEventListener('mousedown', event => event.preventDefault());
            button.addEventListener('click', () => {
                if (current) handler.postMessage({ revision, action: key, selection: current });
            });
            toolbar.append(button);
        }

        function parentElement(node) {
            return node.nodeType === Node.ELEMENT_NODE ? node : node.parentElement;
        }
        function sourceRun(span) {
            const node = span.firstChild;
            if (node?.nodeType !== Node.TEXT_NODE || node.length !== Number(span.dataset.sourceLength)) return null;
            return { node, start: Number(span.dataset.sourceStart), length: node.length, mark: span.dataset.mark || '' };
        }
        function mapRange(range) {
            const block = parentElement(range.startContainer)?.closest('[data-source-block]');
            if (!block || block !== parentElement(range.endContainer)?.closest('[data-source-block]')) return null;
            const pieces = [];
            for (const span of block.querySelectorAll(selector)) {
                if (!range.intersectsNode(span)) continue;
                const run = sourceRun(span);
                if (!run) return null;
                const start = range.startContainer === run.node ? range.startOffset : 0;
                const end = range.endContainer === run.node ? range.endOffset : run.length;
                if (end > start) pieces.push({ run, start: run.start + start, end: run.start + end });
            }
            if (!pieces.length) return null;
            const first = pieces[0], last = pieces[pieces.length - 1];
            return {
                start: first.start, end: last.end,
                runStart: first === last ? first.run.start : -1,
                runLength: first === last ? first.run.length : 0,
                mark: first === last ? first.run.mark : '',
                listEditable: block.dataset.listEditable === 'true',
                listKind: block.tagName === 'LI' ? block.parentElement.tagName : ''
            };
        }
        function position(range) {
            const rects = [...range.getClientRects()].filter(rect => rect.width > 0);
            const last = rects.at(-1);
            toolbar.hidden = !last || last.bottom < 0 || last.top > innerHeight;
            if (toolbar.hidden) return;
            const width = toolbar.offsetWidth, height = toolbar.offsetHeight;
            const x = Math.max(8, Math.min(innerWidth - width - 8, (last.left + last.right - width) / 2));
            const y = last.bottom + height + 14 <= innerHeight
                ? last.bottom + 7 : Math.max(6, rects[0].top - height - 7);
            toolbar.style.left = x + 'px'; toolbar.style.top = y + 'px';
        }
        function refresh() {
            const selection = getSelection();
            const range = selection && !selection.isCollapsed ? selection.getRangeAt(0) : null;
            if (paint) {
                if (range) paint.set('inkfold-selection', new Highlight(range.cloneRange()));
                else paint.delete('inkfold-selection');
            }
            const next = range ? mapRange(range) : null;
            if (JSON.stringify(current) !== JSON.stringify(next)) {
                current = next;
                handler.postMessage({ revision, selection: current });
            }
            if (!next || !range || dragging) { toolbar.hidden = true; return; }
            for (const button of toolbar.querySelectorAll('button')) {
                const action = button.dataset.action;
                const list = action === 'ordered' || action === 'unordered';
                const fullRun = next.start === next.runStart && next.end === next.runStart + next.runLength;
                const delimiter = { bold: '*', italic: '*', strike: '~', code: '`' }[action];
                button.disabled = list ? !next.listEditable : next.runStart < 0 ||
                    (next.mark ? next.mark !== action || !fullRun : range.toString().includes(delimiter));
                button.setAttribute('aria-pressed', String(list
                    ? next.listKind === (action === 'ordered' ? 'OL' : 'UL') : next.mark === action));
            }
            position(range);
        }
        function schedule() {
            if (scheduled) return;
            scheduled = true;
            queueMicrotask(() => { scheduled = false; refresh(); });
        }
        document.addEventListener('selectionchange', schedule);
        document.addEventListener('pointerdown', event => {
            if (event.button === 0 && !toolbar.contains(event.target)) { dragging = true; toolbar.hidden = true; }
        });
        // Triple click selects the block's own text. WebKit's paragraph selection also takes the
        // trailing line break, which paints into the margin and crosses into the next block.
        document.addEventListener('mousedown', event => {
            if (event.button !== 0 || event.detail !== 3 || toolbar.contains(event.target)) return;
            const block = event.target.closest('[data-source-block], p, li, h1, h2, h3, h4, h5, h6, blockquote, th, td, pre');
            if (!block) return;
            const edges = textEdges(block);
            if (!edges) return;
            event.preventDefault();
            const range = document.createRange();
            range.setStart(edges.first, edges.start);
            range.setEnd(edges.last, edges.end);
            const selection = getSelection();
            selection.removeAllRanges(); selection.addRange(range);
            dragging = false; schedule();
        });
        // A drag that overshoots past the end of a block (or starts before it) only picks up
        // line breaks from the neighbour; pull those edges back so the block stays editable.
        function textEdges(block) {
            const walker = document.createTreeWalker(block, NodeFilter.SHOW_TEXT,
                { acceptNode: node => node.data.trim() ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_SKIP });
            const first = walker.nextNode();
            if (!first) return null;
            let last = first;
            for (let node = walker.nextNode(); node; node = walker.nextNode()) last = node;
            return { first, start: first.data.length - first.data.trimStart().length, last, end: last.data.trimEnd().length };
        }
        function trimOvershoot() {
            const selection = getSelection();
            if (!selection || selection.isCollapsed || !selection.rangeCount) return;
            const range = selection.getRangeAt(0);
            const startBlock = parentElement(range.startContainer)?.closest('[data-source-block]');
            const endBlock = parentElement(range.endContainer)?.closest('[data-source-block]');
            if (startBlock && startBlock === endBlock) return;
            const next = range.cloneRange();
            const gap = document.createRange();
            if (startBlock && startBlock.contains(range.startContainer)) {
                gap.setStartAfter(startBlock); gap.setEnd(range.endContainer, range.endOffset);
                const edges = textEdges(startBlock);
                if (!edges || gap.toString().trim()) return;
                next.setEnd(edges.last, edges.end);
            } else if (endBlock) {
                gap.setStart(range.startContainer, range.startOffset); gap.setEndBefore(endBlock);
                const edges = textEdges(endBlock);
                if (!edges || gap.toString().trim()) return;
                next.setStart(edges.first, edges.start);
            } else return;
            if (next.collapsed) return;
            selection.removeAllRanges(); selection.addRange(next);
        }
        window.addEventListener('pointerup', () => { dragging = false; trimOvershoot(); schedule(); });
        window.addEventListener('pointercancel', () => { dragging = false; schedule(); });
        window.addEventListener('scroll', schedule, { passive: true });
        window.addEventListener('resize', schedule);
        document.addEventListener('keydown', event => {
            if (event.key === 'Escape' && current) { getSelection().removeAllRanges(); schedule(); }
        });
        document.addEventListener('dblclick', event => {
            const block = event.target.closest('[data-source-block]');
            if (!block || event.button !== 0) return;
            const probe = document.createRange();
            const glyphs = [];
            const segmenter = new Intl.Segmenter('zh', { granularity: 'grapheme' });
            for (const span of block.querySelectorAll(selector)) {
                const run = sourceRun(span);
                if (!run) return;
                for (const { index, segment } of segmenter.segment(run.node.data)) {
                    const end = index + segment.length;
                    probe.setStart(run.node, index); probe.setEnd(run.node, end);
                    const rect = probe.getClientRects()[0];
                    if (rect?.width) glyphs.push({ node: run.node, start: index, end, y: rect.top + rect.height / 2 });
                }
            }
            if (!glyphs.length) return;
            const nearest = glyphs.reduce((best, next) =>
                Math.abs(next.y - event.clientY) < Math.abs(best.y - event.clientY) ? next : best);
            const tolerance = parseFloat(getComputedStyle(block).lineHeight) * .4;
            const line = glyphs.filter(glyph => Math.abs(glyph.y - nearest.y) < tolerance);
            if (!line.length) return;
            event.preventDefault();
            const first = line[0], last = line.at(-1);
            probe.setStart(first.node, first.start); probe.setEnd(last.node, last.end);
            const selection = getSelection();
            selection.removeAllRanges(); selection.addRange(probe); schedule();
        });
        window.inkfoldRestoreSelection = (start, end) => {
            const runs = [...document.querySelectorAll(selector)].map(sourceRun).filter(Boolean);
            const first = runs.find(run => run.start <= start && start < run.start + run.length);
            const last = runs.find(run => run.start < end && end <= run.start + run.length);
            if (!first || !last) return;
            const range = document.createRange();
            range.setStart(first.node, start - first.start); range.setEnd(last.node, end - last.start);
            const selection = getSelection();
            selection.removeAllRanges(); selection.addRange(range); schedule();
        };
    })();
    """#
}
