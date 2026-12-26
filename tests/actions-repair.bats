#!/usr/bin/env bats

setup() {
	root="$BATS_TEST_DIRNAME/.."
	cd "$BATS_TEST_TMPDIR"
	export GITHUB_OUTPUT="$PWD/output"
	export GITHUB_REPOSITORY=srivasv/wispr-flow-linux GITHUB_EVENT_PATH="$PWD/event"
	cat > event <<'JSON'
{"workflow_run":{"id":11,"run_attempt":2,"workflow_id":99,
 "head_sha":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
 "path":".github/workflows/check-wispr-version.yml"}}
JSON
	export PATH="$PWD:$PATH"
	mkdir -p scripts/setup
	cp "$root"/scripts/setup/{installer-pin,write-installer-pin}.sh scripts/setup/
	cat > gh <<'SCRIPT'
#!/usr/bin/env bash
if [[ $2 == --paginate ]]; then set -- "$1" "$3"; fi
case "$1 $2" in
	'api --help') echo '--allow-escape-sequences' ;;
	"api repos/$GITHUB_REPOSITORY/actions/runs/11/attempts/2/jobs?per_page=100")
		if [[ -z $NO_JOBS ]]; then
			echo '{"id":22,"name":"check-version","steps":["Pre-check the bump the way a tag build would"]}'
		fi ;;
	"api repos/$GITHUB_REPOSITORY/actions/jobs/22/logs")
		[[ $3 == --allow-escape-sequences ]] || exit 1
		cat failure ;;
	'pr list') echo "${OPEN:-0}" ;;
	*) exit 1 ;;
esac
SCRIPT
	cat > scripts/setup/resolve-installer-url.sh <<'SCRIPT'
#!/usr/bin/env bash
echo 'VERSION=1.2.3'
echo 'URL=https://example.org/Setup-v1.2.3.exe'
printf 'SHA256=%064d\n' 1
SCRIPT
	cat > curl <<'SCRIPT'
#!/usr/bin/env bash
echo '<annotation-message class="annotation">'
echo '<div>Policy blocked this workflow</div>'
echo '</annotation-message>'
SCRIPT
	chmod +x gh curl scripts/setup/resolve-installer-url.sh
	printf 'timestamp Resolved upstream: 1.2.3 https://example.org/Setup-v1.2.3.exe sha256=%064d\n' 1 > failure
	touch output
}

@test "repair: download errors get general diagnosis without a candidate" {
	echo 'timestamp ok 29 _fail: outputs [FAIL] and increments' >> failure
	echo 'timestamp [FAIL] step 2 exits 0' >> failure
	bash "$root/scripts/maint/select-repair.sh"
	grep -Fxq 'branch=fix/codex-actions-99-aaaaaaaaaaaa' output
	run grep -q '^digest=' output
	[[ $status -eq 1 ]]
}

@test "repair: match the failed candidate once and reject manifest drift" {
	echo 'timestamp [FAIL] check-upstream-tripwires.sh: mismatch' >> failure
	OPEN=1 bash "$root/scripts/maint/select-repair.sh"
	run grep -q '^branch=' output
	[[ $status -eq 1 ]]
	bash "$root/scripts/maint/select-repair.sh"
	grep -Fxq 'branch=fix/codex-actions-wispr-1.2.3-000000000000' output
	: > output
	sed -i 's/01$/02/' failure
	bash "$root/scripts/maint/select-repair.sh"
	[[ ! -s output ]]
}

@test "repair: stage only patch and test changes without executing them" {
	git init -q
	git add scripts/setup
	git -c user.name=test -c user.email=test@example.org commit -qm base
	mkdir -p scripts/patches tests
	echo 'exit 1' > scripts/patches/example.sh
	echo 'example' > tests/example.bats
	echo 'module.exports = {}' > tests/example.cjs
	git add scripts/patches tests
	git diff --cached > valid.diff
	echo 'bad' >> scripts/setup/installer-pin.sh
	git add scripts/setup
	git diff --cached > invalid.diff
	git restore --staged --worktree scripts tests
	run bash "$root/scripts/maint/apply-repair.sh" invalid.diff
	[[ $status -eq 1 && $output == *'Unexpected path'* ]]
	git restore --staged .
	bash "$root/scripts/maint/apply-repair.sh" valid.diff
	git show :scripts/patches/example.sh | grep -Fxq 'exit 1'
	[[ ! -f scripts/patches/example.sh ]]
}

