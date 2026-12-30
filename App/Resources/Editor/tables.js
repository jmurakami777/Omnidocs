// Tables: what the buttons do, and how a table looks on the page.
import { TextSelection } from "prosemirror-state";
import * as tables from "prosemirror-tables";
import { schema } from "./schema.js";

const { CellSelection, TableMap } = tables;
const { nodes } = schema;

// MARK: Commands

/** On a touch screen people select text over several cells. The commands need the cells. */
function selectingCells(state) {
  const { selection } = state;
  if (selection instanceof CellSelection || selection.empty) return state;
  const from = tables.cellAround(selection.$from), to = tables.cellAround(selection.$to);
  if (!from || !to || from.pos === to.pos || !tables.inSameTable(from, to)) return state;
  return state.apply(state.tr.setSelection(CellSelection.create(state.doc, from.pos, to.pos)));
}

const onCells = (command) => (state, dispatch) => command(selectingCells(state), dispatch);

/** The first paragraph of a cell without its text. */
const emptyParagraph = (cell) => {
  const attrs = cell?.firstChild?.type === nodes.paragraph ? cell.firstChild.attrs : {};
  return nodes.paragraph.create({ ...attrs, source: null, section: null, page: null });
};

/** New cells look like their neighbors. */
const likeNeighbors = (command, isRow) => onCells((state, dispatch) =>
  command(state, dispatch && ((transaction) => {
    const $cell = tables.selectionCell(state), tablePosition = $cell.before(-1);
    const known = new Set();
    $cell.node(-1).descendants((node, position) => {
      if (node.type !== nodes.table_cell) return true;
      known.add(transaction.mapping.map($cell.start(-1) + position));
      return false;
    });
    const table = transaction.doc.nodeAt(tablePosition), map = TableMap.get(table), start = tablePosition + 1;
    const isNew = (position) => !known.has(start + position);
    // From the end, so that the places further up stay right.
    for (const position of [...new Set(map.map)].sort((a, b) => b - a)) {
      if (!isNew(position)) continue;
      const { left, top, right, bottom } = map.findCell(position);
      const around = isRow ? [[left, top - 1], [left, bottom]] : [[left - 1, top], [right, top]];
      const neighbor = around
        .filter(([column, row]) => column >= 0 && row >= 0 && column < map.width && row < map.height)
        .map(([column, row]) => map.map[row * map.width + column])
        .find((place) => !isNew(place));
      if (neighbor === undefined) continue;
      const paragraph = emptyParagraph(table.nodeAt(neighbor));
      transaction.replaceWith(start + position + 1, start + position + 1 + table.nodeAt(position).content.size, paragraph);
    }
    dispatch(transaction);
  }))
);

export const addRowBefore = likeNeighbors(tables.addRowBefore, true);
export const addRowAfter = likeNeighbors(tables.addRowAfter, true);
export const addColumnBefore = likeNeighbors(tables.addColumnBefore, false);
export const addColumnAfter = likeNeighbors(tables.addColumnAfter, false);
export const splitCell = onCells(tables.splitCell);

/** A cell that is selected as a whole would lose everything in it with the next letter. */
const thenCursor = (command) => (state, dispatch) => command(state, dispatch && ((transaction) => {
  const { $anchorCell } = transaction.selection;
  if ($anchorCell) {
    const end = transaction.doc.resolve($anchorCell.pos + $anchorCell.nodeAfter.nodeSize - 1);
    transaction.setSelection(TextSelection.near(end, -1));
  }
  dispatch(transaction);
}));

export const mergeCells = thenCursor(onCells(tables.mergeCells));

/** On a touch screen it is easier to join two neighbors than to select both. */
const mergeWith = (isRight) => thenCursor((state, dispatch) => {
  if (!tables.isInTable(state)) return false;
  const $cell = tables.selectionCell(state), start = $cell.start(-1), map = TableMap.get($cell.node(-1));
  const cell = map.findCell($cell.pos - start), { left, top, right, bottom } = cell;
  const column = isRight ? right : left, row = isRight ? top : bottom;
  if (column >= map.width || row >= map.height) return false;
  const neighbor = map.map[row * map.width + column], both = map.rectBetween($cell.pos - start, neighbor);
  // A larger neighbor would bring others with it.
  const edges = isRight ? ["top", "bottom"] : ["left", "right"];
  if (edges.some((edge) => both[edge] !== cell[edge])) return false;
  const cells = CellSelection.create(state.doc, $cell.pos, start + neighbor);
  return tables.mergeCells(state.apply(state.tr.setSelection(cells)), dispatch);
});

