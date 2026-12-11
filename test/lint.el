;;; lint.el --- Byte-compile (warnings are errors) and checkdoc user-lisp. -*- lexical-binding: t -*-

;;; Commentary:

;; Run after test-helper.el.  Exits non-zero when any file has a warning.

;;; Code:

(require 'test-helper)
(require 'bytecomp)
(require 'checkdoc)

(test-helper-require-package 'nyan-mode 'crc)
;; Libraries `my-mode-line' customizes without requiring: loading them tells the compiler
;; their variables and functions exist.
(require 'flymake)
(require 'tab-line)

(defconst lint--files
  (directory-files (expand-file-name "user-lisp" test-helper-root) t "\\`[^.].*\\.el\\'"))

(defun lint--byte-compile (file)
  "Byte-compile FILE to a temporary directory; return non-nil when it has no warnings."
  (let* ((out-dir (make-temp-file "lint-elc-" t))
         (byte-compile-error-on-warn t)
         (byte-compile-dest-file-function
          (lambda (source)
            (expand-file-name (concat (file-name-nondirectory source) "c") out-dir))))
    (unwind-protect (byte-compile-file file)
      (delete-directory out-dir t))))

(defun lint--checkdoc (file)
  "Run checkdoc on FILE; return non-nil when it reports nothing."
  (let ((warnings (get-buffer-create "*Warnings*")))
    (with-current-buffer warnings (erase-buffer))
    (checkdoc-file file)
    (with-current-buffer warnings
      (or (zerop (buffer-size))
          (progn (princ (format "checkdoc: %s\n%s\n" file (buffer-string))) nil)))))

(let ((failures (seq-remove (lambda (file)
                              (let ((compiled (lint--byte-compile file))
                                    (documented (lint--checkdoc file)))
                                (and compiled documented)))
                            lint--files)))
  (when failures
    (princ (format "lint failed for: %s\n" (mapconcat #'file-name-nondirectory failures ", ")))
    (kill-emacs 1))
  (princ (format "lint ok: %d files\n" (length lint--files))))

;;; lint.el ends here
