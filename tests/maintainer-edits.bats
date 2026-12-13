#!/usr/bin/env bats

@test "maintainer edits: close only a unique current fork PR with edits off" {
	node - "$BATS_TEST_DIRNAME/../.github/workflows/maintainer-edits.yml" <<'JS'
const assert = require('node:assert/strict');
const fs = require('node:fs');
const workflow = fs.readFileSync(process.argv[2], 'utf8');
const AsyncFunction = Object.getPrototypeOf(async () => {}).constructor;
const check = new AsyncFunction('github', 'context', workflow.split('script: |')[1]);
const head = {id: 2, owner: {login: 'contributor'}};
const payload = {repository: {id: 1}, workflow_run: {
  head_branch: 'work', head_repository: head, head_sha: 'abc', pull_requests: [],
}};
const pr = {number: 123, state: 'open', base: {repo: payload.repository},
  head: {repo: head, ref: 'work', sha: 'abc'}, maintainer_can_modify: false};
async function run(current, listed = [pr]) {
  const writes = [];
  const github = {
    paginate: async (_, args) => {
      assert.equal(args.head, 'contributor:work');
      return listed;
    },
    rest: {
      issues: {createComment: async args => writes.push(['comment', args.issue_number])},
      pulls: {get: async () => ({data: current}),
        update: async args => writes.push([args.state, args.pull_number])},
    },
  };
  await check(github, {payload, repo: {owner: 'owner', repo: 'repo'}});
  return writes;
}
(async () => {
  assert.deepEqual(await run(pr), [['comment', 123], ['closed', 123]]);
  for (const override of [{maintainer_can_modify: true}, {maintainer_can_modify: null},
    {state: 'closed'}, {head: {...pr.head, sha: 'moved'}}, {head: {...pr.head, repo: null}}]) {
    assert.deepEqual(await run({...pr, ...override}), []);
  }
  assert.deepEqual(await run(pr, []), []);
  assert.deepEqual(await run(pr, [pr, pr]), []);
  payload.workflow_run.head_repository = payload.repository;
  assert.deepEqual(await run(pr), []);
})().catch(error => { console.error(error); process.exitCode = 1; });
JS
}
