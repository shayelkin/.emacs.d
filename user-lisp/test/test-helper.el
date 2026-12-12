;;; test-helper.el --- Shared setup for the ERT suites. -*- lexical-binding: t -*-

;; Author: Shay Elkin <shay@elkin.io>
;; SPDX-License-Identifier: MIT

;; This file is not part of GNU Emacs.

;;; Commentary:

;; Load with: emacs -Q --batch -l user-lisp/test/test-helper.el -l <suite>
;; `-Q' skips `user-lisp' activation, so it is done here, the way init does it, for the
;; `user-lisp' directory this file lives in.
;; `early-init.el' lists "test" in `user-lisp-ignored-directories' so that init doesn't compile
;; or scan the tests; this file does the same, and puts its own directory on `load-path'.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'seq)
(require 'package)

;; `cl-letf' on a primitive only takes effect for non-native-compiled callers, and
;; redefining one would otherwise try to compile a trampoline for it.
(setq native-comp-jit-compilation nil
      native-comp-enable-subr-trampolines nil)
(when (fboundp 'native-compile-async)
  (advice-add 'native-compile-async :override #'ignore))

(defconst test-helper-dir
  (file-name-directory (or load-file-name buffer-file-name))
  "Directory of the tests, holding the isolated package and native-compilation caches.")

(defconst test-helper-user-lisp
  (file-name-as-directory (expand-file-name ".." test-helper-dir))
  "The `user-lisp' directory under test.")

;; Don't pick up natively compiled copies from the user's own `eln-cache'; they'd bypass stubs.
(setq native-comp-eln-load-path (list (expand-file-name ".eln/" test-helper-dir)))

(defconst test-helper-package-archives
  '(("gnu" . "https://elpa.gnu.org/packages/")
    ("melpa" . "https://melpa.org/packages/")))

;; Already-installed test dependencies must be on `load-path' before `prepare-user-lisp'
;; byte-compiles `user-lisp', which `require's them.
(setq package-user-dir (expand-file-name ".elpa" test-helper-dir)
      package-archives test-helper-package-archives)
(package-initialize)

(setq user-lisp-directory test-helper-user-lisp)
(add-to-list 'user-lisp-ignored-directories "test")
(prepare-user-lisp)

(add-to-list 'load-path test-helper-dir)

(unless (member test-helper-user-lisp (mapcar #'file-name-as-directory load-path))
  (error "%s is not in `load-path'" test-helper-user-lisp))

(defun test-helper-require-package (&rest packages)
  "Install PACKAGES into an isolated directory when missing, then `require' them."
  (when-let* ((missing (seq-remove #'package-installed-p packages)))
    (package-refresh-contents)
    (mapc #'package-install missing))
  (mapc #'require packages))

(defmacro test-helper-check (message form)
  "Assert FORM, reporting MESSAGE when it fails."
  (declare (indent 1))
  `(ert-info (,message) (should ,form)))

(defmacro test-helper-check-not (message form)
  "Assert FORM is nil, reporting MESSAGE when it fails."
  (declare (indent 1))
  `(ert-info (,message) (should-not ,form)))

(defun test-helper-seed (name)
  "Seed `random' from NAME, or from the TEST_SEED environment variable when it is set.

The seed is printed, so a failing property run can be reproduced with TEST_SEED=<seed>."
  (let ((seed (or (getenv "TEST_SEED") name)))
    (message "seed: %s" seed)
    (random seed)))

(defun test-helper-random-string (min max alphabet)
  "Random string of length MIN to MAX made of characters from the string ALPHABET."
  (let ((len (+ min (random (1+ (- max min))))))
    (apply #'string (cl-loop repeat len collect (aref alphabet (random (length alphabet)))))))

(defmacro test-helper-with-git-env (&rest body)
  "Run BODY with a git environment that ignores the user's own git configuration."
  (declare (indent 0))
  `(let ((process-environment
          (append (list "GIT_CONFIG_GLOBAL=/dev/null"
                        "GIT_CONFIG_SYSTEM=/dev/null"
                        "GIT_CONFIG_NOSYSTEM=1"
                        ;; A bare name unsets the variable, so a hook's repository doesn't leak in.
                        "GIT_DIR" "GIT_WORK_TREE" "GIT_INDEX_FILE" "GIT_PREFIX"
                        "GIT_COMMON_DIR" "GIT_OBJECT_DIRECTORY")
                  process-environment)))
     ,@body))

(defun test-helper-git (dir &rest args)
  "Run git with ARGS in DIR, signaling an error on failure."
  (let ((default-directory dir))
    (unless (zerop (apply #'call-process "git" nil nil nil
                          "-c" "user.name=Test" "-c" "user.email=test@example.com"
                          "-c" "commit.gpgsign=false" args))
      (error "git %S failed in %s" args dir))))

(defmacro test-helper-with-repo (spec &rest body)
  "Bind (car SPEC) to a fresh git repository and run BODY.

(cadr SPEC) is a list of (NAME . URL) remotes added in order.  The repository has one
commit and `default-directory' points at it."
  (declare (indent 1))
  (let ((dir (car spec)))
    `(test-helper-with-git-env
       (let* ((,dir (file-name-as-directory
                     (file-truename (make-temp-file "ert-repo-" t))))
              (process-environment
               (cons (concat "GIT_CEILING_DIRECTORIES="
                             (file-name-directory (directory-file-name ,dir)))
                     process-environment))
              (default-directory ,dir))
         (unwind-protect
             (progn
               (test-helper-git ,dir "init" "-q" "-b" "main")
               (dolist (remote ,(cadr spec))
                 (test-helper-git ,dir "remote" "add" (car remote) (cdr remote)))
               (test-helper-git ,dir "commit" "-q" "--allow-empty" "-m" "init")
               ,@body)
           (delete-directory ,dir t))))))

(defmacro test-helper-with-plain-dir (dir &rest body)
  "Bind DIR to a fresh directory outside any git repository and run BODY there."
  (declare (indent 1))
  `(test-helper-with-git-env
     (let* ((,dir (file-name-as-directory (file-truename (make-temp-file "ert-dir-" t))))
            (process-environment
             (cons (concat "GIT_CEILING_DIRECTORIES="
                           (file-name-directory (directory-file-name ,dir)))
                   process-environment))
            (default-directory ,dir))
       (unwind-protect (progn ,@body)
         (delete-directory ,dir t)))))

(provide 'test-helper)
;;; test-helper.el ends here
