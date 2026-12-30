// From the app to the page and back. What nobody has changed goes back as a number.
import { schema } from "./schema.js";

export const readBlocks = (blocks) => schema.nodeFromJSON({ type: "doc", content: blocks });

const isThing = (node) => node.isInline && node.attrs.source != null;

/** Remembers the text as it was opened. */
export class Original {
  constructor(doc) {
    this.nodes = new Map();
    doc.descendants((node) => {
      if (node.isBlock && node.attrs.source != null) this.nodes.set(node.attrs.source, node);
      return !node.isTextblock;
    });
  }

  isSame(node) {
    const original = this.nodes.get(node.attrs.source);
    return original !== undefined && (original === node || original.eq(node));
  }
}

/**
 * The numbers that are in the text already. Only the first thing with a number can be the original, everything
 * after it is a copy. Blocks and things inside of a paragraph have numbers of their own.
 */
class Used {
  constructor() {
    this.blocks = new Set();
    this.things = new Set();
  }

  isFree(node) {
    if (node.isBlock && node.attrs.source != null && this.blocks.has(node.attrs.source)) return false;
    let isFree = true;
    node.descendants((child) => {
      if (child.isBlock ? this.blocks.has(child.attrs.source) : isThing(child) && this.things.has(child.attrs.source))
        isFree = false;
      return isFree;
    });
    return isFree;
  }

  take(node, isDeep) {
    if (node.isBlock && node.attrs.source != null) this.blocks.add(node.attrs.source);
    if (!isDeep) return;
    node.descendants((child) => {
      if (child.isBlock && child.attrs.source != null) this.blocks.add(child.attrs.source);
      if (isThing(child)) this.things.add(child.attrs.source);
    });
  }
}

/** The whole text for the app. */
export function writeBlocks(doc, original) {
  const used = new Used();
  const write = (node) => {
    if (original.isSame(node) && used.isFree(node)) {
      used.take(node, true);
      const same = { same: node.attrs.source };
      if (node.type.name !== "table_cell") return same;
      // Cells also say how large they are, because others can reach into their row.
      const { colspan, rowspan, colwidth } = node.attrs;
      return { ...same, attrs: { colspan, rowspan, colwidth } };
    }
    used.take(node, node.isTextblock);
    if (node.isTextblock || node.isLeaf) return node.toJSON();
    const content = [];
    node.forEach((child) => content.push(write(child)));
    return { type: node.type.name, attrs: node.attrs, content };
  };
  const blocks = [];
  doc.forEach((node) => blocks.push(write(node)));
  return blocks;
}

/**
 * The text again as it was when the page has sent it.
 * @param blocks what `writeBlocks` has made from it.
 */
export function restoreBlocks(blocks, original) {
  const read = ({ same, type, attrs, content, ...rest }) => {
    if (same !== undefined) {
      const node = original.nodes.get(same);
      if (!node) throw new RangeError(`There is no block ${same}`);
      return node;
    }
    const kind = schema.nodes[type];
    const isWhole = !kind || kind.isTextblock || kind.isLeaf;
    return isWhole ? schema.nodeFromJSON({ type, attrs, content, ...rest }) : kind.create(attrs, content.map(read));
  };
  return schema.nodes.doc.create(null, blocks.map(read));
}

/** As text for the app. What is not there is left out. */
export const encode = (value) => JSON.stringify(value, (_, part) => (part === null ? undefined : part));
