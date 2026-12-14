;;; my-misc-tests.el --- Tests for my-misc. -*- lexical-binding: t -*-

;; Author: Shay Elkin <shay@elkin.io>
;; SPDX-License-Identifier: MIT

;; This file is not part of GNU Emacs.

;;; Commentary:

;;; Code:

(require 'test-helper)
(require 'my-misc)

(defconst my-misc-tests--alphabet "abcdefghijklmnopqrstuvwxyz0123456789-_")

(defun my-misc-tests--name ()
  "A random file name that is unlikely to clash with an existing buffer."
  (concat "my-misc-" (test-helper-random-string 4 12 my-misc-tests--alphabet)))

(defun my-misc-tests--read (file)
  "The contents of FILE as a string."
  (with-temp-buffer
    (insert-file-contents file)
    (buffer-string)))

(defmacro my-misc-tests--with-file (spec &rest body)
  "Visit a fresh file in a temporary directory and run BODY in its buffer.

SPEC is (DIR FILE CONTENT): DIR and FILE are bound to the directory and the
visited file's path, and the file holds CONTENT."
  (declare (indent 1))
  (let ((dir (nth 0 spec)) (file (nth 1 spec)) (content (nth 2 spec)))
    `(test-helper-with-plain-dir ,dir
       (let* ((,file (expand-file-name (my-misc-tests--name) ,dir))
              (buffer (progn (write-region ,content nil ,file nil 'silent)
                             (find-file-noselect ,file))))
         (unwind-protect
             (with-current-buffer buffer ,@body)
           (when (buffer-live-p buffer)
             (with-current-buffer buffer (set-buffer-modified-p nil))
             (kill-buffer buffer)))))))

;;; rename-file-and-buffer

(ert-deftest my-misc-tests-rename-moves-the-file ()
  (test-helper-seed "my-misc-rename-file")
  (dotimes (_ 20)
    (my-misc-tests--with-file (dir file "content")
      (let ((new-name (my-misc-tests--name))
            (old-file file))
        (rename-file-and-buffer new-name)
        (test-helper-check-not "the old file no longer exists"
          (file-exists-p old-file))
        (test-helper-check "the file exists under the new name"
          (file-exists-p (expand-file-name new-name dir)))))))

(ert-deftest my-misc-tests-rename-renames-the-buffer-and-visited-file ()
  (test-helper-seed "my-misc-rename-buffer")
  (dotimes (_ 20)
    (my-misc-tests--with-file (dir file "content")
      (let ((new-name (my-misc-tests--name)))
        (rename-file-and-buffer new-name)
        (test-helper-check "the buffer has the new name"
          (equal (buffer-name) new-name))
        (test-helper-check "the buffer visits the new file"
          (equal (buffer-file-name) (expand-file-name new-name dir)))
        (test-helper-check-not "the buffer is unmodified"
          (buffer-modified-p))))))

(ert-deftest my-misc-tests-rename-preserves-content ()
  (test-helper-seed "my-misc-rename-content")
  (dotimes (_ 20)
    (let ((content (test-helper-random-string 0 50 my-misc-tests--alphabet)))
      (my-misc-tests--with-file (dir file content)
        (let ((new-name (my-misc-tests--name)))
          (rename-file-and-buffer new-name)
          (test-helper-check "the buffer text is unchanged"
            (equal (buffer-string) content))
          (test-helper-check "the file on disk holds the same text"
            (equal (my-misc-tests--read (expand-file-name new-name dir)) content)))))))

(ert-deftest my-misc-tests-rename-without-file-leaves-buffer-alone ()
  (let ((buffer (generate-new-buffer "my-misc-no-file")))
    (unwind-protect
        (with-current-buffer buffer
          (let ((name (buffer-name)))
            (rename-file-and-buffer "my-misc-other")
            (test-helper-check "a buffer without a file keeps its name"
              (equal (buffer-name) name))
            (test-helper-check-not "a buffer without a file stays without a file"
              (buffer-file-name))))
      (kill-buffer buffer))))

(ert-deftest my-misc-tests-rename-to-existing-buffer-name-changes-nothing ()
  (my-misc-tests--with-file (dir file "content")
    (let ((other (generate-new-buffer "my-misc-taken"))
          (name (buffer-name)))
      (unwind-protect
          (progn
            (rename-file-and-buffer (buffer-name other))
            (test-helper-check "the buffer keeps its name"
              (equal (buffer-name) name))
            (test-helper-check "the file is not moved"
              (file-exists-p file)))
        (kill-buffer other)))))

(ert-deftest my-misc-tests-rename-to-existing-file-asks-before-overwriting ()
  (my-misc-tests--with-file (dir file "content")
    (let ((target (my-misc-tests--name))
          (asked nil))
      (write-region "other" nil (expand-file-name target dir) nil 'silent)
      (cl-letf (((symbol-function 'yes-or-no-p) (lambda (&rest _) (setq asked t) nil))
                ((symbol-function 'y-or-n-p) (lambda (&rest _) (setq asked t) nil)))
        (ignore-errors (rename-file-and-buffer target)))
      (test-helper-check "overwriting an existing file asks for confirmation" asked)
      (test-helper-check "the existing file is untouched when declined"
        (equal (my-misc-tests--read (expand-file-name target dir)) "other")))))

(provide 'my-misc-tests)
;;; my-misc-tests.el ends here
