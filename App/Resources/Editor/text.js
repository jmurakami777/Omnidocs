// The text without its look: for other apps, for a file, and for counting.
import { Counter } from "./lists.js";

function lineOf(node) {
  let text = "";
  node.forEach((child) => {
    if (child.isText) text += child.text;
    else if (child.type.name === "pause") text += "\n";
    else if (child.type.name === "kept" && child.attrs.kind !== "deleted") text += child.attrs.label;
  });
  return text;
}

/** @param parent the text, or a piece of it. */
export function plainText(parent) {
  const counter = new Counter();
  const write = (node) => {
    if (node.isTextblock) {
      const number = counter.next(node);
      return (number ? number.text + "\t" : "") + lineOf(node);
    }
    if (node.isText) return node.text;
    if (node.type.name === "kept_block") return node.attrs.label;
    const parts = [];
    node.forEach((child) => parts.push(write(child)));
    if (node.type.name === "table_cell") return parts.join(" ");
    return parts.join(node.type.name === "table_row" ? "\t" : "\n");
  };
  const parts = [];
  parent.forEach((node) => parts.push(write(node)));
  return parts.join("\n");
}

// Chinese and Japanese have no spaces between words. Word counts their signs.
const SIGN = /[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}]/gu;

export function countWords(text) {
  let words = 0;
  for (const part of text.split(/\s+/u)) {
    if (!part) continue;
    const signs = part.match(SIGN);
    words += signs ? signs.length + part.split(SIGN).filter((rest) => /[\p{L}\p{N}]/u.test(rest)).length : 1;
  }
  return words;
}

/** Words, letters with and without spaces, and paragraphs that are not empty. */
export function count(doc) {
  const total = { words: 0, characters: 0, withSpaces: 0, paragraphs: 0 };
  doc.descendants((node) => {
    if (!node.isTextblock) return true;
    const text = lineOf(node);
    if (!text.trim()) return false;
    total.words += countWords(text);
    total.withSpaces += [...text.replace(/\n/g, "")].length;
    total.characters += [...text.replace(/\s/gu, "")].length;
    total.paragraphs += 1;
    return false;
  });
  return total;
}
