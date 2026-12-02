#!/bin/zsh
# Guards the two things every session shares: the all-widgets branch and the one live app.
#   combined.sh lock <widget>     take the lock, waiting up to 9 minutes for another holder
#   combined.sh status            show the lock holder and what is live
#   combined.sh check <widget>    run the pre-install checks only
#   combined.sh install <widget>  check, back up the settings, install, verify
#   combined.sh adopt <commit>    record the commit the live app was built from, when it was
#                                 installed some other way
#   combined.sh unlock <widget>   release the lock
# Run check and install from the worktree that has all-widgets checked out.
set -euo pipefail

BRANCH=all-widgets
DOMAIN=pro.seol.EdgeCompanion
APP="$HOME/Applications/EdgeCompanion.app"
BINARY="$APP/Contents/MacOS/EdgeCompanion"
BACKUPS="$HOME/Library/Application Support/EdgeCompanion"
HERE="${0:A:h}"
COMMON=$(git rev-parse --path-format=absolute --git-common-dir)
LOCK="$COMMON/all-widgets.lock"
RECORD="$COMMON/all-widgets.installed"   # "<commit> <sha256 of the installed binary>"

die() { print -u2 "STOP: $*"; exit 1; }
hash_of() { shasum -a 256 "$1" | cut -d' ' -f1; }
holder() { cat "$LOCK/owner" 2>/dev/null || echo "unknown"; }
layout() { python3 -I "$HERE/layout.py" "$@"; }
need_name() { [[ -n "${1:-}" ]] || die "give the widget's name"; }

take_lock() {
  local i
  for i in {1..54}; do
    if mkdir "$LOCK" 2>/dev/null; then
      print -r -- "$1" > "$LOCK/owner"
      echo "lock taken by $1"
      return
    fi
    [[ "$(holder)" == "$1" ]] && { echo "lock already held by $1"; return; }
    (( i == 1 )) && echo "waiting: lock held by $(holder) since $(stat -f %Sm "$LOCK")"
    sleep 10
  done
  die "lock still held by $(holder). Ask the user before releasing someone else's lock."
}

check() {
  cd "$(git rev-parse --show-toplevel)"
  [[ "$(holder)" == "$1" ]] || die "the lock is held by '$(holder)', not '$1'; run lock first"
  [[ "$(git branch --show-current)" == "$BRANCH" ]] || die "not on $BRANCH"
  [[ -z "$(git status --porcelain)" ]] || die "uncommitted changes in $PWD"
  ! pgrep -f 'zsh scripts/build-app.sh' >/dev/null || die "another build-app.sh is running"
  if [[ -f "$BINARY" ]]; then
    [[ -f "$RECORD" ]] || die "no record of what is live; find its commit, then run adopt <commit>"
    local commit sum
    read -r commit sum < "$RECORD"
    [[ "$(hash_of "$BINARY")" == "$sum" ]] || die "the live app was replaced outside this script; find its commit, then run adopt <commit>"
    git merge-base --is-ancestor "$commit" HEAD || die "HEAD doesn't contain the live commit $commit; merge it first"
    echo "HEAD contains the live commit ${commit[1,7]}"
  fi
  layout check Sources/EdgeCompanion/App/Settings.swift
}

case "${1:-}" in
  lock) need_name "${2:-}"; take_lock "$2" ;;
  unlock)
    need_name "${2:-}"
    [[ -d "$LOCK" ]] || { echo "no lock to release"; exit 0; }
    [[ "$(holder)" == "$2" ]] || die "the lock is held by '$(holder)', not '$2'"
    rm -f "$LOCK/owner"; rmdir "$LOCK"; echo "lock released" ;;
  status)
    if [[ -d "$LOCK" ]]; then echo "lock: held by $(holder) since $(stat -f %Sm "$LOCK")"; else echo "lock: free"; fi
    [[ -f "$RECORD" ]] && echo "recorded live commit: $(cut -c1-7 "$RECORD")" || echo "recorded live commit: none"
    [[ -f "$BINARY" ]] && echo "live build number: $(defaults read "$APP/Contents/Info.plist" CFBundleVersion)" || echo "no app installed"
    layout list ;;
  adopt)
    commit=$(git rev-parse --verify "${2:?give the commit}^{commit}")
    count=$(git rev-list --count "$commit")
    live=$(defaults read "$APP/Contents/Info.plist" CFBundleVersion)
    [[ "$count" == "$live" ]] || die "${commit[1,7]} would be build $count, but the live app is build $live"
    print -r -- "$commit $(hash_of "$BINARY")" > "$RECORD"
    echo "recorded ${commit[1,7]} as live (build $live)" ;;
  check) need_name "${2:-}"; check "$2"; echo "ready to install $(git rev-parse --short HEAD)" ;;
  install)
    need_name "${2:-}"; check "$2"
    mkdir -p "$BACKUPS"
    backup="$BACKUPS/settings-before-$2-$(date +%Y%m%d-%H%M%S).plist"
    defaults export "$DOMAIN" "$backup"
    echo "settings backed up to $backup"
    before=$(layout list)
    scripts/build-app.sh --install
    sleep 5
    [[ "$(hash_of dist/EdgeCompanion.app/Contents/MacOS/EdgeCompanion)" == "$(hash_of "$BINARY")" ]] || die "the installed binary isn't the one just built"
    codesign --verify --strict "$APP" || die "the installed app's signature doesn't verify"
    pgrep -f "$BINARY" >/dev/null || die "the app isn't running"
    print -r -- "$(git rev-parse HEAD) $(hash_of "$BINARY")" > "$RECORD"
    after=$(layout list)
    [[ "$before" == "$after" ]] || die "the saved layout changed during the install. Before:
$before
After:
$after
Backup: $backup"
    echo "LIVE: $(git rev-parse --short HEAD), build $(defaults read "$APP/Contents/Info.plist" CFBundleVersion), running, layout unchanged" ;;
  *) sed -n '2,11p' "$0"; exit 2 ;;
esac
