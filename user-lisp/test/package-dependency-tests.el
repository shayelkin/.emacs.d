;;; package-dependency-tests.el --- Tests for package-dependency. -*- lexical-binding: t -*-

;; Author: Shay Elkin <shay@elkin.io>
;; SPDX-License-Identifier: MIT

;; This file is not part of GNU Emacs.

;;; Commentary:

;;; Code:

(require 'test-helper)
(require 'package-dependency)

(defun package-dependency-tests--alist (spec)
  "Build a `package-alist' from SPEC, a list of (NAME DEP...) entries.

Like the real one, each entry lists the newest version first.  An older version of every
package requires `ancient', which no current version does."
  (mapcar (lambda (entry)
            (list (car entry)
                  (package-desc-create :name (car entry)
                                       :version '(2)
                                       :reqs (mapcar (lambda (dep) (list dep '(1)))
                                                     (cdr entry)))
                  (package-desc-create :name (car entry)
                                       :version '(1)
                                       :reqs '((ancient (1))))))
          spec))

(defun package-dependency-tests--random-spec ()
  "Random acyclic package SPEC, with some deps on packages that aren't installed."
  (let* ((count (1+ (random 8)))
         (names (cl-loop for i below count collect (intern (format "pkg%d" i))))
         (outside '(seq cl-lib emacs)))
    (cl-loop for name in names
             for i from 0
             collect (cons name
                           (delete-dups
                            (cl-loop repeat (random 4)
                                     for dep = (if (and (> i 0) (< (random 3) 2))
                                                   (nth (random i) names)
                                                 (nth (random (length outside)) outside))
                                     collect dep))))))

(defun package-dependency-tests--deps (dag name)
  "Dependencies of NAME in DAG."
  (cadr (assq name dag)))

(defun package-dependency-tests--acyclic-p (dag)
  "Non-nil when DAG, in the shape returned by `package-dependency-dag', has no cycle."
  (let ((remaining (mapcar #'car dag))
        (progress t))
    (while (and remaining progress)
      (let ((ready (seq-filter
                    (lambda (name)
                      (seq-every-p (lambda (dep) (not (memq dep remaining)))
                                   (package-dependency-tests--deps dag name)))
                    remaining)))
        (setq progress ready
              remaining (seq-difference remaining ready))))
    (null remaining)))

(ert-deftest package-dependency-tests-every-installed-package-is-a-node ()
  (test-helper-seed "package-dependency-installed")
  (dotimes (_ 50)
    (let* ((spec (package-dependency-tests--random-spec))
           (package-alist (package-dependency-tests--alist spec))
           (dag (package-dependency-dag)))
      (dolist (entry spec)
        (test-helper-check (format "installed package %s is a key of the DAG in %S" (car entry) spec)
          (assq (car entry) dag))))))

(ert-deftest package-dependency-tests-installed-deps-are-preserved ()
  (test-helper-seed "package-dependency-deps")
  (dotimes (_ 50)
    (let* ((spec (package-dependency-tests--random-spec))
           (package-alist (package-dependency-tests--alist spec))
           (dag (package-dependency-dag)))
      (dolist (entry spec)
        (test-helper-check (format "deps of %s are exactly its requirements in %S" (car entry) spec)
          (equal (sort (copy-sequence (package-dependency-tests--deps dag (car entry)))
                       #'string<)
                 (sort (copy-sequence (cdr entry)) #'string<)))))))

(ert-deftest package-dependency-tests-every-dependency-is-a-node ()
  (test-helper-seed "package-dependency-closed")
  (dotimes (_ 50)
    (let* ((spec (package-dependency-tests--random-spec))
           (package-alist (package-dependency-tests--alist spec))
           (dag (package-dependency-dag)))
      (dolist (entry dag)
        (dolist (dep (package-dependency-tests--deps dag (car entry)))
          (test-helper-check (format "dependency %s of %s is a key of the DAG in %S"
                                     dep (car entry) spec)
            (assq dep dag)))))))

(ert-deftest package-dependency-tests-emacs-is-a-root ()
  (test-helper-seed "package-dependency-root")
  (dotimes (_ 20)
    (let* ((package-alist (package-dependency-tests--alist (package-dependency-tests--random-spec)))
           (dag (package-dependency-dag)))
      (test-helper-check "`emacs' is a node"
        (assq 'emacs dag))
      (test-helper-check-not "`emacs' depends on nothing"
        (package-dependency-tests--deps dag 'emacs)))))

(ert-deftest package-dependency-tests-nodes-are-unique ()
  (test-helper-seed "package-dependency-unique")
  (dotimes (_ 50)
    (let* ((spec (package-dependency-tests--random-spec))
           (package-alist (package-dependency-tests--alist spec))
           (names (mapcar #'car (package-dependency-dag))))
      (test-helper-check (format "no node is listed twice for %S" spec)
        (= (length names) (length (delete-dups (copy-sequence names))))))))

(ert-deftest package-dependency-tests-result-is-acyclic ()
  (test-helper-seed "package-dependency-acyclic")
  (dotimes (_ 50)
    (let* ((spec (package-dependency-tests--random-spec))
           (package-alist (package-dependency-tests--alist spec)))
      (test-helper-check (format "DAG for %S can be topologically ordered" spec)
        (package-dependency-tests--acyclic-p (package-dependency-dag))))))

(ert-deftest package-dependency-tests-empty-install-is-just-emacs ()
  (let ((package-alist nil))
    (test-helper-check "with nothing installed only the `emacs' node exists"
      (equal (package-dependency-dag) '((emacs))))))

(ert-deftest package-dependency-tests-cycle-detector-detects-cycles ()
  (dolist (cycle '(((a (a))) ((a (b)) (b (a))) ((a (b)) (b (c)) (c (a)))))
    (test-helper-check (format "the helper rejects the cycle %S, so the acyclic test can fail" cycle)
      (not (package-dependency-tests--acyclic-p cycle))))
  (test-helper-check "the helper accepts a diamond"
    (package-dependency-tests--acyclic-p '((a (b c)) (b (d)) (c (d)) (d)))))

(ert-deftest package-dependency-tests-newest-version-decides-dependencies ()
  (test-helper-seed "package-dependency-newest")
  (dotimes (_ 30)
    (let* ((spec (package-dependency-tests--random-spec))
           (package-alist (package-dependency-tests--alist spec))
           (dag (package-dependency-dag)))
      (test-helper-check (format "requirements of older versions don't leak in for %S" spec)
        (not (assq 'ancient dag))))))

(ert-deftest package-dependency-tests-built-in-nodes-depend-on-emacs-only ()
  (test-helper-seed "package-dependency-builtin")
  (dotimes (_ 50)
    (let* ((spec (package-dependency-tests--random-spec))
           (package-alist (package-dependency-tests--alist spec))
           (installed (mapcar #'car spec)))
      (dolist (entry (package-dependency-dag))
        (unless (or (memq (car entry) installed) (eq (car entry) 'emacs))
          (test-helper-check (format "built-in %s only depends on `emacs' (spec %S)" (car entry) spec)
            (equal (cadr entry) '(emacs))))))))

(ert-deftest package-dependency-tests-cycles-terminate-and-are-preserved ()
  (dolist (spec '(((a a)) ((a b) (b a)) ((a b) (b c) (c a)) ((a b b) (b))))
    (let* ((package-alist (package-dependency-tests--alist spec))
           (dag (package-dependency-dag)))
      (dolist (entry spec)
        (test-helper-check (format "%s keeps its requirements in %S" (car entry) spec)
          (equal (delete-dups (copy-sequence (package-dependency-tests--deps dag (car entry))))
                 (delete-dups (copy-sequence (cdr entry))))))
      (test-helper-check (format "nodes stay unique for %S" spec)
        (= (length dag) (length (delete-dups (mapcar #'car dag))))))))

(ert-deftest package-dependency-tests-installed-package-named-like-a-built-in-keeps-its-own-deps ()
  (let* ((package-alist (package-dependency-tests--alist '((seq cl-lib) (cl-lib))))
         (dag (package-dependency-dag)))
    (test-helper-check "an installed package that shadows a built-in one uses its own requirements"
      (equal (package-dependency-tests--deps dag 'seq) '(cl-lib)))))

(provide 'package-dependency-tests)
;;; package-dependency-tests.el ends here
