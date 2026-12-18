import { lift } from "@milkdown/kit/prose/commands";
import { commandsCtx, editorViewCtx } from "@milkdown/kit/core";
import { wrapInHeadingCommand, turnIntoTextCommand, wrapInBlockquoteCommand } from "@milkdown/kit/preset/commonmark";
import { CrepeBuilder } from "@milkdown/crepe/builder";
import { toolbar } from "@milkdown/crepe/feature/toolbar";
import { table } from "@milkdown/crepe/feature/table";
import { listenerConfigCtx } from "@milkdown/kit/plugin/listener";
import "@milkdown/crepe/theme/common/prosemirror.css";
import "@milkdown/crepe/theme/common/toolbar.css";
import "@milkdown/crepe/theme/common/table.css";
import "@milkdown/crepe/theme/frame.css";

const insideQuote = pos => {
  for (let depth = pos.depth; depth > 0; depth--) {
    if (pos.node(depth).type.name === "blockquote") return true;
  }
  return false;
};
const toolbarConfig = {
  boldLabel: "加粗",
  buildToolbar(builder) {
    const items = builder.build().flatMap(group => group.items);
    builder.clear();
    const paragraph = builder.addGroup("paragraph", "段落样式");
    const paragraphStyle = (label, icon, level) => ({
      label,
      icon,
      active: ctx => {
        const { $from, $to } = ctx.get(editorViewCtx).state.selection;
        if (!$from.sameParent($to)) return false;
        const node = $from.parent;
        return level ? node.type.name === "heading" && node.attrs.level === level : node.type.name === "paragraph" && !insideQuote($from);
      },
      onRun: ctx => {
        const view = ctx.get(editorViewCtx);
        const { $from, $to } = view.state.selection;
        if (level && [$from, $to].some(pos => {
          for (let depth = pos.depth; depth > 0; depth--) {
            if (pos.node(depth).type.spec.tableRole === "table") return true;
          }
          return false;
        })) return;
        const commands = ctx.get(commandsCtx);
        if (level) commands.call(wrapInHeadingCommand.key, level);
        else {
          if (insideQuote($from) && insideQuote($to)) lift(view.state, view.dispatch);
          commands.call(turnIntoTextCommand.key);
        }
        view.focus();
      }
    });
    paragraph.addItem("body", paragraphStyle("正文", "正文", 0))
      .addItem("h1", paragraphStyle("一级标题", "H1", 1))
      .addItem("h2", paragraphStyle("二级标题", "H2", 2))
      .addItem("h3", paragraphStyle("三级标题", "H3", 3));
    const format = builder.addGroup("emphasis", "文字样式");
    format.addItem("bold", items.find(item => item.key === "bold"));
    format.addItem("quote", {
      label: "块引用",
      icon: "❝",
      active: ctx => {
        const { $from, $to } = ctx.get(editorViewCtx).state.selection;
        return insideQuote($from) && insideQuote($to);
      },
      onRun: ctx => {
        const view = ctx.get(editorViewCtx);
        const { $from, $to } = view.state.selection;
        if (insideQuote($from) && insideQuote($to)) lift(view.state, view.dispatch);
        else ctx.get(commandsCtx).call(wrapInBlockquoteCommand.key);
        view.focus();
      }
    });
  }
};

window.makeSummaryEditor = (root, markdown) => {
    const editor = new CrepeBuilder({ root, defaultValue: markdown, preserveSource: true })
        .addFeature(toolbar, toolbarConfig)
        .addFeature(table, { selectCellOnClick: false });
    // Swift 负责延时落盘，视图关闭前需及时收到最新文字。
    editor.editor.config(context => context.set(listenerConfigCtx, { debounce: 0 }));
    return editor;
};
