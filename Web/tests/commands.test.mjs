import assert from "node:assert/strict";
import { test } from "node:test";
import * as commands from "../../App/Resources/Editor/commands.js";
import { emptyLook } from "../../App/Resources/Editor/plugins.js";
import { cursor, find, mark, open, own, p, paragraph, pieces, press, rich, select, selectNode, start, text, type } from "./page.mjs";

const { hasMark, currentValue, setMark, toggle } = commands;
const plain = (value) => JSON.parse(JSON.stringify(value));

// MARK: Text

test("switches bold on and off", () => {
  let state = press(select(start(open(p("one two three"))), "two"), toggle("bold"));
  assert.deepEqual(pieces(state.doc.firstChild), ["one ", "two[bold]", " three"]);
  assert.ok(hasMark(state, "bold"));
  assert.ok(!hasMark(select(state, "one", "two"), "bold"));
  state = press(state, toggle("bold"));
  assert.deepEqual(pieces(state.doc.firstChild), ["one two three"]);
});

test("knows what a style gives", () => {
  // The style "Heading 1" is 16 points large and blue.
  let state = select(start(open(p("Title", { style: "Heading1" }))), "Title");
  assert.equal(currentValue(state, "size"), 16);
  assert.equal(currentValue(state, "color"), "2E74B5");
  state = press(state, setMark("size", 20), setMark("color", "000000"));
  assert.deepEqual([currentValue(state, "size"), currentValue(state, "color")], [20, "000000"]);
  // The same as in the style needs no mark.
  state = press(state, setMark("size", 16), setMark("color", null));
  assert.deepEqual(pieces(state.doc.firstChild), ["Title"]);
});

test("switches off what a special look gives", () => {
  const { looks } = rich();
  const id = looks.findIndex(({ text }) => text.some(({ type }) => type === "underline"));
  let state = select(start(open(p([text("link", mark("look", { id }))]))), "link");
  assert.ok(hasMark(state, "underline"));
  state = press(state, toggle("underline"));
  assert.ok(!hasMark(state, "underline"));
  assert.equal(state.doc.firstChild.firstChild.marks.at(-1).attrs.value, "none");
  state = press(state, toggle("underline"));
  assert.deepEqual(pieces(state.doc.firstChild), ["link[look]"]);
});

test("tells when the selected text differs", () => {
  const doc = open(p([text("a", mark("size", { size: 20 })), text("b")]));
  assert.equal(currentValue(select(start(doc), "ab".slice(0, 1), "b"), "size"), undefined);
  assert.equal(currentValue(select(start(doc), "a"), "size"), 20);
});

test("superscript and subscript replace each other", () => {
  let state = press(select(start(open(p("x2"))), "2"), commands.togglePosition("superscript"));
  assert.equal(currentValue(state, "position"), "superscript");
  state = press(state, commands.togglePosition("subscript"));
  assert.equal(currentValue(state, "position"), "subscript");
  state = press(state, commands.togglePosition("subscript"));
  assert.notEqual(currentValue(state, "position"), "subscript");
});

test("the next letters get what was chosen at the cursor", () => {
  let state = press(cursor(start(open(p("one"))), "one"), toggle("bold"), setMark("size", 30));
  state = type(state, " two");
  assert.deepEqual(pieces(state.doc.firstChild), ["one", " two[size,bold]"]);
});

test("takes the look away, but no links and comments", () => {
  const all = [mark("bold"), mark("size", { size: 20 }), mark("look", { id: 1 }), mark("link", { value: "https://a.b" }), mark("comment", { id: 4 })];
  const state = press(select(start(open(p([text("word", ...all)]))), "word"), commands.clearFormat);
  assert.deepEqual(pieces(state.doc.firstChild), ["word[link,comment]"]);
});

// MARK: Empty paragraphs

test("an empty paragraph remembers the look for its text", () => {
  const look = [{ type: "size", attrs: { size: 14 } }, { type: "bold", attrs: { on: true } }];
  let state = start(open(p("one"), p("", { text: look })), emptyLook);
  state = select(state, 6);
  assert.ok(hasMark(state, "bold"));
  assert.deepEqual(pieces(type(state, "new").doc.lastChild), ["new[size,bold]"]);
  // Switched off, it stays off.
  state = press(state, toggle("bold"));
  assert.deepEqual(pieces(type(state, "new").doc.lastChild), ["new[size]"]);
  state = select(select(state, 1), 6);
  assert.deepEqual(plain(state.doc.lastChild.attrs.text), [{ type: "size", attrs: { size: 14 } }]);
  assert.ok(!hasMark(state, "bold"));
});

