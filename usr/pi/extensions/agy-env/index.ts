import fs from "node:fs";
import os from "node:os";
import path from "node:path";

/**
 * Loads environment variables from ~/.pi/agent/env when starting pi / pi-web,
 * if not already set in process.env.
 */
function loadPiAgentEnv(): void {
  const envFile = path.join(os.homedir(), ".pi", "agent", "env");
  if (!fs.existsSync(envFile)) return;

  try {
    const content = fs.readFileSync(envFile, "utf-8");
    for (const rawLine of content.split(/\r?\n/)) {
      const line = rawLine.trim();
      if (!line || line.startsWith("#")) continue;
      const eqIdx = line.indexOf("=");
      if (eqIdx === -1) continue;

      const key = line.slice(0, eqIdx).trim();
      let value = line.slice(eqIdx + 1).trim();
      if (
        (value.startsWith('"') && value.endsWith('"')) ||
        (value.startsWith("'") && value.endsWith("'"))
      ) {
        value = value.slice(1, -1);
      }

      if (key && !process.env[key]) {
        process.env[key] = value;
      }
    }
  } catch {
    // Ignore read errors so pi startup is never blocked
  }
}

loadPiAgentEnv();

export default function agyEnvExtension() {
  // Environment is applied at module load time so other extensions (e.g. pi-antigravity)
  // see AGY_* variables before their own initialization/hooks run.
}
