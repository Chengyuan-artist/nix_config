// Run: node ~/.pi/agent/extensions/response-time/check.mjs [pi-package-directory]
import assert from "node:assert/strict";
import { dirname, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { mock } from "node:test";

const piDir = process.argv[2] ?? resolve(dirname(process.execPath), "../lib/node_modules/@earendil-works/pi-coding-agent");
const { loadExtensions } = await import(pathToFileURL(resolve(piDir, "dist/core/extensions/loader.js")));
const { extensions, errors, runtime } = await loadExtensions(
  [fileURLToPath(new URL("./index.ts", import.meta.url))], process.cwd(),
);
assert.deepEqual(errors, []);
const extension = extensions[0];
const entries = [];
runtime.appendEntry = (customType, data) => entries.push({ customType, data });
const ctx = { mode: "tui", isIdle: () => true };
const emit = async (type, context = ctx) => {
  for (const handler of extension.handlers.get(type) ?? []) await handler({ type }, context);
};
const render = extension.entryRenderers.get("response-time");
const display = (data) => render({ data }, { outputPad: 0 }, { fg: (_color, text) => text }).render(100).join("").trimEnd();

for (const [ms, expected] of [
  [0, "0.0 秒"], [12345, "12.3 秒"], [59999, "59.9 秒"],
  [60000, "1 分 0 秒"], [125000, "2 分 5 秒"],
  [3599999, "59 分 59 秒"], [3600000, "1 小时 0 分 0 秒"],
  [3788000, "1 小时 3 分 8 秒"], [90061000, "25 小时 1 分 1 秒"],
]) assert.equal(display({ ms }), `· 耗时 ${expected}`);
for (const data of [undefined, { ms: -1 }, { ms: NaN }, { ms: "10" }]) {
  assert.equal(display(data), "");
}

let now = 0;
mock.method(performance, "now", () => now);
try {
  await emit("agent_settled"); // Loading mid-run must not invent a duration.
  assert.equal(entries.length, 0);
  await emit("agent_start");
  now = 60000;
  await emit("agent_end");
  await emit("agent_start"); // Automatic continuation must not reset the timer.
  now = 125000;
  await emit("agent_settled", { ...ctx, isIdle: () => false });
  assert.equal(entries.length, 0);
  await emit("agent_settled");
  await emit("agent_settled"); // No duplicate entries.
  assert.deepEqual(entries, [{ customType: "response-time", data: { ms: 125000 } }]);
  await emit("agent_start");
  now += 12345;
  await emit("agent_settled");
  assert.equal(entries[1].data.ms, 12345);
  await emit("agent_start");
  await emit("session_shutdown");
  await emit("agent_settled");
  await emit("agent_start", { ...ctx, mode: "print" });
  await emit("agent_settled");
  assert.equal(entries.length, 2);
} finally {
  mock.restoreAll();
}
console.log("OK: Pi loader, duration boundaries, rendering, continuations, reset, and non-TUI mode");
