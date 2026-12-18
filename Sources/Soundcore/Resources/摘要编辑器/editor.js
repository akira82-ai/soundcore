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

function splitDocument(markdown) {
    const blocks = [];
    let start = 0;
    for (const match of markdown.matchAll(/^\x60{3}tree[ \t]*\r?\n([\s\S]*?)^\x60{3}[ \t]*(?=\r?$)/gm)) {
        const figure = makeTree(match[1].replaceAll('\r\n', '\n'));
        if (!figure) continue;
        const text = markdown.slice(start, match.index).trim();
        if (text) blocks.push({ text });
        blocks.push({ text: match[0], figure });
        start = match.index + match[0].length;
    }
    const text = markdown.slice(start).trim();
    if (text || !blocks.length) blocks.push({ text });
    return blocks;
}

window.renderSummary = async (markdown, readOnly) => {
    await Promise.all(editors.map(editor => editor.destroy()));
    editors = [];
    article.replaceChildren();
    const blocks = splitDocument(markdown);
    let ready = false;
    for (const [index, block] of blocks.entries()) {
        if (block.figure) {
            article.append(block.figure);
            continue;
        }
        const root = document.createElement('section');
        article.append(root);
        const editor = window.makeSummaryEditor(root, block.text);
        editors.push(editor);
        editor.on(listener => listener.markdownUpdated((_, updated) => {
            if (!ready || readOnly) return;
            block.text = updated;
            send('edit', blocks.map(part => part.text.trim()).filter(Boolean).join('\n\n'));
        }));
        await editor.create();
        editor.setReadonly(readOnly);
        const surface = root.querySelector('.ProseMirror');
        surface.setAttribute('aria-label', blocks.length === 1 ? '摘要正文' : `摘要正文第 ${index + 1} 部分`);
        if (!readOnly) {
            if (blocks.length === 1) surface.dataset.placeholder = '输入摘要，自动保存';
            surface.addEventListener('blur', () => send('blur', null));
        }
    }
    ready = true;
};

new ResizeObserver(() => send('height', Math.ceil(article.getBoundingClientRect().height))).observe(article);
