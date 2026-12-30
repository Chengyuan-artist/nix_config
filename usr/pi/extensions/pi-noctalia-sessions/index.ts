import { randomUUID } from "node:crypto";
import { readFileSync, readlinkSync } from "node:fs";
import { basename } from "node:path";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { StdinBuffer } from "@earendil-works/pi-tui";
import { createSender } from "./transport.ts";

export type KittyOrigin = {
  pid: number;
  windowId?: string;
  listenOn?: string;
  piStartTicks: string;
};

const cleanText = (value: string, length: number) =>
  Array.from(value.replace(/[\x00-\x1f\x7f-\x9f]/g, " ")).slice(0, length).join("");

function recentPrompt(ctx: ExtensionContext): string {
  const branch = ctx.sessionManager.getBranch();
  for (let i = branch.length - 1; i >= 0; i--) {
    const entry = branch[i];
    if (entry.type !== "message" || entry.message.role !== "user") continue;
    const content = entry.message.content;
    const prompt = typeof content === "string"
      ? content
      : content.filter((part) => part.type === "text").map((part) => part.text).join(" ");
    return cleanText(prompt.replace(/\s+/g, " ").trim(), 160);
  }
  return "";
}

function isKittyExecutable(name: string): boolean {
  return name === "kitty" || name === ".kitty-wrapped";
}

export function kittyOrigin(env: NodeJS.ProcessEnv = process.env): KittyOrigin | undefined {
  if (process.platform !== "linux") return undefined;

  const rawWindowId = env.KITTY_WINDOW_ID?.trim();
  const windowId = rawWindowId && /^[1-9]\d*$/.test(rawWindowId) ? rawWindowId : undefined;
  const rawListenOn = env.KITTY_LISTEN_ON?.trim();
  const listenOn = rawListenOn && /^(unix|tcp):[^\x00-\x1f\x7f]+$/.test(rawListenOn) && rawListenOn.length <= 256
    ? rawListenOn
    : undefined;

  let pid = process.ppid;
  for (let depth = 0; pid > 1 && depth < 32; depth++) {
    try {
      const executable = basename(readlinkSync(`/proc/${pid}/exe`));
      if (isKittyExecutable(executable)) {
        const stat = readFileSync("/proc/self/stat", "utf8");
        const end = stat.lastIndexOf(") ");
        const piStartTicks = end < 0 ? undefined : stat.slice(end + 2).trim().split(/\s+/)[19];
        if (!piStartTicks || !/^[1-9]\d*$/.test(piStartTicks)) return undefined;
        return {
          pid,
          ...(windowId ? { windowId } : {}),
          ...(listenOn ? { listenOn } : {}),
          piStartTicks,
        };
      }
      const parent = readFileSync(`/proc/${pid}/status`, "utf8").match(/^PPid:\s*(\d+)$/m);
      if (!parent) break;
      pid = Number(parent[1]);
    } catch {
      break;
    }
  }
  return undefined;
}

