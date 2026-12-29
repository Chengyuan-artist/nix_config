import { execFile } from "node:child_process";

export type SenderExec = (
  file: string,
  args: string[],
  options: { timeout: number; killSignal: NodeJS.Signals; maxBuffer: number },
  callback: () => void,
) => void;

// One subprocess plus one latest-value slot; never queue a turn's token stream.
export function createSender(exec: SenderExec = execFile as unknown as SenderExec) {
  let pending: { event: "upsert" | "remove"; payload: object } | undefined;
  let running: Promise<void> | undefined;
  let closed = false;

  function drain() {
    if (running || !pending) return;
    const { event, payload } = pending;
    pending = undefined;
    running = new Promise<void>((resolve) => {
      try {
        exec(
          "noctalia",
          ["msg", "plugin", "local/pi-sessions:service", "all", event, JSON.stringify(payload)],
          { timeout: 1_000, killSignal: "SIGKILL", maxBuffer: 8_192 },
          () => resolve(),
        );
      } catch {
        resolve();
      }
    });
    void running.then(() => {
      running = undefined;
      drain();
    });
  }

  return {
    send(payload: object) {
      if (closed) return;
      pending = { event: "upsert", payload };
      drain();
    },
    async close(payload: object) {
      if (closed) return;
      closed = true;
      // Remove follows any already-sent update; unsent updates are obsolete.
      pending = { event: "remove", payload };
      drain();
      while (running) await running;
    },
  };
}
