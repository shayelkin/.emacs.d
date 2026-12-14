;;; package-dependency.el --- Build a DAG of installed Packages. -*- lexical-binding: t -*-

;; Author: Shay Elkin <shay@elkin.io>
;; Package-Requires: ((emacs "30.1") (dash "2.20.0"))
;; SPDX-License-Identifier: MIT

;; This file is not part of GNU Emacs.

;;; Commentary:

;;; Code:

(require 'dash)

;;;###autoload
(defun package-dependency-dag ()
  "Builds a complete dependency DAG for all installed packages.
Returns an alist where each entry is (package . (list-of-dependencies))."
  (let* ((dag (cons '(emacs)
                    (->> package-alist
                      (--map (cons (car it) (list  (mapcar #'car (package-desc-reqs (cadr it)))))))))
         (missing (-difference (-distinct (-mapcat #'cadr dag)) (-map #'car dag))))
    (append dag
            ;; Make sure every package, including built-in ones is listed, so we could use `tsort'
            (--map (list it '(emacs)) missing))))

(provide 'package-dependency)
;;; package-dependency.el ends here
