// Derived from xieby1/pi-heuristic-notify, adapted for local Kitty TUI + Noctalia.
// Changes vs upstream:
// - Observes raw process.stdin via StdinBuffer + DECRQM (?1004$p) so fullscreen TUI
//   focus tracking works without patching pi-coding-agent and cooperates with other
//   extensions using DECSET 1004.
// - Delivers notifications via `busctl --user call ... org.freedesktop.Notifications.Notify`
//   (app_name = "Pi") with default expirySeconds = null (expire_timeout = -1 so Noctalia
//   applies its standard notification timeout and keeps history) and actions = ["default", ""]
//   so Noctalia retains the ID in pendingDBusClose after timeout; calling CloseNotification
//   when the terminal regains focus then closes any active toast AND marks the Pi history
//   entry as read (clearing Noctalia's unread indicator while preserving history).
// - Includes session/directory label in notification titles and also listens to
//   native ui_prompt_start/ui_prompt_end events.

import { readFileSync, writeFileSync } from "node:fs";
import { basename, join } from "node:path";
import { stripVTControlCharacters } from "node:util";
import { getAgentDir, type ExtensionAPI, type ExtensionContext } from "@earendil-works/pi-coding-agent";
import { StdinBuffer } from "@earendil-works/pi-tui";

const ESC = "\x1b";
const QUERY_FOCUS_REPORTING = `${ESC}[?1004$p`;
const ENABLE_FOCUS_REPORTING = `${ESC}[?1004h`;
const DISABLE_FOCUS_REPORTING = `${ESC}[?1004l`;
const FOCUS_QUERY_REPLY = /^\x1b\[\?1004;([0-4])\$y$/;

export type FocusState = {
  focused: boolean;
  observed: boolean;
  unfocusedSince: number | undefined;
};

export function createFocusState(): FocusState {
  return { focused: true, observed: false, unfocusedSince: undefined };
}

export function scanFocusInput(data: string, state: FocusState, now: number): string | null | undefined {
  let matched = false;
  const output = data.replace(/\x1b\[([IO])/g, (_sequence, event: string) => {
    matched = true;
    if (event === "I") {
      state.focused = true;
      state.observed = true;
      state.unfocusedSince = undefined;
    } else {
      if (!state.observed || state.focused) state.unfocusedSince = now;
      state.focused = false;
      state.observed = true;
    }
    return "";
  });
  return matched ? output || null : undefined;
}

export function continuousAwayMs(state: FocusState, now: number): number | undefined {
  return state.observed && !state.focused && state.unfocusedSince !== undefined
    ? now - state.unfocusedSince
    : undefined;
}

function writeTerminal(data: string): void {
  try {
    writeFileSync("/dev/tty", data);
  } catch {
    if (process.stdout.isTTY) process.stdout.write(data);
  }
}

export type NotificationUrgency = "low" | "normal" | "critical";

export type NotifyConfig = {
  minimumRunMs: number;
  minimumAwayMs: number;
  urgency: NotificationUrgency;
  expiryMs: number | null;
  showPrompt: boolean;
  notifyOnQuestion: boolean;
};

export const DEFAULT_CONFIG: NotifyConfig = {
  minimumRunMs: 10_000,
  minimumAwayMs: 5_000,
  urgency: "normal",
  expiryMs: null,
  showPrompt: true,
  notifyOnQuestion: true,
};

type ConfigResult =
  | { ok: true; config: NotifyConfig }
  | { ok: false; error: string };

function seconds(value: unknown, property: string, fallbackMs: number): number | string {
  if (value === undefined) return fallbackMs;
  const milliseconds = typeof value === "number" ? value * 1_000 : NaN;
  return Number.isFinite(milliseconds) && (value as number) >= 0
    ? milliseconds
    : `${property} must be a finite non-negative number`;
}

function expirySeconds(value: unknown, fallbackMs: number | null): number | null | string {
  if (value === undefined) return fallbackMs;
  if (value === null || value === -1) return null;
  const milliseconds = typeof value === "number" ? value * 1_000 : NaN;
  return Number.isFinite(milliseconds) && (value as number) >= 0
    ? milliseconds
    : "expirySeconds must be null, -1, or a finite non-negative number";
}

export function parseConfig(values: Record<string, unknown>): ConfigResult {
  const minimumRunMs = seconds(values.minimumRunSeconds, "minimumRunSeconds", DEFAULT_CONFIG.minimumRunMs);
  if (typeof minimumRunMs === "string") return { ok: false, error: minimumRunMs };

  const minimumAwayMs = seconds(values.minimumAwaySeconds, "minimumAwaySeconds", DEFAULT_CONFIG.minimumAwayMs);
  if (typeof minimumAwayMs === "string") return { ok: false, error: minimumAwayMs };

  const expiryMs = expirySeconds(values.expirySeconds, DEFAULT_CONFIG.expiryMs);
  if (typeof expiryMs === "string") return { ok: false, error: expiryMs };

  const urgency = values.urgency ?? DEFAULT_CONFIG.urgency;
  if (urgency !== "low" && urgency !== "normal" && urgency !== "critical") {
    return { ok: false, error: "urgency must be low, normal, or critical" };
  }

  const showPrompt = values.showPrompt ?? DEFAULT_CONFIG.showPrompt;
  if (typeof showPrompt !== "boolean") {
    return { ok: false, error: "showPrompt must be boolean" };
  }
  const notifyOnQuestion = values.notifyOnQuestion ?? DEFAULT_CONFIG.notifyOnQuestion;
  if (typeof notifyOnQuestion !== "boolean") {
    return { ok: false, error: "notifyOnQuestion must be boolean" };
  }

  return {
    ok: true,
    config: { minimumRunMs, minimumAwayMs, urgency, expiryMs, showPrompt, notifyOnQuestion },
  };
}

export function configPath(agentDir = getAgentDir()): string {
  return join(agentDir, "pi-heuristic-notify.json");
}

export function loadConfig(agentDir = getAgentDir()): ConfigResult {
  const path = configPath(agentDir);
  let contents: string;
  try {
    contents = readFileSync(path, "utf8");
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code === "ENOENT") return { ok: true, config: DEFAULT_CONFIG };
    return { ok: false, error: `${path}: ${error instanceof Error ? error.message : String(error)}` };
  }

  try {
    const values: unknown = JSON.parse(contents);
    if (typeof values !== "object" || values === null || Array.isArray(values)) {
      return { ok: false, error: `${path}: configuration must be a JSON object` };
    }
    const result = parseConfig(values as Record<string, unknown>);
    return result.ok ? result : { ok: false, error: `${path}: ${result.error}` };
  } catch (error) {
    return { ok: false, error: `${path}: ${error instanceof Error ? error.message : String(error)}` };
  }
}

export type EligibleRun = {
  prompt: string;
  runDurationMs: number;
  outcome: "complete" | "failed";
  label?: string;
};

export type NotificationContent = {
  title: string;
  body: string;
  urgency: NotificationUrgency;
  expiryMs: number | null;
};

type DeliveryResult =
  | { ok: true; id?: number }
  | { ok: false; error?: string; aborted?: boolean };

function commandError(command: string, result: { code: number; stderr: string; stdout: string }): string {
  const detail = (result.stderr || result.stdout).trim();
  return `${command}: ${detail || `exit code ${result.code}`}`;
}

const NOTIFY_DBUS_SERVICE = "org.freedesktop.Notifications";
const NOTIFY_DBUS_PATH = "/org/freedesktop/Notifications";
const NOTIFY_DBUS_INTERFACE = "org.freedesktop.Notifications";
const URGENCY_BYTE: Record<NotificationUrgency, number> = {
  low: 0,
  normal: 1,
  critical: 2,
};

export function parseNotificationId(stdout: string): number | undefined {
  const match = /^(?:u\s+)?([1-9]\d*)$/.exec(stdout.trim());
  if (!match) return undefined;
  const id = Number(match[1]);
  return Number.isSafeInteger(id) && id <= 0xffff_ffff ? id : undefined;
}

export async function deliverNotification(
  pi: ExtensionAPI,
  notification: NotificationContent,
  signal: AbortSignal,
  platform = process.platform,
): Promise<DeliveryResult> {
  if (signal.aborted) return { ok: false, aborted: true };
  if (platform !== "linux") return { ok: false, error: "no supported notification backend" };
  try {
    const expireTimeout = notification.expiryMs === null
      ? -1
      : Math.min(Math.round(notification.expiryMs), 0x7fff_ffff);
    const result = await pi.exec("busctl", [
      "--user",
      "call",
      "--",
      NOTIFY_DBUS_SERVICE,
      NOTIFY_DBUS_PATH,
      NOTIFY_DBUS_INTERFACE,
      "Notify",
      "susssasa{sv}i",
      "Pi",
      "0",
      "utilities-terminal",
      notification.title,
      notification.body,
      "2",
      "default",
      "",
      "1",
      "urgency",
      "y",
      String(URGENCY_BYTE[notification.urgency]),
      String(expireTimeout),
    ], { signal });
    if (signal.aborted) return { ok: false, aborted: true };
    if (result.code === 0) {
      const id = parseNotificationId(result.stdout);
      return id === undefined ? { ok: true } : { ok: true, id };
    }
    return { ok: false, error: commandError("busctl", result) };
  } catch (error) {
    if (signal.aborted) return { ok: false, aborted: true };
    return { ok: false, error: `busctl: ${error instanceof Error ? error.message : String(error)}` };
  }
}

export async function closeNotification(
  pi: ExtensionAPI,
  id: number,
  platform = process.platform,
): Promise<void> {
  if (platform !== "linux" || !Number.isSafeInteger(id) || id < 1 || id > 0xffff_ffff) return;
  try {
    await pi.exec("busctl", [
      "--user",
      "call",
      "--",
      NOTIFY_DBUS_SERVICE,
      NOTIFY_DBUS_PATH,
      NOTIFY_DBUS_INTERFACE,
      "CloseNotification",
      "u",
      String(id),
    ], { timeout: 2_000 });
  } catch {
    // Best-effort: notification may already be closed or D-Bus unavailable.
  }
}

export function sanitizePrompt(prompt: string, maxCodePoints = 160): string {
  const normalized = stripVTControlCharacters(prompt)
    .replace(/[\x00-\x1f\x7f]/g, " ")
    .replace(/\s+/g, " ")
    .trim();
  const characters = Array.from(normalized);
  return characters.length <= maxCodePoints
    ? normalized
    : `${characters.slice(0, maxCodePoints - 3).join("")}...`;
}

export function formatDuration(durationMs: number): string {
  if (durationMs < 1_000) return `${durationMs}ms`;
  if (durationMs < 60_000) return `${Math.floor(durationMs / 100) / 10}s`;
  const minutes = Math.floor(durationMs / 60_000);
  const secs = Math.floor((durationMs % 60_000) / 1_000);
  return secs ? `${minutes}m ${secs}s` : `${minutes}m`;
}

function withLabel(base: string, label?: string): string {
  const clean = label ? sanitizePrompt(label, 48) : "";
  return clean ? `${base} · ${clean}` : base;
}

export function buildNotification(run: EligibleRun, config: NotifyConfig): NotificationContent {
  const duration = `Duration: ${formatDuration(run.runDurationMs)}`;
  const prompt = sanitizePrompt(run.prompt) || "No prompt";
  return {
    title: withLabel(run.outcome === "failed" ? "Pi run failed" : "Pi run complete", run.label),
    body: config.showPrompt ? `Prompt: ${prompt}\n${duration}` : duration,
    urgency: config.urgency,
    expiryMs: config.expiryMs,
  };
}

export function buildQuestionNotification(
  question: string,
  prompt: string,
  elapsedMs: number,
  config: NotifyConfig,
  label?: string,
): NotificationContent {
  const duration = `Duration: ${formatDuration(elapsedMs)}`;
  const shortQuestion = sanitizePrompt(question);
  const details = [
    shortQuestion && `Question: ${shortQuestion}`,
    `Prompt: ${sanitizePrompt(prompt) || "No prompt"}`,
    duration,
  ].filter(Boolean).join("\n");
  return {
    title: withLabel("Pi needs your input", label),
    body: config.showPrompt ? details : duration,
    urgency: config.urgency,
    expiryMs: config.expiryMs,
  };
}

export function isRexSession(env: NodeJS.ProcessEnv = process.env): boolean {
  return env.TERM_PROGRAM === "rex" || Boolean(env.REX_BLOCK);
}

type Runtime = {
  now?: () => number;
  writeTerminal?: (data: string) => void;
  notify?: (notification: NotificationContent) => void | number | Promise<void | number | undefined>;
  closeNotification?: (id: number) => void | Promise<void>;
  schedule?: (delayMs: number, callback: () => void) => () => void;
  platform?: NodeJS.Platform;
  env?: NodeJS.ProcessEnv;
  loadConfig?: () => ConfigResult;
  attachRawStdin?: boolean;
};

function sessionLabel(ctx: ExtensionContext | undefined): string {
  if (!ctx) return "";
  return ctx.sessionManager.getSessionName() || basename(ctx.cwd) || "";
}

export default function heuristicNotify(
  pi: ExtensionAPI,
  runtime: Runtime = {},
): void {
  const now = runtime.now ?? Date.now;
  const write = runtime.writeTerminal ?? writeTerminal;
  const env = runtime.env ?? process.env;
  const schedule = runtime.schedule ?? ((delayMs, callback) => {
    const timer = setTimeout(callback, delayMs);
    timer.unref?.();
    return () => clearTimeout(timer);
  });
  const attachRawStdin = runtime.attachRawStdin ?? true;
  const focus = createFocusState();
  const controllers = new Set<AbortController>();
  const activeNotificationIds = new Set<number>();
  let dismissEpoch = 0;
  let activeCtx: ExtensionContext | undefined;
  let config: NotifyConfig | undefined;
  let reportError: ((message: string) => void) | undefined;
  let runStart: number | undefined;
  let lastRunDurationMs: number | undefined;
  let suppression = "unknown focus";
  let prompt = "";
  let agentEnded = false;
  let stopReason: string | undefined;
  let cancelPending: (() => void) | undefined;
  let unsubscribeInput: (() => void) | undefined;
  let unsubscribeQuestions: (() => void) | undefined;
  let unsubscribeRetry: (() => void) | undefined;
  let retryId: number | undefined;
  let retryCompleted = false;
  let retrySettlement: { at: number; unfocusedSince: number | undefined; stopReason: string | undefined } | undefined;
  let activeTui = false;
  let watchingFocus = false;
  let ownsFocus = false;
  let queryingFocus = false;
  let cancelFocusQuery: (() => void) | undefined;
  let focusBuffer: StdinBuffer | undefined;
  const questions = new Map<string, { question: string; blocked?: boolean; cancel?: () => void; notified?: boolean; suppressed?: boolean }>();

  const abortDeliveries = () => {
    for (const controller of controllers) controller.abort();
    controllers.clear();
  };
  const send = async (notification: NotificationContent) => {
    const controller = new AbortController();
    controllers.add(controller);
    try {
      return await deliverNotification(pi, notification, controller.signal, runtime.platform);
    } finally {
      controllers.delete(controller);
    }
  };
  const dismissOne = (id: number): Promise<void> => {
    if (runtime.closeNotification) {
      return Promise.resolve(runtime.closeNotification(id)).catch(() => {});
    }
    return closeNotification(pi, id, runtime.platform);
  };
  const dismissActiveNotifications = (): Promise<void> => {
    dismissEpoch += 1;
    if (activeNotificationIds.size === 0) return Promise.resolve();
    const ids = [...activeNotificationIds];
    activeNotificationIds.clear();
    return Promise.all(ids.map((id) => dismissOne(id))).then(() => undefined);
  };
  const recordNotificationId = (id: number | undefined, epoch: number) => {
    if (id === undefined) return;
    if (epoch !== dismissEpoch || !activeTui || (focus.observed && focus.focused)) {
      void dismissOne(id);
      return;
    }
    activeNotificationIds.add(id);
  };
  const notify = (notification: NotificationContent) => {
    const epoch = dismissEpoch;
    if (runtime.notify) {
      void Promise.resolve(runtime.notify(notification))
        .then((id) => {
          if (typeof id === "number") recordNotificationId(id, epoch);
        })
        .catch((error) => {
          reportError?.(error instanceof Error ? error.message : String(error));
        });
      return;
    }
    void send(notification).then((result) => {
      if (result.ok) {
        recordNotificationId(result.id, epoch);
      } else if (!result.aborted) {
        reportError?.(result.error ?? "unknown delivery failure");
      }
    });
  };
  const cancelEligibility = () => {
    cancelPending?.();
    cancelPending = undefined;
  };
  const resetRun = () => {
    runStart = undefined;
    agentEnded = false;
    stopReason = undefined;
    retryCompleted = false;
    retrySettlement = undefined;
  };
  const clearQuestions = () => {
    for (const question of questions.values()) question.cancel?.();
    questions.clear();
  };

  const stopWatchingFocus = () => {
    if (ownsFocus) write(DISABLE_FOCUS_REPORTING);
    watchingFocus = false;
    ownsFocus = false;
    queryingFocus = false;
    cancelFocusQuery?.();
    cancelFocusQuery = undefined;
  };

  const queryFocus = () => {
    if (!activeTui || watchingFocus || queryingFocus) return;
    queryingFocus = true;
    cancelFocusQuery = schedule(1_000, () => {
      cancelFocusQuery = undefined;
      if (!queryingFocus) return;
      queryingFocus = false;
      ownsFocus = true;
      watchingFocus = true;
      write(ENABLE_FOCUS_REPORTING);
    });
    write(QUERY_FOCUS_REPORTING);
  };

  const scheduleQuestion = (id: string) => {
    const question = questions.get(id);
    if (!config?.notifyOnQuestion || !question?.blocked || question.cancel || question.notified || question.suppressed || runStart === undefined) return;
    const awayMs = continuousAwayMs(focus, now());
    if (awayMs === undefined) return;
    question.cancel = schedule(Math.max(config.minimumAwayMs - awayMs, 0), () => {
      delete question.cancel;
      if (questions.get(id) !== question || !question.blocked || !config?.notifyOnQuestion || question.suppressed || runStart === undefined) return;
      const readyAt = now();
      const currentAwayMs = continuousAwayMs(focus, readyAt);
      if (currentAwayMs === undefined) return;
      if (currentAwayMs < config.minimumAwayMs) {
        scheduleQuestion(id);
        return;
      }
      question.notified = true;
      void notify(buildQuestionNotification(question.question, prompt, readyAt - runStart, config, sessionLabel(activeCtx)));
    });
  };

  const handleFocusSequence = (data: string) => {
    if (queryingFocus) {
      const match = FOCUS_QUERY_REPLY.exec(data);
      if (match) {
        queryingFocus = false;
        cancelFocusQuery?.();
        cancelFocusQuery = undefined;
        const mode = match[1];
        if (mode === "1" || mode === "2") {
          ownsFocus = mode === "2";
          watchingFocus = true;
          if (ownsFocus) write(ENABLE_FOCUS_REPORTING);
        } else {
          stopWatchingFocus();
        }
        return;
      }
    }
    if (data.includes(`${ESC}[I`)) {
      cancelEligibility();
      for (const question of questions.values()) {
        question.cancel?.();
        delete question.cancel;
        question.suppressed = true;
      }
      suppression = "focused";
      void dismissActiveNotifications();
    }
    scanFocusInput(data, focus, now());
    if (data.includes(`${ESC}[O`)) {
      for (const id of questions.keys()) scheduleQuestion(id);
    }
  };

  const observeRawStdin = (chunk: string | Buffer) => {
    focusBuffer?.process(chunk);
  };

  const onStdinPause = () => {
    stopWatchingFocus();
    Object.assign(focus, createFocusState());
  };

  const onStdinResume = () => {
    if (activeTui) queryFocus();
  };

  const listenForQuestions = () => {
    if (unsubscribeQuestions) return;
    const stopPrompt = pi.events.on("rpiv:ask-user:prompt", (data) => {
      const payload = data as { toolCallId?: unknown; questions?: Array<{ question?: unknown }> } | null;
      if (!payload || typeof payload.toolCallId !== "string" || !payload.toolCallId) return;
      const question = questions.get(payload.toolCallId) ?? { question: "" };
      question.question = typeof payload.questions?.[0]?.question === "string" ? payload.questions[0].question : "";
      questions.set(payload.toolCallId, question);
    });
    const stopBlocked = pi.events.on("rpiv:ask-user:blocked", (data) => {
      const payload = data as { toolCallId?: unknown; active?: unknown } | null;
      if (!payload || typeof payload.toolCallId !== "string" || !payload.toolCallId) return;
      if (payload.active === false) {
        questions.get(payload.toolCallId)?.cancel?.();
        questions.delete(payload.toolCallId);
      } else if (payload.active === true) {
        const question = questions.get(payload.toolCallId) ?? { question: "" };
        if (question.blocked) return;
        question.blocked = true;
        question.suppressed = !focus.observed || focus.focused;
        questions.set(payload.toolCallId, question);
        scheduleQuestion(payload.toolCallId);
      }
    });
    unsubscribeQuestions = () => { stopPrompt(); stopBlocked(); };
  };

  const cancelRetry = () => {
    if (retryId === undefined) return;
    retryId = undefined;
    cancelEligibility();
    resetRun();
    suppression = "retry cancelled";
  };

  const listenForRetry = () => {
    if (unsubscribeRetry) return;
    const stopStarted = pi.events.on("pi-retry:started", (data) => {
      const id = (data as { retryId?: unknown } | null)?.retryId;
      if (typeof id !== "number") return;
      retryId = id;
      retryCompleted = false;
      retrySettlement = undefined;
      cancelEligibility();
      suppression = "retry in progress";
    });
    const finish = (data: unknown, completed: boolean) => {
      const id = (data as { retryId?: unknown } | null)?.retryId;
      if (id !== retryId || retryId === undefined) return;
      if (completed) {
        retryCompleted = true;
        if (!retrySettlement || retrySettlement.stopReason === "error") return;
      }
      if (retrySettlement) {
        const { at, unfocusedSince } = retrySettlement;
        const awayMs = unfocusedSince !== undefined && focus.unfocusedSince === unfocusedSince
          ? continuousAwayMs(focus, now())
          : undefined;
        retryId = undefined;
        settleRun(at, awayMs ?? null);
      } else {
        retryId = undefined;
      }
    };
    const stopCompleted = pi.events.on("pi-retry:completed", (data) => finish(data, true));
    const stopCancelled = pi.events.on("pi-retry:cancelled", (data) => finish(data, false));
    unsubscribeRetry = () => { stopStarted(); stopCompleted(); stopCancelled(); };
  };

  const detachFocusListeners = () => {
    stopWatchingFocus();
    if (attachRawStdin) {
      process.stdin.off("pause", onStdinPause);
      process.stdin.off("resume", onStdinResume);
      process.stdin.off("data", observeRawStdin);
      process.off("exit", stopWatchingFocus);
      focusBuffer?.destroy();
      focusBuffer = undefined;
    }
    unsubscribeInput?.();
    unsubscribeInput = undefined;
    Object.assign(focus, createFocusState());
  };

  pi.registerCommand("notify-check", {
    description: "Show notification state and suppression reason",
    handler: async (_args, ctx) => {
      const at = now();
      const awayMs = continuousAwayMs(focus, at);
      const focusState = !focus.observed ? "unknown" : focus.focused ? "focused" : "unfocused";
      const runDurationMs = runStart === undefined ? lastRunDurationMs : at - runStart;
      const expiryLabel = config
        ? (config.expiryMs === null
          ? "server default"
          : config.expiryMs === 0
            ? "persistent (0)"
            : formatDuration(config.expiryMs))
        : "n/a";
      const configText = config
        ? `run >= ${formatDuration(config.minimumRunMs)}; away >= ${formatDuration(config.minimumAwayMs)}; urgency ${config.urgency}; expiry ${expiryLabel}; prompt ${config.showPrompt ? "shown" : "hidden"}; questions ${config.notifyOnQuestion ? "on" : "off"}`
        : "invalid";
      ctx.ui.notify([
        `Config file: ${configPath()}`,
        `Config: ${configText}`,
        `Focus: ${focusState}; away ${awayMs === undefined ? "n/a" : formatDuration(awayMs)}; owns1004=${ownsFocus ? "yes" : "no"}`,
        `Run: ${runDurationMs === undefined ? "n/a" : formatDuration(runDurationMs)}`,
        `Pending delivery: ${cancelPending ? "yes" : "no"}`,
        `Active toasts: ${activeNotificationIds.size ? [...activeNotificationIds].join(", ") : "none"}`,
        `Backend: busctl (org.freedesktop.Notifications)`,
        `Suppression: ${suppression}`,
      ].join("\n"), "info");
    },
  });

  pi.on("session_start", (_event, ctx) => {
    abortDeliveries();
    void dismissActiveNotifications();
    cancelEligibility();
    clearQuestions();
    resetRun();
    detachFocusListeners();
    activeCtx = ctx;
    activeTui = false;
    retryId = undefined;
    lastRunDurationMs = undefined;
    prompt = "";

    if (ctx.mode !== "tui") {
      suppression = "non-tui session";
      return;
    }

    if (isRexSession(env)) {
      suppression = "rex session";
      return;
    }

    activeTui = true;

    reportError = (message) => ctx.ui.notify(`pi-heuristic-notify: ${message}`, "error");
    const result = (runtime.loadConfig ?? loadConfig)();
    config = result.ok ? result.config : undefined;
    suppression = result.ok ? "unknown focus" : "invalid config";
    if (!result.ok) ctx.ui.notify(`pi-heuristic-notify disabled: ${result.error}`, "error");
    listenForQuestions();
    listenForRetry();

    if (attachRawStdin) {
      focusBuffer = new StdinBuffer();
      focusBuffer.on("data", handleFocusSequence);
      process.stdin.on("data", observeRawStdin);
      process.stdin.on("pause", onStdinPause);
      process.stdin.on("resume", onStdinResume);
      process.on("exit", stopWatchingFocus);
      unsubscribeInput = ctx.ui.onTerminalInput((data) => {
        if (data === ESC) cancelRetry();
        if (queryingFocus && FOCUS_QUERY_REPLY.test(data)) return { consume: true };
        if (ownsFocus && (data === `${ESC}[I` || data === `${ESC}[O`)) return { consume: true };
        return undefined;
      });
      queryFocus();
    } else {
      unsubscribeInput = ctx.ui.onTerminalInput((data) => {
        if (data === ESC) cancelRetry();
        if (data.includes(`${ESC}[I`) || data.includes(`${ESC}[O`)) {
          handleFocusSequence(data);
          const cleaned = data.replace(/\x1b\[[IO]/g, "");
          return cleaned ? { data: cleaned } : { consume: true };
        }
        return undefined;
      });
      ownsFocus = true;
      watchingFocus = true;
      write(ENABLE_FOCUS_REPORTING);
    }
  });

  pi.on("input", () => {
    cancelRetry();
    if (activeTui) void dismissActiveNotifications();
  });

  pi.on("before_agent_start", (event, ctx) => {
    if (!activeTui) return;
    activeCtx = ctx;
    if (typeof event.prompt === "string") prompt = event.prompt;
  });

  pi.on("agent_start", (_event, ctx) => {
    if (!activeTui) return;
    activeCtx = ctx;
    cancelEligibility();
    void dismissActiveNotifications();
    runStart ??= now();
    suppression = "run in progress";
    agentEnded = false;
    stopReason = undefined;
    retrySettlement = undefined;
  });

  pi.on("ui_prompt_start", (_event, ctx) => {
    if (!activeTui) return;
    activeCtx = ctx;
    const id = "__native_ui_prompt__";
    if (questions.has(id)) return;
    const question = {
      question: "Waiting for confirmation in terminal",
      blocked: true,
      suppressed: !focus.observed || focus.focused,
    };
    questions.set(id, question);
    scheduleQuestion(id);
  });

  pi.on("ui_prompt_end", () => {
    const id = "__native_ui_prompt__";
    questions.get(id)?.cancel?.();
    questions.delete(id);
  });

  pi.on("agent_end", (event, ctx) => {
    if (!activeTui) return;
    activeCtx = ctx;
    agentEnded = true;
    stopReason = ctx.signal?.aborted
      ? "aborted"
      : [...event.messages].reverse().find((message) => message.role === "assistant")?.stopReason;
  });

  const settleRun = (settledAt = now(), awayMs: number | null | undefined = continuousAwayMs(focus, settledAt)) => {
    const startedAt = runStart;
    const ended = agentEnded;
    const finalStopReason = stopReason;
    const settledPrompt = prompt;
    const label = sessionLabel(activeCtx);
    resetRun();

    lastRunDurationMs = startedAt === undefined ? undefined : settledAt - startedAt;
    if (!config) {
      suppression = "invalid config";
      return;
    }
    if (startedAt === undefined || !ended) {
      suppression = "interrupted";
      return;
    }
    if (finalStopReason === "aborted") {
      suppression = "aborted";
      return;
    }
    const settledConfig = config;
    const runDurationMs = lastRunDurationMs!;
    if (runDurationMs < settledConfig.minimumRunMs) {
      suppression = "short run";
      return;
    }
    if (awayMs == null) {
      suppression = focus.observed ? "focused" : "unknown focus";
      return;
    }

    const minimumAwayMs = settledConfig.minimumAwayMs;
    const candidate: EligibleRun = {
      prompt: settledPrompt,
      runDurationMs,
      outcome: finalStopReason === "error" ? "failed" : "complete",
      label,
    };
    const deliver = () => {
      suppression = "eligible";
      void notify(buildNotification(candidate, settledConfig));
    };
    if (awayMs >= minimumAwayMs) {
      deliver();
      return;
    }

    suppression = "waiting for away threshold";
    cancelPending = schedule(minimumAwayMs - awayMs, () => {
      cancelPending = undefined;
      const currentAwayMs = continuousAwayMs(focus, now());
      if (currentAwayMs !== undefined && currentAwayMs >= minimumAwayMs) {
        deliver();
      }
    });
  };

  pi.on("agent_settled", (_event, ctx) => {
    if (!activeTui) return;
    activeCtx = ctx;
    if (retryId === undefined) settleRun();
    else {
      const at = now();
      retrySettlement = {
        at,
        unfocusedSince: continuousAwayMs(focus, at) === undefined ? undefined : focus.unfocusedSince,
        stopReason,
      };
      suppression = "retry in progress";
      if (retryCompleted && retrySettlement.stopReason !== "error") {
        const { at: settledAt, unfocusedSince } = retrySettlement;
        const awayMs = unfocusedSince !== undefined && focus.unfocusedSince === unfocusedSince
          ? continuousAwayMs(focus, now())
          : undefined;
        retryId = undefined;
        settleRun(settledAt, awayMs ?? null);
      }
    }
  });

  pi.on("session_shutdown", async () => {
    activeTui = false;
    activeCtx = undefined;
    cancelEligibility();
    clearQuestions();
    unsubscribeQuestions?.();
    unsubscribeQuestions = undefined;
    unsubscribeRetry?.();
    unsubscribeRetry = undefined;
    retryId = undefined;
    retryCompleted = false;
    abortDeliveries();
    await dismissActiveNotifications();
    reportError = undefined;
    resetRun();
    detachFocusListeners();
  });
}
