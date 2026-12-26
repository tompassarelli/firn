umask 077
stamp=$(date -u +%Y%m%dT%H%M%SZ)
mkdir -p "$out/spool" "$out/fingerprints"
work=$(mktemp -d "$out/work.XXXXXX")
trap 'rm -rf "$work"' EXIT
recipient_args=()
for r in "${recipients[@]}"; do recipient_args+=(-r "$r"); done
box_args=(-i "$box_key" -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=20 -o ServerAliveInterval=15)
box_target=$box_user@$box_host
box_sftp() { sftp -q -b - -P "$box_port" "${box_args[@]}" "$box_target"; }
box_sha() { ssh -p "$box_port" "${box_args[@]}" "$box_target" "sha256sum weekly/$1" | cut -d' ' -f1; }

seal() {
  zstd -q -6 -T4 --long=27 | age "${recipient_args[@]}" -o "$out/spool/$1.tmp" && mv "$out/spool/$1.tmp" "$out/spool/$1"
}

archive_tree() {
  local set=$1 fingerprint
  shift
  fingerprint=$(find "$@" -printf '%y %s %T@ %p\n' 2> /dev/null | LC_ALL=C sort | sha256sum)
  if [ "$fingerprint" = "$(cat "$out/fingerprints/$set" 2> /dev/null)" ]; then
    echo "$set: unchanged since the last copy"
    return 0
  fi
  { LC_ALL=C tar -cf - --ignore-failed-read "${tar_excludes[@]}" "$@" 2> "$work/$set-messages" || [ $? -eq 1 ]; } | seal "$set-$stamp.tar.zst.age" || return 1
  grep "Warning: " "$work/$set-messages" > "$out/unreadable-$set-$stamp.txt" || true
  echo "$set: $(wc -l < "$out/unreadable-$set-$stamp.txt") files unreadable, listed in $out/unreadable-$set-$stamp.txt"
  echo "$fingerprint" > "$out/fingerprints/$set.pending"
}

archive_repos() {
  "$collect" all "$repos_root" "$work/repos" || return 1
  cp "$work/repos/problems.txt" "$out/problems-repos-$stamp.txt"
  tar -C "$work" -cf - repos | seal "repos-$stamp.tar.zst.age"
}

archive_graph() {
  sqlite3 -bail "$graph_db" 'BEGIN' 'SELECT count(*) FROM sqlite_master' ".backup '$work/graph.db'" 'COMMIT' > /dev/null || return 1
  seal "north-graph-$stamp.db.zst.age" < "$work/graph.db" && rm "$work/graph.db"
}

send() {
  local f=$1 name sha verb
  name=$(basename "$f")
  sha=$(sha256sum < "$f" | cut -d' ' -f1)
  echo '-mkdir weekly' | box_sftp > /dev/null 2>&1 || true
  for _ in 1 2 3 4 5; do
    verb=put
    if echo "ls weekly/$name.part" | box_sftp > /dev/null 2>&1; then verb=reput; fi
    echo "$verb $f weekly/$name.part" | box_sftp > /dev/null || true
    if [ "$(box_sha "$name.part")" = "$sha" ]; then
      echo "rename weekly/$name.part weekly/$name" | box_sftp > /dev/null || return 1
      printf '%s\t%s\t%s\n' "$name" "$(stat -c %s "$f")" "$sha" | tee -a "$out/sent.tsv"
      rm "$f"
      return 0
    fi
    sleep 20
  done
  return 1
}

ship() {
  local set=$1 f old
  for f in "$out/spool/$set"-2*.age; do
    if [ -e "$f" ]; then send "$f" || return 1; fi
  done
  if [ -e "$out/fingerprints/$set.pending" ]; then mv "$out/fingerprints/$set.pending" "$out/fingerprints/$set"; fi
  echo "ls -1 weekly/$set-2*.age" | box_sftp | grep '^weekly/' | sort | head -n "-$keep" | while read -r old; do echo "rm $old"; done | box_sftp > /dev/null
}

run_set() {
  local -n paths=$1
  case $1 in
    repos) archive_repos ;;
    north_graph) archive_graph ;;
    *) archive_tree "${1//_/-}" "${paths[@]}" ;;
  esac && ship "${1//_/-}"
}

failed=0
if [ $# -eq 0 ]; then set -- "${sets[@]}"; fi
for s in "$@"; do run_set "$s" || { echo "home-backup-weekly: $s failed" >&2; failed=1; }; done
exit "$failed"
