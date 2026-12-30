// Small rules that hold for every change.
import { Plugin } from "prosemirror-state";
import { schema } from "./schema.js";

const { nodes } = schema;

const marksOf = (node) => (node.attrs.text ?? []).map((mark) => schema.markFromJSON(mark));

/** Text that somebody writes into an empty paragraph looks like the end of that paragraph. */
export const emptyLook = new Plugin({
  appendTransaction(_, __, state) {
    const { empty, $from } = state.selection, paragraph = $from.parent;
    if (!empty || state.storedMarks || paragraph.type !== nodes.paragraph || paragraph.content.size) return null;
    const marks = marksOf(paragraph);
    return marks.length ? state.tr.setStoredMarks(marks) : null;
  },
});

/** The paragraphs that end a section, by its number. */
const endsOf = (doc) => {
  const found = new Map();
  doc.descendants((node, position) => {
    const { section } = node.attrs;
    if (section != null) found.set(section, [...(found.get(section) ?? []), position]);
    return !node.isTextblock;
  });
  return found;
};

/** What has become of a place in the text. */
const follow = (transactions, position, side) =>
  transactions.reduce(
    (place, { mapping }) => {
      const next = mapping.mapResult(place.pos, side);
      return {
        pos: next.pos,
        isBeforeGone: place.isBeforeGone || next.deletedBefore,
        isAfterGone: place.isAfterGone || next.deletedAfter,
        isAcrossGone: place.isAcrossGone || next.deletedAcross,
      };
    },
    { pos: position }
  );

/** The paragraph that ends the section now. Undefined when the section has become one with the next. */
function newEnd(transactions, { doc }, start, end, known) {
  const last = follow(transactions, end, -1);
  // The end is still there. The paragraph in front of it may be another one, or only a part of the old one.
  if (!last.isBeforeGone) return last.pos - doc.resolve(last.pos).nodeBefore.nodeSize;
  // The paragraph goes on with the text of the next section.
  const first = follow(transactions, start, 1);
  if (last.isAcrossGone && !first.isAfterGone) return known.filter((place) => place !== first.pos).at(-1);
  // Its attributes have changed, or it has moved, or it is gone.
  return known.at(-1);
}

/**
 * The last paragraph of a section knows that the section ends there. It has to be the right one after every change:
 * when it is divided, when it becomes one with its neighbors, and when it moves.
 */
export const sections = new Plugin({
  appendTransaction(transactions, old, state) {
    if (!transactions.some(({ docChanged }) => docChanged)) return null;
    const before = endsOf(old.doc);
    if (!before.size) return null;
    const after = endsOf(state.doc), changes = new Map();
    for (const [section, [start]] of before) {
      const known = after.get(section) ?? [];
      const end = newEnd(transactions, state, start, start + old.doc.nodeAt(start).nodeSize, known);
      for (const place of known) if (place !== end && !changes.has(place)) changes.set(place, null);
      if (end !== undefined && !known.includes(end)) changes.set(end, section);
    }
    if (!changes.size) return null;
    const transaction = state.tr;
    for (const [place, section] of changes) {
      transaction.setNodeMarkup(place, null, { ...state.doc.nodeAt(place).attrs, section });
    }
    return transaction;
  },
});
