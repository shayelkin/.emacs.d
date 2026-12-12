;;; init.el --- Emacs initialization file. -*- lexical-binding: t -*-

;; Author: Shay Elkin <shay@elkin.io>
;; SPDX-License-Identifier: MIT
;; Package-Requires: ((emacs "30.1"))

;; This file is not part of GNU Emacs.

;;; Commentary:

;;; Code:

;; Don't bother with backwards compatibility for pre-2025 Emacsen.
(when (version< emacs-version "30.1")
  (error "It is time to upgrade this Emacs installation!"))

;; Take effect early, before anything that may try to connect to a remote host
(setq gnutls-verify-error t)

(add-hook 'emacs-startup-hook
          (lambda ()
            (message "Emacs loaded in %.3f seconds with %d garbage collections done."
                     (float-time (time-subtract after-init-time before-init-time))
                     gcs-done)))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;
;;  use-package
;;
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(eval-when-compile
  (require 'use-package)
  (require 'use-package-ensure))

(setq use-package-always-ensure t)

(setq use-package-compute-statistics t
      ;; `use-package-ensure-elpa' loads package.el unconditionally, which pulls in
      ;; url-handlers and costs ~100ms. Only reach for it when something is missing.
      use-package-ensure-function
      (lambda (name args state &optional no-refresh)
        (unless (seq-every-p (lambda (arg)
                               (and (not (consp arg)) ; `:pin' needs the real thing
                                    (package-installed-p
                                     (if (eq arg t) (use-package-as-symbol name) arg))))
                             args)
          (use-package-ensure-elpa name args state no-refresh))))

(setq package-archives '(("gnu" .  "https://elpa.gnu.org/packages/")
                         ("melpa" . "https://melpa.org/packages/")))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;
