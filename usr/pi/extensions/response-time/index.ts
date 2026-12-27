import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { Text } from "@earendil-works/pi-tui";

function formatDuration(ms: number): string {
  const seconds = Math.floor(ms / 1000);
  if (seconds < 60) return `${(Math.floor(ms / 100) / 10).toFixed(1)} 秒`;
  const minutes = Math.floor(seconds / 60);
  if (minutes < 60) return `${minutes} 分 ${seconds % 60} 秒`;
  return `${Math.floor(minutes / 60)} 小时 ${minutes % 60} 分 ${seconds % 60} 秒`;
}

export default function (pi: ExtensionAPI) {
  let start: number | undefined;

  pi.registerEntryRenderer<{ ms: number }>("response-time", (entry, { outputPad }, theme) => {
    const ms = entry.data?.ms;
    if (typeof ms !== "number" || !Number.isFinite(ms) || ms < 0) {
      return new Text("", outputPad, 0);
    }
    return new Text(theme.fg("dim", `· 耗时 ${formatDuration(ms)}`), outputPad, 0);
  });

  pi.on("agent_start", (_event, ctx) => {
    if (ctx.mode === "tui") start ??= performance.now();
  });

  // Keep the original start across retries, compaction, and queued continuations.
  pi.on("agent_settled", (_event, ctx) => {
    if (start === undefined || !ctx.isIdle()) return;
    const ms = performance.now() - start;
    start = undefined;
    pi.appendEntry("response-time", { ms });
  });

  pi.on("session_shutdown", () => {
    start = undefined;
  });
}
