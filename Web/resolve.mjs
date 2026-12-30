// The tests use the files that are in the app, found by the list in its start page.
import { readFileSync } from "node:fs";
import { registerHooks } from "node:module";

const page = new URL("../App/Resources/Editor/index.html", import.meta.url);
const [, map] = readFileSync(page, "utf8").match(/<script type="importmap">([^<]*)/);
const { imports } = JSON.parse(map);

registerHooks({
  resolve(name, context, next) {
    if (name in imports) return { url: new URL(imports[name], page).href, format: "module", shortCircuit: true };
    const result = next(name, context);
    return result.url.includes("/Resources/Editor/") ? { ...result, format: "module" } : result;
  },
});
