import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import OpenAI from 'openai';
import { repair, workspace } from './repair.mjs';

function fixture(t) {
  const cwd = process.cwd();
  const dir = mkdtempSync(join(tmpdir(), 'repair-'));
  process.chdir(dir);
  t.after(() => {
    process.chdir(cwd);
    rmSync(dir, { recursive: true });
  });
  mkdirSync('build-linux/repair', { recursive: true });
  writeFileSync('build-linux/repair/failure.log', 'workflow name mismatch');
  mkdirSync('.github/workflows', { recursive: true });
  writeFileSync('.github/workflows/tests.yml', 'name: broken\n');
  writeFileSync('.github/workflows/repair-actions.yml', 'name: repair\n');
  symlinkSync('/etc/hosts', '.github/workflows/link.yml');
  execFileSync('git', ['init', '-q']);
  execFileSync('git', ['add', '.github']);
}

test('reject paths outside the tracked checkout, symlinks and self edits', t => {
  fixture(t);
  const repo = workspace();
  for (const path of ['../outside', '.git/config', '/etc/hosts', '.github/workflows/link.yml']) {
    assert.throws(() => repo.inspect({path, literal: '', offset: 0}));
  }
  const path = '.github/workflows/repair-actions.yml';
  assert.equal(repo.editor.updateFile({type:'update_file', path, diff:'@@\n-name: repair\n+name: changed'}).status, 'failed');
});

for (const [candidate, model] of [[false, 'gpt-6-luna'], [true, 'gpt-6.2-sol']]) {
  test(model + ' uses Responses tools without executing edits', async t => {
    fixture(t);
    const path = '.github/workflows/tests.yml';
    const limit = candidate ? 16 : 8;
    const items = [
      ...Array.from({ length: limit - 2 }, (_, i) => ({
        type: 'function_call', name: 'inspect_file', call_id: 'read_' + i,
        arguments: JSON.stringify({path, literal:'', offset:0}),
      })),
      {type:'apply_patch_call', call_id:'edit_1', operation:{type:'update_file', path, diff:'@@\n-name: broken\n+name: fixed'}},
      {type:'message', role:'assistant', content:[{type:'output_text', text:'Fixed name.', annotations:[]}]},
    ];
    const client = new OpenAI({ apiKey:'test', maxRetries:0, fetch: async (url, request) => {
      assert.equal(new URL(url).pathname, '/v1/responses');
      const body = JSON.parse(request.body);
      assert.equal(body.model, model);
      assert.equal(body.store, false);
      assert.deepEqual(body.tools.map(tool => tool.type).sort(), ['apply_patch', 'function']);
      assert.equal(readFileSync(path, 'utf8'), 'name: broken\n');
      assert.ok(body.instructions.includes(`Turn ${limit - items.length + 1} of ${limit}.`));
      if (items.length === 1) {
        assert.equal(body.tool_choice, 'none');
        assert.match(body.instructions, /without calling tools/);
      } else {
        assert.notEqual(body.tool_choice, 'none');
      }
      const next = items.shift();
      return Response.json({id:'resp_' + items.length, object:'response', status:'completed',
        output:[{id:'item_' + items.length, status:'completed', ...next}],
        usage:{input_tokens:100, output_tokens:10, total_tokens:110}});
    }});
    await repair(client, candidate);
    assert.equal(items.length, 0);
    assert.equal(readFileSync(path, 'utf8'), 'name: fixed\n');
  });
}
