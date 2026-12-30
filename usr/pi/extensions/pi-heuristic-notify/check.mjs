import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { existsSync, readFileSync, realpathSync } from "node:fs";
import { registerHooks } from "node:module";
import { dirname, resolve } from "node:path";
import test from "node:test";
import { pathToFileURL } from "node:url";

function findPiPackageJson() {
  const candidates = [];
  if (process.env.PI_PACKAGE_JSON) candidates.push(process.env.PI_PACKAGE_JSON);
  try {
    const piBin = execFileSync("which", ["pi"], { encoding: "utf8" }).trim();
    if (piBin) {
      const real = realpathSync(piBin);
      candidates.push(resolve(dirname(real), "../lib/node_modules/pi-monorepo/package.json"));
      try {
        const text = readFileSync(real, "utf8");
        const match = text.match(/\/nix\/store\/[^\s"']+-pi-coding-agent-[^\s"']+\/bin\/pi/);
        if (match) {
          candidates.push(resolve(dirname(match[0]), "../lib/node_modules/pi-monorepo/package.json"));
        }
      } catch {}
    }
  } catch {}
  candidates.push("/usr/lib/pi-web/package.json");
  return candidates.find((p) => existsSync(p)) ?? "/usr/lib/pi-web/package.json";
}

const piParentUrl = pathToFileURL(findPiPackageJson()).href;

registerHooks({
  resolve(specifier, context, nextResolve) {
    if (specifier.startsWith("@earendil-works/")) {
      return nextResolve(specifier, { ...context, parentURL: piParentUrl });
    }
    return nextResolve(specifier, context);
  },
});

const {
  default: heuristicNotify,
  DEFAULT_CONFIG,
  buildNotification,
  closeNotification,
  continuousAwayMs,
  createFocusState,
  deliverNotification,
  isRexSession,
  parseConfig,
  parseNotificationId,
  scanFocusInput,
} = await import("./index.ts");

function createHarness(initialNow = 1_000, env = {}, runtimeOverrides = {}) {
  let currentNow = initialNow;
  let nextNotificationId = 100;
  const handlers = new Map();
  const eventListeners = new Map();
  const inputListeners = [];
  const notifications = [];
  const closedIds = [];
  const uiNotifications = [];
  const terminalWrites = [];
  const timers = [];

  const commands = [];
  const commandHandlers = new Map();
  const pi = {
    on(event, fn) {
      const list = handlers.get(event) ?? [];
      list.push(fn);
      handlers.set(event, list);
    },
    registerCommand(name, def) {
      commands.push(name);
      if (def?.handler) commandHandlers.set(name, def.handler);
    },
    events: {
      on(event, fn) {
        const list = eventListeners.get(event) ?? [];
        list.push(fn);
        eventListeners.set(event, list);
        return () => {
          eventListeners.set(event, (eventListeners.get(event) ?? []).filter((f) => f !== fn));
        };
      },
      emit(event, data) {
        for (const fn of eventListeners.get(event) ?? []) fn(data);
      },
    },
  };

  const ctx = {
    mode: "tui",
    cwd: "/home/test/my-project",
    signal: undefined,
    sessionManager: {
      getSessionName: () => "demo-session",
    },
    ui: {
      notify(message, level) {
        uiNotifications.push({ message, level });
      },
      onTerminalInput(fn) {
        inputListeners.push(fn);
        return () => {
          const idx = inputListeners.indexOf(fn);
          if (idx >= 0) inputListeners.splice(idx, 1);
        };
      },
    },
  };

  heuristicNotify(pi, {
    now: () => currentNow,
    writeTerminal: (data) => terminalWrites.push(data),
    notify: (n) => {
      notifications.push(n);
      return ++nextNotificationId;
    },
    closeNotification: (id) => {
      closedIds.push(id);
    },
    schedule: (delayMs, cb) => {
      const item = { at: currentNow + delayMs, cb, cancelled: false };
      timers.push(item);
      return () => { item.cancelled = true; };
    },
    env,
    loadConfig: () => ({ ok: true, config: DEFAULT_CONFIG }),
    attachRawStdin: false,
    ...runtimeOverrides,
  });

  const emit = async (event, payload = {}, customCtx = ctx) => {
    for (const fn of handlers.get(event) ?? []) await fn(payload, customCtx);
  };
  const sendInput = (data) => {
    for (const fn of inputListeners) fn(data);
  };
  const advance = (ms) => {
    currentNow += ms;
    for (const timer of timers.slice()) {
      if (!timer.cancelled && timer.at <= currentNow) {
        timer.cancelled = true;
        timer.cb();
      }
    }
  };
  const flush = () => new Promise((resolvePromise) => setImmediate(resolvePromise));

  const runCommand = async (name, args = "", customCtx = ctx) => {
    const fn = commandHandlers.get(name);
    assert.ok(fn, `command ${name} not registered`);
    return await fn(args, customCtx);
  };

  return { emit, sendInput, advance, flush, runCommand, notifications, closedIds, uiNotifications, terminalWrites, commands, ctx };
}

test("default config uses server-default notification expiry (null) and accepts explicit overrides", () => {
  const parsed = parseConfig({});
  assert.equal(parsed.ok, true);
  assert.equal(parsed.config.expiryMs, null);
  assert.equal(parsed.config.minimumRunMs, 10_000);
  assert.equal(parsed.config.minimumAwayMs, 5_000);

  const serverDefault = parseConfig({ expirySeconds: -1 });
  assert.equal(serverDefault.ok, true);
  assert.equal(serverDefault.config.expiryMs, null);

  const explicit = parseConfig({ expirySeconds: 8 });
  assert.equal(explicit.ok, true);
  assert.equal(explicit.config.expiryMs, 8_000);

  const persistent = parseConfig({ expirySeconds: 0 });
  assert.equal(persistent.ok, true);
  assert.equal(persistent.config.expiryMs, 0);

  const invalid = parseConfig({ expirySeconds: -2 });
  assert.equal(invalid.ok, false);
});

test("scanFocusInput tracks away duration across focus transitions", () => {
  const state = createFocusState();
  assert.equal(continuousAwayMs(state, 1_000), undefined);
  scanFocusInput("\x1b[O", state, 2_000);
  assert.equal(continuousAwayMs(state, 6_500), 4_500);
  scanFocusInput("\x1b[I", state, 7_000);
  assert.equal(continuousAwayMs(state, 9_000), undefined);
});

test("notifies after long run when away past threshold and includes session label", async () => {
  const h = createHarness(1_000);
  await h.emit("session_start");
  await h.emit("before_agent_start", { prompt: "refactor widget layout" });
  await h.emit("agent_start");
  h.sendInput("\x1b[O");
  h.advance(12_000);
  await h.emit("agent_end", { messages: [{ role: "assistant", stopReason: "stop" }] });
  await h.emit("agent_settled");

  assert.equal(h.notifications.length, 1);
  assert.equal(h.notifications[0].title, "Pi run complete · demo-session");
  assert.equal(h.notifications[0].expiryMs, null);
  assert.match(h.notifications[0].body, /refactor widget layout/);
});

test("delays notification until away threshold and cancels if refocused", async () => {
  const h = createHarness(1_000);
  await h.emit("session_start");
  await h.emit("before_agent_start", { prompt: "check build" });
  await h.emit("agent_start");
  h.advance(10_000);
  h.sendInput("\x1b[O");
  h.advance(2_000);
  await h.emit("agent_end", { messages: [{ role: "assistant", stopReason: "stop" }] });
  await h.emit("agent_settled");

  assert.equal(h.notifications.length, 0);
  h.sendInput("\x1b[I");
  h.advance(5_000);
  assert.equal(h.notifications.length, 0);
});

test("suppresses notifications for non-tui sessions", async () => {
  const h = createHarness(1_000);
  await h.emit("session_start", {}, { ...h.ctx, mode: "rpc" });
  await h.emit("agent_start");
  h.advance(20_000);
  await h.emit("agent_end", { messages: [{ role: "assistant", stopReason: "stop" }] });
  await h.emit("agent_settled");
  assert.equal(h.notifications.length, 0);
  assert.equal(h.terminalWrites.length, 0);
});

test("detects rex sessions via TERM_PROGRAM or REX_BLOCK", () => {
  assert.equal(isRexSession({}), false);
  assert.equal(isRexSession({ TERM_PROGRAM: "kitty" }), false);
  assert.equal(isRexSession({ TERM_PROGRAM: "rex" }), true);
  assert.equal(isRexSession({ REX_BLOCK: "block:01a2b7f5-a531-7a52-94d9-f3fc6c0ff651" }), true);
  assert.equal(isRexSession({ TERM_PROGRAM: "tmux", REX_BLOCK: "block:nested" }), true);
});

test("suppresses notifications and focus queries inside rex sessions", async () => {
  for (const env of [
    { TERM_PROGRAM: "rex" },
    { REX_BLOCK: "block:01a2b7f5-a531-7a52-94d9-f3fc6c0ff651" },
  ]) {
    const h = createHarness(1_000, env);
    await h.emit("session_start");
    await h.emit("before_agent_start", { prompt: "long task in rex" });
    await h.emit("agent_start");
    h.sendInput("\x1b[O");
    h.advance(20_000);
    await h.emit("agent_end", { messages: [{ role: "assistant", stopReason: "stop" }] });
    await h.emit("agent_settled");

    assert.equal(h.notifications.length, 0);
    assert.equal(h.terminalWrites.length, 0);

    await h.runCommand("notify-check");
    assert.equal(h.uiNotifications.length, 1);
    assert.match(h.uiNotifications[0].message, /Suppression: rex session/);
  }
});

test("buildNotification handles failed outcome", () => {
  const n = buildNotification(
    { prompt: "run tests", runDurationMs: 65_000, outcome: "failed", label: "nix_config" },
    DEFAULT_CONFIG,
  );
  assert.equal(n.title, "Pi run failed · nix_config");
  assert.match(n.body, /1m 5s/);
});

test("registers notify-check without notify-test and delivers via busctl D-Bus Notify with default action", async () => {
  const h = createHarness(1_000);
  assert.deepEqual(h.commands, ["notify-check"]);

  const execCalls = [];
  const res = await deliverNotification(
    {
      async exec(cmd, args) {
        execCalls.push({ cmd, args });
        return { code: 0, stdout: "u 42\n", stderr: "" };
      },
    },
    { title: "Pi run complete · nix_config", body: "Duration: 12s", urgency: "normal", expiryMs: null },
    new AbortController().signal,
    "linux",
  );
  assert.deepEqual(res, { ok: true, id: 42 });
  assert.equal(execCalls.length, 1);
  assert.equal(execCalls[0].cmd, "busctl");
  assert.deepEqual(execCalls[0].args, [
    "--user",
    "call",
    "--",
    "org.freedesktop.Notifications",
    "/org/freedesktop/Notifications",
    "org.freedesktop.Notifications",
    "Notify",
    "susssasa{sv}i",
    "Pi",
    "0",
    "utilities-terminal",
    "Pi run complete · nix_config",
    "Duration: 12s",
    "2",
    "default",
    "",
    "1",
    "urgency",
    "y",
    "1",
    "-1",
  ]);

  const resExplicit = await deliverNotification(
    {
      async exec(cmd, args) {
        execCalls.push({ cmd, args });
        return { code: 0, stdout: "u 43\n", stderr: "" };
      },
    },
    { title: "Pi run failed · nix_config", body: "Duration: 12s", urgency: "critical", expiryMs: 5_000 },
    new AbortController().signal,
    "linux",
  );
  assert.deepEqual(resExplicit, { ok: true, id: 43 });
  assert.deepEqual(execCalls[1].args, [
    "--user",
    "call",
    "--",
    "org.freedesktop.Notifications",
    "/org/freedesktop/Notifications",
    "org.freedesktop.Notifications",
    "Notify",
    "susssasa{sv}i",
    "Pi",
    "0",
    "utilities-terminal",
    "Pi run failed · nix_config",
    "Duration: 12s",
    "2",
    "default",
    "",
    "1",
    "urgency",
    "y",
    "2",
    "5000",
  ]);
});

test("parseNotificationId validates uint32 notification IDs", () => {
  assert.equal(parseNotificationId("u 42\n"), 42);
  assert.equal(parseNotificationId("42\n"), 42);
  assert.equal(parseNotificationId("u 4294967295 "), 4294967295);
  assert.equal(parseNotificationId("u 0"), undefined);
  assert.equal(parseNotificationId("0"), undefined);
  assert.equal(parseNotificationId("-1"), undefined);
  assert.equal(parseNotificationId("u 4294967296"), undefined);
  assert.equal(parseNotificationId(""), undefined);
  assert.equal(parseNotificationId("not-an-id"), undefined);
});

test("closeNotification calls freedesktop D-Bus CloseNotification via busctl", async () => {
  const execCalls = [];
  await closeNotification(
    {
      async exec(cmd, args, opts) {
        execCalls.push({ cmd, args, opts });
        return { code: 0, stdout: "", stderr: "" };
      },
    },
    42,
    "linux",
  );
  assert.equal(execCalls.length, 1);
  assert.equal(execCalls[0].cmd, "busctl");
  assert.deepEqual(execCalls[0].args, [
    "--user",
    "call",
    "--",
    "org.freedesktop.Notifications",
    "/org/freedesktop/Notifications",
    "org.freedesktop.Notifications",
    "CloseNotification",
    "u",
    "42",
  ]);
  assert.equal(execCalls[0].opts.timeout, 2_000);
});

test("dismisses active notification toast once when terminal regains focus", async () => {
  const h = createHarness(1_000);
  await h.emit("session_start");
  await h.emit("before_agent_start", { prompt: "build firmware" });
  await h.emit("agent_start");
  h.sendInput("\x1b[O");
  h.advance(12_000);
  await h.emit("agent_end", { messages: [{ role: "assistant", stopReason: "stop" }] });
  await h.emit("agent_settled");
  await h.flush();

  assert.equal(h.notifications.length, 1);
  assert.deepEqual(h.closedIds, []);

  h.sendInput("\x1b[I");
  await h.flush();
  assert.deepEqual(h.closedIds, [101]);

  h.sendInput("\x1b[I");
  await h.flush();
  assert.deepEqual(h.closedIds, [101]);
});

test("dismisses notification even if focus returns while delivery is still in flight", async () => {
  let resolveDelivery;
  const h = createHarness(1_000, {}, {
    notify: () => new Promise((resolvePromise) => {
      resolveDelivery = resolvePromise;
    }),
  });
  await h.emit("session_start");
  await h.emit("before_agent_start", { prompt: "in-flight test" });
  await h.emit("agent_start");
  h.sendInput("\x1b[O");
  h.advance(12_000);
  await h.emit("agent_end", { messages: [{ role: "assistant", stopReason: "stop" }] });
  await h.emit("agent_settled");

  // User jumps to the window before notify-send prints the notification ID.
  h.sendInput("\x1b[I");
  assert.deepEqual(h.closedIds, []);

  resolveDelivery(77);
  await h.flush();
  assert.deepEqual(h.closedIds, [77]);
});

test("dismisses multiple active notifications (question + completion) on focus and shutdown", async () => {
  const h = createHarness(1_000);
  await h.emit("session_start");
  await h.emit("before_agent_start", { prompt: "deploy stack" });
  await h.emit("agent_start");
  h.sendInput("\x1b[O");
  await h.emit("ui_prompt_start");
  h.advance(6_000);
  await h.emit("ui_prompt_end");
  h.advance(6_000);
  await h.emit("agent_end", { messages: [{ role: "assistant", stopReason: "stop" }] });
  await h.emit("agent_settled");
  await h.flush();

  assert.equal(h.notifications.length, 2);
  assert.deepEqual(h.closedIds, []);

  await h.emit("session_shutdown");
  assert.deepEqual(h.closedIds, [101, 102]);
});

test("dismisses active notification when user starts a new run or sends input", async () => {
  const h = createHarness(1_000);
  await h.emit("session_start");
  await h.emit("before_agent_start", { prompt: "first task" });
  await h.emit("agent_start");
  h.sendInput("\x1b[O");
  h.advance(12_000);
  await h.emit("agent_end", { messages: [{ role: "assistant", stopReason: "stop" }] });
  await h.emit("agent_settled");
  await h.flush();

  assert.deepEqual(h.closedIds, []);
  await h.emit("input");
  await h.flush();
  assert.deepEqual(h.closedIds, [101]);
});
