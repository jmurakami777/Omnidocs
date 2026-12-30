import assert from "node:assert/strict";
import { test } from "node:test";
import { Fragment, Slice } from "prosemirror-model";
import { clipboard, withoutKnownPlaces } from "../../App/Resources/Editor/clipboard.js";
import { pastedLink } from "../../App/Resources/Editor/paste.js";
import { cursor, find, mark, open, own, p, pieces, start, text } from "./page.mjs";

const { props } = clipboard;

test("lines become paragraphs that look like the one around them", () => {
  const doc = open(p([text("ab", mark("bold"))], { style: "Heading1", source: 3, align: "center", section: 0 }));
  const $context = doc.resolve(find(doc, "ab") + 1);
  const { content, openStart } = props.clipboardTextParser("one\r\n\r\ntwo\n", $context, true);
  assert.equal(openStart, 1);
  assert.deepEqual(content.content.map((node) => node.textContent), ["one", "", "two"]);
  for (const node of content.content) assert.deepEqual(own(node), { style: "Heading1", align: "center" });
  assert.deepEqual(pieces(content.firstChild), ["one[bold]"]);
});

test("a comment comes along only when its place is gone", () => {
  const noted = text("noted", mark("comment", { id: 4 }), mark("bold"));
  const slice = new Slice(Fragment.from(p([noted])), 1, 1);
  const names = (doc) => pieces(withoutKnownPlaces(slice, doc).content.firstChild);
  assert.deepEqual(names(open(p([noted]))), ["noted[bold]"]);
  assert.deepEqual(names(open(p("else"))), ["noted[comment,bold]"]);
});

test("a footnote is not copied, but it can move", () => {
  const { kept } = open().type.schema.nodes;
  const noted = p([text("a"), kept.create({ kind: "note", source: 6, label: "1" }), kept.create({ kind: "field", source: 7 })]);
  const slice = new Slice(Fragment.from(noted), 1, 1);
  assert.deepEqual(pieces(withoutKnownPlaces(slice, open(noted)).content.firstChild), ["a", "<kept>"]);
  assert.deepEqual(pieces(withoutKnownPlaces(slice, open(p("else"))).content.firstChild), ["a", "<kept>", "<kept>"]);
});

test("a copy does not end a section, but what was cut out does", () => {
  const end = p("end", { section: 0, align: "right" });
  const slice = new Slice(Fragment.from([end, p("next")]), 0, 0);
  const pasted = (doc) => own(withoutKnownPlaces(slice, doc).content.firstChild);
  assert.deepEqual(pasted(open(end)), { align: "right" });
  assert.deepEqual(pasted(open(p("else"))), { align: "right", section: 0 });
});

test("what was copied here comes back without a loss, elsewhere it does not", () => {
  const doc = open(), state = start(doc), view = { state, dragging: null };
  const slice = doc.slice(find(doc, "Step one"), find(doc, "Step two") + 4);
  props.transformCopied(slice, view);
  // A stand-in for the page. Only the attribute counts here.
  let key = null;
  const element = { appendChild: () => {}, setAttribute: (name, value) => void (key = name === "data-copy" ? value : key) };
  const page = { createDocumentFragment: () => ({ appendChild: () => {}, firstElementChild: element }) };
  props.clipboardSerializer.serializeFragment(Fragment.empty, { document: page });
  assert.ok(key);
  const foreign = new Slice(Fragment.from(p("foreign")), 1, 1);
  props.transformPastedHTML(`<p data-copy="${key}">`);
  assert.ok(props.transformPasted(foreign, view).eq(slice));
  props.transformPastedHTML('<p data-copy="other">');
  assert.ok(props.transformPasted(foreign, view).eq(foreign));
  // Another file has other styles and other numbers.
  open();
  props.transformPastedHTML(`<p data-copy="${key}">`);
  assert.ok(props.transformPasted(foreign, view).eq(foreign));
});

test("only links to somewhere outside are taken over", () => {
  assert.deepEqual(pastedLink("https://a.b"), { value: "https://a.b" });
  assert.deepEqual(pastedLink("MAILTO:a@b.c"), { value: "MAILTO:a@b.c" });
  for (const address of ["javascript:alert(1)", "#top", "page.html", "data:text/html,x", null]) {
    assert.equal(pastedLink(address), false, String(address));
  }
});
