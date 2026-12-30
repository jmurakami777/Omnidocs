import assert from "node:assert/strict";
import { test } from "node:test";
import { history, undo } from "prosemirror-history";
import { Fragment, Slice } from "prosemirror-model";
import { newParagraph, setLayout } from "../../App/Resources/Editor/commands.js";
import { sections } from "../../App/Resources/Editor/plugins.js";
import { cursor, find, open, p, press, start } from "./page.mjs";

const end = (words, section = 0) => p(words, { section });
const begin = (...blocks) => start(open(...blocks), sections, history());
const ends = ({ doc }) => doc.children.map(({ attrs, textContent }) => [textContent, attrs.section]);

/** Backspace at the beginning of the paragraph with this number. */
const join = (state, number) => {
  let position = 0;
  for (let index = 0; index < number; index += 1) position += state.doc.child(index).nodeSize;
  return state.apply(state.tr.join(position));
};

test("return leaves the end where it is", () => {
  const state = press(cursor(begin(end("one two"), p("three")), "one"), newParagraph);
  assert.deepEqual(ends(state), [["one", null], [" two", 0], ["three", null]]);
  assert.deepEqual(ends(press(cursor(state, " two"), newParagraph)), [["one", null], [" two", null], ["", 0], ["three", null]]);
});

test("joined with the paragraph above, that one is the end", () => {
  assert.deepEqual(ends(join(begin(p("one"), end("two"), p("three")), 1)), [["onetwo", 0], ["three", null]]);
});

test("joined with the next section, the end is gone", () => {
  const state = join(begin(end("one"), p("two")), 1);
  assert.deepEqual(ends(state), [["onetwo", null]]);
  assert.deepEqual(ends(press(state, undo)), [["one", 0], ["two", null]]);
  // Two ends in a row: the second one stays.
  assert.deepEqual(ends(join(begin(end("one"), end("two", 1), p("three")), 1)), [["onetwo", 1], ["three", null]]);
});

test("text over the end of a section replaces the end", () => {
  const state = begin(end("one two"), p("three"));
  const next = state.apply(state.tr.insertText("x", find(state.doc, "two"), find(state.doc, "ree")));
  assert.deepEqual(ends(next), [["one xree", null]]);
});

test("a whole paragraph is deleted together with its end", () => {
  const state = begin(p("one"), end("two"), p("three"));
  assert.deepEqual(ends(state.apply(state.tr.delete(5, 10))), [["one", null], ["three", null]]);
});

test("paragraphs in the middle move the end down", () => {
  const state = begin(end("ab"), p("c"));
  const next = state.apply(state.tr.replace(2, 2, new Slice(Fragment.from([p("1"), p("2"), p("3")]), 1, 1)));
  assert.deepEqual(ends(next), [["a1", null], ["2", null], ["3b", 0], ["c", null]]);
});

test("the end goes along when its paragraph moves", () => {
  const state = begin(p("one"), end("two"), p("three"));
  const transaction = state.tr.delete(5, 10);
  assert.deepEqual(ends(state.apply(transaction.insert(0, end("two")))), [["two", 0], ["one", null], ["three", null]]);
});

test("other changes keep it", () => {
  let state = press(cursor(begin(end("one"), p("two")), "one"), setLayout({ align: "center" }));
  assert.deepEqual(ends(state), [["one", 0], ["two", null]]);
  state = state.apply(state.tr.insertText("x", 2));
  assert.deepEqual(ends(state), [["oxne", 0], ["two", null]]);
});
