const article = document.getElementById('document');
const send = (kind, value) => window.webkit.messageHandlers.summary.postMessage({ kind, value });
let editors = [];

function makeTree(source) {
    const lines = source.trimEnd().split('\n');
    const root = document.createElement('ul');
    const levels = [root];
    for (const line of lines) {
        const match = /^( *)(- )(.+)$/.exec(line);
        if (!match || match[1].length % 2) return null;
        const depth = match[1].length / 2;
        if (depth > 4 || depth > levels.length || depth === levels.length && !levels[depth - 1].lastElementChild) return null;
        if (depth === levels.length) {
            const branch = document.createElement('ul');
            levels[depth - 1].lastElementChild.append(branch);
            levels.push(branch);
        }
        levels.length = depth + 1;
        const node = document.createElement('li');
        const label = document.createElement('span');
        label.textContent = match[3];
        node.append(label);
        levels[depth].append(node);
    }
    if (root.children.length !== 1 || !root.querySelector('ul')) return null;
    const figure = document.createElement('figure');
    figure.setAttribute('aria-label', '层级关系图');
    figure.append(root);
    return figure;
}

const svgNamespace = 'http://www.w3.org/2000/svg';
const svgElements = new Set(['svg', 'g', 'rect', 'line', 'path', 'text', 'tspan']);
const svgAttributes = new Set(('viewBox width height x y rx ry fill stroke text-anchor font-size ' +
    'x1 x2 y1 y2 d stroke-width font-weight font-family dx dy opacity fill-opacity stroke-opacity ' +
    'dominant-baseline stroke-linecap stroke-linejoin stroke-dasharray').split(' '));

