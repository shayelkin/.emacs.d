;;; my-misc.el --- Miscellaneous personal commands. -*- lexical-binding: t -*-

;; Author: Shay Elkin <shay@elkin.io>
;; Package-Requires: ((emacs "30.1"))
;; SPDX-License-Identifier: MIT

;; This file is not part of GNU Emacs.

;;; Commentary:

;;; Code:

;;;###autoload
(defun indent-whole-buffer ()
  "Re-indent the whole buffer."
  (interactive)
  (save-excursion
    (indent-region (point-min) (point-max))))

;;;###autoload
(defun rename-file-and-buffer (new-name)
  "Rename both the current buffer and the file it's visiting to NEW-NAME."
  (interactive "sNew name: ")
  (let ((name (buffer-name))
        (filename (buffer-file-name)))
    (cond
     ((not filename)
      (message "Buffer '%s' is not visiting a file!" name))
     ((get-buffer new-name)
      (message "A buffer named '%s' already exists!" new-name))
     (t
      (rename-file name new-name 1)
      (rename-buffer new-name)
      (set-visited-file-name new-name)
      (set-buffer-modified-p nil)))))

(provide 'my-misc)
;;; my-misc.el ends here
