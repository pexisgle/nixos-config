#!/usr/bin/env bash
# Wrapper for updating Nix flake inputs.
# Locally runs the same updater that the GitHub Actions workflow uses.
#
# Usage:
#   ./scripts/update.sh                       # update all flake inputs
#   ./scripts/update.sh flake                 # update flake.lock only
#   FLAKE_INPUTS=nixpkgs ./scripts/update.sh flake   # update specific flake input
#   DRY_RUN=1 ./scripts/update.sh             # preview only (discards changes after run)
set -euo pipefail

script_dir="$(cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd -- "$script_dir/.." && pwd)"
cd "$root"

target="${1:-all}"
dry_run="${DRY_RUN:-0}"

log() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*" >&2; }
err()  { printf '\033[1;31mxx\033[0m %s\n' "$*" >&2; }

run_flake() {
  if [[ -n "${FLAKE_INPUTS:-}" ]]; then
    log "Updating flake.lock (inputs: $FLAKE_INPUTS)..."
    # shellcheck disable=SC2086
    nix flake update $FLAKE_INPUTS
  else
    log "Updating flake.lock (all inputs)..."
    nix flake update
  fi
}

case "$target" in
  all | flake)
    run_flake
    ;;
  *)
    err "Unknown target: $target (use: all | flake)"
    exit 1
    ;;
esac

if [[ "$dry_run" == "1" ]]; then
  warn "DRY_RUN=1 — discarding updater-owned changes only"
  git restore --staged --worktree -- flake.lock 2>/dev/null || true
  exit 0
fi

if [[ -n "$(git status --porcelain -- flake.lock)" ]]; then
  log "Changes detected. Showing diff summary:"
  git status --short -- flake.lock
  log "Review with: git diff -- flake.lock"
  log "Commit with: git add -A && git commit -m 'chore: update'"
else
  log "Nothing to update — already on latest."
fi
