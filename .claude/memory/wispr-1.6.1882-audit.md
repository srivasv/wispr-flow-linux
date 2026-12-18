# Wispr Flow 1.6.1882 patch-stage audit

The scheduled version check resolved 1.6.1882, then stopped in the pristine
bundle tripwire check before applying patches. The later Telegram style and
missing marker failures came from testing that unpatched bundle.

- The main shortcuts module still selects distinct Windows, Linux, and macOS
  maps. The Linux map now uses the same toggle to swap the PTT and Popo
  commands between its two chord entries. Recognize the paired swap and the
  Linux selector without modifying the upstream map or widening a platform
  flag. Continue accepting the previous native map.
- The candidate reports 49 direct Linux equality reads after the existing
  credential-guard exclusion. Require exactly 49 for the paired-toggle bundle
  tier, and retain the previous exact counts for older tiers. No platform or
  credential check in the bundle is changed.

Validation to run in CI: check the candidate and pinned installer with
`tests/test-patch-stage.sh <resources-dir>` and run
`bats tests/check-upstream-tripwires.bats`. No pin or release change is part of
this repair.