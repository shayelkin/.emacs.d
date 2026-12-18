;; md-preview.el -- Show the current Markdown buffer rendered. -*- lexical-binding: t -*-

;; Author: Shay Elkin <shay@elkin.io>
;; Package-Requires: ((emacs "30.1"))
;; SPDX-License-Identifier: MIT

;; This file is not part of GNU Emacs.

;;; Commentary:

;;; Code:

(require 'xwidget)

(defvar-local md-preview--preview-buffer nil
  "In a Markdown buffer: its xwidget preview buffer.")

(defvar-local md-preview--preview-file nil
  "In a Markdown buffer: temp HTML file backing its preview.")

(defun md-preview--render-command (out-file)
  "Program and arguments converting Markdown on stdin to HTML file saved as OUT-FILE."
  (list "pandoc"
        "--from=gfm"
        "--to=html5"
        "--standalone"
        "--metadata=mainfont:sans-serif"
        "--metadata=linestretch:1.4"
        (format "--metadata=pagetitle:%s preview" (buffer-name))
        "-o" out-file))

(defun md-preview--render (out-file)
  "Render the current buffer into OUT-FILE file using `md-preview--render-command'."
  (let* ((cmd (md-preview--render-command out-file)))
    (unless (zerop (apply #'call-process-region
                    nil nil (car cmd) nil nil nil (cdr cmd)))
      (error "%s failed to process the current buffer" (car cmd)))
    out-file))

;;;###autoload
(defun md-preview ()
  "Show the current Markdown buffer rendered."
  (interactive)
  (unless md-preview--preview-file
    (setq md-preview--preview-file (make-temp-file nil nil ".html")))
  (md-preview--render md-preview--preview-file)
  (if (buffer-live-p md-preview--preview-buffer)
      (progn
        (switch-to-buffer md-preview--preview-buffer)
        (xwidget-webkit-reload))
    (let ((src-buffer (current-buffer)))
      (xwidget-webkit-browse-url (url-encode-url (concat "file://" md-preview--preview-file)) t)
      (let ((preview-buffer (current-buffer)))
        (with-current-buffer src-buffer
          (setq md-preview--preview-buffer preview-buffer))))))

(provide 'md-preview)
;;; md-preview.el ends here
