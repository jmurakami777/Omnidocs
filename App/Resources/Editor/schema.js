// The kinds of things in a text. They are the same as in PageNode.swift.
import { Schema } from "prosemirror-model";
import { fontFamily, headingStyle, highlightColor, styleClass } from "./file.js";
import { pastedLink, pastedList } from "./paste.js";

const nothing = (...names) => Object.fromEntries(names.map((name) => [name, { default: null }]));

const points = (value) => `${value}pt`;

// Word measures from line to line of the font, a page from the size of the letters.
const LINE = 1.17;

function paragraphCSS({ align, line, before, after, indent, first, text, css }) {
  const rules = css ? [css] : [];
  // Only an empty paragraph uses these. See page.css.
  for (const { type, attrs } of text ?? []) {
    if (type === "size") rules.push(`--empty-size:${points(attrs.size)}`);
    if (type === "font") rules.push(`--empty-font:${fontFamily(attrs.value)}`);
  }
  if (align != null) rules.push(`text-align:${align}`);
  if (line != null) rules.push(`line-height:${line * LINE}`);
  if (before != null) rules.push(`margin-top:${points(before)}`);
  if (after != null) rules.push(`margin-bottom:${points(after)}`);
  if (indent != null) rules.push(`margin-left:${points(indent)}`);
  if (first != null) rules.push(`text-indent:${points(first)}`);
  return rules.join(";");
}

/** Only with what is there. The browser would write "null" otherwise. */
const attributes = (all) => Object.fromEntries(Object.entries(all).filter(([, value]) => value != null && value !== ""));

const BREAKS = { page: "Page break", column: "Column break" };

const nodes = {
  doc: { content: "block+" },
  text: { group: "inline" },

  paragraph: {
    content: "inline*",
    group: "block",
    attrs: nothing(
      "source", "style", "align", "line", "before", "after", "indent", "first", "list", "level", "page", "text",
      "section", "css"
    ),
    parseDOM: [
      // Other apps put a paragraph into every point.
      { tag: "li > p:first-child", getAttrs: (element) => pastedList(element.parentElement) },
      { tag: "li", getAttrs: (element) => (element.querySelector(":scope > p, :scope > div") ? false : pastedList(element)) },
      ...[1, 2, 3, 4, 5, 6].map((level) => ({ tag: "h" + level, getAttrs: () => ({ style: headingStyle(level) }) })),
      { tag: "p" },
    ],
    toDOM: ({ attrs }) => ["p", attributes({
      class: styleClass(attrs.style) + (attrs.page ? " new-page" : "") + (attrs.section != null ? " end-of-section" : ""),
      style: paragraphCSS(attrs),
    }), 0],
  },

  table: {
    content: "table_row+",
    group: "block",
    tableRole: "table",
    isolating: true,
    attrs: nothing("source", "css"),
    parseDOM: [{ tag: "table" }],
    toDOM: ({ attrs }) => ["table", attributes({ style: attrs.css }), ["tbody", 0]],
  },
  table_row: {
    content: "table_cell*",
    tableRole: "row",
    attrs: nothing("source"),
    parseDOM: [{ tag: "tr" }],
    toDOM: () => ["tr", 0],
  },
  table_cell: {
    content: "block+",
    tableRole: "cell",
    isolating: true,
    attrs: { ...nothing("source", "colwidth", "kind", "css"), colspan: { default: 1 }, rowspan: { default: 1 } },
    parseDOM: [{ tag: "td, th", getAttrs: ({ colSpan, rowSpan }) => ({ colspan: colSpan || 1, rowspan: rowSpan || 1 }) }],
    toDOM: ({ attrs }) => ["td", attributes({
      colspan: attrs.colspan === 1 ? null : attrs.colspan,
      rowspan: attrs.rowspan === 1 ? null : attrs.rowspan,
      class: attrs.kind,
      style: attrs.css,
    }), 0],
  },

  // Around other blocks, such as a content control of Word.
  group: {
    content: "block+",
    group: "block",
    isolating: true,
    attrs: nothing("source"),
    toDOM: () => ["section", { class: "group" }, 0],
  },
  kept_block: {
    group: "block",
    atom: true,
    attrs: { ...nothing("source", "kind"), label: { default: "" } },
    toDOM: ({ attrs }) => ["div", { class: `kept-block ${attrs.kind}` }, attrs.label],
  },

  pause: {
    inline: true,
    group: "inline",
    selectable: false,
    attrs: { kind: { default: "line" } },
    parseDOM: [{ tag: "br" }],
    toDOM: ({ attrs }) => (attrs.kind === "line" ? ["br"] : ["span", { class: "break" }, BREAKS[attrs.kind]]),
  },
  picture: {
    inline: true,
    group: "inline",
    draggable: true,
    attrs: { ...nothing("source", "media", "width", "height"), label: { default: "" } },
    toDOM: ({ attrs }) => ["img", {
      src: "media?" + encodeURIComponent(attrs.media),
      alt: attrs.label,
      style: `width:${points(attrs.width)};aspect-ratio:${attrs.width}/${attrs.height || 1}`,
    }],
  },
  kept: {
    inline: true,
    group: "inline",
    atom: true,
    attrs: { ...nothing("source", "kind"), label: { default: "" } },
    toDOM: ({ attrs }) => ["span", { class: `kept ${attrs.kind}` }, attrs.label || "\u25a1"],
  },
};

