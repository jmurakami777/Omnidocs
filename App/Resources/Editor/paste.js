// What comes from other apps. It takes the look of this text: colors and fonts of a web page have no place here.
const names = new WeakMap();
let count = 0;

/** The attributes of a point in a list, by the lists around it. */
export function pastedList(element) {
  const around = [];
  for (let parent = element.parentElement; parent; parent = parent.parentElement) {
    if (/^(UL|OL|MENU)$/.test(parent.nodeName)) around.push(parent);
  }
  if (!around.length) return {};
  const kind = around[0].nodeName === "OL" ? "number" : "bullet";
  const root = around[around.length - 1];
  // All points of a kind in one pasted list belong together.
  const known = names.get(root) ?? names.set(root, {}).get(root);
  known[kind] ??= newListName(kind);
  return { list: known[kind], level: Math.min(around.length - 1, 8) };
}

/** The app makes a list out of the first word, and one list out of every name. */
export const newListName = (kind) => `${kind}-${Date.now().toString(36)}${++count}`;

/** Only addresses that lead somewhere outside of this page. */
export const pastedLink = (address) => (/^(https?:\/\/|mailto:|tel:)/i.test(address ?? "") ? { value: address } : false);
