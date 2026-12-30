import assert from "node:assert/strict";
import { test } from "node:test";
import { Counter, formatNumber, listPlace, numbers, numbersKey } from "../../App/Resources/Editor/lists.js";
import { cursor, open, p, press, select, start, type } from "./page.mjs";
import { indent, newParagraph, toggleList } from "../../App/Resources/Editor/commands.js";

/** What stands in front of each paragraph. */
const shown = (doc) => {
  const counter = new Counter(), all = [];
  doc.descendants((node) => {
    if (node.isTextblock) all.push(counter.next(node)?.text ?? "");
    return !node.isTextblock;
  });
  return all;
};

const point = (list, level = 0, words = "x") => p(words, { list, level });

test("counts in the ways of Word", () => {
  const cases = {
    decimal: ["1", "4", "28"], decimalZero: ["01", "04", "28"], lowerLetter: ["a", "d", "bb"],
    upperLetter: ["A", "D", "BB"], lowerRoman: ["i", "iv", "xxviii"], upperRoman: ["I", "IV", "XXVIII"],
    russianLower: ["а", "г", "я"], russianUpper: ["А", "Г", "Я"], ganada: ["가", "라", "하하"], chosung: ["ㄱ", "ㄹ", "ㅎㅎ"],
    decimalEnclosedCircle: ["①", "④", "28"], none: ["", "", ""], somethingNew: ["1", "4", "28"],
  };
  for (const [format, wanted] of Object.entries(cases)) {
    assert.deepEqual([1, 4, 28].map((number) => formatNumber(number, format)), wanted, format);
  }
  assert.equal(formatNumber(0, "lowerRoman"), "0");
  assert.equal(formatNumber(1949, "upperRoman"), "MCMXLIX");
});

test("begins inner levels anew", () => {
  const doc = open(
    point("number-1"), point("number-1", 1), point("number-1", 1), point("number-1"), point("number-1", 1), point("number-1", 2)
  );
  assert.deepEqual(shown(doc), ["1.", "a.", "b.", "2.", "a.", "i."]);
});

test("shows the numbers of all levels", () => {
  const doc = open(point("outline-1"), point("outline-1", 1), point("outline-1", 2), point("outline-1", 2), point("outline-1", 1));
  assert.deepEqual(shown(doc), ["1.", "1.1.", "1.1.1.", "1.1.2.", "1.2."]);
});

test("a level without the one above counts it as begun", () => {
  assert.deepEqual(shown(open(point("outline-1", 1), point("outline-1"))), ["1.1.", "2."]);
});

test("other paragraphs do not stop a list, another list does not go on with it", () => {
  assert.deepEqual(shown(open(point("2"), p("between"), point("2"), point("number-1"))), ["1.", "", "2.", "1."]);
});

test("the lists of the example file look as in Word", () => {
  const { doc } = start(open());
  assert.deepEqual(shown(doc).filter(Boolean), ["•", "•", "•", "1.", "2."]);
});

test("a list that the file does not know is no list", () => {
  open();
  assert.equal(listPlace(p("x", { list: "77" })), null);
  assert.equal(listPlace(p("x", { list: "number-9", level: 30 })).level, 8);
});

test("numbers follow every change", () => {
  let state = start(open(p("one"), p("two"), p("three")), numbers);
  const front = () => numbersKey.getState(state).find().map(({ type: { attrs } }) => attrs["data-number"]);
  assert.deepEqual(front(), []);
  state = press(select(state, "one", "three"), toggleList("number"));
  assert.deepEqual(front(), ["1.", "2.", "3."]);
  state = press(cursor(state, "two"), newParagraph);
  assert.deepEqual(front(), ["1.", "2.", "3.", "4."]);
  state = type(state, "new");
  assert.deepEqual(front(), ["1.", "2.", "3.", "4."]);
  state = press(state, indent(1));
  assert.deepEqual(front(), ["1.", "2.", "a.", "3."]);
  // Undoing a point by deleting the end of the one before.
  state = state.apply(state.tr.join(5));
  assert.deepEqual(front(), ["1.", "a.", "2."]);
});

test("the paragraph is stronger than the list, the list is stronger than the style", () => {
  const rule = (attrs) => {
    const { type: { attrs: found } } = numbersKey.getState(start(open(p("x", attrs)), numbers)).find()[0];
    return found.style;
  };
  assert.equal(rule({ list: "1", style: "ListParagraph" }), "margin-left:36pt;text-indent:-18pt;--hang:18pt");
  assert.equal(rule({ list: "1", indent: 54 }), "margin-left:54pt;text-indent:-18pt;--hang:18pt");
  assert.equal(rule({ list: "1", first: 0 }), "margin-left:36pt;text-indent:0pt;--hang:0pt");
});
