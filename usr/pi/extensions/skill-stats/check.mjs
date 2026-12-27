import assert from 'node:assert/strict';
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { loadExtensions } from '/usr/lib/pi-web/node_modules/@earendil-works/pi-coding-agent/dist/core/extensions/loader.js';

const { extensions, errors, runtime } = await loadExtensions([join(import.meta.dirname, 'index.ts')], process.cwd());
assert.deepEqual(errors, []);
runtime.getCommands = () => ['demo', 'unused'].map(name => ({ source: 'skill', name: `skill:${name}`, sourceInfo: {} }));
const command = extensions[0].commands.get('skill-stats');
const root = mkdtempSync(join(tmpdir(), 'pi-stats-'));
try {
  process.env.PI_CODING_AGENT_DIR = root;
  const dir = join(root, 'sessions', 'project');
  mkdirSync(dir, { recursive: true });
  const log = [
    { role: 'assistant', content: ['ok', 'fail'].map(id => ({ type: 'toolCall', name: 'read', id, arguments: { path: '/demo/SKILL.md' } })) },
    { role: 'toolResult', toolCallId: 'ok', isError: false },
    { role: 'toolResult', toolCallId: 'fail', isError: true },
    { role: 'user', content: [{ type: 'text', text: '<skill name="demo" location="/demo/SKILL.md">\nInstructions\n</skill>\n\nargs' }] },
  ].map((message, id) => JSON.stringify({ type: 'message', id, message })).join('\n');
  for (const name of ['session', 'fork']) writeFileSync(join(dir, name + '.jsonl'), log);
  let result;
  await command.handler('', { ui: { select: (_, rows) => { result = rows; } } });
  assert.deepEqual(result, ['2 次（读取 1 · 手动 1） demo', '0 次（读取 0 · 手动 0） unused']);
  console.log('OK');
} finally { rmSync(root, { recursive: true, force: true }); }
