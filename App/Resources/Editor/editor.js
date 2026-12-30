// The editor page. The app opens a text, calls `run` for its buttons, and gets messages about everything else.
import { baseKeymap, chainCommands, deleteSelection } from "prosemirror-commands";
import { dropCursor } from "prosemirror-dropcursor";
import { gapCursor } from "prosemirror-gapcursor";
import { history, redo, redoDepth, undo, undoDepth } from "prosemirror-history";
import { keymap } from "prosemirror-keymap";
import { EditorState, NodeSelection, TextSelection } from "prosemirror-state";
import { EditorView } from "prosemirror-view";
import { clipboard } from "./clipboard.js";
import * as commands from "./commands.js";
import { encode, Original, readBlocks, restoreBlocks, writeBlocks } from "./content.js";
import { file, openFile, styleOf, styleRules } from "./file.js";
import { listPlace, numbers } from "./lists.js";
import { PictureLook } from "./pictures.js";
import { emptyLook, sections } from "./plugins.js";
import * as finding from "./search.js";
import { partsOf, printable, showParts } from "./print.js";
import { schema } from "./schema.js";
import * as tables from "./tables.js";
import { count, plainText } from "./text.js";

/** To the app. */
const tell = (message) => window.webkit?.messageHandlers?.editor?.postMessage(message);

let view = null;
let original = null;
let isEditable = true;

// MARK: Keys

/** Tab moves points of a list, everywhere else it is a letter. */
const tab = (state, dispatch) => {
  const { $from } = state.selection;
  if ($from.parent.type === schema.nodes.paragraph && listPlace($from.parent)) return commands.indent(1)(state, dispatch);
  dispatch?.(state.tr.insertText("\t").scrollIntoView());
  return true;
};

const keys = {
  Enter: commands.newParagraph,
  "Shift-Enter": commands.insertBreak("line"),
  "Mod-Enter": commands.insertBreak("page"),
  Backspace: commands.removePoint,
  Tab: chainCommands(tables.nextCell, tab),
  "Shift-Tab": chainCommands(tables.previousCell, commands.indent(-1)),
  "Mod-b": commands.toggle("bold"),
  "Mod-i": commands.toggle("italic"),
  "Mod-u": commands.toggle("underline"),
  "Mod-z": undo,
  "Shift-Mod-z": redo,
  "Mod-y": redo,
};

const plugins = () => [
  keymap(keys),
  keymap(baseKeymap),
  history(),
  dropCursor({ color: false, class: "drop-cursor" }),
  gapCursor(),
  clipboard,
  emptyLook,
  sections,
  numbers,
  finding.search,
  tables.editing,
];

// MARK: What the app calls

const runnable = {
  toggle: commands.toggle,
  position: commands.togglePosition,
  font: (name) => commands.setMark("font", name),
  size: (points) => commands.setMark("size", points),
  color: (value) => commands.setMark("color", value),
  highlight: (value) => commands.setMark("highlight", value),
  clear: () => commands.clearFormat,
  style: commands.setStyle,
  layout: commands.setLayout,
  indent: commands.indent,
  list: commands.toggleList,
  break: commands.insertBreak,
  pageNumber: () => commands.insertPageNumber,
  picture: commands.insertPicture,
  pictureSize: commands.resizePicture,
  pictureLabel: commands.describePicture,
  link: commands.setLink,
  addComment: commands.addComment,
  removeComment: commands.removeComment,
  showComment: commands.showComment,
  table: tables.insertTable,
  addRowBefore: () => tables.addRowBefore,
  addRowAfter: () => tables.addRowAfter,
  addColumnBefore: () => tables.addColumnBefore,
  addColumnAfter: () => tables.addColumnAfter,
  deleteRow: () => tables.deleteRow,
  deleteColumn: () => tables.deleteColumn,
  deleteTable: () => tables.deleteTable,
  mergeCells: () => tables.mergeCells,
  mergeRight: () => tables.mergeRight,
  mergeDown: () => tables.mergeDown,
  splitCell: () => tables.splitCell,
  undo: () => undo,
  redo: () => redo,
  selectAll: () => baseKeymap["Mod-a"],
  deleteSelection: () => deleteSelection,
  replace: finding.replaceFound,
  replaceAll: finding.replaceAllFound,
};

