slug() { local s=${1#"$root"/}; echo "${s//\//%}"; }
problem() { printf '%s\t%s\n' "$1" "$2" >> "$dest/problems.txt"; }

present_objects() {
  rm -f "$2/unpushed.bundle"
  git --git-dir="$1" rev-list --objects --all --stdin --missing=print < "$1/on-origin" > "$1/wanted" || return 1
  { grep '^?' "$1/wanted" || true; } > "$2/not-held-here.txt"
  { grep -v '^?' "$1/wanted" || true; } | cut -d' ' -f1 | git --git-dir="$1" pack-objects -q --threads=2 --stdout > "$2/unpushed.pack"
}

repo() {
  local common=$1 d t url
  d=$dest/repos/$(slug "$common")
  t=$(mktemp -d "$dest/tmp.XXXXXX")
  mkdir -p "$d"
  git init -q --bare "$t"
  echo "$common/objects" > "$t/objects/info/alternates"
  if [ -e "$common/shallow" ]; then cp "$common/shallow" "$t/shallow"; fi
  {
    git --git-dir="$common" for-each-ref --format='%(objectname) %(refname)'
    git --git-dir="$common" worktree list --porcelain | sed -n 's/^HEAD //p' | grep -v '^0*$' | awk '{print $1, "refs/backup/head/" NR}'
    git --git-dir="$common" reflog show --format=%H refs/stash 2> /dev/null | awk '{print $1, "refs/backup/stash/" NR - 1}'
  } > "$d/refs.txt" || true
  git --git-dir="$t" cat-file --batch-check='%(objectname) %(rest)' < "$d/refs.txt" > "$t/found" || problem "refs unreadable" "$common"
  if grep -q ' missing$' "$t/found"; then problem "$(grep -c ' missing$' "$t/found") refs point at missing objects" "$common"; fi
  grep -v ' missing$' "$t/found" > "$t/packed-refs" || true
  url=$(git --git-dir="$common" config remote.origin.url || true)
  case $url in
    http://* | https://* | ssh://* | git@*)
      timeout 90 git --git-dir="$common" ls-remote origin > "$t/tips" 2> /dev/null || problem "origin did not answer, whole history bundled" "$common"
      awk 'FILENAME == ARGV[1] { on[$2]; print $1; next } { b = $2; if (sub("^refs/remotes/origin/", "refs/heads/", b) && b in on) print $1 }' "$t/tips" "$d/refs.txt" | sort -u | git --git-dir="$t" cat-file --batch-check='%(objectname)' | sed -n '/ missing$/!s/^/^/p' > "$t/on-origin"
      ;;
    *) : > "$t/on-origin" ;;
  esac
  if [ -s "$t/packed-refs" ] && ! git --git-dir="$t" -c pack.threads=2 bundle create -q "$d/unpushed.bundle" --all --stdin < "$t/on-origin" 2> "$t/messages"; then
    grep -q 'empty bundle' "$t/messages" || present_objects "$t" "$d" || problem "neither bundle nor pack: $(grep -v '^warning' "$t/messages" | tail -n 1)" "$common"
  fi
  rm -rf "$t"
}

whole() {
  problem "$1, folder copied whole" "$2"
  LC_ALL=C tar -C "$2" --exclude=node_modules --exclude=target --ignore-failed-read -cf "$3/whole.tar" . 2>> "$dest/problems.txt" || true
}

worktree() {
  local w=$1 d base
  if [ ! -d "$w" ]; then return 0; fi
  d=$dest/worktrees/$(slug "$w")
  mkdir -p "$d"
  if ! git -C "$w" rev-parse --git-dir > /dev/null 2>&1; then
    whole "worktree has lost its repository" "$w" "$d"
    return 0
  fi
  base=$(git -C "$w" rev-parse -q --verify HEAD || git -C "$w" hash-object -t tree /dev/null)
  git --no-optional-locks -C "$w" diff --binary --no-ext-diff --no-textconv "$base" > "$d/changes.patch" 2> "$d/errors" || whole "patch failed: $(tail -n 1 "$d/errors")" "$w" "$d"
  git -C "$w" ls-files -o --exclude-standard -z > "$d/untracked" 2>> "$d/errors" || problem "untracked files not listed" "$w"
  if [ -s "$d/untracked" ]; then
    LC_ALL=C tar -C "$w" --no-recursion --ignore-failed-read --null -T "$d/untracked" -cf "$d/untracked.tar" 2>> "$dest/problems.txt" || true
  fi
  rm -f "$d/errors" "$d/untracked"
  if [ -s "$d/changes.patch" ] || [ -e "$d/untracked.tar" ] || [ -e "$d/whole.tar" ]; then echo "$base" > "$d/base"; else rm -r "$d"; fi
}

mode=$1 root=$2 dest=$3
export GIT_TERMINAL_PROMPT=0
case $mode in
  repo) repo "$4" ;;
  worktree) worktree "$4" ;;
  all)
    mkdir -p "$dest"
    : > "$dest/problems.txt"
    find "$root" \( -name node_modules -o -name target -o -path "$root/north-data" -o -path "$root/.git" \) -prune -o \( -name .git -o -type d -name '*.git' \) -print -prune > "$dest/found.txt" 2>> "$dest/problems.txt" || true
    sed -n 's#/\.git$##p' "$dest/found.txt" | tr '\n' '\0' | xargs -0 -r -P 4 -n 1 "$0" worktree "$root" "$dest"
    while read -r g; do
      if [ "${g##*/}" = .git ]; then g=${g%/.git}; fi
      git -C "$g" rev-parse --path-format=absolute --git-common-dir 2> /dev/null || true
    done < "$dest/found.txt" | sort -u > "$dest/repositories.txt"
    tr '\n' '\0' < "$dest/repositories.txt" | xargs -0 -r -P 4 -n 1 "$0" repo "$root" "$dest"
    ;;
esac
