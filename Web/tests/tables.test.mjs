import assert from "node:assert/strict";
import { test } from "node:test";
import * as tables from "../../App/Resources/Editor/tables.js";
import { cell, cursor, open, own, p, press, row, select, start, table, type } from "./page.mjs";

const texts = (doc) => {
  const rows = [];
  doc.descendants((node) => {
    if (node.type.name === "table_row") rows.push(node.children.map((part) => part.textContent));
  });
  return rows;
};

const centered = (words, attrs) => cell(p(words, { align: "center", source: 5 }), { source: 4, css: "color:red", ...attrs });

test("new rows and columns look like their neighbors", () => {
  const doc = open(table(row(centered("a"), "b"), row("c", "d")));
  let state = press(cursor(start(doc), "a"), tables.addRowAfter);
  assert.deepEqual(texts(state.doc), [["a", "b"], ["", ""], ["c", "d"]]);
  const [first, second] = state.doc.firstChild.child(1).children;
  assert.deepEqual([own(first), own(first.firstChild)], [{}, { align: "center" }]);
  assert.deepEqual(own(second.firstChild), {});
  state = press(cursor(state, "a"), tables.addColumnBefore);
  assert.deepEqual(texts(state.doc), [["", "a", "b"], ["", "", ""], ["", "c", "d"]]);
  assert.deepEqual(own(state.doc.firstChild.firstChild.firstChild.firstChild), { align: "center" });
  state = press(cursor(state, "d"), tables.addColumnAfter);
  assert.deepEqual(texts(state.doc), [["", "a", "b", ""], ["", "", "", ""], ["", "c", "d", ""]]);
});

test("a row above the first one", () => {
  const { doc } = press(cursor(start(open(table(row(centered("a"))))), "a"), tables.addRowBefore);
  assert.deepEqual(texts(doc), [[""], ["a"]]);
  assert.deepEqual(own(doc.firstChild.firstChild.firstChild.firstChild), { align: "center" });
});

test("joins the cells that selected text touches", () => {
  let state = select(start(open(table(row("a", "b"), row("c", "d")))), "a", "b");
  assert.deepEqual(tables.tableState(state), { canMerge: true, canSplit: false });
  state = press(state, tables.mergeCells);
  assert.equal(state.doc.firstChild.firstChild.firstChild.attrs.colspan, 2);
  assert.deepEqual(tables.tableState(cursor(state, "a")), { canMerge: false, canSplit: true });
  state = press(cursor(state, "a"), tables.splitCell);
  assert.deepEqual(state.doc.firstChild.children.map(({ childCount }) => childCount), [2, 2]);
});

test("deletes rows and columns, at last the table", () => {
  let state = cursor(start(open(p("before"), table(row("a", "b"), row("c", "d")), p("after"))), "a");
  state = press(state, tables.deleteRow);
  assert.deepEqual(texts(state.doc), [["c", "d"]]);
  state = press(cursor(state, "c"), tables.deleteColumn);
  assert.deepEqual(texts(state.doc), [["d"]]);
  state = press(cursor(state, "d"), tables.deleteColumn);
  assert.equal(state.doc.childCount, 2);
  assert.equal(tables.deleteRow(state), false);
});

test("a new table takes the place of an empty paragraph", () => {
  const kinds = (doc) => doc.children.map(({ type: { name } }) => name);
  let { doc } = press(select(start(open(p("a"), p(), p("b"))), 4), tables.insertTable(2, 3));
  assert.deepEqual(kinds(doc), ["paragraph", "table", "paragraph"]);
  assert.deepEqual(texts(doc), [["", "", ""], ["", "", ""]]);
  // Otherwise it comes behind the paragraph. At the end there must be a place to go on writing.
  const state = press(cursor(start(open(p("a"))), "a"), tables.insertTable(1, 1));
  assert.deepEqual(kinds(state.doc), ["paragraph", "table", "paragraph"]);
  assert.equal(type(state, "x").doc.child(1).textContent, "x");
  // Between two tables stays a paragraph, or they would become one.
  ({ doc } = press(select(start(open(p(), table(row("a")))), 1), tables.insertTable(1, 1)));
  assert.deepEqual(kinds(doc), ["table", "paragraph", "table"]);
});

test("tab goes through the cells and adds a row at the end", () => {
  let state = cursor(start(open(table(row("a", "b")))), "a");
  const view = { get state() { return state; }, dispatch: (transaction) => (state = state.apply(transaction)) };
  const tab = () => tables.nextCell(view.state, view.dispatch, view);
  assert.ok(tab());
  assert.equal(state.selection.$from.parent.textContent, "b");
  assert.ok(tab());
  assert.deepEqual(texts(state.doc), [["a", "b"], ["", ""]]);
  state = type(state, "c");
  assert.deepEqual(texts(state.doc), [["a", "b"], ["c", ""]]);
  assert.equal(tables.nextCell(start(open(p("x"))), () => {}), false);
});

test("knows the width of every column", () => {
  const wide = (width, attrs) => cell("", { colwidth: width, ...attrs });
  open();
  assert.deepEqual(tables.columnWidths(table(row(wide([100, 50], { colspan: 2 }), wide([70])))), [100, 50, 70]);
  assert.deepEqual(tables.columnWidths(table(row(wide([100]), wide(null)), row(wide(null), wide([60])))), [100, 60]);
  assert.deepEqual(tables.columnWidths(table(row(wide([100]), wide(null)))), [100, 100]);
  assert.equal(tables.columnWidths(table(row("", ""))), null);
});
