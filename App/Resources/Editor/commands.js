// What the buttons of the app do.
import { splitBlockAs } from "prosemirror-commands";
import { NodeSelection, TextSelection } from "prosemirror-state";
import { file, styleOf } from "./file.js";
import { listPlace } from "./lists.js";
import { newListName } from "./paste.js";
import { schema } from "./schema.js";

const { marks, nodes } = schema;

// MARK: Text

const FLAGS = { bold: "on", italic: "on", strike: "on", underline: "value" };

/** The value that text has without a mark of its own: from its special look, or from the style of the paragraph. */
function inherited(name, textMarks, paragraph) {
  const key = name === "size" ? "size" : FLAGS[name] ?? "value";
  const look = textMarks.find((mark) => mark.type === marks.look);
  const find = (list) => list?.find((mark) => mark.type === name)?.attrs[key];
  return find(look && file().looks[look.attrs.id]?.text) ?? find(styleOf(paragraph?.attrs.style).text) ?? null;
}

const isOn = (name, value) => (name === "underline" ? value != null && value !== "none" : value === true);

/** The value of a mark on some text. */
export function valueOf(name, textMarks, paragraph) {
  const key = name === "size" ? "size" : FLAGS[name] ?? "value";
  return textMarks.find((mark) => mark.type.name === name)?.attrs[key] ?? inherited(name, textMarks, paragraph);
}

/** Every piece of the selected text with its paragraph. */
function selectedText(state) {
  const pieces = [];
  for (const { $from, $to } of state.selection.ranges) {
    state.doc.nodesBetween($from.pos, $to.pos, (node, position, parent) => {
      if (!node.isInline) return true;
      const from = Math.max(position, $from.pos), to = Math.min(position + node.nodeSize, $to.pos);
      if (from < to) pieces.push({ node, from, to, paragraph: parent });
      return false;
    });
  }
  return pieces;
}

/** Marks at the cursor, for the text that comes next. */
const cursorMarks = (state) => state.storedMarks ?? state.selection.$from.marks();

/**
 * Sets a mark, or removes it when the text looks like that anyway.
 * @param value null: as the style wants it.
 */
export function setMark(name, value) {
  const type = marks[name];
  const key = name === "size" ? "size" : FLAGS[name] ?? "value";
  const wanted = (textMarks, paragraph) => {
    if (value == null) return null;
    const base = inherited(name, textMarks, paragraph);
    const isUsual = FLAGS[name] ? isOn(name, base) === isOn(name, value) : base === value;
    return isUsual ? null : type.create({ [key]: value });
  };
  const change = (textMarks, paragraph) => {
    const mark = wanted(textMarks, paragraph);
    return mark ? mark.addToSet(textMarks) : type.removeFromSet(textMarks);
  };
  return changeText(
    (transaction, { node, from, to, paragraph }) => {
      const mark = wanted(node.marks, paragraph);
      if (mark) transaction.addMark(from, to, mark);
      else transaction.removeMark(from, to, type);
    },
    change
  );
}

/**
 * Changes the look of the selected text. An empty paragraph, and the end of one that is selected as a whole,
 * remember the look for the text that somebody writes there.
 */
const changeText = (changePiece, changeMarks) => (state, dispatch) => {
  if (!dispatch) return true;
  const transaction = state.tr, { empty, $from, from, to } = state.selection;
  for (const piece of selectedText(state)) changePiece(transaction, piece);
  for (const { node, position } of selectedParagraphs(state)) {
    const isWhole = from <= position + 1 && position + 1 + node.content.size <= to;
    if (!isWhole) continue;
    const old = (node.attrs.text ?? []).map((mark) => schema.markFromJSON(mark));
    const text = changeMarks(old, node).map((mark) => mark.toJSON());
    if (text.length || old.length) transaction.setNodeMarkup(position, null, { ...node.attrs, text });
  }
  // The last step, because every other one forgets it.
  if (empty) transaction.setStoredMarks(changeMarks(cursorMarks(state), $from.parent));
  dispatch(transaction);
  return true;
};

