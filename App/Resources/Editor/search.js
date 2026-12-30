// Find and replace.
import { Plugin, PluginKey, TextSelection } from "prosemirror-state";
import { Decoration, DecorationSet } from "prosemirror-view";

// Every place keeps its number. So a letter that becomes two small ones stays as it is.
const fold = (text) =>
  Array.from({ length: text.length }, (_, index) => {
    const small = text[index].toLowerCase();
    return small.length === 1 ? small : text[index];
  }).join("");

const isLetter = (sign) => sign !== undefined && /[\p{L}\p{N}\p{M}_]/u.test(sign);

/** @returns {{from: number, to: number}[]} */
export function findAll(doc, query, { matchesCase = false, wholeWords = false } = {}) {
  const found = [];
  if (!query) return found;
  const wanted = matchesCase ? query : fold(query);
  doc.descendants((node, position) => {
    if (!node.isTextblock) return true;
    // Everything that is not text counts as one sign, as in the document.
    const text = node.textBetween(0, node.content.size, "\ufffc", "\ufffc");
    const folded = matchesCase ? text : fold(text);
    for (let start = folded.indexOf(wanted); start >= 0; ) {
      const end = start + wanted.length;
      const isRight = !wholeWords || (!isLetter(text[start - 1]) && !isLetter(text[end]));
      if (isRight) found.push({ from: position + 1 + start, to: position + 1 + end });
      start = folded.indexOf(wanted, isRight ? end : start + 1);
    }
    return false;
  });
  return found;
}

export const searchKey = new PluginKey("search");

/** How long somebody has to stop writing before the whole text is searched again. */
const PAUSE = 300;

const NOTHING = { query: "", options: {}, found: [], current: -1, set: DecorationSet.empty };

function result(doc, query, options, near) {
  const found = findAll(doc, query, options);
  if (!found.length) return { ...NOTHING, query, options };
  const next = found.findIndex(({ to }) => to > near);
  return withCurrent(doc, { query, options, found }, next < 0 ? 0 : next);
}

function withCurrent(doc, value, current) {
  const marks = value.found.map(({ from, to }, index) =>
    Decoration.inline(from, to, { class: index === current ? "found current" : "found" })
  );
  return { ...value, current, set: DecorationSet.create(doc, marks) };
}

/** The places as they are after somebody has written something. New ones are found in the next pause. */
function moved(old, { doc, mapping }) {
  const found = old.found
    .map(({ from, to }) => ({ from: mapping.map(from, 1), to: mapping.map(to, -1) }))
    .filter(({ from, to }) => to > from);
  return { ...old, found, current: Math.min(old.current, found.length - 1), set: old.set.map(mapping, doc), isOld: true };
}

/** Before somebody goes to another place, or replaces something. */
export const searchAgain = (state, dispatch) => {
  if (!searchKey.getState(state).isOld) return false;
  dispatch?.(state.tr.setMeta(searchKey, { isAgain: true }));
  return true;
};

export const search = new Plugin({
  key: searchKey,
  state: {
    init: () => NOTHING,
    apply(transaction, old) {
      const change = transaction.getMeta(searchKey);
      if (change?.query !== undefined) return result(transaction.doc, change.query, change.options, change.near);
      if (change?.current !== undefined) return withCurrent(transaction.doc, old, change.current);
      const isAgain = change?.near !== undefined || change?.isAgain;
      if (!old.query || (!transaction.docChanged && !isAgain)) return old;
      if (!isAgain) return moved(old, transaction);
      const near = change.near ?? transaction.mapping.map(old.found[old.current]?.from ?? 0);
      return result(transaction.doc, old.query, old.options, near);
    },
  },
  view: () => {
    let timer = null;
    return {
      update(view) {
        clearTimeout(timer);
        if (searchKey.getState(view.state).isOld) timer = setTimeout(() => searchAgain(view.state, view.dispatch), PAUSE);
      },
      destroy: () => clearTimeout(timer),
    };
  },
  props: { decorations: (state) => searchKey.getState(state).set },
});

/** An empty query ends the search. */
export const setSearch = (query, options = {}) => (state, dispatch) => {
  dispatch?.(state.tr.setMeta(searchKey, { query, options, near: state.selection.from }));
  return true;
};

/** Selects the current place, so that the page shows it. */
export const showFound = (state, dispatch) => {
  const { found, current } = searchKey.getState(state);
  if (current < 0) return false;
  const { from, to } = found[current];
  dispatch?.(state.tr.setSelection(TextSelection.create(state.doc, from, to)).scrollIntoView());
  return true;
};

/** @param direction 1: the next one, -1: the one before. After the last one comes the first. */
export const moveFound = (direction) => (state, dispatch) => {
  const { found, current } = searchKey.getState(state);
  if (!found.length) return false;
  dispatch?.(state.tr.setMeta(searchKey, { current: (current + direction + found.length) % found.length }));
  return true;
};

export const replaceFound = (text) => (state, dispatch) => {
  const { found, current } = searchKey.getState(state);
  if (current < 0) return false;
  const { from, to } = found[current];
  dispatch?.(replace(state.tr, text, from, to).setMeta(searchKey, { near: from + text.length }));
  return true;
};

export const replaceAllFound = (text) => (state, dispatch) => {
  const { found } = searchKey.getState(state);
  if (!found.length) return false;
  // From the end, so that the places further up stay right.
  const transaction = found.reduceRight((all, { from, to }) => replace(all, text, from, to), state.tr);
  dispatch?.(transaction.setMeta(searchKey, { isAgain: true }));
  return true;
};

/** The new text looks like the beginning of the old one. */
function replace(transaction, text, from, to) {
  if (!text) return transaction.delete(from, to);
  const { marks } = transaction.doc.nodeAt(from);
  return transaction.replaceWith(from, to, transaction.doc.type.schema.text(text, marks));
}
