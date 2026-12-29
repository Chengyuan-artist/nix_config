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
  isRexSession,
  parseConfig,
  scanFocusInput,
} = await import("./index.ts");

function createHarness(initialNow = 1_000, env = {}) {
  let currentNow = initialNow;
  const handlers = new Map();
  const eventListeners = new Map();
  const inputListeners = [];
  const notifications = [];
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
    notify: (n) => { notifications.push(n); },
    schedule: (delayMs, cb) => {
      const item = { at: currentNow + delayMs, cb, cancelled: false };
      timers.push(item);
      return () => { item.cancelled = true; };
    },
    env,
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

  const runCommand = async (name, args = "", customCtx = ctx) => {
    const fn = commandHandlers.get(name);
    assert.ok(fn, `command ${name} not registered`);
    return await fn(args, customCtx);
  };

  return { emit, sendInput, advance, runCommand, notifications, uiNotifications, terminalWrites, commands, ctx };
}

test("default config uses persistent notification expiry (0)", () => {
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

test("registers notify-check without notify-test and delivers via notify-send", async () => {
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
  assert.equal(execCalls[0].cmd, "notify-send");
  assert.deepEqual(execCalls[0].args, [
    "--app-name=Pi",
    "--icon=utilities-terminal",
    "--urgency=normal",
    "--expire-time=0",
    "--",
    "Pi run complete · nix_config",
    "Duration: 12s",
  ]);
});
