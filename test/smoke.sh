#!/usr/bin/env bash

# Load init.el in batch mode and fail on any init error or warning.

set -euo pipefail

: "${SMOKE_INIT_DIRECTORY:=$(emacs -Q --batch --eval '(princ (directory-file-name (expand-file-name user-emacs-directory)))')}"
export SMOKE_INIT_DIRECTORY

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

echo "smoke: loading init.el (installs anything missing)"
output="$scratch/output"
if ! HOME="$scratch" emacs --batch -u "" --debug-init --init-directory="$SMOKE_INIT_DIRECTORY" >"$output" 2>&1; then
    cat "$output" >&2
    echo "smoke: emacs exited with an error while loading init.el" >&2
    exit 1
fi
if grep -E 'Error in init file|^(Error|Warning) \((initialization|use-package)\)' "$output" >&2; then
    cat "$output" >&2
    echo "smoke: init.el reported errors or warnings" >&2
    exit 1
fi

echo "smoke: ok"
