#!/usr/bin/env bash
# Build agents/*.json from the sources in agents/src/.
#
#   agents/build.sh               write agents/<name>.json for every agents/src/<name>.json, then install
#   agents/build.sh --no-install  build only
#   agents/build.sh --check       build into a temp dir and fail with a diff if agents/*.json differ
#
# Install copies agents/*.json into ~/.kiro/agents, steering/*.md into ~/.kiro/steering, and
# crons/*.py and crons/*.json into ~/.kiro/crew/crons. They are copies because KiroCrew refuses a symlinked agent
# spec and `kiro-cli chat --v3` skips symlinked steering files (kirodotdev/Kiro#9787). Prompts are
# not copied: agents load them from this repo through file:// resources.
#
# A source file is a normal agent spec that may contain two markers:
#   {"$include": "<fragment>"}  is replaced by the JSON in agents/src/fragments/<fragment>.json
#   {"$splice": "<fragment>"}   inside an array is replaced by the elements of that fragment's array
#
# Requires bash and jq 1.6 or later.
set -euo pipefail

AGENTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
SRC_DIR="$AGENTS_DIR/src"
FRAGMENTS_DIR="$SRC_DIR/fragments"

usage() {
  echo "usage: $0 [--check]" >&2
  exit 2
}

check=0
install=1
case "${1:-}" in
  "") ;;
  --check) check=1; install=0 ;;
  --no-install) install=0 ;;
  *) usage ;;
esac
[ "$#" -le 1 ] || usage

if ! command -v jq >/dev/null 2>&1; then
  echo "error: jq is required (1.6 or later)" >&2
  exit 1
fi

jq_version="$(jq --version 2>/dev/null || true)"
jq_version="${jq_version#jq-}"
jq_major="${jq_version%%.*}"
jq_minor="${jq_version#*.}"
jq_minor="${jq_minor%%[!0-9]*}"
if ! [[ "$jq_major" =~ ^[0-9]+$ && "$jq_minor" =~ ^[0-9]+$ ]] \
  || [ "$jq_major" -lt 1 ] || { [ "$jq_major" -eq 1 ] && [ "$jq_minor" -lt 6 ]; }; then
  echo "error: jq 1.6 or later is required (found: ${jq_version:-unknown})" >&2
  exit 1
fi

shopt -s nullglob

