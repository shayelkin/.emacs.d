# AGENTS.md

## init.el

- Configure every package with `use-package`, including those bundled with Emacs.
- `use-package-always-ensure` is on: add `:ensure nil ;; built-in` or `:ensure nil ;; a user-lisp
  package` for non-ELPA packages.
- Prefer `:custom`/`:custom-face` over `setq`/`set-face-attribute`.
- Keep startup fast: load lazily via `:bind`, `:hook`, `:mode`, `:commands`, or `:defer t`. Use
  `:config` only for what must run after load.
- Packages outside ELPA use `:vc`; external binaries use `:ensure-system-package`;
  platform-specific ones use `:if`.

## user-lisp

- Own code goes in `user-lisp/<name>.el` (declare dependencies in `Package-Requires`) with tests in
  `user-lisp/test/<name>-tests.el`. Verify with `make all`.
- Use `dash` where it significantly simplifies code; not for trivial cases.
