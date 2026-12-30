// The text for a PDF file: without anything that only helps while writing, and one section after the other.

/**
 * @returns the blocks of each section, and its number. The last one has none.
 */
export function partsOf(doc) {
  const parts = [{ section: null, from: 0, to: 0 }];
  doc.forEach((node, _, index) => {
    const current = parts.at(-1);
    current.to = index + 1;
    const section = endIn(node);
    if (section === null) return;
    current.section = section;
    parts.push({ section: null, from: index + 1, to: index + 1 });
  });
  // An empty rest would become an empty sheet.
  return parts.length > 1 && parts.at(-1).from === parts.at(-1).to ? parts.slice(0, -1) : parts;
}

/** The number of the last section that ends in here. */
function endIn(node) {
  let found = node.attrs.section ?? null;
  if (node.isTextblock) return found;
  node.descendants((child) => {
    found = child.attrs.section ?? found;
    return !child.isTextblock;
  });
  return found;
}

/** A copy that nobody can write in. */
export function printable(text, parts) {
  const copy = text.cloneNode(true);
  copy.removeAttribute("contenteditable");
  parts.forEach(({ from, to }, index) => {
    for (const block of [...copy.children].slice(from, to)) block.dataset.part = index;
    // The first block is at the top of a page anyway.
    copy.children[from]?.classList.remove("new-page");
  });
  return copy;
}

export function showParts(text, first, last) {
  for (const block of text.children) {
    const part = Number(block.dataset.part);
    block.classList.toggle("elsewhere", part < first || part > last);
  }
}
