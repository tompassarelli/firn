stamp=$(date -u +%Y%m%dT%H%M%SZ)
umask 077
mkdir -p "$out"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
recipient_args=()
for r in "${recipients[@]}"; do recipient_args+=(-r "$r"); done

unreadable=$out/unreadable-$stamp.txt
tarq() { LC_ALL=C tar "$@" 2> "$work/tar-messages" || [ $? -eq 1 ]; }
list_unreadable() {
  grep "Warning: " "$work/tar-messages" > "$unreadable" || true
  echo "$(wc -l < "$unreadable") files unreadable, listed in $unreadable"
}

seal() {
  zstd -q "${zstd_args[@]}" | age "${recipient_args[@]}" -o "$out/$1.tmp"
  mv "$out/$1.tmp" "$out/$1"
}

if [ "${#ledger_dbs[@]}" -eq 0 ]; then
  while IFS= read -r -d "" db; do ledger_dbs+=("$db"); done < <(find "$HOME/.local/state" -name threads.db -type f -print0)
fi
for db in "${ledger_dbs[@]}"; do
  name=$(basename "$(dirname "$db")")-$(basename "$db" .db)
  sqlite3 "$db" ".backup '$work/copy.db'"
  sqlite3 "$work/copy.db" .dump | seal "ledger-$name-$stamp.sql.zst.age"
  rm -f "$work/copy.db"
done

existing=()
for p in "${paths[@]}"; do if [ -e "$p" ]; then existing+=("$p"); fi; done
marker=$out/.incr-marker
last_full=$(find "$out" -maxdepth 1 -name 'state-full-*.age' -mtime -7 | head -n1)
touch "$work/next-marker"
tar_excludes=()
prune=()
for x in "${excludes[@]}"; do
  tar_excludes+=("--exclude=$x")
  prune+=(-path "$x" -prune -o)
done
if [ "${#existing[@]}" -gt 0 ]; then
  if [ -z "$last_full" ] || [ ! -e "$marker" ] || [ "$(date +%u)" = 7 ]; then
    tarq -cf - --ignore-failed-read "${tar_excludes[@]}" "${existing[@]}" | seal "state-full-$stamp.tar.zst.age"
  else
    find "${existing[@]}" "${prune[@]}" -type f -newer "$marker" -print0 > "$work/changed" 2>/dev/null || true
    tarq -cf - --null --no-recursion --ignore-failed-read -T "$work/changed" | seal "state-incr-$stamp.tar.zst.age"
  fi
  list_unreadable
fi
cp -p "$work/next-marker" "$marker"

find "$out" -maxdepth 1 \( -name '*.age' -o -name 'unreadable-*.txt' \) -mtime "+$keep_days" -delete
find "$out" -maxdepth 1 -name '*.tmp' -delete
date -u +%Y-%m-%dT%H:%M:%SZ > "$out/last-ok"
