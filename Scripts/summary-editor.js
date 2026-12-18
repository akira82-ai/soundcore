import { CrepeBuilder } from "@milkdown/crepe/builder";
import { toolbar } from "@milkdown/crepe/feature/toolbar";
import { table } from "@milkdown/crepe/feature/table";
import { listenerConfigCtx } from "@milkdown/kit/plugin/listener";
import "@milkdown/crepe/theme/common/prosemirror.css";
import "@milkdown/crepe/theme/common/toolbar.css";
import "@milkdown/crepe/theme/common/table.css";
import "@milkdown/crepe/theme/frame.css";

window.makeSummaryEditor = (root, markdown) => {
    const editor = new CrepeBuilder({ root, defaultValue: markdown, preserveSource: true })
        .addFeature(toolbar)
        .addFeature(table, { selectCellOnClick: false });
    // Swift 负责延时落盘，视图关闭前需及时收到最新文字。
    editor.editor.config(context => context.set(listenerConfigCtx, { debounce: 0 }));
    return editor;
};
