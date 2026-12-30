// What the opened file says about its styles, lists and fonts. It does not change while a text is open.
const EMPTY = { styles: [], looks: [], lists: {}, papers: [], fonts: {}, highlights: {}, standard: null };

let content = EMPTY;
let numbers = new Map();
let listNumbers = new Map();
// Belongs to one opened text. Copied paragraphs carry it, so that they are only put back into the same text.
let token = "";

export function openFile(file) {
  content = { ...EMPTY, ...file };
  numbers = new Map(content.styles.map((style, index) => [style.id, index]));
  listNumbers = new Map(Object.keys(content.lists).map((name, index) => [name, index]));
  token = Math.random().toString(36).slice(2);
}

export const file = () => content;
export const fileToken = () => token;

/** The style of a paragraph. One that the file does not know counts as ordinary text. */
export function styleOf(id) {
  return content.styles[numbers.get(id) ?? numbers.get(content.standard)] ?? { id: null, layout: {}, text: [] };
}

/** The style of a file for headings of this level, whatever it is called. */
export const headingStyle = (level) => content.styles.find(({ heading }) => heading === level)?.id ?? null;

export const styleClass = (id) => "s" + (numbers.get(id) ?? numbers.get(content.standard) ?? "");

/** Lists that the editor has begun are named after their kind: "bullet-1". */
const listName = (name) => (name in content.lists ? name : String(name).split("-")[0]);

export const listOf = (name) => content.lists[listName(name)];

export const listClass = (name, level) => `list${listNumbers.get(listName(name))}-${level}`;

export const fontFamily = (name) => content.fonts[name] ?? JSON.stringify(String(name).replace(/[^\p{L}\p{N} ._-]/gu, ""));

export const highlightColor = (name) =>
  /^#[0-9a-f]{6}$/i.test(name) ? name : content.highlights[name] ?? "transparent";

/** The rules for all styles and all special looks of this file. The values come checked from the app. */
export function styleRules() {
  return [
    ...content.styles.map((style, index) => `.s${index}{${style.css ?? ""}}`),
    ...content.looks.map((look, index) => `.look${index}{${look.css ?? ""}}`),
    ...Object.keys(content.lists).flatMap((name) =>
      content.lists[name].levels.map(({ css }, level) => `.${listClass(name, level)}::before{${css ?? ""}}`)
    ),
  ];
}
