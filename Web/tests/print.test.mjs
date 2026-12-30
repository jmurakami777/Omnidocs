import assert from "node:assert/strict";
import { test } from "node:test";
import { partsOf } from "../../App/Resources/Editor/print.js";
import { schema } from "../../App/Resources/Editor/schema.js";
import { open, p } from "./page.mjs";

const end = (words, section) => p(words, { section });

test("a text without sections is one part", () => {
  assert.deepEqual(partsOf(open(p("one"), p("two"))), [{ section: null, from: 0, to: 2 }]);
});

test("each section is a part, also when it ends in a group", () => {
  const group = schema.nodes.group.create(null, [end("two", 1), p("rest")]);
  assert.deepEqual(partsOf(open(p("one"), end("end", 0), group, p("three"))), [
    { section: 0, from: 0, to: 2 }, { section: 1, from: 2, to: 3 }, { section: null, from: 3, to: 4 },
  ]);
});

test("nothing comes after an end at the very bottom", () => {
  assert.deepEqual(partsOf(open(end("one", 0))), [{ section: 0, from: 0, to: 1 }]);
});