/** Whether all of the selected text has it. */
export function hasMark(state, name) {
  if (state.selection.empty) return isOn(name, valueOf(name, cursorMarks(state), state.selection.$from.parent));
  const pieces = selectedText(state).filter(({ node }) => node.isText);
  return pieces.length > 0 && pieces.every(({ node, paragraph }) => isOn(name, valueOf(name, node.marks, paragraph)));
}

export const toggle = (name) => (state, dispatch) => {
  const on = !hasMark(state, name);
  return setMark(name, name === "underline" ? (on ? "single" : "none") : on)(state, dispatch);
};

/** Superscript and subscript exclude each other. */
export const togglePosition = (value) => (state, dispatch) =>
  setMark("position", currentValue(state, "position") === value ? "baseline" : value)(state, dispatch);

/** The value that all of the selected text has. Undefined when it differs. */
export function currentValue(state, name) {
  if (state.selection.empty) return valueOf(name, cursorMarks(state), state.selection.$from.parent);
  const values = new Set(
    selectedText(state).filter(({ node }) => node.isText).map(({ node, paragraph }) => valueOf(name, node.marks, paragraph))
  );
  return values.size === 1 ? [...values][0] : undefined;
}

const isNoLook = ({ type }) => type === marks.link || type === marks.comment;

/** Back to the look of the style. Links and comments stay. */
export const clearFormat = changeText(
  (transaction, { node, from, to }) => {
    for (const mark of node.marks) if (!isNoLook(mark)) transaction.removeMark(from, to, mark);
  },
  (textMarks) => textMarks.filter(isNoLook)
);

// MARK: Paragraphs

/** Every paragraph that the selection touches. */
export function selectedParagraphs(state) {
  const found = new Map();
  for (const { $from, $to } of state.selection.ranges) {
    state.doc.nodesBetween($from.pos, $to.pos, (node, position) => {
      if (node.type === nodes.paragraph) found.set(position, node);
      return !node.isTextblock;
    });
  }
  return [...found].map(([position, node]) => ({ position, node }));
}

/** @param change gets a paragraph and says which attributes are new. */
export const changeParagraphs = (change) => (state, dispatch) => {
  const paragraphs = selectedParagraphs(state);
  if (!paragraphs.length) return false;
  if (dispatch) {
    const transaction = state.tr;
    for (const { position, node } of paragraphs) {
      transaction.setNodeMarkup(position, null, { ...node.attrs, ...change(node) });
    }
    dispatch(transaction);
  }
  return true;
};

/** The value of a paragraph, whoever has decided it. */
export const layoutValue = (node, name) => node.attrs[name] ?? styleOf(node.attrs.style).layout[name] ?? null;

/** Sets a value, or leaves it to the style when that wants the same. */
export const setLayout = (values) =>
  changeParagraphs((node) => {
    const { layout } = styleOf(node.attrs.style);
    return Object.fromEntries(
      Object.entries(values).map(([name, value]) => [name, value === (layout[name] ?? null) ? null : value])
    );
  });

/** A style brings its own layout. What was set by hand for this paragraph goes, as in Word. */
export const setStyle = (id) => (state, dispatch) =>
  changeParagraphs((node) => ({
    style: id === file().standard ? null : id,
    align: null, line: null, before: null, after: null, indent: null, first: null,
    ...(styleOf(id).heading ? { list: null, level: null } : {}),
    page: node.attrs.page,
  }))(state, dispatch);

const STEP = 36;

/** Lists change their level, other paragraphs move by half an inch. */
export const indent = (direction) =>
  changeParagraphs((node) => {
    const place = listPlace(node);
    if (place) {
      const level = Math.min(Math.max(place.level + direction, 0), place.list.levels.length - 1);
      return { list: place.name, level, indent: null, first: null };
    }
    return { indent: Math.max(0, (layoutValue(node, "indent") ?? 0) + direction * STEP) || null };
  });

// MARK: Lists

