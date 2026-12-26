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
patch_change=false
while IFS= read -r -d '' file; do
	mode=$(git ls-files -s -- "$file" | cut -d' ' -f1) || exit 1
	[[ $mode == 100644 || $mode == 100755 ]] || exit 1
	case "$file" in
		.github/workflows/repair-actions.yml|scripts/maint/*|\
		scripts/setup/installer-pin.sh|tests/actions-repair.bats)
			echo 'Unexpected path in the repair patch.' >&2
			exit 1 ;;
		scripts/patches/*|scripts/check-upstream-tripwires.sh|\
		scripts/verify-patches.sh)
			patch_change=true ;;
		tests/*.bats) tests=true ;;
	esac
	if [[ $file =~ ^\.github/workflows/[a-zA-Z0-9_.-]+\.ya?ml$ ]]; then
		# A PAT push can trigger a proposed workflow before anyone
		# reviews it. Never allow it to run on the repair branch push.
		git show ":$file" | ruby -ryaml -e '
			doc = YAML.safe_load(STDIN.read)
			events = doc.fetch("on") { doc.fetch(true) }
			if events.is_a?(Hash)
				events.each do |name, config|
					abort "Unsafe event" if name == "create"
					next unless name == "push"
					next if config.is_a?(Hash) && (
						config["branches"] == ["main"] ||
						(config["tags"] && !config.key?("branches")))
					abort "Push can run before review"
				end
			elsif !(Array(events) & %w[create push]).empty?
				abort "Unsafe event"
			end
		' || exit 1
	elif [[ ! $file =~ ^(scripts|tests)/[a-zA-Z0-9_./-]+\.(sh|js|tsv|bats)$ &&
		! $file =~ ^tests/[a-zA-Z0-9_./-]+\.cjs$ &&
		! $file =~ ^(build\.sh|flake\.nix|nix/[a-z0-9_./-]+\.nix)$ &&
		! $file =~ ^docs/[a-zA-Z0-9_./-]+\.md$ &&
		! $file =~ ^\.claude/memory/wispr-[0-9.]+-audit\.md$ ]]; then
		echo 'Unexpected path in the repair patch.' >&2
		exit 1
	fi
done < <(git diff --cached --no-renames --name-only -z)
if [[ $patch_change == true && $tests != true ]]; then
	echo 'Linux patch changes require a regression test.' >&2
	exit 1
fi