export default function piNoctaliaSessions(pi: ExtensionAPI) {
  let sender: ReturnType<typeof createSender> | undefined;
  let heartbeat: ReturnType<typeof setInterval> | undefined;
  let context: ExtensionContext;
  let kitty: KittyOrigin | undefined;
  let instanceId: string;
  let startedAt: number;
  let lastUsedAt: number;
  let sequence = 0;
  let working = false;
  let waiting = false;
  let unseen = false;
  let focused: boolean | undefined;
  let watchingFocus = false;
  let ownsFocus = false;
  let queryingFocus = false;
  let focusBuffer: StdinBuffer | undefined;
  let focusTimeout: ReturnType<typeof setTimeout> | undefined;
  let stopFocusInput: (() => void) | undefined;
  let aborted = false;

  function stopWatchingFocus() {
    if (ownsFocus && process.stdout.isTTY) {
      try { process.stdout.write("\x1b[?1004l"); } catch {}
    }
    watchingFocus = false;
    ownsFocus = false;
    queryingFocus = false;
    clearTimeout(focusTimeout);
    focusTimeout = undefined;
  }

  function observeFocus(data: string | Buffer) {
    focusBuffer?.process(data);
  }

  function publish(ctx = context) {
    if (!sender) return;
    context = ctx;
    const usage = ctx.getContextUsage();
    sender.send({
      schema: 1,
      instanceId,
      sequence: ++sequence,
      startedAt,
      lastUsedAt,
      pid: process.pid,
      kitty: kitty ?? null,
      sessionId: cleanText(ctx.sessionManager.getSessionId(), 128),
      name: cleanText(ctx.sessionManager.getSessionName() || basename(ctx.cwd) || "Pi", 128),
      cwd: cleanText(ctx.cwd, 1024),
      model: cleanText(ctx.model ? `${ctx.model.provider}/${ctx.model.id}` : "", 256),
      contextTokens: usage?.tokens ?? null,
      contextWindow: usage?.contextWindow ?? null,
      recentPrompt: recentPrompt(ctx),
      state: waiting ? "waiting" : working ? "working" : unseen ? "unseen" : "idle",
      focused: focused ?? null,
      aborted,
    });
  }

  function queryFocus() {
    if (!sender || watchingFocus || queryingFocus || process.env.TMUX || process.env.ZELLIJ || process.env.STY) return;
    if (!process.stdout.isTTY) return;
    queryingFocus = true;
    focusTimeout = setTimeout(() => {
      focusTimeout = undefined;
      if (!queryingFocus) return;
      queryingFocus = false;
      ownsFocus = true;
      watchingFocus = true;
      try { process.stdout.write("\x1b[?1004h"); } catch {}
    }, 1_000);
    focusTimeout.unref();
    // Query ownership before enabling, so another extension's reporting is never disabled.
    try { process.stdout.write("\x1b[?1004$p"); } catch {}
  }

  function onPause() {
    const hadFocus = focused !== undefined;
    stopWatchingFocus();
    focused = undefined;
    if (hadFocus) publish();
  }

  function cleanupSession() {
    stopWatchingFocus();
    process.stdin.off("pause", onPause);
    process.stdin.off("resume", queryFocus);
    process.stdin.off("data", observeFocus);
    focusBuffer?.destroy();
    focusBuffer = undefined;
    process.off("exit", stopWatchingFocus);
    stopFocusInput?.();
    stopFocusInput = undefined;
    clearInterval(heartbeat);
    heartbeat = undefined;
  }

  pi.on("session_start", (_event, ctx) => {
    // Only report interactive Kitty TUI sessions.
    if (ctx.mode !== "tui") return;
    cleanupSession();

    kitty = kittyOrigin();
    if (!kitty) return;

    instanceId = randomUUID();
    startedAt = Date.now();
    lastUsedAt = startedAt;
    sequence = 0;
    working = !ctx.isIdle();
    waiting = false;
    unseen = false;
    aborted = false;
    focused = undefined;

    process.stdin.on("pause", onPause);
    process.stdin.on("resume", queryFocus);
    process.on("exit", stopWatchingFocus);

    focusBuffer = new StdinBuffer();
    focusBuffer.on("data", (data) => {
      if (queryingFocus && /^\x1b\[\?1004;[0-4]\$y$/.test(data)) {
        queryingFocus = false;
        clearTimeout(focusTimeout);
        focusTimeout = undefined;
        if (data === "\x1b[?1004;1$y" || data === "\x1b[?1004;2$y") {
          ownsFocus = data === "\x1b[?1004;2$y";
          watchingFocus = true;
          if (ownsFocus) {
            try { process.stdout.write("\x1b[?1004h"); } catch {}
          }
        } else {
          stopWatchingFocus();
        }
        return;
      }
      if (!watchingFocus || (data !== "\x1b[I" && data !== "\x1b[O")) return;
      const nextFocused = data === "\x1b[I";
      const prevFocused = focused;
      const changed = prevFocused !== nextFocused || (nextFocused && unseen);
      focused = nextFocused;
      if (nextFocused) unseen = false;
      if (nextFocused || prevFocused !== false) lastUsedAt = Date.now();
      if (changed) publish();
    });

    process.stdin.on("data", observeFocus);
    stopFocusInput = ctx.ui.onTerminalInput((data) => {
      if ((queryingFocus && /^\x1b\[\?1004;[0-4]\$y$/.test(data)) ||
          (ownsFocus && (data === "\x1b[I" || data === "\x1b[O"))) {
        return { consume: true };
      }
      return undefined;
    });

    sender = createSender();
    publish(ctx);
    queryFocus();
    heartbeat = setInterval(() => {
      working = !context.isIdle();
      publish();
    }, 15_000);
    heartbeat.unref();
  });

  pi.on("input", (_event, ctx) => {
    if (!sender) return;
    unseen = false;
    lastUsedAt = Date.now();
    publish(ctx);
  });

  pi.on("agent_start", (_event, ctx) => {
    working = true;
    unseen = false;
    aborted = false;
    lastUsedAt = Date.now();
    publish(ctx);
  });

  pi.on("agent_settled", (event, ctx) => {
    if (!sender) return;
    working = false;
    aborted = Boolean((event as { aborted?: boolean })?.aborted);
    unseen = !aborted && focused === false;
    lastUsedAt = Date.now();
    publish(ctx);
  });

  pi.on("ui_prompt_start", (_event, ctx) => {
    waiting = true;
    lastUsedAt = Date.now();
    publish(ctx);
  });

  pi.on("ui_prompt_end", (_event, ctx) => {
    waiting = false;
    lastUsedAt = Date.now();
    publish(ctx);
  });

  pi.on("context", (_event, ctx) => publish(ctx));
  pi.on("turn_end", (_event, ctx) => publish(ctx));
  pi.on("session_compact", (_event, ctx) => {
    lastUsedAt = Date.now();
    publish(ctx);
  });
  pi.on("session_tree", (_event, ctx) => {
    lastUsedAt = Date.now();
    publish(ctx);
  });
  pi.on("session_info_changed", (_event, ctx) => publish(ctx));
  pi.on("model_select", (_event, ctx) => {
    lastUsedAt = Date.now();
    publish(ctx);
  });

  pi.on("session_shutdown", async () => {
    cleanupSession();
    const closing = sender;
    sender = undefined;
    if (closing) {
      await closing.close({ schema: 1, instanceId, sequence: ++sequence });
    }
  });
}