@test "repair: startup failures include the public annotation without jobs" {
	NO_JOBS=1 bash "$root/scripts/maint/select-repair.sh"
	grep -q 'Policy blocked' build-linux/repair/failure.log
	grep -Fxq 'branch=fix/codex-actions-99-aaaaaaaaaaaa' output
}

@test "repair: ordinary CI failures report the job without changing pins" {
	sed -i 's/check-wispr-version/ci/' event
	echo 'timestamp [FAIL] step 3 exits 0' >> failure
	bash "$root/scripts/maint/select-repair.sh"
	grep -Fxq 'branch=fix/codex-actions-99-aaaaaaaaaaaa' output
	grep -Fq '[FAIL] step 3' build-linux/repair/failure.log
	cmp scripts/setup/installer-pin.sh "$root/scripts/setup/installer-pin.sh"
}

@test "repair: workflow fixes cannot run on push or edit their publisher" {
	git init -q
	git -c user.name=test -c user.email=test@example.org commit -qm base --allow-empty
	for name in build repair-actions; do
		mkdir -p .github/workflows
		file=".github/workflows/$name.yml"
		echo 'on: [workflow_dispatch]' > "$file"
		git add "$file"
		git diff --cached > "$name.diff"
		git restore --staged --worktree "$file"
	done
	sed 's/workflow_dispatch/push/' build.diff > unsafe.diff
	run bash "$root/scripts/maint/apply-repair.sh" unsafe.diff
	[[ $status -eq 1 && $output == *'Unsafe event'* ]]
	git restore --staged .
	run bash "$root/scripts/maint/apply-repair.sh" repair-actions.diff
	[[ $status -eq 1 && $output == *'Unexpected path'* ]]
	git restore --staged .
	bash "$root/scripts/maint/apply-repair.sh" build.diff
}

@test "repair: allow redirected ANSI logs but keep only plain text evidence" {
	printf 'timestamp \033[31m[FAIL]\033[0m step 3 exits 0\r\n' >> failure
	bash "$root/scripts/maint/select-repair.sh"
	grep -Fxq '[FAIL] step 3 exits 0' build-linux/repair/failure.log
	grep -Fxq 'version=1.2.3' output
}

@test "repair: merge only the validated head with complete passing checks" {
	git init -q
	git -c user.name=test -c user.email=test@example.org commit -qm base --allow-empty
	export GITHUB_SHA=base GITHUB_STEP_SUMMARY="$PWD/summary"
	export HEAD_SHA="$(git rev-parse HEAD)"
	cat > gh <<'SCRIPT'
#!/usr/bin/env bash
case "$1 $2" in
	'pr view') cat pr.json ;;
	'api repos/srivasv/wispr-flow-linux/commits/main') echo base ;;
	'api --method')
		printf '%s\n' "$@" > merge
		echo '{"merged":true}' ;;
	*) exit 1 ;;
esac
SCRIPT
	# End the wait after one incomplete poll.
	printf '#!/usr/bin/env bash\necho "{}" > pr.json\n' > sleep
	chmod +x gh sleep
	jq -n --arg head "$HEAD_SHA" '{
		state:"OPEN", isDraft:false, isCrossRepository:false,
		baseRefName:"main", headRefOid:$head, mergeStateStatus:"CLEAN",
		reviews:[], reviewRequests:[],
		statusCheckRollup: ([
			"Test Flags Parsing / test-flags",
			"Shellcheck / Check shell scripts",
			"Codespell / Check for spelling errors",
			"BATS Tests / BATS unit tests"
		] | map({workflowName:"CI", name:., conclusion:"SUCCESS"}) + [
			{workflowName:"Maintainer Edits Request", name:"request",
				conclusion:"SUCCESS"},
			{workflowName:"CI", name:"Create Release", conclusion:"SKIPPED"}
		])
	}' > clean.json
	for change in '.headRefOid="other"' '.isDraft=true' '.reviews=[{}]' 		'.statusCheckRollup=[]' '.statusCheckRollup[0].conclusion="SKIPPED"' 		'.statusCheckRollup[1].conclusion="FAILURE"' 		'.statusCheckRollup[2].conclusion=null' '.mergeStateStatus="DIRTY"'
	do
		jq "$change" clean.json > pr.json
		bash "$root/scripts/maint/merge-repair.sh" 52
		[[ ! -e merge ]]
	done
	cp clean.json pr.json
	GITHUB_SHA=changed bash "$root/scripts/maint/merge-repair.sh" 52
	[[ ! -e merge ]]
	bash "$root/scripts/maint/merge-repair.sh" 52
	grep -Fxq "sha=$HEAD_SHA" merge
	grep -Fxq "repos/$GITHUB_REPOSITORY/pulls/52/merge" merge
}