function svgImageURL(source) {
    if (source.length > 100000 || /<!|<\?/.test(source)) return null;
    const document = new DOMParser().parseFromString(source, 'image/svg+xml');
    const root = document.documentElement;
    if (root.localName !== 'svg' || root.namespaceURI !== svgNamespace) return null;
    const bounds = (root.getAttribute('viewBox') ?? '').trim().split(/[ ,]+/).map(Number);
    if (bounds.length !== 4 || !bounds.every(Number.isFinite) || bounds[2] <= 0 || bounds[3] <= 0) return null;
    for (const node of document.querySelectorAll('*')) {
        if (node.namespaceURI !== svgNamespace || !svgElements.has(node.localName)) return null;
        for (const attribute of node.attributes) {
            if (node === root && attribute.name === 'xmlns' && attribute.value === svgNamespace) continue;
            if (attribute.namespaceURI || !svgAttributes.has(attribute.name) ||
                /[^\p{L}\p{N}#.,+%\s-]/u.test(attribute.value)) return null;
        }
    }
    const encoded = encodeURIComponent(source).replaceAll('(', '%28').replaceAll(')', '%29');
    return `data:image/svg+xml,${encoded}`;
}

function splitDocument(markdown) {
    const blocks = [];
    let start = 0;
    for (const match of markdown.matchAll(/^\x60{3}(tree|svg)[ \t]*\r?\n([\s\S]*?)^\x60{3}[ \t]*(?=\r?$)/gm)) {
        const source = match[2].replaceAll('\r\n', '\n');
        const isSVG = match[1] === 'svg';
        const figure = isSVG ? null : makeTree(source);
        if (!isSVG && !figure) continue;
        const text = markdown.slice(start, match.index).trim();
        if (text) blocks.push({ text });
        blocks.push({ text: match[0], figure, svg: isSVG ? svgImageURL(source) : undefined });
        start = match.index + match[0].length;
    }
    const text = markdown.slice(start).trim();
    if (text || !blocks.length) blocks.push({ text });
    return blocks;
}

function addFigurePreview(figure, markdown, label) {
    figure.classList.add('summary-zoomable');
    const zoom = document.createElement('button');
    zoom.type = 'button';
    zoom.className = 'summary-figure-zoom';
    zoom.textContent = '⤢';
    zoom.setAttribute('aria-label', label);
    zoom.setAttribute('aria-haspopup', 'dialog');
    zoom.title = label;
    figure.append(zoom);
    zoom.addEventListener('mousedown', event => event.preventDefault());
    figure.addEventListener('click', event => {
        const selection = window.getSelection();
        if (event.target !== zoom && selection && !selection.isCollapsed && figure.contains(selection.anchorNode)) return;
        window.focusSummaryFigureTrigger = () => {
            if (zoom.isConnected) zoom.focus({ preventScroll: true });
        };
        send('preview', markdown);
    });
}

window.renderSummary = async (markdown, readOnly) => {
    await Promise.all(editors.map(editor => editor.destroy()));
    editors = [];
    article.replaceChildren();
    article.classList.add('summary-document');
    const blocks = splitDocument(markdown);
    let ready = false;
    for (const [index, block] of blocks.entries()) {
        if (block.figure) {
            addFigurePreview(block.figure, block.text, '放大层级图');
            article.append(block.figure);
            continue;
        }
        if (block.svg !== undefined) {
            const figure = document.createElement('figure');
            figure.className = 'summary-svg';
            article.append(figure);
            if (block.svg === null) {
                figure.textContent = '摘要图无法显示';
                continue;
            }
            const root = document.createElement('div');
            figure.append(root);
            const editor = window.makeSummaryEditor(root, `![摘要图](${block.svg})`);
            editors.push(editor);
            await editor.create();
            editor.setReadonly(true);
            const image = root.querySelector('img[src^="data:image/svg+xml,"]');
            if (!image) throw new Error('摘要图图片节点缺失');
            addFigurePreview(figure, block.text, '放大摘要图');
            image.addEventListener('error', () => { figure.textContent = '摘要图无法显示'; }, { once: true });
            continue;
        }
        const root = document.createElement('section');
        article.append(root);
        const editor = window.makeSummaryEditor(root, block.text);
        editors.push(editor);
        let composing = false;
        let compositionChanged = false;
        function publish(updated) {
            if (updated === block.text) return;
            block.text = updated;
            send('edit', blocks.map(part => part.text.trim()).filter(Boolean).join('\n\n'));
        }
        editor.on(listener => listener.markdownUpdated((_, updated) => {
            if (!ready || readOnly) return;
            if (composing) {
                compositionChanged = true;
                return;
            }
            publish(updated);
        }));
        await editor.create();
        editor.setReadonly(readOnly);
        const surface = root.querySelector('.ProseMirror');
        surface.setAttribute('aria-label', blocks.length === 1 ? '摘要正文' : `摘要正文第 ${index + 1} 部分`);
        if (!readOnly) {
            if (blocks.length === 1) surface.dataset.placeholder = '输入摘要，自动保存';
            surface.addEventListener('compositionstart', () => { composing = true; });
            surface.addEventListener('compositionend', () => {
                composing = false;
                if (!compositionChanged) return;
                compositionChanged = false;
                // 让 WebKit 和 ProseMirror 先处理本次输入，再读取确认后的正文。
                setTimeout(() => {
                    if (surface.isConnected && !composing) publish(editor.getMarkdown());
                });
            });
            surface.addEventListener('blur', () => send('blur', null));
        }
    }
    ready = true;
};

window.renderSummaryFigure = async (markdown, actualSize) => {
    const [block] = splitDocument(markdown);
    let art = block.figure;
    if (block.svg) {
        const image = new Image();
        image.alt = '摘要图';
        image.src = block.svg;
        await image.decode();
        if (!image.naturalWidth || !image.naturalHeight) throw new Error('摘要图尺寸无效');
        image.style.width = `${image.naturalWidth}px`;
        art = image;
    }
    if (!art) throw new Error('摘要图无法渲染');
    const mat = document.createElement('div');
    mat.className = 'summary-preview-mat';
    const size = document.createElement('div');
    size.className = 'summary-preview-size';
    size.append(art);
    mat.append(size);
    article.classList.add('summary-preview-stage');
    article.replaceChildren(mat);
    article.setAttribute('aria-label', '摘要图预览区域');
    article.tabIndex = 0;

    function resize() {
        const width = art.offsetWidth;
        const height = art.offsetHeight;
        const scale = actualSize ? 1 : Math.min(1,
            (article.clientWidth - 24) / width, (article.clientHeight - 24) / height);
        size.style.width = `${width * scale}px`;
        size.style.height = `${height * scale}px`;
        art.style.transform = `scale(${scale})`;
    }
    window.resizeSummaryFigure = nextSize => {
        actualSize = nextSize;
        resize();
        article.scrollTo(0, 0);
    };
    new ResizeObserver(resize).observe(article);
    resize();
    document.addEventListener('keydown', event => {
        if (event.key !== 'Escape') return;
        event.preventDefault();
        send('closePreview', null);
    });
};

new ResizeObserver(() => send('height', Math.ceil(article.getBoundingClientRect().height))).observe(article);
