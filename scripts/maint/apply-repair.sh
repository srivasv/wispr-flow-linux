#!/usr/bin/env bash
# Both jobs start on the trusted base. Keep proposed files in the index
# until validation. Never execute candidate code in the publishing job.
set -uo pipefail
patch=$1
[[ -s $patch ]] || exit 1
git apply --cached --whitespace=error "$patch" || exit 1
git diff --cached --check || exit 1
git diff --cached --quiet && exit 1

# Reject symlinks, deletions and files outside the repair area.
if [[ -n $(git diff --cached --no-renames --diff-filter=DT --name-only) ]]; then
	exit 1
fi
tests=false
source_change=false
while IFS= read -r -d '' file; do
	mode=$(git ls-files -s -- "$file" | cut -d' ' -f1) || exit 1
	[[ $mode == 100644 || $mode == 100755 ]] || exit 1
	if [[ $file =~ ^scripts/patches/[a-z0-9_.-]+\.(sh|js|tsv)$ ||
		$file == scripts/check-upstream-tripwires.sh ||
		$file == scripts/verify-patches.sh ]]; then
		source_change=true
	elif [[ $file =~ ^tests/[a-z0-9_-]+\.bats$ ]]; then
		tests=true
	elif [[ ! $file =~ ^\.claude/memory/wispr-[0-9.]+-audit\.md$ ]]; then
		echo 'Unexpected path in the repair patch.' >&2
		exit 1
	fi
done < <(git diff --cached --no-renames --name-only -z)
if [[ $tests != true || $source_change != true ]]; then
	echo 'A repair needs both a source change and a regression test.' >&2
	exit 1
fi