test("a selection over whole paragraphs changes the empty ones, too", () => {
  const state = press(select(start(open(p("one"), p(), p("two"))), "one", "two"), setMark("size", 30));
  const looks = state.doc.children.map(({ attrs }) => attrs.text?.map(({ attrs }) => attrs.size));
  assert.deepEqual(looks, [[30], [30], [30]]);
  // A part of a paragraph says nothing about its end.
  const part = press(select(start(open(p("one two"))), "one"), setMark("size", 30));
  assert.equal(part.doc.firstChild.attrs.text, null);
});

// MARK: Paragraphs

test("sets the layout only where the style wants something else", () => {
  // "Normal" has 6 points below.
  let state = press(select(start(open(p("a"), p("b"))), "a", "b"), commands.setLayout({ align: "center", after: 6, line: 1.5 }));
  for (const node of state.doc.children) assert.deepEqual(own(node), { align: "center", line: 1.5 });
  state = press(state, commands.setLayout({ line: 1, align: null }));
  for (const node of state.doc.children) assert.deepEqual(own(node), {});
});

test("a style brings its own layout", () => {
  const doc = open(p("Title", { source: 3, align: "center", list: "2", level: 0, page: true, indent: 20 }));
  const state = press(cursor(start(doc), "Title"), commands.setStyle("Heading2"));
  assert.deepEqual(own(state.doc.firstChild), { source: 3, style: "Heading2", page: true });
  assert.deepEqual(own(press(state, commands.setStyle("Normal")).doc.firstChild), { source: 3, page: true });
});

test("indents paragraphs and points", () => {
  let state = cursor(start(open(p("plain"), p("point", { list: "number-1" }))), "plain");
  state = press(state, commands.indent(1), commands.indent(1));
  assert.equal(state.doc.firstChild.attrs.indent, 72);
  state = press(state, commands.indent(-1), commands.indent(-1), commands.indent(-1));
  assert.equal(state.doc.firstChild.attrs.indent, null);
  state = press(cursor(state, "point"), commands.indent(-1), commands.indent(1), commands.indent(1));
  assert.deepEqual(own(state.doc.lastChild), { list: "number-1", level: 2 });
});

// MARK: Lists

test("makes lists and takes them away", () => {
  let state = press(select(start(open(p("a"), p("b"))), "a", "b"), commands.toggleList("bullet"));
  const [first, second] = state.doc.children.map(({ attrs }) => attrs.list);
  assert.equal(first, second);
  assert.match(first, /^bullet-/);
  // The other kind of list is a new one.
  state = press(state, commands.toggleList("number"));
  assert.match(state.doc.firstChild.attrs.list, /^number-/);
  state = press(state, commands.toggleList("number"));
  assert.deepEqual(state.doc.children.map(own), [{}, {}]);
});

test("Word's style for points goes with the list", () => {
  const state = press(cursor(start(open(p("a", { list: "2", level: 0, style: "ListParagraph" }))), "a"), commands.toggleList("number"));
  assert.deepEqual(own(state.doc.firstChild), {});
});

test("a new point goes on with the list above", () => {
  const state = press(cursor(start(open(p("a", { list: "2", level: 0 }), p("b"))), "b"), commands.toggleList("number"));
  assert.deepEqual(own(state.doc.lastChild), { list: "2", level: 0 });
});

test("return makes the next point, and in an empty point ends the list", () => {
  let state = press(cursor(start(open(p("a", { list: "2", level: 0 }))), "a"), commands.newParagraph);
  assert.deepEqual(state.doc.children.map(own), [{ list: "2", level: 0 }, { list: "2", level: 0 }]);
  state = press(state, commands.newParagraph);
  assert.equal(state.doc.childCount, 2);
  assert.deepEqual(own(state.doc.lastChild), {});
});

