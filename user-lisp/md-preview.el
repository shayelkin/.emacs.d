;; md-preview.el -- Show the current Markdown buffer rendered. -*- lexical-binding: t -*-

;; Author: Shay Elkin <shay@elkin.io>
;; Package-Requires: ((emacs "30.1") (dash "2.18.0"))
;; SPDX-License-Identifier: MIT

;; This file is not part of GNU Emacs.

;;; Commentary:

;; Use pandoc to render Markdown to HTML, and show the result in Emacs xwidget-webkit frame.

;;; Code:

(require 'xwidget)
(require 'dash)

(defvar-local md-preview--preview-buffer nil
  "In a Markdown buffer: its xwidget preview buffer.")

(defvar-local md-preview--preview-file nil
  "In a Markdown buffer: the temporary HTML file backing its preview.")

(defcustom md-preview-metadata '()
  "Metadata variables to pass to pandoc.

See https://pandoc.org/MANUAL.html#variables-for-html."
  :group 'md-preview
  :type '(alist :key-type string :value-type string))

(defun md-preview--render-command (out-file)
  "Program and arguments converting Markdown on stdin to HTML file saved as OUT-FILE."
  (append (list "pandoc"
                "--from=gfm"
                "--to=html5"
                "--standalone"
                (format "--metadata=pagetitle:%s preview" (buffer-name))
                "-o" out-file)
          (--map (format "--metadata=%s:%s" (car it) (cdr it)) md-preview-metadata)))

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
