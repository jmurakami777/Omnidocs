// Small helpers for all tests: short ways to write a text, to select something, and to press a button.
import { readFileSync } from "node:fs";
import { Mark } from "prosemirror-model";
import { EditorState, NodeSelection, TextSelection } from "prosemirror-state";
import { readBlocks } from "../../App/Resources/Editor/content.js";
import { openFile } from "../../App/Resources/Editor/file.js";
import { schema } from "../../App/Resources/Editor/schema.js";

const { nodes, marks } = schema;

/** The same file that the tests of the Word engine read. */
export const rich = () => JSON.parse(readFileSync(new URL("rich.json", import.meta.url), "utf8"));

/** Opens a file with the styles and lists of the example, and with this text or its own. */
export function open(...blocks) {
  const page = rich();
  openFile(page);
  const doc = blocks.length ? nodes.doc.create(null, blocks) : readBlocks(page.blocks);
  doc.check();
  return doc;
}

export const mark = (name, attrs) => marks[name].create(attrs);
export const text = (value, ...all) => schema.text(value, Mark.setFrom(all));
export const p = (content = "", attrs = null) =>
  nodes.paragraph.create(attrs, typeof content === "string" ? (content ? schema.text(content) : null) : content);
export const cell = (content, attrs = null) =>
  nodes.table_cell.create(attrs, typeof content === "string" ? p(content) : content);
export const row = (...cells) => nodes.table_row.create(null, cells.map((part) => (typeof part === "string" ? cell(part) : part)));
export const table = (...rows) => nodes.table.create(null, rows);

/** The position in front of these words. */
export function find(doc, words) {
  let found = null;
  doc.descendants((node, position) => {
    if (found === null && node.isText && node.text.includes(words)) found = position + node.text.indexOf(words);
    return found === null;
  });
  if (found === null) throw new Error(`"${words}" is not in the text`);
  return found;
}

/** @param from words, or a position. Without `to` the words themselves are selected. */
export function select(state, from, to) {
  const start = typeof from === "string" ? find(state.doc, from) : from;
  const end = typeof to === "string" ? find(state.doc, to) + to.length : to ?? (typeof from === "string" ? start + from.length : start);
  return state.apply(state.tr.setSelection(TextSelection.create(state.doc, start, end)));
}

/** Puts the cursor behind these words. */
export const cursor = (state, words) => select(state, find(state.doc, words) + words.length);

export const selectNode = (state, position) =>
  state.apply(state.tr.setSelection(NodeSelection.create(state.doc, position)));

export const start = (doc, ...plugins) => EditorState.create({ doc, plugins });

/** Like a button. Fails when it does nothing. */
export function press(state, ...commands) {
  for (const command of commands) {
    let next = null;
    const isDone = command(state, (transaction) => (next = state.apply(transaction)));
    if (!isDone || !next) throw new Error("This button does nothing here");
    next.doc.check();
    state = next;
  }
  return state;
}

export const type = (state, words) => state.apply(state.tr.insertText(words));

/** The first paragraph with these words. */
export function paragraph(doc, words) {
  let found = null;
  doc.descendants((node) => {
    if (!found && node.type === nodes.paragraph && node.textContent.includes(words)) found = node;
    return !found;
  });
  return found;
}

/** Only what is not usual, so that it can be compared. */
export const own = ({ attrs, type: { spec } }) =>
  Object.fromEntries(Object.entries(attrs).filter(([name, value]) => value !== spec.attrs[name].default));

/** "words[bold,size]" for each piece of a paragraph. */
export const pieces = (node) => {
  const all = [];
  node.forEach((child) => {
    const names = child.marks.map(({ type: { name }, attrs }) => name + (attrs.on === false ? "=off" : ""));
    all.push((child.text ?? `<${child.type.name}>`) + (names.length ? `[${names}]` : ""));
  });
  return all;
};
