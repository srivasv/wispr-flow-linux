#!/usr/bin/env bash
# Select only the failed patch pre-check. Runner setup, downloads, and
# publication failures need operator attention, not a generated patch.
set -uo pipefail

api="repos/$GITHUB_REPOSITORY/actions"
dir='build-linux/repair'
mkdir -p "$dir" || exit 1
jobs="$api/runs/$RUN_ID/attempts/$ATTEMPT/jobs"
job=$(gh api "$jobs" --jq '
	.jobs[] | select(.name == "check-version") |
	select(any(.steps[];
		.name == "Pre-check the bump the way a tag build would"
		and .conclusion == "failure")) | .id') || exit 1
[[ -n $job ]] || exit 0
[[ $job =~ ^[0-9]+$ ]] || exit 1
gh api "$api/jobs/$job/logs" > "$dir/job.log" || exit 1

# Strip the GitHub timestamp. A passing Bats test has "[FAIL]" in its name.
cut -d' ' -f2- "$dir/job.log" > "$dir/failure.log" || exit 1
grep -qE '^\[FAIL\] (check-upstream-tripwires\.sh:|step 3 |second step 3 |verify-patches\.sh:|app classifier:)' \
	"$dir/failure.log" || exit 0

# Re-resolve rather than trusting a URL from a log. If the manifest moved,
# let the next check evaluate the newer installer.
scripts/setup/resolve-installer-url.sh > "$dir/resolved" || exit 1
scripts/setup/write-installer-pin.sh < "$dir/resolved" || exit 1
source scripts/setup/installer-pin.sh || exit 1
resolved="Resolved upstream: $WISPR_VERSION $WISPR_INSTALLER_URL"
if ! grep -Fxq "$resolved sha256=$WISPR_INSTALLER_SHA256" "$dir/failure.log"; then
	echo 'Candidate changed since the failure. Skipping repair.'
	exit 0
fi

branch="fix/wispr-$WISPR_VERSION-${WISPR_INSTALLER_SHA256:0:12}"
existing=$(gh pr list --repo "$GITHUB_REPOSITORY" --base main \
	--head "$branch" --state open --json number --jq 'length') || exit 1
if [[ $existing != 0 ]]; then
	echo "A repair PR already exists for $branch."
	exit 0
fi

{
	echo "branch=$branch"
	echo "version=$WISPR_VERSION"
	echo "digest=$WISPR_INSTALLER_SHA256"
} >> "$GITHUB_OUTPUT"
