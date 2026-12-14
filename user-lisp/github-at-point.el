;;; github-at-point.el --- Get a GitHub link for the point. -*- lexical-binding: t -*-

;; Author: Shay Elkin <shay@elkin.io>
;; Package-Requires: ((emacs "30.1") (dash "2.20.0"))
;; SPDX-License-Identifier: MIT

;; This file is not part of GNU Emacs.

;;; Commentary:

;;; Code:

(require 'browse-url)
(require 'url-util)
(require 'dash)

(defconst github-at-point--remote-regexp
  (concat "\\`\\(?:"
          "\\(?:ssh\\|git\\|https?\\)://\\(?:[^/@]+@\\)?github\\.com\\(?::[0-9]+\\)?/"
          "\\|\\(?:[^/@:]+@\\)?github\\.com:"
          "\\)\\([-A-Za-z0-9_.]+/[-A-Za-z0-9_.]+?\\)\\(?:\\.git\\)?/?\\'")
  "Matches a git remote hosted on GitHub; group 1 is OWNER/REPOSITORY.")

(defun github-at-point--git (&rest args)
  "Run git with ARGS and return its output as a list of lines, or nil on failure."
  (with-temp-buffer
    (when (eq 0 (condition-case nil
                    (apply #'process-file "git" nil '(t nil) nil args)
                  (file-error nil)))
      (split-string (buffer-string) "\n" t))))

(defun github-at-point--base-url (remote)
  "Return the https URL of the GitHub repository REMOTE points to, or nil if it isn't one."
  (when (string-match github-at-point--remote-regexp remote)
    (concat "https://github.com/" (match-string 1 remote))))

(defun github-at-point--remote-url ()
  "Return a URL for the current buffer's git remotes that are hosted on GitHub.

If there are multiple GitHub hosted remotes, returns the first one."
  (->> (github-at-point--git "config" "--get-regexp" "^remote\\..*\\.url$")
    (--map (substring it (1+ (string-match " " it))))
    (-first #'github-at-point--base-url)))

;;;###autoload
(defun github-at-point ()
  "Generate a GitHub link for current file position and copy it into the clipboard."
  (interactive)
  (if-let* ((filename (buffer-file-name))
            (default-directory (file-name-directory filename))
            (remote (github-at-point--remote-url))
            (base-url (github-at-point--base-url remote))
            (toplevel (car (github-at-point--git "rev-parse" "--show-toplevel")))
            (relative-path (file-relative-name (file-truename filename) toplevel))
            (rev (car (github-at-point--git "rev-parse" "HEAD")))
            (url (format "%s/blob/%s/%s#L%d"
                         base-url
                         rev
                         (mapconcat #'url-hexify-string (split-string relative-path "/") "/")
                         (line-number-at-pos nil t))))
      (progn
        (when (called-interactively-p 'interactive)
          (browse-url url))
        url)
    (when (called-interactively-p 'interactive)
      (message "Can't find a GitHub hosted remote for the current buffer"))))

(provide 'github-at-point)
;;; github-at-point.el ends here
