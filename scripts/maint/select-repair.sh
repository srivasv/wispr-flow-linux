#!/usr/bin/env bash
# Only query the base repository. Treat all event and log text as data.
set -uo pipefail

dir='build-linux/repair'
mkdir -p "$dir" || exit 1
api="repos/$GITHUB_REPOSITORY/actions"
run=$(jq -ce '.workflow_run' "$GITHUB_EVENT_PATH") || exit 1
id=$(jq -er '.id' <<< "$run") || exit 1
attempt=$(jq -er '.run_attempt' <<< "$run") || exit 1
workflow=$(jq -er '.workflow_id' <<< "$run") || exit 1
sha=$(jq -er '.head_sha' <<< "$run") || exit 1
[[ $id =~ ^[0-9]+$ && $attempt =~ ^[0-9]+$ ]] || exit 1
[[ $workflow =~ ^[0-9]+$ && $sha =~ ^[0-9a-f]{40}$ ]] || exit 1

jq '{name,path,event,head_branch,head_sha,conclusion,html_url,run_attempt}' \
	<<< "$run" > "$dir/failure.log" || exit 1
jobs="$api/runs/$id/attempts/$attempt/jobs?per_page=100"
gh api --paginate "$jobs" --jq '
	.jobs[] | select(.conclusion != "success" and .conclusion != "skipped")
	| {id,name,conclusion,steps:[.steps[]? | select(.conclusion=="failure")
	| .name]}' > "$dir/jobs.json" || exit 1
jq -c . "$dir/jobs.json" >> "$dir/failure.log" || exit 1

# Startup failures can have no jobs at all. The public run page still
# reports policy or syntax errors that are absent from the jobs API.
if [[ ! -s $dir/jobs.json ]]; then
	curl -fsS --max-time 20 "https://github.com/$GITHUB_REPOSITORY/actions/runs/$id" |
		sed -n '/<annotation-message /,/<\/annotation-message>/p' |
		sed -E 's/<[^>]*>//g; /^[[:space:]]*$/d' |
		head -c 16000 >> "$dir/failure.log" ||
		echo 'No public annotation available.' >> "$dir/failure.log"
fi

# Recent gh versions reject ANSI even when redirected. Only allow it
# into a private pipe and remove control sequences before saving evidence.
log_flags=()
if gh api --help | grep -F -- '--allow-escape-sequences' >/dev/null; then
	log_flags+=(--allow-escape-sequences)
fi

# Include the tail of each failed job, bounded even for a release matrix.
while read -r job; do
	[[ $job =~ ^[0-9]+$ ]] || exit 1
	if gh api "$api/jobs/$job/logs" "${log_flags[@]}" |
		node -e '
			const { stripVTControlCharacters } = require("node:util");
			const lines = require("node:readline").createInterface({
				input: process.stdin, crlfDelay: Infinity
			});
			lines.on("line", line => console.log(stripVTControlCharacters(line)));
		' | cut -d' ' -f2- > "$dir/stripped.log"; then
		grep -m1 '^Resolved upstream: ' "$dir/stripped.log" \
			>> "$dir/failure.log" || true
		tail -c 64000 "$dir/stripped.log" >> "$dir/failure.log"
	else
		echo "Job $job log unavailable." >> "$dir/failure.log"
	fi
done < <(jq -r '.id' "$dir/jobs.json" | head -10)

branch="fix/codex-actions-$workflow-${sha:0:12}"
# Only the version pre-check needs a second installer. Other failures
# still get a diagnosis, including setup failures and timeouts.
if jq -e '.path == ".github/workflows/check-wispr-version.yml"' \
	<<< "$run" >/dev/null &&
	jq -es 'any(.[]; .name == "check-version" and
		(.steps | index("Pre-check the bump the way a tag build would")))' \
	"$dir/jobs.json" >/dev/null &&
	grep -qE '^\[FAIL\] (check-upstream-tripwires\.sh:|step 3 |second step 3 |verify-patches\.sh:|app classifier:)' \
	"$dir/failure.log"; then
	scripts/setup/resolve-installer-url.sh > "$dir/resolved" || exit 1
	scripts/setup/write-installer-pin.sh < "$dir/resolved" || exit 1
	source scripts/setup/installer-pin.sh || exit 1
	resolved="Resolved upstream: $WISPR_VERSION $WISPR_INSTALLER_URL"
	if ! grep -Fxq "$resolved sha256=$WISPR_INSTALLER_SHA256" "$dir/failure.log"; then
		echo 'Candidate changed since the failure. Skipping stale repair.'
		exit 0
	fi
	branch="fix/codex-actions-wispr-$WISPR_VERSION-${WISPR_INSTALLER_SHA256:0:12}"
	echo "version=$WISPR_VERSION" >> "$GITHUB_OUTPUT"
	echo "digest=$WISPR_INSTALLER_SHA256" >> "$GITHUB_OUTPUT"
fi

existing=$(gh pr list --repo "$GITHUB_REPOSITORY" --base main \
	--head "$branch" --state open --json number --jq 'length') || exit 1
if [[ $existing != 0 ]]; then
	echo "A repair PR already exists for $branch."
	exit 0
fi
echo "branch=$branch" >> "$GITHUB_OUTPUT"
