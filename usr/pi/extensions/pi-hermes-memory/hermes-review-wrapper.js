import { fileURLToPath } from 'node:url';
import hermes from './src/index.ts';

const bridge = '@BRIDGE_ENTRY@';
const envBin = '@ENV_BIN@';
const nodeBin = '@NODE_BIN@';

// Hermes' direct call has no routing ID. Use its existing fallback, never the foreground ACP driver.
function reviewContext(ctx) {
  if (ctx.model?.provider !== 'antigravity') return ctx;
  const registry = Object.create(ctx.modelRegistry);
  registry.streamSimple = (model, context, options) => {
    if (model.provider === 'antigravity') throw new Error('Antigravity review requires an isolated Pi session');
    return ctx.modelRegistry.streamSimple(model, context, options);
  };
  return Object.create(ctx, { modelRegistry: { value: registry } });
}

/** @param {import('@earendil-works/pi-coding-agent').ExtensionAPI} pi */
export default function (pi) {
  return hermes({
    ...pi,
    on(event, handler) {
      // Maintenance prompts are not user messages: never re-review, flush or capture corrections from them.
      if (event === 'message_end' && process.env.PI_HERMES_MEMORY_CHILD === '1') return () => {};
      if (!['turn_end', 'session_before_compact', 'session_shutdown'].includes(event)) return pi.on(event, handler);
      return pi.on(event, (e, ctx) => handler(e, reviewContext(ctx)));
    },
    registerCommand(name, command) {
      if (name !== 'memory-consolidate') return pi.registerCommand(name, command);
      pi.registerCommand(name, { ...command, handler: (args, ctx) => command.handler(args, reviewContext(ctx)) });
    },
    exec(command, args, options) {
      if (!args?.[0]?.endsWith('/child-process-watchdog.mjs')) return pi.exec(command, args, options);
      // The packaged Bun Pi executable parses .mjs as a prompt instead of running the watchdog.
      const node = process.versions.bun ? nodeBin : command;
      const model = args.indexOf('--model');
      const provider = model < 0 ? pi.getSettings().defaultProvider : args[model + 1].split('/')[0];
      if (provider !== 'antigravity') return pi.exec(node, args, options);

      // Keep --no-extensions and the memory-only allowlist, including on overflow consolidation.
      const child = args.map(arg => arg.endsWith('/pi-hermes-memory/src/index.ts') ? fileURLToPath(import.meta.url) : arg);
      child.splice(-1, 0, '-e', bridge);
      return pi.exec(envBin, [
        'AGY_SKIP_PERMISSIONS=0', 'AGY_APPROVALS=shadow', 'AGY_APPROVALS_MODE=deny', node, ...child,
      ], options);
    },
  });
}
