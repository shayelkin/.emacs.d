;;; ask-claude-tests.el --- Tests for ask-claude. -*- lexical-binding: t -*-

;; Author: Shay Elkin <shay@elkin.io>
;; SPDX-License-Identifier: MIT

;; This file is not part of GNU Emacs.

;;; Commentary:

;; The real `claude' CLI is never run.  A stand-in executable named `claude' is put first on
;; `exec-path', so the process is really started with the arguments and stdin `ask-claude'
;; builds, and what it prints is what the buffer receives.

;;; Code:

(require 'test-helper)
(require 'ask-claude)

(defconst ask-claude-tests--echo-stub
  "#!/bin/sh
for arg in \"$@\"; do printf 'ARG<%s>\\n' \"$arg\"; done
printf 'STDIN<'; cat; printf '>'
"
  "Stand-in that prints each argument and its entire stdin.")

(defvar ask-claude-tests--displayed nil
  "Buffers `ask-claude' passed to `display-buffer', oldest first.")

(defmacro ask-claude-tests--with-stub (script &rest body)
  "Run BODY with an executable named `claude' running shell SCRIPT first on `exec-path'.

Process I/O is UTF-8 whatever the environment's locale is.  `display-buffer' is recorded
in `ask-claude-tests--displayed' instead of showing anything."
  (declare (indent 1))
  `(let* ((dir (make-temp-file "ert-claude-" t))
          (exec-path (cons dir exec-path))
          (coding-system-for-read 'utf-8-unix)
          (coding-system-for-write 'utf-8-unix)
          (ask-claude-tests--displayed nil))
     (unwind-protect
         (progn
           (with-temp-file (expand-file-name "claude" dir) (insert ,script))
           (set-file-modes (expand-file-name "claude" dir) #o755)
           (cl-letf (((symbol-function 'display-buffer)
                      (lambda (buffer &rest _)
                        (setq ask-claude-tests--displayed
                              (append ask-claude-tests--displayed (list buffer))))))
             ,@body))
       (dolist (buffer ask-claude-tests--displayed)
         (when-let* ((process (get-buffer-process buffer)))
           (delete-process process))
         (kill-buffer buffer))
       (delete-directory dir t))))

(defun ask-claude-tests--wait (buffer)
  "Wait until the process of BUFFER has exited and its sentinel has run."
  (with-timeout (10 (error "claude stand-in did not finish"))
    (while (buffer-local-value 'mode-line-process buffer)
      (accept-process-output nil 0.02))))

(defun ask-claude-tests--ask (prompt)
  "Run `ask-claude' on PROMPT, wait for it, and return the result buffer's text."
  (ask-claude prompt)
  (let ((buffer (car (last ask-claude-tests--displayed))))
    (ask-claude-tests--wait buffer)
    (with-current-buffer buffer (buffer-string))))

(defun ask-claude-tests--stdin (text prompt)
  "The stdin the echo stub reported in TEXT, the result buffer for PROMPT, or nil."
  (let* ((header (concat "> " prompt "\n\n"))
         (trailer ">\n\n[claude finished]")
         (output (and (string-prefix-p header text) (string-suffix-p trailer text)
                      (substring text (length header) (- (length trailer)))))
         (start (and output (string-search "STDIN<" output))))
    (and start (substring output (+ start (length "STDIN<"))))))

(ert-deftest ask-claude-tests-arguments-are-print-and-model-only ()
  (ask-claude-tests--with-stub ask-claude-tests--echo-stub
    (let ((ask-claude-model "opus"))
      (test-helper-check "only --print and --model reach argv, the prompt does not"
        (string-prefix-p "> hi\n\nARG<--print>\nARG<--model>\nARG<opus>\nSTDIN<"
                         (ask-claude-tests--ask "hi"))))))

(ert-deftest ask-claude-tests-no-model-flag-when-model-is-nil ()
  (ask-claude-tests--with-stub ask-claude-tests--echo-stub
    (let ((ask-claude-model nil))
      (test-helper-check "with a nil model the CLI default is used, so argv is just --print"
        (string-prefix-p "> hi\n\nARG<--print>\nSTDIN<" (ask-claude-tests--ask "hi"))))))

(ert-deftest ask-claude-tests-prompt-reaches-stdin-exactly ()
  (test-helper-seed "ask-claude-stdin")
  (ask-claude-tests--with-stub ask-claude-tests--echo-stub
    (dolist (prompt (append '("" "--help" "-p x" "--" " " "\n" "a\n\nb\n" "tab\there"
                              "\"quoted\" 'single' `tick` $HOME \\n *.el {a,b} ; rm -rf /"
                              "é 日本語 🙂" "STDIN<x>" "[claude finished]")
                            (cl-loop repeat 15
                                     collect (test-helper-random-string
                                              0 40 "ab -\"'$`\\\n\t{}*;&|<>é日"))))
      (test-helper-check (format "prompt %S arrives on stdin unchanged" prompt)
        (equal (ask-claude-tests--stdin (ask-claude-tests--ask prompt) prompt) prompt)))))

(ert-deftest ask-claude-tests-large-prompt-reaches-stdin ()
  (ask-claude-tests--with-stub ask-claude-tests--echo-stub
    (let ((prompt (make-string 300000 ?x)))
      (test-helper-check "a prompt far above the command line size limit still arrives whole"
        (equal (ask-claude-tests--stdin (ask-claude-tests--ask prompt) prompt) prompt)))))

(ert-deftest ask-claude-tests-buffer-is-exactly-prompt-output-and-trailer ()
  (ask-claude-tests--with-stub "#!/bin/sh\ncat; printf done\n"
    (test-helper-check "buffer is the quoted prompt, the output, then the exit status"
      (equal (ask-claude-tests--ask "q") "> q\n\nqdone\n\n[claude finished]"))))

(ert-deftest ask-claude-tests-large-output-is-kept-whole ()
  (ask-claude-tests--with-stub "#!/bin/sh\ncat >/dev/null; head -c 300000 /dev/zero | tr '\\0' x\n"
    (let ((text (ask-claude-tests--ask "q")))
      (test-helper-check "all 300000 characters of output are in the buffer"
        (= (length text) (+ (length "> q\n\n") 300000 (length "\n\n[claude finished]")))))))

(ert-deftest ask-claude-tests-non-ascii-output-is-decoded ()
  (ask-claude-tests--with-stub "#!/bin/sh\ncat >/dev/null; printf 'é日本語🙂'\n"
    (test-helper-check "UTF-8 output is shown as characters"
      (string-match-p "é日本語🙂" (ask-claude-tests--ask "q")))))

(ert-deftest ask-claude-tests-failure-status-is-reported ()
  (ask-claude-tests--with-stub "#!/bin/sh\ncat >/dev/null; exit 3\n"
    (test-helper-check "a non-zero exit is reflected in the trailer"
      (string-suffix-p "\n\n[claude exited abnormally with code 3]" (ask-claude-tests--ask "q")))))

(ert-deftest ask-claude-tests-signal-death-is-reported ()
  (ask-claude-tests--with-stub "#!/bin/sh\ncat >/dev/null; kill -9 $$\n"
    (test-helper-check "a process killed by a signal says so in the trailer"
      (string-match-p "\n\n\\[claude killed\\(?:: 9\\)?\\]\\'" (ask-claude-tests--ask "q")))))

(ert-deftest ask-claude-tests-stdin-is-closed ()
  (ask-claude-tests--with-stub "#!/bin/sh\ncat >/dev/null; printf done\n"
    (test-helper-check "the process sees EOF on stdin, so it can't hang waiting for input"
      (string-match-p "done" (ask-claude-tests--ask "q")))))

(ert-deftest ask-claude-tests-state-while-running ()
  (ask-claude-tests--with-stub "#!/bin/sh\ncat >/dev/null; sleep 0.3; printf ans\n"
    (ask-claude "q")
    (let* ((buffer (car ask-claude-tests--displayed))
           (process (get-buffer-process buffer)))
      (test-helper-check "the result buffer is displayed exactly once"
        (equal ask-claude-tests--displayed (list buffer)))
      (test-helper-check "the process is running"
        (process-live-p process))
      (test-helper-check-not "exiting Emacs doesn't prompt about the process"
        (process-query-on-exit-flag process))
      (with-current-buffer buffer
        (test-helper-check "a `running' indicator is shown in the mode line"
          mode-line-process)
        (test-helper-check "the buffer is read-only"
          buffer-read-only)
        (test-helper-check "the buffer is in view mode"
          view-mode))
      (ask-claude-tests--wait buffer)
      (with-current-buffer buffer
        (test-helper-check-not "the indicator is cleared once the process exits"
          mode-line-process)
        (test-helper-check "the buffer is still read-only afterwards"
          buffer-read-only)))))

(ert-deftest ask-claude-tests-output-is-appended-even-if-point-was-moved ()
  (ask-claude-tests--with-stub "#!/bin/sh\ncat >/dev/null; sleep 0.3; printf ans\n"
    (ask-claude "q")
    (let ((buffer (car ask-claude-tests--displayed)))
      (with-current-buffer buffer (goto-char (point-min)))
      (ask-claude-tests--wait buffer)
      (test-helper-check "the exit status goes at the end, not where point was"
        (equal (with-current-buffer buffer (buffer-string))
               "> q\n\nans\n\n[claude finished]")))))

(ert-deftest ask-claude-tests-each-call-gets-its-own-buffer ()
  (ask-claude-tests--with-stub "#!/bin/sh\ncat >/dev/null; printf out\n"
    (let* ((first (progn (ask-claude-tests--ask "one") (car ask-claude-tests--displayed)))
           (second (progn (ask-claude-tests--ask "two") (cadr ask-claude-tests--displayed))))
      (test-helper-check "two calls give two distinct buffers"
        (not (eq first second)))
      (test-helper-check "the first buffer keeps its own conversation"
        (string-prefix-p "> one\n\n" (with-current-buffer first (buffer-string))))
      (test-helper-check "the second buffer has its own conversation"
        (string-prefix-p "> two\n\n" (with-current-buffer second (buffer-string)))))))

(ert-deftest ask-claude-tests-missing-executable-signals-and-leaves-no-buffer ()
  (ask-claude-tests--with-stub "#!/bin/sh\n"
    (let ((exec-path nil)
          (before (buffer-list)))
      (test-helper-check "a missing `claude' executable is an error"
        (should-error (ask-claude "q")))
      (test-helper-check-not "the half-built result buffer is not leaked"
        (seq-find (lambda (buffer) (and (not (memq buffer before))
                                        (string-prefix-p "*claude*" (buffer-name buffer))))
                  (buffer-list)))
      (test-helper-check-not "nothing was displayed"
        ask-claude-tests--displayed))))

(defun ask-claude-tests--interactive-default (region-text)
  "Initial input `ask-claude' offers when called interactively with REGION-TEXT selected.

REGION-TEXT nil means no active region."
  (let ((initial 'unset))
    (cl-letf (((symbol-function 'read-string)
               (lambda (_prompt &optional default &rest _) (setq initial default) "x")))
      (with-temp-buffer
        (insert "before " (or region-text "") " after")
        (transient-mark-mode 1)
        (when region-text
          (set-mark (+ 1 (length "before ")))
          (goto-char (+ 1 (length "before ") (length region-text)))
          (activate-mark))
        (eval (cadr (interactive-form 'ask-claude)) t)))
    initial))

(ert-deftest ask-claude-tests-region-is-the-default-prompt ()
  (dolist (text '("selected" "multi\nline" "é日本"))
    (test-helper-check (format "active region %S is offered as the default prompt" text)
      (equal (ask-claude-tests--interactive-default text) text))))

(ert-deftest ask-claude-tests-no-default-prompt-without-region ()
  (test-helper-check-not "without an active region nothing is pre-filled"
    (ask-claude-tests--interactive-default nil)))

(provide 'ask-claude-tests)
;;; ask-claude-tests.el ends here
