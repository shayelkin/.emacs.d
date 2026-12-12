;;; my-mode-line-tests.el --- Tests for my-mode-line. -*- lexical-binding: t -*-

;; Author: Shay Elkin <shay@elkin.io>
;; SPDX-License-Identifier: MIT

;; This file is not part of GNU Emacs.

;;; Commentary:

;; In batch Emacs `string-pixel-width' measures in columns, so one character is one pixel (two
;; for wide ones), and `format-mode-line' renders nothing.  Tests that need either say what is
;; stubbed.  What a GUI frame would render (real faces' widths, the nyan image, fringes) can't
;; be checked here.
;;
;; `my-mode-line' changes global state when loaded, which is fine for a throwaway process.

;;; Code:

(require 'test-helper)
(test-helper-require-package 'nyan-mode 'crc)
(require 'flymake)
(require 'tab-line)
(require 'my-mode-line)

(defconst my-mode-line-tests--chars "abcdefghijklmnopqrstuvwxyz ")

;;; string-pixel-width-face

(ert-deftest my-mode-line-tests-pixel-width-face-does-not-mutate-its-argument ()
  (test-helper-seed "my-mode-line-pixel-mutate")
  (dotimes (_ 20)
    (let* ((str (propertize (test-helper-random-string 1 10 my-mode-line-tests--chars)
                            'face 'italic))
           (before (copy-sequence str)))
      (string-pixel-width-face str 'bold)
      (test-helper-check "the string and its properties are unchanged"
        (equal-including-properties str before)))))

(ert-deftest my-mode-line-tests-pixel-width-face-measures-with-the-face-as-base ()
  (let ((measured nil))
    (cl-letf (((symbol-function 'string-pixel-width)
               (lambda (str &rest _) (setq measured str) 0)))
      (string-pixel-width-face (propertize "ab" 'face 'italic) 'bold))
    (test-helper-check "the face is added to every character"
      (cl-every (lambda (i) (memq 'bold (ensure-list (get-text-property i 'face measured))))
                (number-sequence 0 1)))
    (test-helper-check "the string's own face stays and takes precedence over the base face"
      (equal (get-text-property 0 'face measured) '(italic bold)))))

(ert-deftest my-mode-line-tests-pixel-width-face-of-empty-string-is-zero ()
  (test-helper-check "an empty string has no width"
    (= 0 (string-pixel-width-face "" 'mode-line))))

;;; Flymake

(defun my-mode-line-tests--flymake (exception counters)
  "Mode line construct with flymake on, EXCEPTION and COUNTERS as given.

Batch `format-mode-line' renders nothing, so it is replaced by one that passes strings through."
  (let ((flymake-mode t)
        (flymake-mode-line-exception exception)
        (flymake-mode-line-counters counters))
    (cl-letf (((symbol-function 'format-mode-line)
               (lambda (format &rest _) (if (stringp format) format ""))))
      (my--flymake-mode-line))))

(ert-deftest my-mode-line-tests-flymake-is-nil-when-mode-is-off ()
  (let ((flymake-mode nil))
    (test-helper-check-not "nothing is shown without flymake"
      (my--flymake-mode-line))))

(ert-deftest my-mode-line-tests-flymake-shows-counters-when-there-are-diagnostics ()
  (test-helper-seed "my-mode-line-flymake-counters")
  (dotimes (_ 30)
    (let* ((errors (random 5))
           (warnings (random 5))
           (notes (1+ (random 5)))
           (counters (format "%d %d %d " errors warnings notes))
           (result (my-mode-line-tests--flymake "" counters)))
      (test-helper-check (format "counters %S are displayed as they are" counters)
        (equal (cadr result) counters)))))

(ert-deftest my-mode-line-tests-flymake-counts-digits-in-odd-counter-text ()
  (dolist (case '(("E1" . t) ("1e3" . t) ("-1" . t) ("W 00001 " . t) ("99999999999999999999" . t)
                  ("E0 W0 N0" . nil) ("none" . nil) ("" . nil) ("   " . nil) ("-0" . nil)))
    (let ((result (my-mode-line-tests--flymake "" (car case))))
      (test-helper-check (format "counters %S %s" (car case)
                                 (if (cdr case) "are shown" "mean all clear"))
        (eq (equal (cadr result) (car case)) (cdr case))))))

