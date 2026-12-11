;;; ask-claude-tests.el --- Tests for ask-claude. -*- lexical-binding: t -*-

;;; Commentary:

;; The real `claude' CLI is never run: `make-process' is redirected to a local shell command,
;; so only the command line `ask-claude' builds and its buffer/sentinel handling are covered.

;;; Code:

(require 'test-helper)
(require 'ask-claude)

(defvar ask-claude-tests--commands nil
  "Command lines `ask-claude' asked `make-process' to run, most recent first.")

(defun ask-claude-tests--run (prompt shell-script)
  "Run `ask-claude' on PROMPT with SHELL-SCRIPT standing in for the CLI.

Returns the result buffer's contents once the process has finished."
  (let* ((original (symbol-function 'make-process))
         (process nil))
    (setq ask-claude-tests--commands nil)
    (cl-letf (((symbol-function 'make-process)
               (lambda (&rest args)
                 (push (plist-get args :command) ask-claude-tests--commands)
                 (setq process (apply original
                                      (plist-put (copy-sequence args) :command
                                                 (list "sh" "-c" shell-script))))))
              ((symbol-function 'display-buffer) #'ignore))
      (ask-claude prompt))
    (with-timeout (10 (error "claude stand-in did not finish"))
      (while (not (with-current-buffer (process-buffer process)
                    (string-match-p "\\[claude [^]]*\\]\\'" (buffer-string))))
        (accept-process-output nil 0.05)))
    (with-current-buffer (process-buffer process)
      (prog1 (list (buffer-string) mode-line-process buffer-read-only)
        (kill-buffer)))))

(ert-deftest ask-claude-tests-command-line-has-model-and-prompt-last ()
  (test-helper-seed "ask-claude-command")
  (dotimes (_ 8)
    (let* ((prompt (test-helper-random-string 1 30 "ab -\"'$`\\\n{}*é"))
           (ask-claude-model "opus"))
      (ask-claude-tests--run prompt "cat >/dev/null")
      (test-helper-check (format "command for prompt %S passes it as one final argument" prompt)
        (equal (car ask-claude-tests--commands)
               (list "claude" "--print" "--model" "opus" prompt))))))

(ert-deftest ask-claude-tests-no-model-flag-when-model-is-nil ()
  (let ((ask-claude-model nil))
    (ask-claude-tests--run "hi" "cat >/dev/null")
    (test-helper-check "with a nil model the CLI default is used, so no --model flag"
      (equal (car ask-claude-tests--commands) '("claude" "--print" "hi")))))

(ert-deftest ask-claude-tests-buffer-shows-prompt-output-and-status ()
  (let* ((result (ask-claude-tests--run "what?" "cat >/dev/null; printf answer"))
         (text (nth 0 result)))
    (test-helper-check "buffer starts with the quoted prompt"
      (string-prefix-p "> what?\n\n" text))
    (test-helper-check "process output is in the buffer"
      (string-match-p "answer" text))
    (test-helper-check "exit status is appended by the sentinel"
      (string-match-p "\\[claude finished\\]\\'" text))))

(ert-deftest ask-claude-tests-running-indicator-cleared-on-exit ()
  (let ((result (ask-claude-tests--run "q" "cat >/dev/null")))
    (test-helper-check-not "the mode-line `running' indicator is gone once the process exits"
      (nth 1 result))))

(ert-deftest ask-claude-tests-result-buffer-is-read-only ()
  (let ((result (ask-claude-tests--run "q" "cat >/dev/null")))
    (test-helper-check "the result buffer can't be edited by accident"
      (nth 2 result))))

(ert-deftest ask-claude-tests-failure-status-is-reported ()
  (let ((result (ask-claude-tests--run "q" "cat >/dev/null; exit 3")))
    (test-helper-check "a non-zero exit is reflected in the trailer"
      (string-match-p "\\[claude exited abnormally with code 3\\]\\'" (nth 0 result)))))

(ert-deftest ask-claude-tests-stdin-is-closed ()
  (let ((result (ask-claude-tests--run "q" "cat; printf done")))
    (test-helper-check "the process sees EOF on stdin, so it can't hang waiting for input"
      (string-match-p "done" (nth 0 result)))))

(provide 'ask-claude-tests)
;;; ask-claude-tests.el ends here