sources=("$SRC_DIR"/*.json)
if [ "${#sources[@]}" -eq 0 ]; then
  echo "error: no agent sources found in $SRC_DIR" >&2
  exit 1
fi

out_dir="$(mktemp -d "${TMPDIR:-/tmp}/agents-build.XXXXXX")"
trap 'rm -rf "$out_dir"' EXIT

# Collect every fragment into one object keyed by its path under fragments/, without ".json".
fragments="$out_dir/fragments.json"
fragment_files=()
while IFS= read -r file; do
  fragment_files+=("$file")
done < <(find "$FRAGMENTS_DIR" -type f -name '*.json' | LC_ALL=C sort)

if [ "${#fragment_files[@]}" -eq 0 ]; then
  echo '{}' >"$fragments"
else
  jq -n --arg root "$FRAGMENTS_DIR/" '
    reduce inputs as $f ({}; . + {(input_filename | ltrimstr($root) | rtrimstr(".json")): $f})
  ' "${fragment_files[@]}" >"$fragments"
fi

# Expand the markers. keys_unsorted keeps each object's key order, so the output matches the source.
expand='
  $all[0] as $frags
  | def frag($name):
      if $frags | has($name) then $frags[$name]
      else error("unknown fragment: \($name)") end;
    def marker($key): type == "object" and keys_unsorted == [$key];
    def expand:
      if marker("$include") then frag(.["$include"]) | expand
      elif type == "object" then
        . as $o | reduce keys_unsorted[] as $k ({}; . + {($k): ($o[$k] | expand)})
      elif type == "array" then
        [ .[] | if marker("$splice") then
            .["$splice"] as $name
            | frag($name)
            | if type == "array" then .[] | expand
              else error("fragment is not an array: \($name)") end
          else expand end ]
      else . end;
    expand
'

for src in "${sources[@]}"; do
  name="$(basename "$src")"
  if ! jq --slurpfile all "$fragments" "$expand" "$src" >"$out_dir/$name"; then
    echo "error: failed to build $name from $src" >&2
    exit 1
  fi
done

# Every agents/*.json must come from a source, so a hand-written spec can't slip past the build.
status=0
for out in "$AGENTS_DIR"/*.json; do
  name="$(basename "$out")"
  if [ ! -f "$SRC_DIR/$name" ]; then
    echo "error: agents/$name has no source; add agents/src/$name or delete agents/$name" >&2
    status=1
  fi
done
[ "$status" -eq 0 ] || exit "$status"

for src in "${sources[@]}"; do
  name="$(basename "$src")"
  built="$out_dir/$name"
  dest="$AGENTS_DIR/$name"
  if [ "$check" -eq 1 ]; then
    if [ ! -f "$dest" ]; then
      echo "out of date: agents/$name is missing" >&2
      status=1
    elif ! cmp -s "$built" "$dest"; then
      echo "out of date: agents/$name differs from its source" >&2
      diff -u --label "agents/$name (committed)" --label "agents/$name (built)" "$dest" "$built" >&2 || true
      status=1
    fi
  elif ! cmp -s "$built" "$dest" 2>/dev/null; then
    cp "$built" "$dest"
    echo "built: agents/$name"
  else
    echo "ok: agents/$name"
  fi
done

if [ "$check" -eq 1 ] && [ "$status" -ne 0 ]; then
  echo "run agents/build.sh and commit the sources and agents/*.json together" >&2
fi
[ "$status" -eq 0 ] || exit "$status"
[ "$install" -eq 1 ] || exit 0

REPO_DIR="$(cd "$AGENTS_DIR/.." && pwd -P)"
MANIFEST_NAME=".asanford-agentic-files.manifest"

# backup_path <path>: print a backup path that does not exist yet.
backup_path() {
  local backup="$1.bak"
  if [ -e "$backup" ] || [ -L "$backup" ]; then
    backup="$1.bak.$(date +%Y%m%d%H%M%S)"
  fi
  echo "$backup"
}

# install_dir <source dir> <glob suffixes, space separated> <target dir>: copy each file, back up a changed target,
# and remove copies installed earlier whose source is gone (tracked in a manifest per target dir).
install_dir() {
  local source_dir="$1" suffix="$2" target_dir="$3"
  local src name dest old_name manifest
  local -a files names=()
  local suffix_item
  mkdir -p "$target_dir"
  manifest="$target_dir/$MANIFEST_NAME"
  for suffix_item in $suffix; do
    files+=("$source_dir"/*"$suffix_item")
  done
  for src in "${files[@]}"; do
    name="$(basename "$src")"
    dest="$target_dir/$name"
    names+=("$name")
    if [ -L "$dest" ]; then
      rm "$dest"
      cp "$src" "$dest"
      echo "installed: $dest (replaced link)"
    elif [ -e "$dest" ]; then
      if ! cmp -s "$src" "$dest"; then
        mv "$dest" "$(backup_path "$dest")"
        cp "$src" "$dest"
        echo "installed: $dest (old copy backed up)"
      fi
    else
      cp "$src" "$dest"
      echo "installed: $dest"
    fi
  done
  if [ -f "$manifest" ]; then
    while IFS= read -r old_name; do
      [ -n "$old_name" ] || continue
      case " ${names[*]} " in *" $old_name "*) continue ;; esac
      if [ -f "$target_dir/$old_name" ] && [ ! -L "$target_dir/$old_name" ]; then
        rm "$target_dir/$old_name"
        echo "removed stale copy: $target_dir/$old_name"
      fi
    done <"$manifest"
  fi
  printf '%s\n' "${names[@]}" >"$manifest"
}

install_dir "$AGENTS_DIR" .json "${KIRO_AGENTS_DIR:-$HOME/.kiro/agents}"
install_dir "$REPO_DIR/steering" .md "${KIRO_STEERING_DIR:-$HOME/.kiro/steering}"
install_dir "$REPO_DIR/crons" ".py .json" "${KIROCREW_CRONS_DIR:-$HOME/.kiro/crew/crons}"
echo "installed. Start a new chat to pick up agent changes."
