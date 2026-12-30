// Word writes no numbers into the text, only the name of the list. They are counted here and shown in front.
import { Plugin, PluginKey } from "prosemirror-state";
import { Decoration, DecorationSet } from "prosemirror-view";
import { listClass, listOf, styleOf } from "./file.js";

const letters = (number, first, count) =>
  String.fromCodePoint(first + ((number - 1) % count)).repeat(Math.ceil(number / count));

function roman(number) {
  const signs = [
    [1000, "m"], [900, "cm"], [500, "d"], [400, "cd"], [100, "c"], [90, "xc"], [50, "l"], [40, "xl"], [10, "x"],
    [9, "ix"], [5, "v"], [4, "iv"], [1, "i"],
  ];
  let text = "";
  for (const [value, sign] of signs) {
    while (number >= value) {
      text += sign;
      number -= value;
    }
  }
  return text;
}

const HANGUL = "가나다라마바사아자차카타파하";
const JAMO = "ㄱㄴㄷㄹㅁㅂㅅㅇㅈㅊㅋㅌㅍㅎ";
// Without the letters that are not used for counting.
const RUSSIAN = "абвгдежзиклмнопрстуфхцчшщэюя";
const pick = (signs, number) => signs[(number - 1) % signs.length].repeat(Math.ceil(number / signs.length));

/** One number in the way of Word's names for formats. */
export function formatNumber(number, format) {
  if (number < 1) return format === "none" ? "" : String(number);
  switch (format) {
    case "none": return "";
    case "decimalZero": return String(number).padStart(2, "0");
    case "lowerLetter": return letters(number, 97, 26);
    case "upperLetter": return letters(number, 65, 26);
    case "lowerRoman": return roman(number);
    case "upperRoman": return roman(number).toUpperCase();
    case "russianLower": return pick(RUSSIAN, number);
    case "russianUpper": return pick(RUSSIAN, number).toUpperCase();
    case "ganada": return pick(HANGUL, number);
    case "chosung": return pick(JAMO, number);
    case "decimalEnclosedCircle": return number <= 20 ? String.fromCodePoint(0x245f + number) : String(number);
    default: return String(number);
  }
}

/** The list and the level of a paragraph. Also when only its style has one. */
export function listPlace({ attrs }) {
  const { layout } = styleOf(attrs.style);
  const name = attrs.list ?? layout.list;
  if (!name) return null;
  const list = listOf(name);
  const level = Math.min(attrs.level ?? layout.level ?? 0, (list?.levels.length ?? 0) - 1);
  return level < 0 ? null : { name, list, level };
}

/** Counts through a text from top to bottom. */
export class Counter {
  constructor() {
    this.groups = new Map();
    this.seen = new Set();
  }

  /** What stands in front of this paragraph. Null: nothing. */
  next(node) {
    const place = listPlace(node);
    if (!place) return null;
    const { name, list, level } = place;
    const group = list.group || name;
    let counts = this.groups.get(group);
    if (!counts) this.groups.set(group, (counts = []));
    if (!this.seen.has(name)) {
      this.seen.add(name);
      for (const index of list.restarts ?? []) counts[index] = undefined;
    }
    counts[level] = counts[level] === undefined ? list.levels[level].start : counts[level] + 1;
    // Everything further inside begins anew.
    counts.length = level + 1;
    const definition = list.levels[level];
    if (definition.format === "bullet") return { ...place, text: definition.text, definition };
    const text = definition.text.replace(/%([1-9])/g, (_, digit) => {
      const index = digit - 1;
      if (counts[index] === undefined) counts[index] = list.levels[index]?.start ?? 1;
      return formatNumber(counts[index], list.levels[index]?.format);
    });
    return { ...place, text, definition };
  }
}

function decorate(node, position, { name, level, text, definition }) {
  const { layout } = styleOf(node.attrs.style);
  // The place of a list is stronger than the style, but weaker than what the paragraph says itself.
  const isOwn = node.attrs.list != null || layout.list == null;
  const indent = node.attrs.indent ?? (isOwn ? definition.indent : layout.indent ?? definition.indent) ?? 0;
  const first = node.attrs.first ?? (isOwn ? definition.first : layout.first ?? definition.first) ?? 0;
  const rules = [`margin-left:${indent}pt`, `text-indent:${first}pt`, `--hang:${Math.max(0, -first)}pt`];
  return Decoration.node(position, position + node.nodeSize, {
    class: `numbered ${listClass(name, level)}`, "data-number": text, style: rules.join(";"),
  });
}

function decorations(doc) {
  const counter = new Counter();
  const found = [];
  doc.descendants((node, position) => {
    if (!node.isTextblock) return true;
    const number = counter.next(node);
    if (number) found.push(decorate(node, position, number));
    return false;
  });
  return DecorationSet.create(doc, found);
}

/** Typing inside a paragraph cannot change a number. */
function changesOnlyText(transaction) {
  return transaction.steps.every((step, index) => {
    const { from, to, slice } = step;
    if (from === undefined || step.gapFrom !== undefined || step.mark || (slice && (slice.openStart || slice.openEnd)))
      return Boolean(step.mark);
    const doc = transaction.docs[index];
    const place = doc.resolve(from);
    return place.parent.isTextblock && place.sameParent(doc.resolve(to)) && !slice.content.firstChild?.isBlock;
  });
}

export const numbersKey = new PluginKey("numbers");

export const numbers = new Plugin({
  key: numbersKey,
  state: {
    init: (_, state) => decorations(state.doc),
    apply(transaction, old) {
      if (!transaction.docChanged) return old;
      return changesOnlyText(transaction) ? old.map(transaction.mapping, transaction.doc) : decorations(transaction.doc);
    },
  },
  props: { decorations: (state) => numbersKey.getState(state) },
});
