;;; my-mode-line.el --- Mode line customizations. -*- lexical-binding: t -*-

;; Author: Shay Elkin <shay@elkin.io>
;; Package-Requires: ((emacs "30.1")
;;                    (nyan-mode "1.1.3")
;;                    (crc "1.0.0"))
;;
;; SPDX-License-Identifier: MIT

;; This file is not part of GNU Emacs.

;;; Commentary:

;; My most extenstive customization to Emacs: a more sparse mode-line, inspired by
;; `mood-line', with a `nyan-mode' scroll bar between the left and right parts.

;;; Code:

(require 'face-remap)
(require 'nyan-mode)
(require 'crc)

(setq mode-line-right-align-edge 'right-fringe
      ;; `my--mode-line-middle' puts a `%p' if needed.
      mode-line-percent-position nil
      vc-display-status 'no-backend
      ;; Remove the square brackets around the counters.
      flymake-mode-line-counter-format '(""
                                         flymake-mode-line-error-counter
                                         flymake-mode-line-warning-counter
                                         flymake-mode-line-note-counter " "))

(defvar my--flymake-empty-counters-propertized-str
  `(:propertize ("✔ ")
                help-echo "mouse-1: Check now"
                local-map ,(let ((map (make-sparse-keymap)))
                             (define-key map [mode-line down-mouse-1] 'flymake-start)
                             map)))

(defun my--flymake-mode-line ()
  "Mode line construct for Flymake information."
  (when (bound-and-true-p flymake-mode)
    (let* ((exception (format-mode-line flymake-mode-line-exception))
           (counters (format-mode-line flymake-mode-line-counters))
           ;; Extract the counters and sum them
           (counters-sum (apply #'+ (mapcar #'string-to-number (split-string counters "[^0-9]+" t)))))
      (list
       exception
       (cond ((> counters-sum 0) counters)
             ((length= exception 0) my--flymake-empty-counters-propertized-str))))))

;; The default value for mode-line-buffer-identification is ("%12b"), I want just " %b ".
(defvar my--propertized-buffer-identification
  (car (propertized-buffer-identification " %b ")))

(defface mode-line-buffer-id-modified
  '((t (:inherit (mode-line-buffer-id warning))))
  "Face used for buffer identification in the mode line, when buffer is modified."
  :group 'mode-line-faces)

(defvar my--propertized-buffer-identification-modified
  (let ((copy (copy-sequence my--propertized-buffer-identification)))
    (add-face-text-property 1 (1- (length copy)) 'mode-line-buffer-id-modified t copy)
    copy))

(defun my--mode-line-buffer-identification ()
  "Return `mode-line-buffer-identification', in `mode-line-buffer-id-modified' when modified."
  (cond
   ((local-variable-p 'mode-line-buffer-identification) mode-line-buffer-identification)
   ((buffer-modified-p) my--propertized-buffer-identification-modified)
   (t my--propertized-buffer-identification)))

(defun string-pixel-width-face (str face)
  "Return pixel width of STR when rendered with in FACE."
  (let ((copy (copy-sequence str)))
    ;; Append as base face to preserving existing face properties in `str'
    (add-face-text-property 0 (length copy) face t copy)
    (string-pixel-width copy)))

(defconst my--nyan-char-width-px 8)

(defvar-local nyan-cache nil
  "A cons cell with (nyan-bar-length (point)) as car, and a matching nyan bar as cdr.")

(defvar my--mode-line-format-left)
(defvar my--mode-line-format-right)

(defun my--mode-line-middle ()
  "Mode line construct between the left and right parts: a `nyan-mode' bar, or the percentage."
  (let* ((left-str (format-mode-line my--mode-line-format-left))
         (left-px  (string-pixel-width-face left-str 'mode-line))
         (right-str (format-mode-line my--mode-line-format-right))
         (right-px  (string-pixel-width-face right-str 'mode-line))
         (space-px (- (window-pixel-width) left-px right-px))
         (nyan-bar-length (1- (/ space-px my--nyan-char-width-px)))
         (draw-nyan (and (display-graphic-p) (> nyan-bar-length 3))))
    (list ""
          (if (not draw-nyan) '(-3 "%p")
            (let ((cache-args (cons nyan-bar-length (point))))
              (when (not (equal cache-args (car nyan-cache)))
                ;; At a glance `nyan-create' looks far from optimal, but benchmarking
                ;; different concatanation strategies and caching create-image doesn't
                ;; show much difference.
                (setq nyan-cache (cons cache-args (nyan-create)))))
            (cdr nyan-cache))
          (propertize " " 'display `(space :align-to (- right-fringe (,right-px)))))))

(defvar my--mode-line-format-left
  '(("" mode-line-mule-info mode-line-client mode-line-modified
     mode-line-remote mode-line-window-dedicated)
    (:eval (my--mode-line-buffer-identification))
    (vc-mode vc-mode) "\t"
    mode-line-position))

(defvar my--mode-line-format-right
  `((:eval (when indent-tabs-mode #("TAB " 0 3 (face warning))))
    mode-line-misc-info
    (:propertize ("" mode-name)
                 help-echo "mouse-1: Display major mode menu\n\
mouse-2: Show help for major mode\n\
mouse-3: Toggle minor modes"
                 mouse-face mode-line-highlight
                 local-map ,mode-line-major-mode-keymap)
    " "
    (:eval (my--flymake-mode-line))
    mode-line-process))

(defcustom mode-line-repo-background-colors
  '("#451111" "#165a38" "#310c31" "#2b4511" "#16165a" "#311f0c"
    "#114545" "#5a1638" "#0c310c" "#2b1145" "#5a5a16" "#0c1f31")
  "Mode-line background colors used to differentiate a buffer source.

The color is picked by the local git repository a buffer belongs to.  Buffers outside any git
repository, or with no colors set, keep the theme's mode-line color."
  :type '(repeat color)
  :group 'mode-line-faces)

(defcustom mode-line-repo-foreground-color "#fff"
  "Mode-line foreground color used along with `mode-line-repo-background-colors'."
  :type 'color
  :group 'mode-line-faces)

(defvar-local git-repo-id 'unset
  "A unique ID per local git repository, nil when the buffer isn't in one.
Holds `unset' until looked up for the buffer.")

(defvar my--git-repo-id-cache (make-hash-table :test 'equal)
  "Maps a `default-directory' to its repository ID, or to nil when it has none.")

(defvar-local mode-line-background-remap-cookie nil
  "Face-remap cookie for this buffer's mode-line, so re-applying doesn't stack.")

(defun set-buffer-mode-line-background (color)
  "Set this buffer's mode-line background to COLOR, or reset it when COLOR is nil."
  (when mode-line-background-remap-cookie
    (face-remap-remove-relative mode-line-background-remap-cookie)
    (setq mode-line-background-remap-cookie nil))
  (when color
    (setq mode-line-background-remap-cookie
          (face-remap-add-relative 'mode-line-active
                                   :foreground mode-line-repo-foreground-color
                                   :background color))))

(defun my--git-common-dir ()
  "Return the absolute path of this buffer's git common dir, or nil if there is none."
  (with-temp-buffer
    (when (eq 0 (process-file "git" nil '(t nil) nil
                              "rev-parse" "--path-format=absolute" "--git-common-dir"))
      (car (split-string (buffer-string) "\n" t)))))

(defun my--apply-mode-line-repo-background ()
  "Set a unique color for the mode-line, based on the git repository it belongs to."
  (when (eq git-repo-id 'unset)
    (setq git-repo-id
          (let ((cached (gethash default-directory my--git-repo-id-cache 'unset)))
            (if (not (eq cached 'unset)) cached
              (puthash default-directory
                       (when-let* ((common-dir (my--git-common-dir)))
                         (file-name-nondirectory (string-remove-suffix "/.git" common-dir)))
                       my--git-repo-id-cache)))))
  (set-buffer-mode-line-background
   (when (and git-repo-id mode-line-repo-background-colors)
     (nth (% (crc-32 git-repo-id) (length mode-line-repo-background-colors))
          mode-line-repo-background-colors))))

(add-hook 'after-change-major-mode-hook #'my--apply-mode-line-repo-background)

(setq-default mode-line-format
              `(,@my--mode-line-format-left
                (:eval (my--mode-line-middle))
                ,@my--mode-line-format-right))

;;; `tab-line-mode' isn't strictly part of the mode-line, but we can think of both as
;;; the "chrome".

(defcustom tab-line-tab-min-width-px 24
  "Minimum width of a tab-line tab in pixels."
  :type 'integer
  :group 'tab-line)

(defun my--tab-line-padding (pixels)
  "Return a string that renders as PIXELS of blank space."
  (propertize " " 'display `(space :width (,pixels))))

(defun my--tab-line-separator-px ()
  "Pixel width of one tab-line separator."
  (string-pixel-width-face (or tab-line-separator " ") 'tab-line))

(define-advice tab-line-auto-hscroll (:around (fn strings hscroll) fit-whole-window)
  "Show scroll arrows only when STRINGS overflow the whole window, margins included.
The function `tab-line-auto-hscroll' measures against the text area alone, which excludes
margins and fringes, although the tab line is drawn across all of them."
  (let ((result (funcall fn strings hscroll)))
    (if (and (car result)
             (<= (+ (my--tab-line-separator-px)
                    (apply #'+ (mapcar (lambda (str) (string-pixel-width-face str 'tab-line))
                                       strings)))
                 (window-pixel-width)))
        (list nil nil)
      result)))

(defun my--tab-line-tab-name-buffer (buffer &rest buffers)
  "Tab name for BUFFER, centered in a width that fills the window evenly.

Widths are measured and padded in pixels, so this works with variable-pitch faces.
BUFFERS are passed on to `tab-line-tab-name-truncated-buffer'."
  (let* ((name (tab-line-tab-name-truncated-buffer buffer buffers))
         (window (selected-window))
         (face (if (eq buffer (window-buffer window)) 'tab-line-tab-current 'tab-line-tab-inactive))
         (tabs-count (max 1 (length (with-current-buffer buffer (tab-line-tabs-window-buffers)))))
         (separators-px (* (1+ tabs-count) (my--tab-line-separator-px)))
         (target-px (max tab-line-tab-min-width-px (/ (- (window-pixel-width window) separators-px) tabs-count)))
         (padding-px (- target-px (string-pixel-width-face name face))))
    (if (<= padding-px 0)
        name
      (let ((left-px (/ padding-px 2)))
        (concat (my--tab-line-padding left-px)
                name
                (my--tab-line-padding (- padding-px left-px)))))))

(add-hook 'window-configuration-change-hook
          (lambda () (dolist (window (window-list))
            (set-window-parameter window 'tab-line-cache nil))))

(setq tab-line-tab-name-truncated-max 35
      tab-line-new-button-show nil
      tab-line-close-button-show nil
      tab-line-tab-name-function #'my--tab-line-tab-name-buffer)

(global-tab-line-mode)

(deftheme my-mode-line "Face settings for the mode-line and tab-line.")

(custom-theme-set-faces
 'my-mode-line
 '(mode-line ((t (:inherit variable-pitch :height 1.2))))
 '(mode-line-active ((t (:inherit variable-pitch :height 1.2))))
 '(mode-line-inactive ((t (:inherit variable-pitch :height 1.2))))
 '(tab-line ((t (:background "grey85" :foreground "black" :height 140 :inherit variable-pitch))))
 '(tab-line-tab ((t :box (:line-width (1 . -1) :color nil :style released-button) :inherit tab-line)))
 '(tab-line-tab-current ((t (:height 140 :inherit (mode-line-active tab-line-tab)))))
 '(tab-line-tab-modified ((t)))
 '(tab-line-tab-special ((t)))
 '(tab-line-highlight ((t))))

(provide 'my-mode-line)
;;; my-mode-line.el ends here
