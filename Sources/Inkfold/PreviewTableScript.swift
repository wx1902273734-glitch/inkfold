enum PreviewTableScript {
    static let source = #"""
    (() => {
        const revision = document.querySelector('meta[name="inkfold-selection-revision"]')?.content;
        if (!revision) return;
        const handler = window.webkit.messageHandlers.inkfoldSelection;
        const style = document.createElement('style');
        style.textContent = `
            [data-table-key] { padding-right: 7px; }
            [data-table-key] th { position: relative; }
            .inkfold-table-grip {
                position: absolute; inset: 0 -6px 0 auto; z-index: 1; width: 12px;
                background: none; border: 0; padding: 0; cursor: col-resize;
                touch-action: none; user-select: none; color: var(--inkfold-grip, #688078);
            }
            .inkfold-table-grip[data-edge] { cursor: ew-resize; }
            .inkfold-table-grip::before {
                content: ""; position: absolute; inset: 0 5px; border-radius: 2px;
                background: currentColor; opacity: 0;
            }
            .inkfold-table-grip::after {
                content: ""; position: absolute; left: 4px; top: calc(50% - 5px);
                width: 4px; height: 10px; border-radius: 2px; background: currentColor; opacity: .72;
            }
            .inkfold-table-grip[data-edge]::after { left: 3px; width: 6px; }
            .inkfold-table-grip:hover, .inkfold-table-grip:focus-visible, .inkfold-table-grip[data-dragging] {
                color: var(--inkfold-grip-active, #306758);
            }
            .inkfold-table-grip:hover::before, .inkfold-table-grip:focus-visible::before,
            .inkfold-table-grip[data-dragging]::before { opacity: 1; }
            .inkfold-table-tools { position: relative; height: 0; z-index: 2; }
            .inkfold-table-tools[hidden] { display: none; }
            .inkfold-table-tools button { position: absolute; top: 0; right: 7px; border: 0; border-radius: 4px; padding: 3px 6px;
                background: transparent; color: var(--inkfold-grip-active, #306758); font: 11px -apple-system, sans-serif; }
            .inkfold-table-tools button:hover { background: #30675816; }
            @media (prefers-color-scheme: dark) {
                :root { --inkfold-grip: #a5bbb2; --inkfold-grip-active: #a0d9c6; }
            }
        `;
        document.head.append(style);

        const tables = new Map();
        let drag;

        function paint(entry, layout) {
            entry.layout = layout;
            if (layout) {
                if (!entry.group) {
                    entry.group = document.createElement('colgroup');
                    for (const _ of layout.columns) entry.group.append(document.createElement('col'));
                    entry.table.prepend(entry.group);
                }
                layout.columns.forEach((width, index) => { entry.group.children[index].style.width = width + '%'; });
                entry.table.setAttribute('data-custom-width', '');
                entry.table.style.width = layout.width + '%';
                entry.table.style.minWidth = 5600 / Math.min(...layout.columns) + 'px';
            } else {
                entry.group?.remove();
                entry.group = null;
                entry.table.removeAttribute('data-custom-width');
                entry.table.style.removeProperty('width');
                entry.table.style.removeProperty('min-width');
            }
            entry.tools.hidden = !layout;
            entry.handles.forEach((handle, index) => {
                const width = handle.hasAttribute('data-edge') ? layout?.width : layout?.columns[index];
                handle.title = handle.getAttribute('aria-label') + (width ? ' · ' + Math.round(width) + '%' : '');
            });
        }
        function measure(entry) {
            const viewport = parseFloat(getComputedStyle(entry.viewport).width) - 7;
            const width = entry.table.getBoundingClientRect().width;
            if (viewport <= 0 || width <= 0) return null;
            const cells = entry.headers.map(cell => cell.getBoundingClientRect().width);
            const sum = cells.reduce((acc, value) => acc + value, 0);
            if (sum <= 0 || cells.some(value => value <= 0)) return null;
            return {
                viewport, width,
                layout: { width: 100 * width / viewport, columns: cells.map(value => 100 * value / sum) }
            };
        }
        function resize(base, index, delta) {
            const old = base.layout;
            if (delta === 0) return null;
            if (index === old.columns.length - 1) {
                const minimum = Math.min(old.width, 560000 / Math.min(...old.columns) / base.viewport);
                const maximum = Math.min(4000, Math.max(old.width, 240));
                const width = Math.min(maximum, Math.max(minimum, old.width + 100 * delta / base.viewport));
                return Math.abs(width - old.width) < .01 ? null : { width, columns: old.columns };
            }
            const columns = [...old.columns];
            const sum = columns[index] + columns[index + 1];
            // Leave at least 56 CSS pixels on each side when the pair has space.
            const low = Math.min(columns[index], 5600 / base.width);
            const high = sum - Math.min(columns[index + 1], 5600 / base.width);
            const width = Math.min(high, Math.max(low, columns[index] + 100 * delta / base.width));
            if (Math.abs(width - columns[index]) < .01) return null;
            columns[index] = width;
            columns[index + 1] = sum - width;
            return { width: old.width, columns };
        }
        function commit(entry) {
            handler.postMessage({ revision, tableKey: entry.key, layout: entry.layout });
        }
        for (const viewport of document.querySelectorAll('[data-table-key]')) {
            const table = viewport.querySelector('table');
            const headers = Array.from(table?.tHead?.rows[0]?.cells || []);
            if (!headers.length) continue;
            const tools = document.createElement('div');
            tools.className = 'inkfold-table-tools';
            tools.hidden = true;
            const reset = document.createElement('button');
            reset.type = 'button';
            reset.textContent = '恢复自动宽度';
            tools.append(reset);
            viewport.before(tools);
            const entry = { key: viewport.dataset.tableKey, table, headers, viewport, tools, handles: [], layout: null };
            reset.addEventListener('click', () => { paint(entry, null); commit(entry); });
            headers.forEach((header, index) => {
                const handle = document.createElement('button');
                handle.type = 'button';
                handle.className = 'inkfold-table-grip';
                const label = header.textContent.trim();
                if (index === headers.length - 1) handle.dataset.edge = '';
                handle.setAttribute('aria-label', index === headers.length - 1
                    ? '调整整表宽度' : '调整' + (label ? '「' + label + '」' : '第 ' + (index + 1)) + '列宽');
                handle.title = handle.getAttribute('aria-label');
                handle.addEventListener('pointerdown', event => {
                    if (event.button !== 0 || drag) return;
                    const base = measure(entry);
                    if (!base) return;
                    event.preventDefault();
                    event.stopPropagation();
                    drag = { entry, base, index, handle, pointer: event.pointerId, x: event.clientX, before: entry.layout };
                    handle.dataset.dragging = '';
                    if (event.isTrusted) handle.setPointerCapture(event.pointerId);
                });
                handle.addEventListener('lostpointercapture', event => finish(event, false));
                handle.addEventListener('keydown', event => {
                    if (event.key !== 'ArrowLeft' && event.key !== 'ArrowRight') return;
                    const base = measure(entry);
                    if (!base) return;
                    event.preventDefault();
                    const delta = (event.key === 'ArrowLeft' ? -1 : 1) * (event.shiftKey ? 32 : 8);
                    const next = resize(base, index, delta);
                    if (next) { paint(entry, next); commit(entry); }
                });
                header.append(handle);
                entry.handles.push(handle);
            });
            tables.set(entry.key, entry);
        }
        window.addEventListener('pointermove', event => {
            if (drag?.pointer !== event.pointerId) return;
            const next = resize(drag.base, drag.index, event.clientX - drag.x);
            if (next || drag.entry.layout !== drag.before) paint(drag.entry, next || drag.before);
        });
        function finish(event, save) {
            if (drag?.pointer !== event.pointerId) return;
            const { entry, before, handle } = drag;
            drag = null;
            delete handle.dataset.dragging;
            if (!save) paint(entry, before);
            else if (entry.layout !== before) commit(entry);
        }
        window.addEventListener('pointerup', event => finish(event, true));
        window.addEventListener('pointercancel', event => finish(event, false));
        window.inkfoldSetTableLayouts = layouts => {
            for (const [key, entry] of tables) {
                const layout = layouts[key];
                const next = layout?.columns.length === entry.headers.length ? layout : null;
                if (drag?.entry !== entry && JSON.stringify(entry.layout) !== JSON.stringify(next)) paint(entry, next);
            }
        };
    })();
    """#
}
