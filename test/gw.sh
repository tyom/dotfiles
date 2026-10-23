#!/bin/bash

# Exercise gw through a real throwaway repository and worktree.

set -e

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
TMP=$(cd "$TMP" && pwd -P)

mkdir -p "$TMP/bin" "$TMP/repo"
cat >"$TMP/bin/less" <<'EOF'
#!/bin/bash
cat
EOF
chmod +x "$TMP/bin/less"

git -C "$TMP/repo" init -q -b develop
echo 'base' >"$TMP/repo/file"
git -C "$TMP/repo" add file
git -C "$TMP/repo" -c user.name=test -c user.email=test@example.com \
  commit -qm 'base' --no-gpg-sign
git -C "$TMP/repo" branch feature
git -C "$TMP/repo" worktree add -q "$TMP/feature" feature
echo 'feature' >>"$TMP/feature/file"
git -C "$TMP/feature" add file
git -C "$TMP/feature" -c user.name=test -c user.email=test@example.com \
  commit -qm 'feature' --no-gpg-sign
git -C "$TMP/repo" merge -q --ff-only feature

# This is the local state made by `git remote set-head origin -a`.
git -C "$TMP/repo" update-ref refs/remotes/origin/develop refs/heads/develop
git -C "$TMP/repo" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/develop

set +e
output=$(cd "$TMP/repo" && COLUMNS=120 PATH="$TMP/bin:/usr/bin:/bin" "$ROOT/home/bin/gw" list)
result=$?
set -e
if [ "$result" -ne 0 ] || [[ "$output" != *'✓'*feature* ]]; then
  echo ' ✖ gw does not mark a feature merged into the develop default branch'
  exit 1
fi

echo ' ✔ gw uses the repository default branch when classifying worktrees'

git -C "$TMP/repo" branch -m develop main
git -C "$TMP/repo" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
git -C "$TMP/repo" worktree move "$TMP/feature" "$TMP/feature tree"
mkdir "$TMP/repo/subdir"

for shell in bash zsh; do
  PATH="$ROOT/home/bin:/usr/bin:/bin" "$shell" -f -e -c '
    source "$1/shell/functions.sh"
    cd "$2/repo/subdir"
    gw switch feature
    [[ "$PWD" -ef "$2/feature tree" ]]
    gw switch main
    [[ "$PWD" -ef "$2/repo" ]]
  ' _ "$ROOT" "$TMP"
  echo " ✔ gw switches to a feature worktree and back to main in $shell"

  PATH="$ROOT/home/bin:/usr/bin:/bin" "$shell" -f -e -c '
    source "$1/shell/functions.sh"
    cd "$2/repo"
    for target in missing ""; do
      if gw switch "$target"; then
        echo " ✖ gw switch unexpectedly succeeded for [$target]"
        exit 1
      fi
      [[ "$PWD" -ef "$2/repo" ]] || exit 1
    done
  ' _ "$ROOT" "$TMP"
  echo " ✔ gw leaves the directory unchanged after failed lookups in $shell"
done

git init -q -b main "$TMP/summary"
GIT_AUTHOR_DATE='2024-01-01T12:00:00Z' GIT_COMMITTER_DATE='2024-01-01T12:00:00Z' \
  git -C "$TMP/summary" -c user.name=test -c user.email=test@example.com \
  commit -qm base --allow-empty --no-gpg-sign
git -C "$TMP/summary" worktree add -q --detach "$TMP/summary-old"
for day in 2 3 4; do
  git -C "$TMP/summary" worktree add -q -b "branch-$day" "$TMP/summary-$day"
  GIT_AUTHOR_DATE="2024-01-0${day}T12:00:00Z" GIT_COMMITTER_DATE="2024-01-0${day}T12:00:00Z" \
    git -C "$TMP/summary-$day" -c user.name=test -c user.email=test@example.com \
    commit -qm "work $day" --allow-empty --no-gpg-sign
done
git -C "$TMP/summary-3" checkout -q --detach

output=$(cd "$TMP/summary" && COLUMNS=120 "$ROOT/home/bin/gw")
plain=$(printf '%s\n' "$output" | sed $'s/\033\\[[0-9;]*m//g')
actual=$(printf '%s\n' "$plain" | awk '/summary-/{print $NF}')
expected=$(printf '%s\n' "$TMP/summary-4" "$TMP/summary-3" "$TMP/summary-2")
if [[ "$plain" != *'5 worktrees · 2 detached'* || "$actual" != "$expected" ]]; then
  printf ' ✖ gw summary should count all worktrees and show only the latest three:\n%s\n' "$plain"
  exit 1
fi
for command in 'gw list' 'gw switch <branch|sha>' 'gw prune' 'gw --help'; do
  if [[ "$plain" != *"$command"* ]]; then
    echo " ✖ gw summary is missing $command"
    exit 1
  fi
done
echo ' ✔ gw summarises all worktrees, shows the latest three and lists commands'

output=$(cd "$TMP/summary" && COLUMNS=120 "$ROOT/home/bin/gw" list)
count=$(printf '%s\n' "$output" | awk '/\/summary/{count++} END{print count}')
if [[ "$count" != 5 || "$output" != *"$TMP/summary-old"* ]]; then
  echo ' ✖ gw list should still show all five worktrees'
  exit 1
fi
echo ' ✔ gw list preserves the full listing'

output=$(cd "$TMP/repo" && COLUMNS=120 "$ROOT/home/bin/gw")
if [[ "$output" != *'2 worktrees · 0 detached'* ||
      "$output" != *"$TMP/repo"* || "$output" != *"$TMP/feature tree"* ]]; then
  echo ' ✖ gw should summarise repositories with fewer than three worktrees'
  exit 1
fi
echo ' ✔ gw summarises fewer than three worktrees with none detached'

git -C "$TMP/repo" worktree add -q --detach "$TMP/detached"
git -C "$TMP/detached" -c user.name=test -c user.email=test@example.com \
  commit -qm 'detached work' --allow-empty --no-gpg-sign
sha=$(git -C "$TMP/detached" rev-parse --short HEAD)

for shell in bash zsh; do
  PATH="$ROOT/home/bin:/usr/bin:/bin" "$shell" -f -e -c '
    source "$1/shell/functions.sh"
    cd "$2/repo"
    gw switch "$3"
    [[ "$PWD" -ef "$2/detached" ]]
    gw switch main
    [[ "$PWD" -ef "$2/repo" ]]
  ' _ "$ROOT" "$TMP" "$sha"
  echo " ✔ gw switches to a detached worktree by SHA and back to main in $shell"
done
