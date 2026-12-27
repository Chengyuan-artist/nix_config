import { readFile, readdir } from 'node:fs/promises';
import { basename, dirname, join } from 'node:path';
import { getAgentDir, parseSkillBlock, type ExtensionAPI } from '@earendil-works/pi-coding-agent';

export default function (pi: ExtensionAPI) {
  pi.registerCommand('skill-stats', {
    description: '按 Skill 统计所有已保存会话中的成功读取和手动调用次数',
    async handler(_, ctx) {
      const stats = new Map<string, { read: number; manual: number }>();
      const paths = new Map<string, string>();
      const seen = new Set<string>();
      function row(name: string) {
        if (!stats.has(name)) stats.set(name, { read: 0, manual: 0 });
        return stats.get(name)!;
      }
      for (const cmd of pi.getCommands()) {
        if (cmd.source !== 'skill') continue;
        const name = cmd.name.replace(/^skill:/, '');
        row(name);
        if (cmd.sourceInfo.path) paths.set(cmd.sourceInfo.path, name);
      }

      const root = join(getAgentDir(), 'sessions');
      let skipped = 0;
      const files = await readdir(root, { recursive: true }).catch(error => {
        if (error.code === 'ENOENT') return [];
        throw error;
      });
      for (const file of files) {
        if (!file.endsWith('.jsonl')) continue;
        const text = await readFile(join(root, file), 'utf8').catch(() => null);
        if (text === null) { skipped++; continue; }
        const pending = new Map<string, string>();
        for (const line of text.split('\n')) {
          if (!line.includes('"toolCall"') && !line.includes('"toolResult"') && !line.includes('<skill name=')) continue;
          let entry;
          try { entry = JSON.parse(line); } catch { skipped++; continue; }
          if (entry?.type !== 'message' || !entry.message) continue;
          const m = entry.message;
          if (m.role === 'assistant' && Array.isArray(m.content)) {
            for (const call of m.content) {
              if (call?.type !== 'toolCall' || call.name !== 'read' || !call.id) continue;
              const path = call.arguments?.path;
              if (typeof path !== 'string') continue;
              const name = paths.get(path) ?? (basename(path) === 'SKILL.md' ? basename(dirname(path)) : '');
              if (name && name !== '.') pending.set(call.id, name);
            }
          } else if (m.role === 'toolResult' && pending.has(m.toolCallId)) {
            const name = pending.get(m.toolCallId)!;
            pending.delete(m.toolCallId);
            const key = `read:${m.timestamp}:${m.toolCallId}`;
            if (m.isError || seen.has(key)) continue;
            seen.add(key);
            row(name).read++;
          } else if (m.role === 'user') {
            const input = typeof m.content === 'string' ? m.content : m.content?.[0]?.text;
            const skill = typeof input === 'string' && parseSkillBlock(input);
            // Forked sessions can contain copies of earlier messages.
            const key = `manual:${entry.timestamp}:${entry.id}`;
            if (!skill || seen.has(key)) continue;
            seen.add(key);
            row(skill.name).manual++;
          }
        }
      }
      const rows = [...stats].map(([name, s]) => ({ name, ...s, total: s.read + s.manual }));
      rows.sort((a, b) => b.total - a.total || a.name.localeCompare(b.name));
      const total = rows.reduce((sum, s) => sum + s.total, 0);
      if (skipped) ctx.ui.notify(`已跳过 ${skipped} 个无法读取的文件或记录`, 'warning');
      if (!rows.length) return ctx.ui.notify('未找到 Skill 或调用记录', 'info');
      await ctx.ui.select(`Skill 调用统计 · 全部已保存会话 · 共 ${total} 次`,
        rows.map(s => `${s.total} 次（读取 ${s.read} · 手动 ${s.manual}） ${s.name.replace(/[\x00-\x1f\x7f]/g, '')}`));
    },
  });
}
