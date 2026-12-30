import assert from "node:assert/strict";
import { test } from "node:test";
import { findAll, moveFound, replaceAllFound, replaceFound, search, searchAgain, searchKey, setSearch, showFound } from "../../App/Resources/Editor/search.js";
import { cursor, mark, open, p, pieces, press, select, start, text, type } from "./page.mjs";

const places = (doc, query, options) => findAll(doc, query, options).map(({ from }) => from);

test("finds with and without capital letters", () => {
  const doc = open(p("Şertnama we ŞERTNAMA"), p("Договор, ДОГОВОР, договора"), p("계약 계약서"));
  assert.equal(places(doc, "şertnama").length, 2);
  assert.equal(places(doc, "Şertnama", { matchesCase: true }).length, 1);
  assert.equal(places(doc, "договор").length, 3);
  assert.equal(places(doc, "договор", { wholeWords: true }).length, 2);
  assert.equal(places(doc, "계약", { wholeWords: true }).length, 1);
  assert.deepEqual(places(doc, ""), []);
});

test("the places stay right behind letters that grow", () => {
  // The small letter of "İ" has two parts.
  const doc = open(p("İİ word"));
  assert.deepEqual(findAll(doc, "WORD"), [{ from: 4, to: 8 }]);
});

test("finds text over different looks, but not over a picture", () => {
  const doc = open(p([text("wo", mark("bold")), text("rd")]));
  assert.deepEqual(findAll(doc, "word"), [{ from: 1, to: 5 }]);
  const { schema } = doc.type;
  assert.deepEqual(findAll(open(p([text("wo"), schema.nodes.pause.create(), text("rd")])), "word"), []);
});

test("goes around the text", () => {
  let state = start(open(p("a b a"), p("a")), search);
  state = press(cursor(state, "b"), setSearch("a"), showFound);
  const now = () => [searchKey.getState(state).current, state.selection.from];
  assert.deepEqual(now(), [1, 5]);
  state = press(state, moveFound(1), showFound);
  assert.deepEqual(now(), [2, 8]);
  state = press(state, moveFound(1), showFound);
  assert.deepEqual(now(), [0, 1]);
  state = press(state, moveFound(-1), showFound);
  assert.deepEqual(now(), [2, 8]);
  state = press(state, setSearch(""));
  assert.equal(searchKey.getState(state).found.length, 0);
  assert.equal(moveFound(1)(state), false);
});

test("replaces one place, then goes to the next", () => {
  let state = press(start(open(p([text("old", mark("bold")), text(" old")]), p("old")), search), setSearch("old"));
  state = press(state, replaceFound("Täze"));
  assert.deepEqual(pieces(state.doc.firstChild), ["Täze[bold]", " old"]);
  assert.deepEqual([searchKey.getState(state).found.length, searchKey.getState(state).current], [2, 0]);
  state = press(state, moveFound(1), replaceFound(""));
  assert.equal(state.doc.childCount, 2);
  assert.equal(state.doc.lastChild.textContent, "");
});

test("replaces everything in one step", () => {
  let state = press(start(open(p("aa a"), p("a")), search), setSearch("a"));
  state = press(state, replaceAllFound("aa"));
  assert.deepEqual(state.doc.children.map((node) => node.textContent), ["aaaa aa", "aa"]);
  state = press(state, setSearch("a b"));
  assert.equal(replaceAllFound("x")(state), false);
});

test("the places move while somebody types", () => {
  let state = press(start(open(p("one word"), p("word")), search), setSearch("word"));
  state = type(select(state, 1), "xx ");
  const places = () => searchKey.getState(state).found.map(({ from }) => from);
  assert.deepEqual(places(), [8, 14]);
  state = type(select(state, 9), "x");
  assert.deepEqual(places(), [8, 15]);
  assert.equal(searchKey.getState(state).isOld, true);
  // In the next pause, the word that is no longer the same is forgotten.
  state = press(state, searchAgain);
  assert.deepEqual(places(), [15]);
  assert.equal(searchAgain(state), false);
});
