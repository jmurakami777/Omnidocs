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

const sectionsOf = (doc) => {
  const found = new Map();
  doc.descendants((node, position) => {
    if (node.attrs.section != null) found.set(node.attrs.section, position + node.nodeSize - 1);
    return !node.isTextblock;
  });
  return found;
};

/**
 * The last paragraph of a section knows where the section ends. When it becomes one with the paragraph above, that
 * one takes over. Only when its end is deleted, the two sections become one.
 */
export const sections = new Plugin({
  appendTransaction(transactions, old, state) {
    if (!transactions.some(({ docChanged }) => docChanged)) return null;
    const before = sectionsOf(old.doc);
    if (!before.size) return null;
    const after = sectionsOf(state.doc);
    let transaction = null;
    for (const [section, end] of before) {
      if (after.has(section)) continue;
      const place = transactions.reduce(
        (result, { mapping }) => {
          const next = mapping.mapResult(result.pos, 1);
          return { pos: next.pos, deleted: result.deleted || next.deletedAfter };
        },
        { pos: end, deleted: false }
      );
      const $place = state.doc.resolve(place.pos);
      if (place.deleted || $place.parent.type !== nodes.paragraph || $place.parent.attrs.section != null) continue;
      transaction ??= state.tr;
      transaction.setNodeMarkup($place.before(), null, { ...$place.parent.attrs, section });
    }
    return transaction;
  },
});
