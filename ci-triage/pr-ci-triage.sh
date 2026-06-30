#!/usr/bin/env bash
#
# pr-ci-triage.sh - Token-efficient GitHub PR CI failure triage
#
# Three-layer cost ladder (cheap -> expensive). Stop at the first
# layer that explains the failure; an LLM only ever sees the
# narrowest useful slice.
#
#   Layer 1: annotations    structured failure messages (tiny)
#   Layer 2: --log-failed   only the failed steps' logs
#   Layer 3: full-log grep  fallback when Layer 2 is empty (gh bug #10551)
#
# Read-only: never reruns, cancels, or deletes anything.
#
# Usage:
#   ./pr-ci-triage.sh <PR_NUMBER> [--repo OWNER/REPO]
#                                 [--watch]             block until runs finish
#                                 [--max-log-lines N]   (default 200)
#                                 [--layer 1|2|3|all]   (default all)
#
# --watch blocks until all in-flight runs for the PR head commit finish.
# Watch progress is sent to stderr (stays out of captured stdout). If every
# run passes, the script exits 0 with no triage output; triage runs only on
# failure -- so an LLM consuming stdout sees nothing unless something broke.
#
# Requires: gh (authenticated), jq

set -euo pipefail

# ---- defaults ----
MAX_LOG_LINES=200
LAYER="all"
WATCH=0
REPO=""
PR=""

die() { printf 'error: %s\n' "$*" >&2; exit 1; }

# ---- arg parsing ----
while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo)          REPO="${2:?}"; shift 2 ;;
    --max-log-lines) MAX_LOG_LINES="${2:?}"; shift 2 ;;
    --layer)         LAYER="${2:?}"; shift 2 ;;
    --watch)         WATCH=1; shift ;;
    -h|--help)       grep '^#' "$0" | grep -v '^#!' | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*)              die "unknown flag: $1" ;;
    *)               PR="$1"; shift ;;
  esac
done

[[ -n "$PR" ]] || die "PR number required. Usage: $0 <PR_NUMBER> [--repo OWNER/REPO]"
command -v gh >/dev/null || die "gh CLI not found"
command -v jq >/dev/null || die "jq not found"

# ---- resolve repo + PR head sha ----
if [[ -z "$REPO" ]]; then
  REPO="$(gh repo view --json nameWithOwner -q .nameWithOwner)" \
    || die "could not resolve repo from cwd; pass --repo OWNER/REPO"
fi

SHA="$(gh pr view "$PR" --repo "$REPO" --json headRefOid -q .headRefOid)" \
  || die "could not resolve PR #$PR in $REPO"

printf '== PR #%s @ %s (%s) ==\n' "$PR" "${SHA:0:12}" "$REPO"

# ---- Watch mode: block until in-flight runs finish; triage only on failure ----
watch_runs() {
  echo "--- watch: waiting for runs on ${SHA:0:12} ---" >&2
  local tries ids
  # Runs may still be queuing right after a push; give them a moment to appear.
  for tries in 1 2 3 4 5 6; do
    ids="$(gh api "repos/$REPO/actions/runs?head_sha=$SHA&per_page=100" \
      --jq '.workflow_runs[].id' 2>/dev/null || true)"
    [[ -n "$ids" ]] && break
    sleep 5
  done
  if [[ -z "$ids" ]]; then
    echo "(no workflow runs found for this commit)" >&2
    return 0
  fi

  local id any_failed=0
  for id in $ids; do
    # --exit-status: nonzero when the run concludes in failure.
    # Progress -> stderr, so it never lands in captured stdout (token-clean).
    if ! gh run watch "$id" --repo "$REPO" --exit-status 1>&2; then
      any_failed=1
    fi
  done
  return "$any_failed"
}

if [[ "$WATCH" -eq 1 ]]; then
  if watch_runs; then
    echo "all watched runs passed - nothing to triage." >&2
    exit 0
  fi
  echo "(failure detected - running triage)" >&2
fi

# ---- Layer 0: PR check overview (status only, ~free) ----
echo
echo "--- checks overview ---"
gh pr checks "$PR" --repo "$REPO" || true   # nonzero exit when a check failed

# ---- Layer 1: annotations (structured failure messages) ----
emit_annotations() {
  echo
  echo "--- layer 1: failure/warning annotations ---"
  local check_runs
  check_runs="$(gh api --paginate "repos/$REPO/commits/$SHA/check-runs" \
    --jq '.check_runs[]
          | select(.conclusion=="failure" or .conclusion=="action_required" or .conclusion=="timed_out")
          | {id, name}' 2>/dev/null || true)"

  if [[ -z "$check_runs" ]]; then
    echo "(no failing check runs)"
    return
  fi

  echo "$check_runs" | jq -c '.' | while read -r cr; do
    local id name ann
    id="$(jq -r '.id'   <<<"$cr")"
    name="$(jq -r '.name' <<<"$cr")"
    ann="$(gh api "repos/$REPO/check-runs/$id/annotations" \
      --jq '.[]
            | select(.annotation_level=="failure" or .annotation_level=="warning")
            | "  [\(.annotation_level)] \(.path // "?"):\(.start_line // 0)  \((.message // "") | gsub("\n";" ") | .[0:300])"' \
      2>/dev/null || true)"
    [[ -n "$ann" ]] && printf '* %s\n%s\n' "$name" "$ann"
  done
}

# ---- Layer 2/3: failed-step logs, with full-log grep fallback ----
emit_logs() {
  echo
  echo "--- layer 2: failed-step logs ---"
  local run_ids
  run_ids="$(gh api "repos/$REPO/actions/runs?head_sha=$SHA&per_page=100" \
    --jq '.workflow_runs[] | select(.conclusion=="failure") | .id' 2>/dev/null || true)"

  if [[ -z "$run_ids" ]]; then
    echo "(no failed workflow runs)"
    return
  fi

  local id out
  for id in $run_ids; do
    echo
    echo "run $id:"
    out="$(gh run view "$id" --repo "$REPO" --log-failed 2>/dev/null || true)"
    if [[ -n "$out" ]]; then
      echo "$out" | tail -n "$MAX_LOG_LINES"
    else
      # Layer 3 fallback: --log-failed silently empty (gh cli #10551)
      echo "  (--log-failed empty; falling back to full-log grep)"
      gh run view "$id" --repo "$REPO" --log 2>/dev/null \
        | grep -iE 'error|fail|panic|fatal|exception|denied|exit code' \
        | tail -n "$MAX_LOG_LINES" \
        || echo "  (no matching lines)"
    fi
  done
}

# ---- dispatch ----
case "$LAYER" in
  1)   emit_annotations ;;
  2|3) emit_logs ;;
  all) emit_annotations; emit_logs ;;
  *)   die "invalid --layer: $LAYER (use 1|2|3|all)" ;;
esac
