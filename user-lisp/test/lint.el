;;; lint.el --- Byte-compile (warnings are errors) and checkdoc user-lisp. -*- lexical-binding: t -*-

;; Author: Shay Elkin <shay@elkin.io>
;; SPDX-License-Identifier: MIT

;; This file is not part of GNU Emacs.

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

(defconst lint--user-lisp-files
  (directory-files test-helper-user-lisp t "\\`[^.].*\\.el\\'"))

(defconst lint--init-directory (file-name-directory (directory-file-name test-helper-user-lisp)))

(defconst lint--early-init (expand-file-name "early-init.el" lint--init-directory))

;; init.el is byte-compiled by the smoke test, which has every package it uses installed.
(defconst lint--init (expand-file-name "init.el" lint--init-directory))

(defconst lint--files (append lint--user-lisp-files (list lint--early-init lint--init))
  "Files checked by checkdoc.")

(defconst lint--compiled-files (append lint--user-lisp-files (list lint--early-init))
  "Files byte-compiled with warnings as errors.")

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
                              (let ((compiled (or (not (member file lint--compiled-files)) (lint--byte-compile file)))
                                    (documented (lint--checkdoc file)))
                                (and compiled documented)))
                            lint--files)))
  (when failures
    (princ (format "lint failed for: %s\n" (mapconcat #'file-name-nondirectory failures ", ")))
    (kill-emacs 1))
  (princ (format "lint ok: %d files\n" (length lint--files))))

;;; lint.el ends here