export const mergeRight = mergeWith(true);
export const mergeDown = mergeWith(false);

/** Without its last row or column a table has no use. */
const orTable = (command) => onCells((state, dispatch) => {
  if (!tables.isInTable(state)) return false;
  let isDone = false;
  command(state, (transaction) => {
    isDone = true;
    dispatch?.(transaction);
  });
  return isDone || tables.deleteTable(state, dispatch);
});

export const deleteRow = orTable(tables.deleteRow);
export const deleteColumn = orTable(tables.deleteColumn);
export const deleteTable = tables.deleteTable;

/** What the buttons can do at this place. */
export function tableState(state) {
  if (!tables.isInTable(state)) return null;
  const cells = selectingCells(state);
  return {
    canMerge: tables.mergeCells(cells), canMergeRight: mergeRight(state), canMergeDown: mergeDown(state),
    canSplit: tables.splitCell(cells),
  };
}

export const insertTable = (rows, columns) => (state, dispatch) => {
  const cell = () => nodes.table_cell.create(null, nodes.paragraph.create());
  const row = () => nodes.table_row.create(null, Array.from({ length: columns }, cell));
  const table = nodes.table.create(null, Array.from({ length: rows }, row));
  const { $from } = state.selection;
  // Between two blocks. An empty paragraph makes room for the table.
  const depth = $from.sharedDepth($from.pos), block = $from.depth ? $from.parent : null;
  const isEmpty = block?.type === nodes.paragraph && !block.content.size && block.attrs.section == null;
  const from = !depth ? $from.pos : isEmpty ? $from.before() : $from.after(), to = isEmpty ? $from.after() : from;
  const transaction = state.tr;
  const next = transaction.doc.resolve(to).nodeAfter;
  // Word needs a paragraph between two tables, and people need a place to go on writing.
  const content = !next || next.type === nodes.table ? [table, nodes.paragraph.create()] : [table];
  transaction.replaceWith(from, to, content);
  dispatch?.(transaction.setSelection(TextSelection.near(transaction.doc.resolve(from + 1))).scrollIntoView());
  return true;
};

/** Tab goes to the next cell. After the last one it adds a row. */
export const nextCell = (state, dispatch, view) => {
  if (!tables.isInTable(state)) return false;
  if (tables.goToNextCell(1)(state, dispatch)) return true;
  addRowAfter(state, (transaction) => dispatch?.(transaction));
  return !view || tables.goToNextCell(1)(view.state, view.dispatch);
};

export const previousCell = tables.goToNextCell(-1);

export const editing = tables.tableEditing();

// MARK: Look

/** The width of each column in points. Null: nothing is known. */
export function columnWidths(table) {
  const map = TableMap.get(table), widths = Array(map.width).fill(0);
  for (const position of new Set(map.map)) {
    const { colwidth } = table.nodeAt(position).attrs, { left, right } = map.findCell(position);
    for (let column = left; column < right; column++) widths[column] ||= colwidth?.[column - left] ?? 0;
  }
  const known = widths.filter((width) => width > 0);
  if (!known.length) return null;
  const average = known.reduce((sum, width) => sum + width, 0) / known.length;
  return widths.map((width) => width || average);
}

/** Shows a table with the widths of the file, but never wider than the page. */
export class TableLook {
  constructor(node) {
    this.dom = document.createElement("div");
    this.dom.className = "table";
    this.table = this.dom.appendChild(document.createElement("table"));
    this.columns = this.table.appendChild(document.createElement("colgroup"));
    this.contentDOM = this.table.appendChild(document.createElement("tbody"));
    this.show(node);
  }

  show(node) {
    this.node = node;
    const widths = columnWidths(node), count = TableMap.get(node).width;
    const total = widths?.reduce((sum, width) => sum + width, 0);
    this.table.className = node.attrs.source == null ? "new" : "";
    this.table.style.cssText = node.attrs.css ?? "";
    this.table.style.width = total ? `${total}pt` : "100%";
    this.table.style.setProperty("--columns", count);
    this.columns.replaceChildren(...Array.from({ length: count }, (_, index) => {
      const column = document.createElement("col");
      column.style.width = total ? `${(100 * widths[index]) / total}%` : `${100 / count}%`;
      return column;
    }));
  }

  update(node) {
    if (node.type !== this.node.type) return false;
    if (node !== this.node) this.show(node);
    return true;
  }

  ignoreMutation(record) {
    return record.type === "attributes" && !this.contentDOM.contains(record.target);
  }
}