(ert-deftest my-mode-line-tests-flymake-shows-checkmark-when-clean ()
  (dolist (counters '("" "   " "0 0 0 "))
    (let ((result (my-mode-line-tests--flymake "" counters)))
      (test-helper-check (format "counters %S mean no diagnostics, so a checkmark is shown" counters)
        (eq (cadr result) my--flymake-empty-counters-propertized-str)))))

(ert-deftest my-mode-line-tests-flymake-exception-replaces-checkmark ()
  (let ((result (my-mode-line-tests--flymake " ![err]" "")))
    (test-helper-check "an exception is shown"
      (equal (car result) " ![err]"))
    (test-helper-check-not "with an exception the all-clear checkmark would be misleading"
      (cadr result))))

(ert-deftest my-mode-line-tests-flymake-exception-and-counters-are-both-shown ()
  (let ((result (my-mode-line-tests--flymake " ![err]" "2 0 0 ")))
    (test-helper-check "the exception is shown"
      (equal (car result) " ![err]"))
    (test-helper-check "so are the counters"
      (equal (cadr result) "2 0 0 "))))

;;; Buffer identification

(ert-deftest my-mode-line-tests-buffer-identification-follows-modified-state ()
  (with-temp-buffer
    (set-buffer-modified-p nil)
    (test-helper-check "an unmodified buffer uses the plain identification"
      (eq (my--mode-line-buffer-identification) my--propertized-buffer-identification))
    (insert "x")
    (test-helper-check "a modified buffer uses the modified identification"
      (eq (my--mode-line-buffer-identification) my--propertized-buffer-identification-modified))))

(ert-deftest my-mode-line-tests-buffer-identification-respects-buffer-local-value ()
  (with-temp-buffer
    (setq-local mode-line-buffer-identification "custom")
    (insert "x")
    (test-helper-check "a major mode's own identification wins even when modified"
      (equal (my--mode-line-buffer-identification) "custom"))))

(ert-deftest my-mode-line-tests-modified-identification-faces ()
  (let* ((plain my--propertized-buffer-identification)
         (modified my--propertized-buffer-identification-modified)
         (last (1- (length plain))))
    (test-helper-check "the modified copy has the same text"
      (equal (substring-no-properties plain) (substring-no-properties modified)))
    (dolist (position (list 0 last))
      (test-helper-check (format "padding character %d keeps exactly the original face" position)
        (equal (get-text-property position 'face modified) (get-text-property position 'face plain))))
    (dolist (position (number-sequence 1 (1- last)))
      (let ((original (ensure-list (get-text-property position 'face plain)))
            (faces (ensure-list (get-text-property position 'face modified))))
        (test-helper-check (format "character %d adds the modified face" position)
          (memq 'mode-line-buffer-id-modified faces))
        (test-helper-check (format "character %d keeps its original faces first, so they win" position)
          (equal (seq-take faces (length original)) original))))))

(ert-deftest my-mode-line-tests-modified-face-is-not-shared-with-the-plain-string ()
  (test-helper-check "building the modified string left the plain one without the modified face"
    (not (memq 'mode-line-buffer-id-modified
               (ensure-list (get-text-property 1 'face my--propertized-buffer-identification))))))

;;; Tab line

(ert-deftest my-mode-line-tests-tab-line-padding-is-a-single-space-of-given-width ()
  (test-helper-seed "my-mode-line-padding")
  (dotimes (_ 30)
    (let* ((pixels (random 200))
           (padding (my--tab-line-padding pixels)))
      (test-helper-check "padding is one character"
        (= (length padding) 1))
      (test-helper-check (format "padding displays as %d pixels of space" pixels)
        (equal (get-text-property 0 'display padding) `(space :width (,pixels)))))))

(ert-deftest my-mode-line-tests-tab-line-separator-width-matches-separator ()
  (dolist (separator '(nil " " "|" "  " "日"))
    (let ((tab-line-separator separator))
      (test-helper-check (format "separator %S is measured as its own width (default: one space)" separator)
        (= (my--tab-line-separator-px) (string-width (or separator " ")))))))

(defun my-mode-line-tests--padding-px (str position)
  "Width in pixels of the padding space at POSITION in STR."
  (car (nth 2 (get-text-property position 'display str))))

(defun my-mode-line-tests--tab (name tabs-count window-px &optional current)
  "Tab string for a buffer called NAME among TABS-COUNT tabs in a window WINDOW-PX wide.

Returns (BUFFER-NAME . TAB), where BUFFER-NAME is the name of the buffer used.  With CURRENT the
buffer is the selected window's."
  (let ((buffer (if current (window-buffer (selected-window)) (generate-new-buffer name))))
    (unwind-protect
        (cl-letf (((symbol-function 'window-pixel-width) (lambda (&rest _) window-px))
                  ((symbol-function 'tab-line-tabs-window-buffers)
                   (lambda () (make-list tabs-count buffer))))
          (cons (buffer-name buffer) (my--tab-line-tab-name-buffer buffer)))
      (unless current (kill-buffer buffer)))))

(defun my-mode-line-tests--tab-width (tab)
  "Width of TAB, a string from `my--tab-line-tab-name-buffer', including its padding."
  (+ (string-width (substring-no-properties tab))
     (if (get-text-property 0 'display tab)
         (+ (my-mode-line-tests--padding-px tab 0)
            (my-mode-line-tests--padding-px tab (1- (length tab)))
            (- (string-width (substring-no-properties tab 0 1)))
            (- (string-width (substring-no-properties tab -1))))
       0)))

(ert-deftest my-mode-line-tests-tabs-have-equal-widths-that-fill-the-window ()
  (test-helper-seed "my-mode-line-tab-width")
  (dotimes (_ 50)
    (let* ((tabs (1+ (random 8)))
           (window-px (+ 60 (random 400)))
           (separator (my--tab-line-separator-px))
           (names (cl-loop repeat 5
                           collect (test-helper-random-string 1 12 "abcdefghij日本")))
           (widths (mapcar (lambda (name)
                             (my-mode-line-tests--tab-width
                              (cdr (my-mode-line-tests--tab name tabs window-px))))
                           names))
           (unpadded (seq-filter (lambda (width) (> width tab-line-tab-min-width-px)) widths)))
      (ert-info ((format "names %S, %d tabs, window %d: widths %S" names tabs window-px widths))
        (test-helper-check "every tab is at least the minimum width"
          (cl-every (lambda (width) (>= width tab-line-tab-min-width-px)) widths))
        (test-helper-check "tabs that were padded all have the same width"
          (= 1 (length (delete-dups (copy-sequence
                                     (seq-filter (lambda (width) (= width (apply #'min widths)))
                                                 widths))))))
        (let ((common (apply #'max widths)))
          (when (> common tab-line-tab-min-width-px)
            (test-helper-check "all tabs plus separators fit in the window"
              (<= (+ (* tabs common) (* (1+ tabs) separator)) window-px))
            (test-helper-check "less than a pixel per tab is left unused"
              (< (- window-px (+ (* tabs common) (* (1+ tabs) separator))) tabs))))
        (ignore unpadded)))))

(ert-deftest my-mode-line-tests-tab-is-centered-in-its-padding ()
  (test-helper-seed "my-mode-line-tab-center")
  (dotimes (_ 50)
    (let* ((name (test-helper-random-string 1 10 "abcdefghij"))
           (result (my-mode-line-tests--tab name (1+ (random 5)) (+ 100 (random 300))))
           (tab (cdr result))
           (left (my-mode-line-tests--padding-px tab 0))
           (right (my-mode-line-tests--padding-px tab (1- (length tab)))))
      (ert-info ((format "name %S" name))
        (test-helper-check "the tab name sits between the two padding characters"
          (equal (substring-no-properties tab 1 -1) (car result)))
        (test-helper-check "left and right padding differ by at most one pixel, the right one larger"
          (<= 0 (- right left) 1))))))

(ert-deftest my-mode-line-tests-tab-without-room-for-padding-gets-none ()
  (let* ((tab-line-tab-min-width-px 0)
         (name (make-string 20 ?x))
         (name-px (length name))
         (window-px (lambda (slot) (+ slot (* 2 (my--tab-line-separator-px)))))
         (exact (cdr (my-mode-line-tests--tab name 1 (funcall window-px name-px))))
         (one-short (cdr (my-mode-line-tests--tab name 1 (funcall window-px (1+ name-px))))))
    (test-helper-check "a tab that exactly fills its slot is returned without padding"
      (not (get-text-property 0 'display exact)))
    (test-helper-check "one pixel more room pads that pixel on the right only"
      (and (= (my-mode-line-tests--padding-px one-short 0) 0)
           (= (my-mode-line-tests--padding-px one-short (1- (length one-short))) 1)))))

(ert-deftest my-mode-line-tests-tab-respects-minimum-width ()
  (let* ((tab-line-tab-min-width-px 30)
         (result (my-mode-line-tests--tab "a" 20 100)))
    (test-helper-check "with a tiny slot the tab is still padded up to the minimum width"
      (= (my-mode-line-tests--tab-width (cdr result)) 30))))

(ert-deftest my-mode-line-tests-tab-survives-degenerate-windows ()
  (dolist (window-px '(0 1 -5 -1000))
    (let ((result (my-mode-line-tests--tab "name" 3 window-px)))
      (test-helper-check (format "a %d px window gives a tab of the minimum width" window-px)
        (= (my-mode-line-tests--tab-width (cdr result)) tab-line-tab-min-width-px)))))

(ert-deftest my-mode-line-tests-tab-survives-no-tabs ()
  (let ((result (my-mode-line-tests--tab "name" 0 200)))
    (test-helper-check "an empty tab list doesn't divide by zero, and the name is still shown"
      (string-match-p "name" (cdr result)))))

(ert-deftest my-mode-line-tests-tab-names-are-truncated ()
  (let* ((name (make-string 100 ?x))
         (result (my-mode-line-tests--tab name 1 2000)))
    (test-helper-check "a very long buffer name is cut to `tab-line-tab-name-truncated-max'"
      (<= (string-width (string-trim (substring-no-properties (cdr result))))
          tab-line-tab-name-truncated-max))))

(ert-deftest my-mode-line-tests-tab-measures-current-and-other-tabs-with-their-own-faces ()
  (dolist (case '((t . tab-line-tab-current) (nil . tab-line-tab-inactive)))
    (let ((faces nil))
      (cl-letf (((symbol-function 'string-pixel-width-face)
                 (lambda (str face) (push face faces) (string-width str))))
        (my-mode-line-tests--tab "name" 2 200 (car case)))
      (test-helper-check (format "the name is measured with %s (current: %s)" (cdr case) (car case))
        (memq (cdr case) faces))
      (test-helper-check-not "and not with the other tab face"
        (memq (if (car case) 'tab-line-tab-inactive 'tab-line-tab-current) faces)))))

(defun my-mode-line-tests--hscroll (fn-result strings window-px)
  "Result of the hscroll advice around a function returning FN-RESULT."
  (cl-letf (((symbol-function 'window-pixel-width) (lambda (&rest _) window-px)))
    (funcall #'tab-line-auto-hscroll@fit-whole-window
             (lambda (&rest _) fn-result) strings 0)))

(defun my-mode-line-tests--strings-px (strings)
  "Pixels the STRINGS take in a tab line, with the leading separator."
  (+ (my--tab-line-separator-px) (apply #'+ (mapcar #'string-width strings))))

(ert-deftest my-mode-line-tests-hscroll-advice-is-installed ()
  (test-helper-check "the advice is active on `tab-line-auto-hscroll'"
    (advice-member-p #'tab-line-auto-hscroll@fit-whole-window 'tab-line-auto-hscroll)))

(ert-deftest my-mode-line-tests-hscroll-is-disabled-when-tabs-fit-the-whole-window ()
  (test-helper-seed "my-mode-line-hscroll-fit")
  (dotimes (_ 30)
    (let* ((strings (cl-loop repeat (1+ (random 5))
                             collect (test-helper-random-string 1 10 "abcdef")))
           (total (my-mode-line-tests--strings-px strings))
           (window-px (+ total (random 50))))
      (test-helper-check (format "%S (%d px) fit a %d px window, so no scroll arrows" strings total window-px)
        (equal (my-mode-line-tests--hscroll '(t 3) strings window-px) '(nil nil))))))

(ert-deftest my-mode-line-tests-hscroll-is-kept-when-tabs-overflow-the-window ()
  (test-helper-seed "my-mode-line-hscroll-overflow")
  (dotimes (_ 30)
    (let* ((strings (cl-loop repeat (1+ (random 5))
                             collect (test-helper-random-string 1 10 "abcdef")))
           (total (my-mode-line-tests--strings-px strings))
           (window-px (random total)))
      (test-helper-check (format "%S (%d px) overflow a %d px window, so scrolling is kept" strings total window-px)
        (equal (my-mode-line-tests--hscroll '(t 3) strings window-px) '(t 3))))))

(ert-deftest my-mode-line-tests-hscroll-boundary-counts-the-separator ()
  (let* ((strings '("abc" "de"))
         (total (my-mode-line-tests--strings-px strings)))
    (test-helper-check "tabs that exactly fill the window don't need arrows"
      (equal (my-mode-line-tests--hscroll '(t 1) strings total) '(nil nil)))
    (test-helper-check "one pixel short, they do (the separator is part of the total)"
      (equal (my-mode-line-tests--hscroll '(t 1) strings (1- total)) '(t 1)))
    (test-helper-check "a window as wide as the tabs alone is still too narrow"
      (equal (my-mode-line-tests--hscroll '(t 1) strings (- total (my--tab-line-separator-px)))
             '(t 1)))))

(ert-deftest my-mode-line-tests-hscroll-handles-no-tabs ()
  (test-helper-check "no tabs always fit"
    (equal (my-mode-line-tests--hscroll '(t 0) nil 100) '(nil nil))))

(ert-deftest my-mode-line-tests-hscroll-passes-through-when-original-does-not-scroll ()
  (test-helper-check "when the original function wants no scrolling the result is untouched"
    (equal (my-mode-line-tests--hscroll '(nil 7) '("a") 1000) '(nil 7))))

;;; Middle section

(defmacro my-mode-line-tests--with-rendered-parts (left right &rest body)
  "Run BODY with the left and right mode-line parts rendering as the strings LEFT and RIGHT.

Batch `format-mode-line' renders nothing, so it is replaced."
  (declare (indent 2))
  `(cl-letf (((symbol-function 'format-mode-line)
              (lambda (format &rest _)
                (cond ((eq format my--mode-line-format-left) ,left)
                      ((eq format my--mode-line-format-right) ,right)
                      (t "")))))
     ,@body))

(ert-deftest my-mode-line-tests-middle-shows-percentage-without-graphics ()
  (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) nil)))
    (test-helper-check "on a tty the scroll position is shown as a percentage"
      (equal (nth 1 (my--mode-line-middle)) '(-3 "%p")))))

(ert-deftest my-mode-line-tests-middle-right-aligns-right-part ()
  (test-helper-seed "my-mode-line-align")
  (dotimes (_ 20)
    (let* ((right (test-helper-random-string 0 20 "abc"))
           (result (my-mode-line-tests--with-rendered-parts "left" right (my--mode-line-middle)))
           (display (get-text-property 0 'display (nth 2 result))))
      (test-helper-check "the spacer is a space aligned to the right fringe minus the right part's width"
        (equal display `(space :align-to (- right-fringe (,(length right)))))))))

(defun my-mode-line-tests--draws-nyan-p (left-px right-px window-px)
  "Non-nil when the middle section draws the nyan bar for these part and window widths."
  (let ((drawn nil))
    (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
              ((symbol-function 'window-pixel-width) (lambda (&rest _) window-px))
              ((symbol-function 'nyan-create) (lambda () (setq drawn t) "nyan")))
      (with-temp-buffer
        (my-mode-line-tests--with-rendered-parts
            (make-string left-px ?l) (make-string right-px ?r)
          (my--mode-line-middle))))
    drawn))

(ert-deftest my-mode-line-tests-middle-draws-nyan-from-four-cells ()
  (test-helper-check "40 free pixels make a bar of 4 cells (5 minus 1), which is drawn"
    (my-mode-line-tests--draws-nyan-p 10 20 (+ 10 20 40)))
  (test-helper-check "39 free pixels make a bar of 3 cells, which is too small"
    (not (my-mode-line-tests--draws-nyan-p 10 20 (+ 10 20 39))))
  (test-helper-check "plenty of room draws the bar"
    (my-mode-line-tests--draws-nyan-p 10 20 (+ 10 20 400))))

(ert-deftest my-mode-line-tests-middle-copes-with-parts-wider-than-the-window ()
  (dolist (window-px '(0 10 29))
    (test-helper-check (format "parts of 30 px in a %d px window don't draw a bar, nor fail" window-px)
      (not (my-mode-line-tests--draws-nyan-p 10 20 window-px)))))

(ert-deftest my-mode-line-tests-middle-caches-nyan-bar-per-length-and-point ()
  (with-temp-buffer
    (insert (make-string 50 ?x))
    (let ((calls 0))
      (my-mode-line-tests--with-rendered-parts "abcd" "xy"
        (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
                  ((symbol-function 'window-pixel-width) (lambda (&rest _) 400))
                  ((symbol-function 'nyan-create) (lambda () (cl-incf calls) "nyan")))
          (setq nyan-cache nil)
          (my--mode-line-middle)
          (my--mode-line-middle)
          (test-helper-check "same width and point reuse the cached bar"
            (= calls 1))
          (goto-char (point-min))
          (my--mode-line-middle)
          (test-helper-check "moving point recomputes the bar"
            (= calls 2))
          (cl-letf (((symbol-function 'window-pixel-width) (lambda (&rest _) 300)))
            (my--mode-line-middle))
          (test-helper-check "a different width recomputes the bar"
            (= calls 3))
          (test-helper-check "the bar is what `nyan-create' returned"
            (equal (nth 1 (my--mode-line-middle)) "nyan"))
          (test-helper-check "the cache key is the bar length in cells and point"
            (equal (car nyan-cache) (cons 48 (point)))))))))

(ert-deftest my-mode-line-tests-mode-line-format-order ()
  (let* ((format (default-value 'mode-line-format))
         (middle (seq-position format '(:eval (my--mode-line-middle))))
         (left (seq-position format 'mode-line-position))
         (right (seq-position format 'mode-line-misc-info)))
    (test-helper-check "the middle section is part of the default mode line"
      middle)
    (test-helper-check "the left part comes before the middle section"
      (and left (< left middle)))
    (test-helper-check "the right part comes after the middle section"
      (and right (< middle right)))))

;;; Repository color

(ert-deftest my-mode-line-tests-git-common-dir-is-nil-outside-a-repo ()
  (test-helper-with-plain-dir dir
    (test-helper-check-not "no repository, no common dir"
      (my--git-common-dir))))

(ert-deftest my-mode-line-tests-git-common-dir-finds-the-repository ()
  (test-helper-with-repo (dir nil)
    (test-helper-check "the common dir of a repository is its .git directory"
      (equal (my--git-common-dir) (concat dir ".git")))))

(ert-deftest my-mode-line-tests-git-common-dir-from-a-subdirectory ()
  (test-helper-with-repo (dir nil)
    (make-directory (expand-file-name "a/b" dir) t)
    (let ((default-directory (expand-file-name "a/b/" dir)))
      (test-helper-check "any directory of the repository gives its .git directory"
        (equal (my--git-common-dir) (concat dir ".git"))))))

(ert-deftest my-mode-line-tests-git-common-dir-of-a-worktree-is-the-main-repository ()
  (test-helper-with-repo (dir nil)
    (let ((worktree (concat (directory-file-name dir) "-wt")))
      (unwind-protect
          (progn
            (test-helper-git dir "worktree" "add" "-q" worktree)
            (let ((default-directory (file-name-as-directory (file-truename worktree))))
              (test-helper-check "worktrees share the main repository's .git"
                (equal (my--git-common-dir) (concat dir ".git")))))
        (delete-directory worktree t)))))

(ert-deftest my-mode-line-tests-git-common-dir-of-a-bare-repository ()
  (test-helper-with-plain-dir dir
    (test-helper-git dir "init" "-q" "--bare" "bare.git")
    (let ((default-directory (file-name-as-directory (expand-file-name "bare.git" dir))))
      (test-helper-check "a bare repository is its own common dir"
        (equal (my--git-common-dir) (directory-file-name default-directory))))))

(defun my-mode-line-tests--applied-hue (repo-id)
  "Hue chosen for a buffer whose `git-repo-id' is REPO-ID."
  (let ((hue 'none))
    (cl-letf (((symbol-function 'set-buffer-mode-line-background-hue)
               (lambda (value) (setq hue value))))
      (with-temp-buffer
        (setq git-repo-id repo-id)
        (my--apply-mode-line-repo-background-hue)))
    hue))

(ert-deftest my-mode-line-tests-hue-is-zero-outside-repositories ()
  (test-helper-check "buffers outside any repository use hue 0"
    (= 0.0 (my-mode-line-tests--applied-hue nil))))

(ert-deftest my-mode-line-tests-hue-is-stable-and-in-range-per-repository ()
  (test-helper-seed "my-mode-line-hue")
  (dotimes (_ 100)
    (let* ((id (test-helper-random-string 1 20 "abcdefghijklmnopqrstuvwxyz0123456789-_.日本é"))
           (hue (my-mode-line-tests--applied-hue id))
           (count mode-line-repo-background-colors-count))
      (test-helper-check (format "hue for %S is one of the %d-1 repository slots, never the non-repository one"
                                 id count)
        (and (<= 1 (* hue count) (1- count))
             (< (abs (- (* hue count) (round (* hue count)))) 1e-9)))
      (test-helper-check "the same repository always gets the same hue"
        (= hue (my-mode-line-tests--applied-hue id))))))

(ert-deftest my-mode-line-tests-hues-spread-across-repositories ()
  (test-helper-seed "my-mode-line-hue-spread")
  (let ((hues (delete-dups
               (cl-loop repeat 100
                        collect (my-mode-line-tests--applied-hue
                                 (test-helper-random-string 3 12 "abcdefghijklmnopqrstuvwxyz"))))))
    (test-helper-check (format "100 random repositories use most of the available colors, got %d" (length hues))
      (>= (length hues) 8))))

(ert-deftest my-mode-line-tests-hue-copes-with-degenerate-color-counts ()
  (dolist (count '(0 1 2 3 100))
    (let ((mode-line-repo-background-colors-count count))
      (dolist (id '(nil "repo" "日本"))
        (let ((hue (my-mode-line-tests--applied-hue id)))
          (test-helper-check (format "%d colors and repository %S give a hue in [0, 1]" count id)
            (and (numberp hue) (<= 0 hue 1))))))))

(ert-deftest my-mode-line-tests-repo-id-is-the-repository-directory-name ()
  (dolist (case '(("/a/b/myrepo/.git" . "myrepo") ("/a/b/bare.git" . "bare.git")
                  ("/a/b/we ird/.git" . "we ird")))
    (let ((my--git-repo-id-cache (make-hash-table :test 'equal)))
      (cl-letf (((symbol-function 'my--git-common-dir) (lambda () (car case)))
                ((symbol-function 'set-buffer-mode-line-background-hue) #'ignore))
        (with-temp-buffer
          (my--apply-mode-line-repo-background-hue)
          (test-helper-check (format "git dir %s maps to id %s" (car case) (cdr case))
            (equal git-repo-id (cdr case))))))))

(ert-deftest my-mode-line-tests-repo-id-lookup-is-cached-per-directory ()
  (let ((my--git-repo-id-cache (make-hash-table :test 'equal))
        (calls 0))
    (cl-letf (((symbol-function 'my--git-common-dir)
               (lambda () (cl-incf calls) "/a/repo/.git"))
              ((symbol-function 'set-buffer-mode-line-background-hue) #'ignore))
      (dotimes (_ 3)
        (with-temp-buffer
          (setq default-directory "/a/repo/")
          (my--apply-mode-line-repo-background-hue)))
      (test-helper-check "git runs once for many buffers in the same directory"
        (= calls 1))
      (with-temp-buffer
        (setq default-directory "/a/other/")
        (my--apply-mode-line-repo-background-hue))
      (test-helper-check "a different directory is looked up separately"
        (= calls 2)))))

(ert-deftest my-mode-line-tests-negative-lookups-are-cached ()
  (let ((my--git-repo-id-cache (make-hash-table :test 'equal))
        (calls 0))
    (cl-letf (((symbol-function 'my--git-common-dir) (lambda () (cl-incf calls) nil))
              ((symbol-function 'set-buffer-mode-line-background-hue) #'ignore))
      (dotimes (_ 3)
        (with-temp-buffer
          (setq default-directory "/not/a/repo/")
          (my--apply-mode-line-repo-background-hue)))
      (test-helper-check "directories outside repositories are remembered too"
        (= calls 1)))))

(ert-deftest my-mode-line-tests-repo-id-is-looked-up-once-per-buffer ()
  (let ((calls 0))
    (cl-letf (((symbol-function 'my--git-common-dir) (lambda () (cl-incf calls) "/a/repo/.git"))
              ((symbol-function 'set-buffer-mode-line-background-hue) #'ignore))
      (with-temp-buffer
        (let ((my--git-repo-id-cache (make-hash-table :test 'equal)))
          (my--apply-mode-line-repo-background-hue))
        (let ((my--git-repo-id-cache (make-hash-table :test 'equal)))
          (my--apply-mode-line-repo-background-hue))
        (test-helper-check "once a buffer knows its repository, it doesn't ask git again"
          (= calls 1))))))

(defun my-mode-line-tests--background-specs ()
  "`:background' specs remapped for `mode-line-active' in the current buffer."
  (seq-filter (lambda (spec) (and (listp spec) (plist-member spec :background)))
              (cdr (assq 'mode-line-active face-remapping-alist))))

(ert-deftest my-mode-line-tests-background-hue-does-not-stack-remaps ()
  (test-helper-seed "my-mode-line-remap")
  (with-temp-buffer
    (dotimes (_ 10)
      (set-buffer-mode-line-background-hue (/ (random 100) 100.0))
      (test-helper-check "re-applying a hue replaces the previous remap"
        (= (length (my-mode-line-tests--background-specs)) 1)))))

(defun my-mode-line-tests--hex-to-rgb (color)
  "Components in [0, 1] of COLOR, a #RGB, #RRGGBB, #RRRGGGBBB or #RRRRGGGGBBBB string.

`color-name-to-rgb' can't parse these without a display."
  (let* ((digits (substring color 1))
         (size (/ (length digits) 3)))
    (cl-loop for i below 3
             collect (/ (string-to-number (substring digits (* i size) (* (1+ i) size)) 16)
                        (float (1- (expt 16 size)))))))

(ert-deftest my-mode-line-tests-background-has-the-requested-hue-saturation-and-lightness ()
  (test-helper-seed "my-mode-line-hsl")
  (with-temp-buffer
    (dotimes (_ 20)
      (let ((hue (+ 0.05 (* 0.9 (/ (random 1000) 1000.0)))))
        (set-buffer-mode-line-background-hue hue)
        (let* ((background (plist-get (car (my-mode-line-tests--background-specs)) :background))
               (hsl (apply #'color-rgb-to-hsl (my-mode-line-tests--hex-to-rgb background))))
          (ert-info ((format "hue %f gave %s = %S" hue background hsl))
            (test-helper-check "the hue is the requested one"
              (< (abs (- (nth 0 hsl) hue)) 0.01))
            (test-helper-check "saturation and lightness are the fixed 0.45"
              (and (< (abs (- (nth 1 hsl) 0.45)) 0.01) (< (abs (- (nth 2 hsl) 0.45)) 0.01)))))))))

(ert-deftest my-mode-line-tests-nil-hue-removes-the-remap ()
  (with-temp-buffer
    (set-buffer-mode-line-background-hue 0.5)
    (set-buffer-mode-line-background-hue nil)
    (test-helper-check-not "a nil hue clears the buffer's mode-line background"
      (my-mode-line-tests--background-specs))))

(ert-deftest my-mode-line-tests-repository-color-is-applied-when-the-major-mode-changes ()
  (let ((my--git-repo-id-cache (make-hash-table :test 'equal)))
    (test-helper-with-repo (dir nil)
      (let ((in-repo (with-temp-buffer
                       (setq default-directory dir)
                       (text-mode)
                       (my-mode-line-tests--background-specs))))
        (test-helper-with-plain-dir plain
          (let ((outside (with-temp-buffer
                           (setq default-directory plain)
                           (text-mode)
                           (my-mode-line-tests--background-specs))))
            (test-helper-check "a buffer in a repository gets a background"
              (= (length in-repo) 1))
            (test-helper-check "a buffer outside any repository gets one too"
              (= (length outside) 1))
            (test-helper-check "and the two differ"
              (not (equal in-repo outside)))))))))

(provide 'my-mode-line-tests)
;;; my-mode-line-tests.el ends here
