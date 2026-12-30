import assert from "node:assert/strict";
import { test } from "node:test";
import { count, countWords, plainText } from "../../App/Resources/Editor/text.js";
import { cell, open, p, row, table } from "./page.mjs";

test("counts words like Word", () => {
  const cases = {
    "": 0, "   ": 0, "one": 1, "one two\u00a0three": 3, "well-known, e.g.": 2, "– and –": 3,
    "Türkmençe mysal": 2, "Пример текста": 2, "예시 문서입니다": 2, "日本語": 3, "漢字 and かな": 5, "PDF文書": 3,
  };
  for (const [text, words] of Object.entries(cases)) assert.equal(countWords(text), words, text);
});

test("counts the whole text", () => {
  const doc = open(p("Ýaş çözgüt"), p(), p("a b", { list: "2", level: 0 }), table(row("c", "d 😀")));
  assert.deepEqual(count(doc), { words: 7, characters: 14, withSpaces: 17, paragraphs: 4 });
});

test("writes a text without its look", () => {
  const doc = open(
    p("Title", { style: "Heading1" }), p("one", { list: "2", level: 0 }), p("two", { list: "2", level: 0 }), p(),
    table(row("a", cell([p("b"), p("c")])), row("d", "e")), p("end")
  );
  assert.equal(plainText(doc), "Title\n1.\tone\n2.\ttwo\n\na\tb c\nd\te\nend");
});

test("writes things as their labels, but nothing that was deleted", () => {
  const lines = plainText(open()).split("\n");
  assert.ok(lines.includes("Name: Aýna Öwezowa."));
  assert.ok(lines.includes("This sentence has a word that is going to be. Inserted later."));
  assert.ok(lines.includes("1.\tStep one"));
});
