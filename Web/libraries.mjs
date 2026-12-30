// Copies the libraries of the editor page into the app, unchanged. The start page of the editor gets a list of them.
// node libraries.mjs          copies
// node libraries.mjs --check  fails when a file in the app is not the one of package-lock.json
import { createHash } from "node:crypto";
import { existsSync, readdirSync, readFileSync, writeFileSync } from "node:fs";

const isCheck = process.argv.includes("--check");
const here = new URL("./", import.meta.url);
const page = new URL("../App/Resources/Editor/", here);
const read = (url) => (existsSync(url) ? readFileSync(url, "utf8") : null);
const lock = JSON.parse(read(new URL("package-lock.json", here)));
const names = Object.keys(lock.packages).filter(Boolean).map((path) => path.replace("node_modules/", ""));

const wanted = new Map();
for (const name of names) {
  const folder = new URL(`node_modules/${name}/`, here);
  const { version, module, main } = JSON.parse(read(new URL("package.json", folder)));
  if (version !== lock.packages[`node_modules/${name}`].version) throw new Error(`${name} has another version`);
  wanted.set(`lib/${name}.js`, read(new URL(module ?? main, folder)));
  const styles = new URL("style/", folder);
  if (!existsSync(styles)) continue;
  for (const file of readdirSync(styles)) wanted.set(`lib/${name}.css`, read(new URL(file, styles)));
}

// Safari only accepts this list inside of the page. The page allows no other script there, so it needs a fingerprint.
const imports = Object.fromEntries(names.map((name) => [name, `./lib/${name}.js`]));
const map = `\n${JSON.stringify({ imports }, null, 2)}\n`;
const hash = createHash("sha256").update(map).digest("base64");
const start = read(new URL("index.html", page));
wanted.set("index.html", start
  .replace(/(<script type="importmap">)[^<]*/, (_, tag) => tag + map)
  .replace(/'sha256-[^']*'/, `'sha256-${hash}'`));

const different = [...wanted].filter(([name, text]) => read(new URL(name, page)) !== text).map(([name]) => name);
if (isCheck && different.length) {
  console.error("Not the files of package-lock.json:", different.join(", "));
  process.exit(1);
}
for (const name of different) writeFileSync(new URL(name, page), wanted.get(name));
console.log(isCheck ? `${wanted.size} files are right` : `copied: ${different.join(", ") || "nothing"}`);