/** The list right in front of a paragraph. */
function neighbour(state, position) {
  const place = state.doc.resolve(position);
  const before = place.nodeBefore;
  return before?.type === nodes.paragraph ? listPlace(before) : null;
}

export const kindOf = (place) => (place?.list.levels[place.level].format === "bullet" ? "bullet" : place ? "number" : null);

/** @param kind "bullet", "number" or "outline". */
export const toggleList = (kind) => (state, dispatch) => {
  const paragraphs = selectedParagraphs(state);
  if (!paragraphs.length) return false;
  const isBullet = kind === "bullet";
  const isThere = paragraphs.every(({ node }) => {
    const place = listPlace(node);
    return place && (kindOf(place) === "bullet") === isBullet;
  });
  if (isThere) return leaveList(state, dispatch);
  // Goes on with the list above when it is of the same kind.
  const above = neighbour(state, paragraphs[0].position);
  const goesOn = above && (kindOf(above) === "bullet") === isBullet && kind !== "outline";
  const name = goesOn ? above.name : newListName(kind);
  return changeParagraphs((node) => ({
    list: name, level: listPlace(node)?.level ?? (goesOn ? above.level : 0), indent: null, first: null,
  }))(state, dispatch);
};

export const leaveList = (state, dispatch) =>
  changeParagraphs((node) => ({
    // An empty name takes a paragraph out of the list of its style.
    list: styleOf(node.attrs.style).layout.list ? "" : null, level: null, indent: null, first: null,
  }))(state, dispatch);

// MARK: New paragraphs

const splitParagraph = splitBlockAs((node, atEnd) => {
  if (node.type !== nodes.paragraph) return null;
  const { next } = styleOf(node.attrs.style);
  // After a heading comes ordinary text.
  if (atEnd && next && next !== (node.attrs.style ?? file().standard)) {
    return { type: node.type, attrs: { style: next === file().standard ? null : next } };
  }
  return { type: node.type, attrs: { ...node.attrs, page: null } };
});

/** The marks that go on in the next paragraph. */
const goingOn = (all) => all.filter((mark) => !isNoLook(mark));

/** Return: a new paragraph with the same look. */
export function newParagraph(state, dispatch) {
  const { $from, empty } = state.selection;
  if (!$from.parent.isTextblock) return false;
  const section = $from.parent.attrs.section;
  // Return in an empty point ends the list.
  if (empty && !$from.parent.content.size && listPlace($from.parent)) return leaveList(state, dispatch);
  const marksHere = cursorMarks(state);
  return splitParagraph(state, dispatch && ((transaction) => {
    if (section != null) {
      // The end of the section stays at the end.
      const place = transaction.selection.$from.before();
      const first = transaction.doc.resolve(place).nodeBefore;
      transaction.setNodeMarkup(place - first.nodeSize, null, { ...first.attrs, section: null });
      transaction.setNodeMarkup(place, null, { ...transaction.doc.nodeAt(place).attrs, section });
    }
    const $new = transaction.selection.$from, isSameStyle = $new.parent.attrs.style === $from.parent.attrs.style;
    if (isSameStyle && !$new.parent.content.size) {
      const look = goingOn(marksHere), text = look.length ? look.map((mark) => mark.toJSON()) : null;
      transaction.setNodeMarkup($new.before(), null, { ...$new.parent.attrs, text }).setStoredMarks(look);
    }
    dispatch(transaction.scrollIntoView());
  }));
}

/** Backspace at the beginning of a point removes the point first, then the indent. */
export function removePoint(state, dispatch) {
  const { $from, empty } = state.selection;
  if (!empty || $from.parentOffset || $from.parent.type !== nodes.paragraph) return false;
  if (listPlace($from.parent)) return leaveList(state, dispatch);
  if ($from.parent.attrs.indent || $from.parent.attrs.first > 0) return setLayout({ indent: null, first: null })(state, dispatch);
  return false;
}

// MARK: Things to insert

export const insert = (node) => (state, dispatch) => {
  dispatch?.(state.tr.replaceSelectionWith(node, false).scrollIntoView());
  return true;
};