test("backspace removes the point, then the indent", () => {
  let state = select(start(open(p("a", { list: "2", level: 1 }))), 1);
  state = press(state, commands.removePoint);
  assert.deepEqual(own(state.doc.firstChild), {});
  state = press(select(start(open(p("a", { indent: 36 }))), 1), commands.removePoint);
  assert.deepEqual(own(state.doc.firstChild), {});
  assert.equal(commands.removePoint(state), false);
});

// MARK: Return

test("after a heading comes ordinary text", () => {
  let state = press(cursor(start(open(p("Title", { style: "Heading1" }))), "Title"), commands.newParagraph);
  assert.deepEqual(state.doc.children.map(own), [{ style: "Heading1" }, {}]);
  // In the middle both parts stay headings.
  state = press(cursor(start(open(p("Title", { style: "Heading1", page: true }))), "Ti"), commands.newParagraph);
  assert.deepEqual(state.doc.children.map(own), [{ style: "Heading1", page: true }, { style: "Heading1" }]);
});

test("the look goes on in the next paragraph, a link does not", () => {
  const doc = open(p([text("word", mark("bold"), mark("link", { value: "https://a.b" }))]));
  let state = press(cursor(start(doc, emptyLook), "word"), commands.newParagraph);
  assert.deepEqual(plain(state.doc.lastChild.attrs.text), [{ type: "bold", attrs: { on: true } }]);
  state = type(state, "next");
  assert.deepEqual(pieces(state.doc.lastChild), ["next[bold]"]);
});

// MARK: Things

test("sets, changes and removes a link", () => {
  let state = press(select(start(open(p("see here now"))), "here"), commands.setLink("https://a.b"));
  assert.deepEqual(pieces(state.doc.firstChild), ["see ", "here[link]", " now"]);
  state = press(cursor(state, "he"), commands.setLink("https://c.d"));
  assert.equal(commands.markRange(state.selection.$from, state.schema.marks.link).mark.attrs.value, "https://c.d");
  state = press(state, commands.setLink(""));
  assert.deepEqual(pieces(state.doc.firstChild), ["see here now"]);
  state = press(cursor(state, "see "), commands.setLink("https://a.b", "new "));
  assert.deepEqual(pieces(state.doc.firstChild), ["see ", "new [link]", "here now"]);
  assert.equal(commands.setLink("")(cursor(state, "now")), false);
});

test("a comment belongs to the selection or to the word", () => {
  let state = press(cursor(start(open(p("eins zwei drei"))), "zw"), commands.addComment(7));
  assert.deepEqual(pieces(state.doc.firstChild), ["eins ", "zwei[comment]", " drei"]);
  assert.deepEqual(commands.commentsAt(state), [7]);
  state = press(select(state, "eins", "zw"), commands.addComment(8));
  assert.deepEqual(pieces(state.doc.firstChild), ["eins [comment]", "zw[comment,comment]", "ei[comment]", " drei"]);
  state = press(state, commands.removeComment(7));
  assert.deepEqual(pieces(state.doc.firstChild), ["eins zw[comment]", "ei drei"]);
  assert.equal(press(select(state, "drei"), commands.showComment(8)).selection.from, 1);
  assert.equal(commands.showComment(99)(state), false);
  assert.equal(commands.addComment(9)(start(open(p()))), false);
});

test("letters behind a comment do not belong to it", () => {
  const state = type(cursor(start(open(p([text("ab", mark("comment", { id: 1 }))]))), "ab"), "c");
  assert.deepEqual(pieces(state.doc.firstChild), ["ab[comment]", "c"]);
});

test("puts in pictures, breaks and page numbers", () => {
  let state = press(cursor(start(open(p("ab"))), "a"), commands.insertPicture("new-1", 100, 50, "A map"));
  const picture = state.doc.firstChild.child(1);
  assert.deepEqual(own(picture), { media: "new-1", width: 100, height: 50, label: "A map" });
  state = press(selectNode(state, 2), commands.resizePicture(200, 100), commands.describePicture("Karta"));
  assert.deepEqual(own(state.doc.firstChild.child(1)), { media: "new-1", width: 200, height: 100, label: "Karta" });
  state = press(cursor(state, "b"), commands.insertBreak("page"), commands.insertPageNumber);
  assert.deepEqual(pieces(state.doc.firstChild), ["a", "<picture>", "b", "<pause>", "<kept>"]);
  assert.equal(commands.resizePicture(1, 1)(state), false);
});
