#!/usr/bin/env bats

setup() {
	root="$BATS_TEST_DIRNAME/.."
	cd "$BATS_TEST_TMPDIR"
	export GITHUB_OUTPUT="$PWD/output"
	export GITHUB_REPOSITORY=srivasv/wispr-flow-linux RUN_ID=11 ATTEMPT=2
	export PATH="$PWD:$PATH"
	mkdir -p scripts/setup
	cp "$root"/scripts/setup/{installer-pin,write-installer-pin}.sh scripts/setup/
	cat > gh <<'SCRIPT'
#!/usr/bin/env bash
case "$1 $2" in
	"api repos/$GITHUB_REPOSITORY/actions/runs/11/attempts/2/jobs")
		echo 22 ;;
	"api repos/$GITHUB_REPOSITORY/actions/jobs/22/logs")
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
	chmod +x gh scripts/setup/resolve-installer-url.sh
	printf 'timestamp Resolved upstream: 1.2.3 https://example.org/Setup-v1.2.3.exe sha256=%064d\n' 1 > failure
	touch output
}

@test "repair: a passing test mentioning FAIL and a download failure do not qualify" {
	echo 'timestamp ok 29 _fail: outputs [FAIL] and increments' >> failure
	echo 'timestamp [FAIL] step 2 exits 0' >> failure
	bash "$root/scripts/maint/version-repair.sh"
	[[ ! -s output ]]
}

@test "repair: match the failed candidate once and reject manifest drift" {
	echo 'timestamp [FAIL] check-upstream-tripwires.sh: mismatch' >> failure
	OPEN=1 bash "$root/scripts/maint/version-repair.sh"
	[[ ! -s output ]]
	bash "$root/scripts/maint/version-repair.sh"
	grep -Fxq 'branch=fix/wispr-1.2.3-000000000000' output
	: > output
	sed -i 's/01$/02/' failure
	bash "$root/scripts/maint/version-repair.sh"
	[[ ! -s output ]]
}

@test "repair: stage only patch and test changes without executing them" {
	git init -q
	git add scripts/setup
	git -c user.name=test -c user.email=test@example.org commit -qm base
	mkdir -p scripts/patches tests
	echo 'exit 1' > scripts/patches/example.sh
	echo 'example' > tests/example.bats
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