// Everything else changes the text.
const harmless = new Set(["selectAll", "showComment"]);

const page = {
  /**
   * @param text what `WordFile.page` has written.
   * @param changed what this page has sent for the same file. Empty: the text as it is in the file.
   * @returns what `text` gives as long as everything is as in the file.
   */
  open(text, changed) {
    clearTimeout(timer);
    firstChange = null;
    lastState = null;
    openFile(JSON.parse(text));
    const saved = readBlocks(file().blocks);
    original = new Original(saved);
    const doc = changed ? restoreBlocks(JSON.parse(changed).blocks, original) : saved;
    doc.check();
    styles.replaceSync(styleRules().join("\n"));
    showPaper(file().papers[0]);
    view?.destroy();
    view = new EditorView(document.getElementById("text"), {
      state: EditorState.create({ doc, plugins: plugins() }),
      editable: () => isEditable,
      attributes: { role: "textbox", "aria-multiline": "true", "aria-label": "Document" },
      nodeViews: {
        table: (node) => new tables.TableLook(node),
        picture: (node, view, getPosition) => new PictureLook(node, view, getPosition),
      },
      dispatchTransaction,
    });
    tellState();
    return encode({ blocks: writeBlocks(saved, original) });
  },

  /** @returns whether something has happened. */
  run(name, ...values) {
    const command = runnable[name];
    if (!command || !view || (!isEditable && !harmless.has(name))) return false;
    if (name === "replace" || name === "replaceAll") apply(finding.searchAgain);
    return command(...values)(view.state, view.dispatch, view);
  },

  /** Everything that is written now. */
  text() {
    clearTimeout(timer);
    firstChange = null;
    return encode({ blocks: writeBlocks(view.state.doc, original) });
  },

  plainText: () => plainText(view.state.doc),

  /** Of the selection, or of everything. */
  count() {
    const { selection, doc } = view.state;
    return { all: count(doc), selected: selection.empty ? null : count(doc.cut(selection.from, selection.to)) };
  },

  /** @returns how many places there are, and the number of the current one. */
  find(query, options) {
    apply(finding.setSearch(query, options));
    if (query) apply(finding.showFound);
    return foundPlaces();
  },
  moveFound(direction) {
    apply(finding.searchAgain);
    apply(finding.moveFound(direction));
    apply(finding.showFound);
    return foundPlaces();
  },

  /** The headings, for a table of contents. */
  headings() {
    const headings = [];
    view.state.doc.descendants((node, position) => {
      const level = node.type === schema.nodes.paragraph ? styleOf(node.attrs.style).heading : null;
      if (level && node.textContent.trim()) headings.push({ level, text: node.textContent, position });
      return !node.isTextblock;
    });
    return headings;
  },
  goTo(position) {
    const { doc, tr } = view.state;
    const place = doc.resolve(Math.min(position + 1, doc.content.size));
    view.dispatch(tr.setSelection(TextSelection.near(place)));
    const { top } = view.coordsAtPos(place.pos);
    window.scrollTo({ top: window.scrollY + top - 24 });
  },

  /**
   * Turns the page into something that is only printed. It has to be opened again before anybody can write.
   * @returns the sections, from top to bottom, by their numbers. Null: the last one.
   */
  async print() {
    const parts = partsOf(view.state.doc);
    const text = printable(view.dom, parts);
    view.destroy();
    view = null;
    document.documentElement.classList.remove("paper");
    document.documentElement.classList.add("printed");
    document.getElementById("text").replaceChildren(text);
    const isLoaded = (image) => image.complete || new Promise((go) => (image.onload = image.onerror = go));
    await Promise.all([...document.images].map(isLoaded));
    return parts.map(({ section }) => section);
  },
  /** Shows only these sections. */
  printParts: (first, last) => showParts(document.querySelector(".ProseMirror"), first, last),
  /** @returns the height of a text of this width. Both in points. */
  printedHeight(width) {
    const text = document.querySelector(".ProseMirror");
    text.style.width = `${width}pt`;
    return (text.getBoundingClientRect().height * 3) / 4;
  },
  /** @returns whether any of them is shown. */
  printNumbers(number, count) {
    const numbers = document.querySelectorAll(".pageNumber"), counts = document.querySelectorAll(".pageCount");
    for (const place of numbers) place.textContent = number;
    for (const place of counts) place.textContent = count;
    return numbers.length + counts.length > 0;
  },

  /** The words of each comment, from top to bottom. */
  comments: () => commentsIn(view.state.doc),

  setEditable(value) {
    isEditable = value;
    view?.setProps({ editable: () => isEditable });
  },

  /**
   * @param isPaper with the width and the margins of the page, or as wide as the screen.
   * @returns the room that the paper needs, in points of the screen. Null: as wide as the screen.
   */
  setPaper(isPaper) {
    document.documentElement.classList.toggle("paper", isPaper);
    const paper = file().papers[0];
    return isPaper && paper ? (paper.width * 4) / 3 + 32 : null;
  },
};

