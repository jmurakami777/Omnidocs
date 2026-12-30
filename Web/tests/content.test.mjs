import assert from "node:assert/strict";
import { test } from "node:test";
import { encode, Original, readBlocks, restoreBlocks, writeBlocks } from "../../App/Resources/Editor/content.js";
import { find, open, paragraph, press, rich, select, selectNode, start, type } from "./page.mjs";
import { toggle } from "../../App/Resources/Editor/commands.js";
import { addRowAfter } from "../../App/Resources/Editor/tables.js";

const opened = () => {
  const doc = open();
  return { original: new Original(doc), state: start(doc) };
};

const numbers = (blocks) => blocks.map(({ same }) => same);

test("reads every kind of content", () => {
  const kinds = new Set();
  open().descendants((node) => void kinds.add(node.type.name));
  for (const kind of ["paragraph", "table", "table_row", "table_cell", "picture", "kept", "pause"]) assert.ok(kinds.has(kind), kind);
});

test("sends only numbers when nothing has changed", () => {
  const { original, state } = opened();
  const blocks = writeBlocks(state.doc, original);
  assert.deepEqual(blocks, rich().blocks.map(({ attrs }) => ({ same: attrs.source })));
});

test("sends only the paragraph that has changed", () => {
  const { original, state } = opened();
  const { doc } = type(select(state, "Step two"), "Ädim 2 – второй шаг – 둘째");
  const blocks = writeBlocks(doc, original);
  const changed = blocks.filter(({ same }) => same === undefined);
  assert.equal(changed.length, 1);
  assert.equal(changed[0].attrs.source, 15);
  assert.equal(changed[0].content[0].text, "Ädim 2 – второй шаг – 둘째");
});

test("what is changed and changed back counts as unchanged", () => {
  const { original, state } = opened();
  const away = type(select(state, "Step two"), "Ädim");
  const { doc } = type(select(away, "Ädim"), "Step two");
  assert.ok(writeBlocks(doc, original).every(({ same }) => same !== undefined));
});

test("only the first copy is the original", () => {
  const { original, state } = opened();
  const copy = paragraph(state.doc, "Step two");
  const doc = state.apply(state.tr.insert(state.doc.content.size, copy)).doc;
  const blocks = writeBlocks(doc, original);
  assert.equal(blocks.at(-1).same, undefined);
  assert.equal(blocks.at(-1).attrs.source, 15);
  assert.equal(numbers(blocks).filter((same) => same === 15).length, 1);
});

test("a copied picture does not count as the original", () => {
  const { original, state } = opened();
  let picture = null;
  state.doc.descendants((node) => void (picture ??= node.type.name === "picture" ? node : null));
  // In front of the original, and in a paragraph that is sent as a whole.
  const doc = state.apply(state.tr.insert(find(state.doc, "First point"), picture)).doc;
  const blocks = writeBlocks(doc, original);
  const first = blocks.find((block) => block.attrs?.source === 11);
  assert.equal(first.content[0].attrs.source, picture.attrs.source);
  // Its paragraph cannot be "the same" any more, because the picture has already been used.
  assert.equal(numbers(blocks).includes(38), false);
});

test("a table only sends what is new in it", () => {
  const { original, state } = opened();
  const { doc } = type(select(state, "R2 C2"), "new");
  const { type: kind, attrs, content } = writeBlocks(doc, original).find((block) => block.type === "table");
  assert.equal(kind, "table");
  assert.equal(attrs.source, 17);
  assert.equal(content[0].same, 18);
  assert.equal(content[2].same, 32);
  assert.deepEqual(content[1].content[0], { same: 25, attrs: { colspan: 1, rowspan: 1, colwidth: [156] } });
  assert.equal(content[1].content[1].content[0].content[0].text, "new");
  assert.deepEqual(content[1].content[2], { same: 29, attrs: { colspan: 1, rowspan: 2, colwidth: [156] } });
});

test("a new row has no numbers", () => {
  const { original, state } = opened();
  const { doc } = press(select(state, "R1 C1"), addRowAfter);
  const { content } = writeBlocks(doc, original).find((block) => block.type === "table");
  assert.equal(content.length, 4);
  assert.equal(content[1].attrs.source, null);
  for (const cell of content[1].content) {
    assert.equal(cell.attrs.source, null);
    assert.equal(cell.content[0].attrs.source, null);
  }
});

test("goes through the page and back without a loss", () => {
  const { original, state } = opened();
  // Changes something in every paragraph, so that all of them are sent.
  let transaction = state.tr;
  state.doc.descendants((node, position) => {
    if (node.isTextblock) transaction = transaction.setNodeMarkup(position, null, { ...node.attrs, indent: 7 });
  });
  const sent = JSON.parse(encode({ blocks: writeBlocks(transaction.doc, original) })).blocks;
  const clean = (node) => {
    const { css, section, indent, ...attrs } = node.attrs ?? {};
    const all = Object.entries(attrs).filter(([, value]) => value !== null && value !== undefined && value !== "");
    const isSpan = ([name, value]) => /span$/.test(name) && value === 1;
    return {
      type: node.type, text: node.text, marks: node.marks ?? [],
      attrs: Object.fromEntries(all.filter((entry) => !isSpan(entry)).sort()), content: (node.content ?? []).map(clean),
    };
  };
  assert.deepEqual(sent.map(clean), rich().blocks.map(clean));
});

test("brings back a changed text from what the app has got", () => {
  const { original, state } = opened();
  let next = type(select(state, "Step two"), "Ädim 2 – второй шаг – 둘째");
  next = press(select(next, "R2 C2"), toggle("bold"), addRowAfter);
  const copy = paragraph(next.doc, "First point");
  next = next.apply(next.tr.insert(0, copy));
  next = next.apply(next.tr.delete(next.doc.content.size - next.doc.lastChild.nodeSize, next.doc.content.size));
  const sent = encode({ blocks: writeBlocks(next.doc, original) });
  const restored = restoreBlocks(JSON.parse(sent).blocks, original);
  restored.check();
  assert.ok(restored.eq(next.doc));
  // From here on the same is sent as before.
  assert.equal(encode({ blocks: writeBlocks(restored, original) }), sent);
});

test("a text that belongs to another file is not brought back", () => {
  const { original } = opened();
  assert.throws(() => restoreBlocks([{ same: 12345 }], original));
});

test("leaves out what is not there", () => {
  assert.equal(encode({ a: null, b: [1, { c: null, d: "" }] }), '{"b":[1,{"d":""}]}');
});

test("refuses content that the page does not know", () => {
  open();
  assert.throws(() => readBlocks([{ type: "video" }]));
  assert.throws(() => readBlocks([{ type: "table", content: [{ type: "paragraph" }] }]).check());
});

test("a selected picture can be deleted without touching its paragraph", () => {
  const { original, state } = opened();
  let place = null;
  state.doc.descendants((node, position) => void (place ??= node.type.name === "picture" ? position : null));
  const { doc } = state.apply(selectNode(state, place).tr.deleteSelection());
  const block = writeBlocks(doc, original).find(({ attrs }) => attrs?.source === 38);
  assert.equal(block.content, undefined);
});