;;  Environment
;;
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(defconst on-mac-window-system (memq window-system '(mac ns))
  "Non-nil when running on macOS graphical environment.")

(when on-mac-window-system
  (setq mac-option-modifier 'meta)

  ;; Like `exec-path-from-shell' but faster, as it just gets PATH from bash or zsh,
  ;; which is all I care for.
  (let ((path-string (string-trim
                      (with-temp-buffer
                        (call-process (getenv "SHELL") nil t nil "-lc" "echo $PATH")
                        (buffer-string)))))
    (setq exec-path (parse-colon-path path-string))
    (setenv "PATH" path-string)))

;; Important optimization: having the scratch buffer be `lisp-interaction-mode'
;; costs ~150ms at startup.
(setq initial-major-mode 'fundamental-mode)

(setq delete-by-moving-to-trash t
      blink-cursor-blinks       2
      inhibit-startup-message   t
      ring-bell-function        'ignore
      show-trailing-whitespace  t
      create-lockfiles          nil
      ;; See https://debbugs.gnu.org/cgi/bugreport.cgi?msg=5;bug=55737
      read-process-output-max   65535
      use-dialog-box            nil
      use-short-answers         t
      ;; TAB indents, or if already indented, complete-at-point.
      tab-always-indent         'complete
      ;; Small speed up by not bothering with VCs other than git
      vc-handled-backends       '(Git))

(setq read-file-name-completion-ignore-case t)

(setq-default cursor-type 'hbar
              indent-tabs-mode nil
              fill-column 99)

(add-hook 'before-save-hook #'delete-trailing-whitespace)

(column-number-mode t)

(add-hook 'text-mode-hook #'turn-on-auto-fill)
(add-hook 'text-mode-hook #'visual-line-mode)

(add-hook 'prog-mode-hook #'electric-pair-local-mode)
(setq js-indent-level 2)

(setopt Buffer-menu-group-by '(Buffer-menu-group-by-mode)
        text-mode-ispell-word-completion nil)

(setq frame-title-format '(buffer-file-name
                           (:eval (abbreviate-file-name (buffer-file-name)))
                           "%b"))

;; Split the inital frame
(when (< split-width-threshold (frame-parameter nil 'width))
  (split-window-horizontally))

(defun rename-file-and-buffer (new-name)
  "Renames both the current buffer and the file it's visiting to NEW-NAME."
  (interactive "sNew name: ")
  (let ((name (buffer-name))
        (filename (buffer-file-name)))
    (if (not filename)
        (message "Buffer '%s' is not visiting a file!" name)
      (if (get-buffer new-name)
          (message "A buffer named '%s' already exists!" new-name)
        (progn
          (rename-file name new-name 1)
          (rename-buffer new-name)
          (set-visited-file-name new-name)
          (set-buffer-modified-p nil))))))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;
;;  user-lisp packages
;;
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(unless user-lisp-directory
  (setq user-lisp-directory (expand-file-name "user-lisp" user-emacs-directory)))

(when (version< emacs-version "31.1")
  ;; https://www.gnu.org/software/emacs/manual/html_node/emacs/User-Lisp-Directory.html
  (add-to-list 'load-path user-lisp-directory))

;;; Install packages required by user-lisp packages (if not already installed).
(eval-when-compile
  (require 'lisp-mnt)
  (when-let* ((missing (seq-uniq
                        (seq-mapcat
                         (lambda (file)
                           (seq-keep (lambda (requirement)
                                       (let ((package (car requirement)))
                                         (unless (or (eq package 'emacs)
                                                     (locate-library (symbol-name package)))
                                           package)))
                                     (lm-package-requires file)))
                         (directory-files user-lisp-directory t "\\`[^.].*\\.el\\'")))))
    (package-refresh-contents)
    (dolist (package missing)
      (package-install package 'dont-select))))

(use-package github-at-point
  :ensure nil ;; a user-lisp package
  :bind ("<f8>" . github-at-point))

(use-package ask-claude
  :ensure nil ;; a user-lisp package
  :bind ("<f11>" . ask-claude))

(use-package shrink-expand-frame
  :ensure nil ;; a user-lisp package
  :bind* (("C-{" . shrink-frame-horizontally)
          ("C-}" . expand-frame-horizontally)))

(use-package my-mode-line
  :ensure nil) ;; a user-lisp package

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;
;;  Key Bindings
;;
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(bind-key "C-c C-i" (lambda ()
                      "Indent the whole buffer."
                      (interactive)
                      (indent-region (point-min) (point-max) nil)))

(bind-key "M-j" (lambda ()
                  "Joins the next line to this, regardless of where the point is in the line."
                  (interactive)
                  (join-line -1)))

(bind-keys
 ("<f2>"      . revert-buffer-quick)
 ("C-c C-k"   . kill-region)
 ("C-h m"     . manual-entry)
 ("C-w"       . backward-kill-word)
 ("C-x C-s-f" . find-file-other-window)
 ("C-z"       . undo)
 ;; M-> is S-M-. which is set to effectively undo M-.
 ("M->"       . pop-tag-mark))

(bind-key* "C-." #'completion-at-point)

;; Unset mouse wheel changing font size: easy to accidently trigger.
(keymap-global-unset "C-<wheel-up>")
(keymap-global-unset "C-<wheel-down>")

(bind-keys ("C-+" . text-scale-increase)
           ("C-_" . text-scale-decrease))
;; C-) (aka C-S-0) needs bind-key* to override a default binding in `paredit-mode-map'.
(bind-key* "C-)" (lambda ()
                   (interactive) (text-scale-increase 0)))

(when on-mac-window-system
  (keymap-global-unset  "s-t")
  (keymap-global-unset  "s-q")
  (bind-keys ("s-<return>" . 'toggle-frame-maximized)
             ("s-w" . delete-frame))
  ;; Emulate a 3-button mouse (<mouse-2> is middle click, <mouse-3> right click)
  (keymap-set key-translation-map "s-<mouse-3>" "<mouse-2>"))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;
;;  Packages
;;
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(use-package display-line-numbers :config (global-display-line-numbers-mode 1))
(use-package paren        :config (show-paren-mode))
(use-package windmove     :config (windmove-default-keybindings))
(use-package which-key    :config (which-key-mode))

(use-package server
  :config
  (setq server-socket-dir
        (expand-file-name "~/.var/emacs-server"))
  (unless (file-directory-p server-socket-dir)
    (make-directory server-socket-dir t))
  (unless (= (file-modes server-socket-dir) #o700)
    (set-file-modes server-socket-dir #o700))
  (server-start))

(use-package frame
  :ensure nil ;; built-in
  ;; Continue the window-divider all the way the top of the frame
  :custom
  (window-divider-default-places 'right-only)
  (window-divider-default-right-width 1)
  :custom-face
  (window-divider ((t (:inherit default))))
  :config
  (window-divider-mode 1))

(use-package sr-speedbar
  ;; Don't :after speedbar, as then use-package won't bind-key. Instead, :defer
  ;; the speedbar package below.
  :custom
  (sr-speedbar-use-frame-root-window t)
  (sr-speedbar-right-side nil)
  :commands sr-speed-bar-toggle
  :bind ("<f10>" . sr-speedbar-toggle))

(use-package speedbar
  :defer t   ;; See comment on the use-package stanza for `sr-speedbar'.
  :custom (speedbar-show-unknown-files t))

(use-package markdown-ts-mode
  :mode "\\.md\\'"
  :custom-face
  (markdown-ts-heading-1
   ((t (:inherit font-lock-function-name-face :weight bold :height 1.5))))
  (markdown-ts-heading-2
   ((t (:inherit font-lock-function-name-face :weight bold :height 1.4))))
  (markdown-ts-heading-3
   ((t (:inherit font-lock-function-name-face :weight bold :height 1.3))))
  (markdown-ts-heading-4
   ((t (:inherit font-lock-function-name-face :weight bold :height 1.2))))
  (markdown-ts-heading-5
   ((t (:inherit font-lock-function-name-face :weight bold :height 1.1)))))

(use-package auto-dim-other-buffers
  ;; There's massive speedup from starting this in `after-init-hook', but doing it there
  ;; would override a face if set by a theme loaded earlier. Explicitly save and restore it.
  :hook (after-init . (lambda ()
                        (let ((bg (face-attribute 'auto-dim-other-buffers :background)))
                          (auto-dim-other-buffers-mode)
                          (set-face-attribute 'auto-dim-other-buffers nil :background bg)))))

;; Corfu for in-buffer completions, Vertico for mini-buffer completions
(use-package corfu
  :config
  (global-corfu-mode)
  ;; Show corfu-info-documentation in a popup
  (corfu-popupinfo-mode))

(use-package vertico :config (vertico-mode))

(use-package marginalia
  :after vertico
  :config (marginalia-mode)
  :bind ((:map minibuffer-local-map ("M-A" . marginalia-cycle))
         (:map completion-list-mode-map ("M-A" . marginalia-cycle)))
  ;; :bind implies defer, but this need to be started not only in response
  ;; to the defined keybindings
  :demand t)

(use-package yasnippet
  :defer t)

;; (use-package smtpmail
;;   :autoload smtpmail-send-it
;;   :custom
;;   (send-mail-function 'smtpmail-send-it)
;;   (smtpmail-smtp-server "smtp.gmail.com")
;;   (smtpmail-smtp-service 465)
;;   (smtpmail-stream-type 'ssl)
;;   (smtpmail-servers-requiring-authorization "\\.gmail\\.com"))

;; Buttonize URLs and e-mail addresses.
(use-package goto-addr
  :config (global-goto-address-mode))

(use-package flyspell
  :bind ((:map flyspell-mode-map) ("<mouse-3>" . flyspell-correct-word-before-point))
  :hook ((text-mode . flyspell-mode)
         (prog-mode . flyspell-prog-mode)))

(use-package magit
  :bind (("C-x g" . magit-status)
         ("C-c g" . magit-file-dispatch))
  :custom
  (magit-display-buffer-function #'magit-display-buffer-same-window-except-diff-v1)
  (magit-section-initial-visibility-alist '((stashes . show)
                                            (recent . show)
                                            (unpushed . show)))
  (magit-status-margin '(t age magit-log-margin-width nil 18))
  :hook (git-commit-setup . (lambda () (setq-local fill-column 72)))
  :config (magit-add-section-hook 'magit-status-sections-hook
                                  'magit-insert-worktrees
                                  'magit-insert-stashes
                                  t))

(use-package diff-hl
  :after magit
  :config (global-diff-hl-mode)
  :hook ((magit-pre-refresh  . diff-hl-magit-pre-refresh)
         (magit-post-refresh . diff-hl-magit-post-refresh)))

(use-package ghostel
  :vc (:url "https://github.com/dakra/ghostel"
       :lisp-dir "lisp"
       :rev :newest)
  :custom (ghostel-spinner-type 'half-circle)
  :hook (after-init . ghostel-compile-global-mode)
  :bind ("<f12>" . ghostel))

(use-package deadgrep
  :ensure-system-package (rg . ripgrep)
  :bind ("<f3>" . deadgrep))

(use-package dash-at-point
  :if on-mac-window-system
  :ensure-system-package "/Applications/Dash.app"
  :bind ("C-?" . dash-at-point))

(use-package which-func
  :config
  (setq which-func-unknown "")
  ;; Drop the brackets
  (when (equal (car which-func-format) "[")
    (setq which-func-format (cadr which-func-format)))
  :custom-face (which-func ((t (:inherit nil))))
  ;; Package is called `which-func', but mode is `which-function-mode'
  :hook ((c++-ts-mode java-ts-mode js-ts-mode) . which-function-mode))

(use-package eglot
  :config
  (add-to-list 'eglot-server-programs '((swift-mode swift-ts-mode) . ("sourcekit-lsp")))
  :bind ((:map eglot-mode-map
               ("C-c i" . eglot-find-implementation)
               ("C-c d" . eglot-find-declaration)
               ("C-c t" . eglot-find-typeDeclaration))))

(use-package paredit
  :hook ((lisp-mode emacs-lisp-mode lisp-data-mode) . enable-paredit-mode))

(use-package makefile-executor
  :hook (makefile-mode . makefile-executor-mode))

(use-package python-mode
  :magic ("\\`#!.*\\<uv run --script\\>" . python-ts-mode))

(use-package uv-mode
  :hook ((python-ts-mode python-mode) . uv-mode-auto-activate-hook))

(use-package go-ts-mode
  :mode "\\.go\\'"
  :hook ((go-ts-mode . (lambda ()
                         (setq-local indent-tabs-mode nil)))))

(use-package awk-ts-mode      :mode "\\.[mg]?awk\\'")
(use-package perl-ts-mode     :mode "\\.pl\\'")
(use-package protobuf-ts-mode :mode "\\.proto\\'")
(use-package scala-ts-mode    :mode "\\.sc\\(ala\\)?\\'" "\\.sbt\\'")
(use-package swift-ts-mode    :mode "\\.swift\\'")
(use-package terraform-mode   :mode "\\.t\\(f\\(vars\\)?\\|ofu\\)\\'")

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;
;;  Flymake
;;
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(defvar flymake-ignore-patterns nil
  "Buffer-local list of regexes for flymake diagnostics text to ignore.")
(make-variable-buffer-local 'flymake-ignore-patterns)

(defun my--flymake-filter-by-pattern (orig-fn &rest args)
  "Advice around `flymake--publish-diagnostics', calling ORIG-FN with ARGS minus ignored diagnostics."
  (if (null flymake-ignore-patterns)
      (apply orig-fn args)
    (let ((diags (car args)))
      (apply orig-fn
             (cons (cl-remove-if
                    (lambda (d)
                      (let ((text (flymake-diagnostic-text d)))
                        (cl-some (lambda (re) (string-match-p re text)) flymake-ignore-patterns)))
                    diags)
                   (cdr args))))))

(use-package flymake
  :custom
  (flymake-fringe-indicator-position 'right-fringe)
  (flymake-wrap-around t)
  :config (advice-add 'flymake--publish-diagnostics :around  #'my--flymake-filter-by-pattern)
  :bind
  ("<f7>" . flymake-show-buffer-diagnostics)
  (:map flymake-mode-map
        ("M-n" . flymake-goto-next-error)
        ("M-p" . flymake-goto-prev-error))
  ;; Usually flymake-mode would be started by Eglot, but `emacs-lisp-mode'
  ;; doesn't use LSP/Eglot.
  :hook (emacs-lisp-mode . flymake-mode))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;
;;  Tree-sitter
;;
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(setq treesit-extra-load-path '("/usr/local/lib"))
(setopt treesit-font-lock-level 2)

;; `treesit-auto' is slow to load. Simply define major-mode-remap-alist for the
;; built-in modes instead:
(setq major-mode-remap-alist '((awk-mode        . awk-ts-mode)
                               (c++-mode        . c++-ts-mode)
                               (c-mode          . c-ts-mode)
                               (conf-toml-mode  . toml-ts-mode)
                               (csharp-mode     . csharp-ts-mode)
                               (css-mode        . css-ts-mode)
                               (java-mode       . java-ts-mode)
                               (javascript-mode . js-ts-mode)
                               (js-json-mode    . json-ts-mode)
                               (js-mode         . js-ts-mode)
                               (mhtml-mode      . html-ts-mode)
                               (perl-mode       . perl-ts-mode)
                               (python-mode     . python-ts-mode)
                               (ruby-mode       . ruby-ts-mode)
                               (sgml-mode       . html-ts-mode)
                               (sh-mode         . bash-ts-mode)))

;; These ts-modes have no non-ts fallback and/or their `auto-mode-alist' setup runs only
;; after load.
(dolist (entry '(("/Dockerfile\\'" . dockerfile-ts-mode)
                 ("/go\\.mod\\'"   . go-mod-ts-mode)
                 ("\\.exs?\\'"     . elixir-ts-mode)
                 ("\\.heex\\'"     . heex-ts-mode)
                 ("\\.go\\'"       . go-ts-mode)
                 ("\\.lua\\'"      . lua-ts-mode)
                 ("\\.mjs\\'"      . js-ts-mode)
                 ("\\.rs\\'"       . rust-ts-mode)
                 ("\\.ts\\'"       . typescript-ts-mode)
                 ("\\.tsx\\'"      . tsx-ts-mode)
                 ("\\.ya?ml\\'"    . yaml-ts-mode)))
  (unless (assoc (car entry) auto-mode-alist)
    (push entry auto-mode-alist)))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;
;;  Fonts
;;
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(set-charset-priority 'unicode)

(when (display-multi-font-p)
  (set-fontset-font t nil (font-spec :family "Noto Sans Symbols") nil :append)
  (set-fontset-font t nil (font-spec :family "Noto Sans Symbols 2") nil :append))

(set-face-attribute 'default nil :family "Comic Code")
(set-face-attribute 'variable-pitch nil :family "Noto Sans")

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;
;;  Text (Terminal) Frames
;;
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(use-package xt-mouse
  :if (version< emacs-version "31") ;; auto-enabled in Emacs 31
  :commands xterm-mouse-mode
  :init
  ;; can't use `:hook', as after-make-frame-functions doesn't have a -hook suffix.
  (add-hook 'after-make-frame-functions (lambda (&optional frame)
                                          (unless (display-graphic-p frame)
                                            (xterm-mouse-mode)))))

(defun hide-menu-bar-on-text-frames (&optional frame)
  "Toggle the menu bar for FRAME only on macOS graphic display."
  (let ((frame (or frame (selected-frame))))
    (set-frame-parameter frame 'menu-bar-lines
                         (if (and on-mac-window-system
                                  (display-graphic-p frame)) 1 0))))

(add-hook 'after-make-frame-functions #'hide-menu-bar-on-text-frames)

;; Also apply to the already created initial frame.
(dolist (frame (frame-list))
  (hide-menu-bar-on-text-frames frame)
  (unless (display-graphic-p) (xterm-mouse-mode)))

;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;
;;
;;  Custom File
;;
;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;;

(setq custom-file (expand-file-name "custom.el" user-emacs-directory))
(when (file-exists-p custom-file)
  (load-file custom-file))

(provide 'init)
;;; init.el ends here