const apply = (command) => command(view.state, view.dispatch, view);

function foundPlaces() {
  const { found, current } = finding.searchKey.getState(view.state);
  return { count: found.length, current };
}

function commentsIn(doc) {
  const texts = new Map();
  doc.descendants((node) => {
    for (const { type, attrs } of node.marks) {
      if (type === schema.marks.comment) texts.set(attrs.id, (texts.get(attrs.id) ?? "") + (node.text ?? " "));
    }
  });
  return [...texts].map(([id, text]) => ({ id, text }));
}

// MARK: Look

const styles = new CSSStyleSheet();
document.adoptedStyleSheets = [...document.adoptedStyleSheets, styles];

function showPaper(paper) {
  if (!paper) return;
  const { style } = document.documentElement;
  for (const name of ["width", "height", "top", "bottom", "left", "right"]) {
    style.setProperty(`--paper-${name}`, `${paper[name]}pt`);
  }
}

// MARK: What the app hears

// A moment after the last change, but not later than this after the first one.
const SOON = 600;
const LATEST = 3000;
let timer = 0;
let firstChange = null;
let isWaiting = false;
let lastState = null;

function dispatchTransaction(transaction) {
  view.updateState(view.state.apply(transaction));
  if (transaction.docChanged) {
    firstChange ??= Date.now();
    clearTimeout(timer);
    timer = setTimeout(tellText, Math.min(SOON, Math.max(0, firstChange + LATEST - Date.now())));
  }
  tellState();
}

const tellText = () => tell({ type: "text", text: page.text() });

/** At most once for each picture on the screen, and only news. */
function tellState() {
  if (isWaiting) return;
  isWaiting = true;
  requestAnimationFrame(() => {
    isWaiting = false;
    const state = encode(describe(view.state));
    if (state === lastState) return;
    lastState = state;
    tell({ type: "state", state });
  });
}

/** What the buttons of the app show. A value that is missing differs inside of the selection. */
function describe(state) {
  const paragraphs = commands.selectedParagraphs(state).map(({ node }) => node);
  const common = (value) => {
    const values = new Set(paragraphs.map(value));
    return values.size === 1 ? [...values][0] : undefined;
  };
  const layout = (name) => common((node) => commands.layoutValue(node, name));
  const { selection } = state;
  const picture = selection instanceof NodeSelection && selection.node.type === schema.nodes.picture;
  const link = commands.markRange(selection.$from, schema.marks.link);
  const comments = commands.commentsAt(state);
  return {
    bold: commands.hasMark(state, "bold"),
    italic: commands.hasMark(state, "italic"),
    underline: commands.hasMark(state, "underline"),
    strike: commands.hasMark(state, "strike"),
    position: commands.currentValue(state, "position"),
    font: commands.currentValue(state, "font"),
    size: commands.currentValue(state, "size"),
    color: commands.currentValue(state, "color"),
    highlight: commands.currentValue(state, "highlight"),
    style: common((node) => styleOf(node.attrs.style).id),
    align: layout("align"),
    line: layout("line"),
    before: layout("before"),
    after: layout("after"),
    list: common((node) => commands.kindOf(listPlace(node))),
    link: link?.mark.attrs.value,
    comments,
    table: tables.tableState(state),
    picture: picture ? { ...selection.node.attrs, source: null } : null,
    selected: !selection.empty,
    comment: commands.addComment(0)(state),
    undo: undoDepth(state) > 0,
    redo: redoDepth(state) > 0,
  };
}

window.editor = page;
tell({ type: "ready" });