const styled = (attrs, rule) => ({ attrs, toDOM: (mark) => ["span", { style: rule(mark.attrs) }, 0] });

// The first ones are outside of the others. What is further inside wins.
const marks = {
  look: { attrs: { id: {} }, toDOM: (mark) => ["span", { class: "look" + mark.attrs.id }, 0] },
  link: {
    attrs: { value: {}, source: { default: null } },
    inclusive: false,
    parseDOM: [{ tag: "a[href]", getAttrs: (element) => pastedLink(element.getAttribute("href")) }],
    toDOM: (mark) => ["a", { title: mark.attrs.value }, 0],
  },
  comment: {
    attrs: { id: {} },
    inclusive: false,
    excludes: "",
    toDOM: (mark) => ["span", { class: "comment", "data-comment": mark.attrs.id }, 0],
  },
  font: styled({ value: {} }, ({ value }) => `font-family:${fontFamily(value)}`),
  size: styled({ size: {} }, ({ size }) => `font-size:${points(size)}`),
  color: styled({ value: {} }, ({ value }) => `color:${/^[0-9a-f]{6}$/i.test(value) ? "#" + value : "var(--ink)"}`),
  highlight: styled({ value: {} }, ({ value }) => `background-color:${highlightColor(value)}`),
  position: {
    attrs: { value: {} },
    parseDOM: [
      { tag: "sup", attrs: { value: "superscript" } },
      { tag: "sub", attrs: { value: "subscript" } },
    ],
    toDOM: ({ attrs: { value } }) => ["span", { class: value }, 0],
  },
  strike: {
    ...styled({ on: { default: true } }, ({ on }) => `text-decoration-line:${on ? "line-through" : "none"}`),
    parseDOM: [{ tag: "s, strike, del" }, { style: "text-decoration-line=line-through" }],
  },
  underline: {
    attrs: { value: { default: "single" } },
    parseDOM: [{ tag: "u, ins" }, { style: "text-decoration-line=underline" }],
    toDOM: ({ attrs: { value } }) => ["span", { class: `line line-${value.toLowerCase()}` }, 0],
  },
  italic: {
    ...styled({ on: { default: true } }, ({ on }) => `font-style:${on ? "italic" : "normal"}`),
    parseDOM: [{ tag: "i, em" }, { style: "font-style=italic" }],
  },
  bold: {
    ...styled({ on: { default: true } }, ({ on }) => `font-weight:${on ? "bold" : "normal"}`),
    parseDOM: [
      { tag: "b, strong", getAttrs: (element) => (element.style?.fontWeight === "normal" ? false : null) },
      { style: "font-weight", getAttrs: (value) => (/^(bold(er)?|[6-9]\d{2})$/.test(value) ? null : false) },
    ],
  },
};

export const schema = new Schema({ nodes, marks });
