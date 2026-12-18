#!/usr/bin/env bash
# Run only in the publisher's trusted checkout. Never check out the PR.
set -uo pipefail

number=$1
head=$(git rev-parse HEAD) || exit 1
fields='state,isDraft,isCrossRepository,headRefOid,baseRefName,mergeStateStatus'
fields+=',reviews,reviewRequests,statusCheckRollup'
[[ $number =~ ^[0-9]+$ ]] || exit 1

# A new PR may report no checks, or only the fast metadata job.
for (( attempt=0; attempt<60; attempt++ )); do
	pr=$(gh pr view "$number" --repo "$GITHUB_REPOSITORY" \
		--json "$fields") || exit 1
	jq -e --arg head "$head" '
		.state == "OPEN" and .isDraft == false and
		.isCrossRepository == false and .baseRefName == "main" and
		.headRefOid == $head and .reviews == [] and .reviewRequests == [] and
		(.statusCheckRollup | all(.conclusion == null or
			.conclusion == "" or .conclusion == "SUCCESS" or
			.conclusion == "SKIPPED"))
	' <<< "$pr" >/dev/null || break

	if jq -e '
		.mergeStateStatus == "CLEAN" and
		(.statusCheckRollup | all(.conclusion == "SUCCESS" or
			.conclusion == "SKIPPED")) and
		([.statusCheckRollup[] | select(.conclusion == "SUCCESS") |
			[.workflowName, .name]] as $passed | [
				["CI", "Test Flags Parsing / test-flags"],
				["CI", "Shellcheck / Check shell scripts"],
				["CI", "Codespell / Check for spelling errors"],
				["CI", "BATS Tests / BATS unit tests"],
				["Maintainer Edits Request", "request"]
			] | all(. as $job | any($passed[]; . == $job)))
	' <<< "$pr" >/dev/null; then
		base=$(gh api "repos/$GITHUB_REPOSITORY/commits/main" --jq .sha) ||
			exit 1
		[[ $base == "$GITHUB_SHA" ]] || break
		gh api --method PUT "repos/$GITHUB_REPOSITORY/pulls/$number/merge" \
			-f sha="$head" -f merge_method=squash \
			-f commit_message="$(git log -1 --format=%b)" |
			jq -e '.merged == true' || exit 1
		exit 0
	fi
	sleep 10
done

echo "Automatic merge withheld for PR #$number." >> "$GITHUB_STEP_SUMMARY"
