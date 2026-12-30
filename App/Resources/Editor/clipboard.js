// Copy, cut and paste. Inside of one text nothing gets lost.
import { DOMSerializer, Fragment, Slice } from "prosemirror-model";
import { Plugin } from "prosemirror-state";
import { fileToken, styleOf } from "./file.js";
import { schema } from "./schema.js";
import { plainText } from "./text.js";

// The last thing that was copied here. Its key is in the clipboard, so that we recognize it when it comes back.
let copied = null;
let comesBack = false;

class Serializer extends DOMSerializer {
  serializeFragment(fragment, options, target) {
    const dom = super.serializeFragment(fragment, options, target);
    if (!target && copied) dom.firstElementChild?.setAttribute("data-copy", copied.key);
    return dom;
  }
}

// For other apps: headings are headings.
const { nodes, marks } = DOMSerializer.fromSchema(schema);
const paragraph = (node) => {
  const [, attributes, hole] = nodes.paragraph(node);
  const heading = headingLevel(node);
  return [heading ? "h" + heading : "p", { style: attributes.style ?? "" }, hole];
};

function headingLevel({ attrs }) {
  const level = styleOf(attrs.style).heading;
  return level && level <= 6 ? level : null;
}

const serializer = new Serializer({ ...nodes, paragraph }, marks);

/** Lines of plain text become paragraphs that look like the one around them. */
function readLines(text, $context) {
  const { attrs, type } = $context.parent;
  const look = { ...attrs, source: null, section: null, page: null };
  const textMarks = $context.marks();
  const lines = text.replace(/\r\n?/g, "\n").split("\n");
  // The end of the last line is not another one.
  if (lines.length > 1 && !lines[lines.length - 1]) lines.pop();
  const parts = lines.map((line) => type.create(look, line ? schema.text(line, textMarks) : null));
  return new Slice(Fragment.from(parts), 1, 1);
}

const isNote = ({ type, attrs }) => type === schema.nodes.kept && attrs.kind === "note";

/** Comments, footnotes and ends of sections belong to one place. Only text that was cut out may bring them along. */
export function withoutKnownPlaces(slice, doc) {
  const comments = new Set(), sections = new Set(), notes = new Set();
  doc.descendants((node) => {
    for (const mark of node.marks) if (mark.type === schema.marks.comment) comments.add(mark.attrs.id);
    if (node.attrs.section != null) sections.add(node.attrs.section);
    if (isNote(node)) notes.add(node.attrs.source);
  });
  if (!comments.size && !sections.size && !notes.size) return slice;
  const clean = (fragment) => {
    const children = [];
    fragment.forEach((node) => {
      if (isNote(node) && notes.has(node.attrs.source)) return;
      const attrs = sections.has(node.attrs.section) ? { ...node.attrs, section: null } : node.attrs;
      const kept = node.marks.filter((mark) => mark.type !== schema.marks.comment || !comments.has(mark.attrs.id));
      children.push(node.isText ? node.mark(kept) : node.type.create(attrs, clean(node.content), kept));
    });
    return Fragment.from(children);
  };
  return new Slice(clean(slice.content), slice.openStart, slice.openEnd);
}

export const clipboard = new Plugin({
  props: {
    transformCopied(slice) {
      copied = { key: Math.random().toString(36).slice(2), token: fileToken(), slice };
      return slice;
    },
    clipboardSerializer: serializer,
    clipboardTextSerializer: (slice) => plainText(slice.content),
    clipboardTextParser: (text, $context) => ($context.parent.isTextblock ? readLines(text, $context) : null),
    transformPastedHTML(html) {
      comesBack = copied !== null && copied.token === fileToken() && html.includes(`data-copy="${copied.key}"`);
      return html;
    },
    transformPasted(slice, view) {
      const own = comesBack ? copied.slice : slice;
      comesBack = false;
      // Text that is being dragged to another place is still in the old one.
      return view.dragging?.move ? own : withoutKnownPlaces(own, view.state.doc);
    },
  },
});