export const insertPicture = (media, width, height, label = "") =>
  insert(nodes.picture.create({ media, width, height, label }));

export const insertBreak = (kind) => (state, dispatch) =>
  insert(nodes.pause.create({ kind }, null, cursorMarks(state)))(state, dispatch);

export const insertPageNumber = (state, dispatch) =>
  insert(nodes.kept.create({ kind: "pageNumber", label: "1" }, null, cursorMarks(state)))(state, dispatch);

/** @param address empty: takes the link away. */
export const setLink = (address, text) => (state, dispatch) => {
  let { from, to, empty } = state.selection;
  const transaction = state.tr;
  if (empty) {
    const range = markRange(state.selection.$from, marks.link);
    if (range) ({ from, to } = range);
    else if (address) {
      transaction.insert(from, schema.text(text || address, cursorMarks(state)));
      to = from + (text || address).length;
    }
  }
  if (from === to) return false;
  transaction.removeMark(from, to, marks.link);
  if (address) transaction.addMark(from, to, marks.link.create({ value: address }));
  dispatch?.(transaction.scrollIntoView());
  return true;
};

/** The whole piece with the same mark around a place. */
export function markRange($place, type, isRight = () => true) {
  const parent = $place.parent;
  const start = $place.start();
  const has = (node) => node.marks.find((mark) => mark.type === type && isRight(mark));
  let offset = 0, found = null, current = null;
  parent.forEach((node) => {
    const mark = has(node);
    if (mark && current && mark.eq(current.mark)) current.to = start + offset + node.nodeSize;
    else current = mark ? { mark, from: start + offset, to: start + offset + node.nodeSize } : null;
    offset += node.nodeSize;
    if (current && current.from <= $place.pos && $place.pos <= current.to) found = current;
  });
  return found;
}

// MARK: Comments

/** Without a selection the whole word gets the comment. */
export const addComment = (id) => (state, dispatch) => {
  let { from, to, $from } = state.selection;
  if (from === to) {
    const text = $from.parent.textBetween(0, $from.parent.content.size, "\ufffc", "\ufffc");
    const offset = $from.parentOffset;
    const before = text.slice(0, offset).match(/[\p{L}\p{N}]*$/u)[0].length;
    const after = text.slice(offset).match(/^[\p{L}\p{N}]*/u)[0].length;
    from -= before;
    to += after;
  }
  if (from === to) return false;
  dispatch?.(state.tr.addMark(from, to, marks.comment.create({ id })));
  return true;
};

export const removeComment = (id) => (state, dispatch) => {
  dispatch?.(state.tr.removeMark(0, state.doc.content.size, marks.comment.create({ id })));
  return true;
};

/** Puts the cursor to a comment. */
export const showComment = (id) => (state, dispatch) => {
  let place = null;
  state.doc.descendants((node, position) => {
    if (place == null && node.marks.some((mark) => mark.type === marks.comment && mark.attrs.id === id)) place = position;
    return place == null;
  });
  if (place == null) return false;
  dispatch?.(state.tr.setSelection(TextSelection.near(state.doc.resolve(place))).scrollIntoView());
  return true;
};

/** The comments at the cursor. */
export function commentsAt(state) {
  const all = state.selection.empty
    ? state.selection.$from.marks()
    : selectedText(state).flatMap(({ node }) => node.marks);
  return [...new Set(all.filter(({ type }) => type === marks.comment).map(({ attrs }) => attrs.id))];
}

// MARK: Pictures

const changePicture = (attrs) => (state, dispatch) => {
  const { selection } = state;
  if (!(selection instanceof NodeSelection) || selection.node.type !== nodes.picture) return false;
  const transaction = state.tr.setNodeMarkup(selection.from, null, { ...selection.node.attrs, ...attrs });
  dispatch?.(transaction.setSelection(NodeSelection.create(transaction.doc, selection.from)));
  return true;
};

export const resizePicture = (width, height) => changePicture({ width, height });

/** For people who cannot see it. */
export const describePicture = (label) => changePicture({ label });
