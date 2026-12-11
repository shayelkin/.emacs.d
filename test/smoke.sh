#!/usr/bin/env bash
# Load the real init.el in batch mode (`-u` makes batch Emacs load the init files) and fail on any init error or warning.
# Unless SKIP_TIMING is set, also fail when the median startup time of warm runs is over
# SMOKE_LIMIT_SECONDS, or over SMOKE_TOLERANCE times the last passing median on this machine.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
emacs=${EMACS:-emacs}
runs=${SMOKE_RUNS:-5}
limit=${SMOKE_LIMIT_SECONDS:-1.0}
tolerance=${SMOKE_TOLERANCE:-1.10}
baseline_file=$root/.startup-baseline
host=$(hostname -s)

# init.el starts a server in a fixed location under $HOME; use a throwaway HOME so a
# running Emacs' socket is never touched.
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

run_init() {
  local output=$scratch/output
  # `-u' makes batch Emacs load the init files, which it skips otherwise.
  if ! HOME=$scratch "$emacs" --batch -u "" --debug-init --init-directory="$root" \
      --eval '(message "STARTUP-SECONDS %.4f" (float-time (time-subtract after-init-time before-init-time)))' \
      >"$output" 2>&1; then
    cat "$output" >&2
    echo "smoke: emacs exited with an error while loading init.el" >&2
    exit 1
  fi
  if grep -E 'Error in init file|^(Error|Warning) \((initialization|use-package)\)' "$output" >&2; then
    cat "$output" >&2
    echo "smoke: init.el reported errors or warnings" >&2
    exit 1
  fi
  sed -n 's/^STARTUP-SECONDS //p' "$output"
}

echo "smoke: loading init.el (untimed, installs anything missing)"
run_init >/dev/null

if [ -n "${SKIP_TIMING:-}" ]; then
  echo "smoke: ok (timing skipped)"
  exit 0
fi

times=$(for _ in $(seq "$runs"); do run_init; done)
median=$(printf '%s\n' "$times" | sort -n | awk '{ v[NR] = $1 } END { print v[int((NR + 1) / 2)] }')
echo "smoke: startup times: $(echo $times) s, median $median s"

if awk -v m="$median" -v l="$limit" 'BEGIN { exit !(m > l) }'; then
  echo "smoke: median startup $median s is over the ${limit} s limit" >&2
  exit 1
fi

baseline=$(awk -v h="$host" '$1 == h { print $2 }' "$baseline_file" 2>/dev/null || true)
if [ -n "$baseline" ] && awk -v m="$median" -v b="$baseline" -v t="$tolerance" 'BEGIN { exit !(m > b * t) }'; then
  echo "smoke: median startup $median s is over ${tolerance}x the last good $baseline s" >&2
  exit 1
fi

{ grep -v "^$host " "$baseline_file" 2>/dev/null || true; echo "$host $median"; } >"$scratch/baseline"
mv "$scratch/baseline" "$baseline_file"
echo "smoke: ok, baseline for $host is now $median s"
