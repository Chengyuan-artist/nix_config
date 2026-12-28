import assert from "node:assert/strict";
import { registerHooks } from "node:module";
import test from "node:test";

registerHooks({
  resolve(specifier, context, nextResolve) {
    if (specifier.startsWith("@earendil-works/")) {
      return nextResolve(specifier, { ...context, parentURL: "file:///usr/lib/pi-web/package.json" });
    }
    return nextResolve(specifier, context);
  },
});

const {
  default: heuristicNotify,
  DEFAULT_CONFIG,
  buildNotification,
  continuousAwayMs,
  createFocusState,
  deliverNotification,
  parseConfig,
  scanFocusInput,
} = await import("./index.ts");

function createHarness(initialNow = 1_000) {
  let currentNow = initialNow;
  const handlers = new Map();
  const eventListeners = new Map();
  const inputListeners = [];
  const notifications = [];
  const terminalWrites = [];
  const timers = [];

  const commands = [];
  const pi = {
    on(event, fn) {
      const list = handlers.get(event) ?? [];
      list.push(fn);
      handlers.set(event, list);
    },
    registerCommand(name) {
      commands.push(name);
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
      notify() {},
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
    notify: (n) => { notifications.push(n); },
    schedule: (delayMs, cb) => {
      const item = { at: currentNow + delayMs, cb, cancelled: false };
      timers.push(item);
      return () => { item.cancelled = true; };
    },
    loadConfig: () => ({ ok: true, config: DEFAULT_CONFIG }),
    attachRawStdin: false,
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

  return { emit, sendInput, advance, notifications, terminalWrites, commands, ctx };
}

test("default config uses persistent DMS expiry (0)", () => {
  const parsed = parseConfig({});
  assert.equal(parsed.ok, true);
  assert.equal(parsed.config.expiryMs, 0);
  assert.equal(parsed.config.minimumRunMs, 10_000);
  assert.equal(parsed.config.minimumAwayMs, 5_000);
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
  assert.equal(h.notifications[0].expiryMs, 0);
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

test("buildNotification handles failed outcome", () => {
  const n = buildNotification(
    { prompt: "run tests", runDurationMs: 65_000, outcome: "failed", label: "nix_config" },
    DEFAULT_CONFIG,
  );
  assert.equal(n.title, "Pi run failed · nix_config");
  assert.match(n.body, /1m 5s/);
});

test("registers notify-check without notify-test and delivers via dms notify", async () => {
  const h = createHarness(1_000);
  assert.deepEqual(h.commands, ["notify-check"]);

  const execCalls = [];
  const res = await deliverNotification(
    {
      async exec(cmd, args) {
        execCalls.push({ cmd, args });
        return { code: 0, stdout: "", stderr: "" };
      },
    },
    { title: "Pi run complete · nix_config", body: "Duration: 12s", urgency: "normal", expiryMs: 0 },
    new AbortController().signal,
    "linux",
  );
  assert.deepEqual(res, { ok: true });
  assert.equal(execCalls.length, 1);
  assert.equal(execCalls[0].cmd, "dms");
  assert.deepEqual(execCalls[0].args, [
    "notify",
    "--app-name=Pi",
    "--icon=utilities-terminal",
    "--urgency=normal",
    "--expire-time=0",
    "Pi run complete · nix_config",
    "Duration: 12s",
  ]);
});
