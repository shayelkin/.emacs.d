;;; my-mode-line-tests.el --- Tests for my-mode-line. -*- lexical-binding: t -*-

;;; Commentary:

;; In batch Emacs `string-pixel-width' measures in columns, so one character is one pixel.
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

(ert-deftest my-mode-line-tests-pixel-width-face-is-additive ()
  (test-helper-seed "my-mode-line-pixel-additive")
  (dotimes (_ 30)
    (let ((a (test-helper-random-string 0 10 my-mode-line-tests--chars))
          (b (test-helper-random-string 0 10 my-mode-line-tests--chars)))
      (test-helper-check (format "width of %S plus %S is the width of their concatenation" a b)
        (= (+ (string-pixel-width-face a 'mode-line) (string-pixel-width-face b 'mode-line))
           (string-pixel-width-face (concat a b) 'mode-line))))))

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

(ert-deftest my-mode-line-tests-modified-identification-adds-modified-face-inside-padding ()
  (let ((str my--propertized-buffer-identification-modified))
    (test-helper-check "the surrounding spaces keep the original face only"
      (not (memq 'mode-line-buffer-id-modified (ensure-list (get-text-property 0 'face str)))))
    (test-helper-check "the name itself gets the modified face"
      (memq 'mode-line-buffer-id-modified (ensure-list (get-text-property 1 'face str))))))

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
  (dolist (separator '(nil " " "|" "  "))
    (let ((tab-line-separator separator))
      (test-helper-check (format "separator %S is measured as its own width (default: one space)" separator)
        (= (my--tab-line-separator-px) (string-width (or separator " ")))))))

(defun my-mode-line-tests--padding-px (str position)
  "Width in pixels of the padding space at POSITION in STR."
  (car (nth 2 (get-text-property position 'display str))))

(defun my-mode-line-tests--tab-name (name tabs-count window-px)
  "Tab name for a buffer called NAME among TABS-COUNT tabs in a window WINDOW-PX wide."
  (let ((buffer (generate-new-buffer name)))
    (unwind-protect
        (cl-letf (((symbol-function 'window-pixel-width) (lambda (&rest _) window-px))
                  ((symbol-function 'tab-line-tabs-window-buffers)
                   (lambda () (make-list tabs-count buffer))))
          (cons (buffer-name buffer) (my--tab-line-tab-name-buffer buffer)))
      (kill-buffer buffer))))

(ert-deftest my-mode-line-tests-tab-name-is-padded-to-fill-the-window-evenly ()
  (test-helper-seed "my-mode-line-tab-name")
  (dotimes (_ 50)
    (let* ((name (test-helper-random-string 1 12 "abcdefghij"))
           (tabs (1+ (random 8)))
           (window-px (+ 40 (random 400)))
           (result (my-mode-line-tests--tab-name name tabs window-px))
           (tab (cdr result))
           (target (max tab-line-tab-min-width-px
                        (/ (- window-px (* (1+ tabs) (my--tab-line-separator-px))) tabs)))
           (padding (- target (string-width (car result)))))
      (ert-info ((format "name %S, %d tabs, window %d, target %d" name tabs window-px target))
        (if (<= padding 0)
            (test-helper-check "a name wider than its slot is left unpadded"
              (equal (substring-no-properties tab) (car result)))
          (let ((left (my-mode-line-tests--padding-px tab 0))
                (right (my-mode-line-tests--padding-px tab (1- (length tab)))))
            (test-helper-check "the name is between two padding characters"
              (equal (substring-no-properties tab 1 -1) (car result)))
            (test-helper-check "padding adds up to the free space in the slot"
              (= (+ left right) padding))
            (test-helper-check "name is centered, the extra pixel going to the right"
              (<= 0 (- right left) 1))))))))

(ert-deftest my-mode-line-tests-tab-name-respects-minimum-width ()
  (let* ((tab-line-tab-min-width-px 30)
         (result (my-mode-line-tests--tab-name "a" 20 100)))
    (test-helper-check "with a tiny slot the tab is still padded up to the minimum width"
      (= (+ (string-width "a")
            (my-mode-line-tests--padding-px (cdr result) 0)
            (my-mode-line-tests--padding-px (cdr result) (1- (length (cdr result)))))
         30))))

(defun my-mode-line-tests--hscroll (fn-result strings window-px)
  "Result of the hscroll advice, wrapping a function returning FN-RESULT."
  (cl-letf (((symbol-function 'window-pixel-width) (lambda (&rest _) window-px)))
    (funcall #'tab-line-auto-hscroll@fit-whole-window
             (lambda (&rest _) fn-result) strings 0)))

(ert-deftest my-mode-line-tests-hscroll-is-disabled-when-tabs-fit-the-whole-window ()
  (test-helper-seed "my-mode-line-hscroll-fit")
  (dotimes (_ 30)
    (let* ((strings (cl-loop repeat (1+ (random 5))
                             collect (test-helper-random-string 1 10 "abcdef")))
           (total (+ (my--tab-line-separator-px) (apply #'+ (mapcar #'string-width strings))))
           (window-px (+ total (random 50))))
      (test-helper-check (format "%S (%d px) fit a %d px window, so no scroll arrows" strings total window-px)
        (equal (my-mode-line-tests--hscroll '(t 3) strings window-px) '(nil nil))))))

(ert-deftest my-mode-line-tests-hscroll-is-kept-when-tabs-overflow-the-window ()
  (test-helper-seed "my-mode-line-hscroll-overflow")
  (dotimes (_ 30)
    (let* ((strings (cl-loop repeat (1+ (random 5))
                             collect (test-helper-random-string 1 10 "abcdef")))
           (total (+ (my--tab-line-separator-px) (apply #'+ (mapcar #'string-width strings))))
           (window-px (random total)))
      (test-helper-check (format "%S (%d px) overflow a %d px window, so scrolling is kept" strings total window-px)
        (equal (my-mode-line-tests--hscroll '(t 3) strings window-px) '(t 3))))))

(ert-deftest my-mode-line-tests-hscroll-passes-through-when-original-does-not-scroll ()
  (test-helper-check "when the original function wants no scrolling the result is untouched"
    (equal (my-mode-line-tests--hscroll '(nil 7) '("a") 1000) '(nil 7))))

;;; Middle section

(ert-deftest my-mode-line-tests-middle-shows-percentage-without-graphics ()
  (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) nil)))
    (test-helper-check "on a tty the scroll position is shown as a percentage"
      (equal (nth 1 (my--mode-line-middle)) '(-3 "%p")))))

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

(ert-deftest my-mode-line-tests-middle-right-aligns-right-part ()
  (test-helper-seed "my-mode-line-align")
  (dotimes (_ 20)
    (let* ((right (test-helper-random-string 0 20 "abc"))
           (result (my-mode-line-tests--with-rendered-parts "left" right (my--mode-line-middle)))
           (display (get-text-property 0 'display (nth 2 result))))
      (test-helper-check "the spacer is a space aligned to the right fringe minus the right part's width"
        (equal display `(space :align-to (- right-fringe (,(length right)))))))))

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
        (test-helper-check "the cache key is the bar length in cells (400 - 4 - 2 px, 8 px per cell, minus one) and point"
          (equal (car nyan-cache) (cons 48 (point)))))))))

(ert-deftest my-mode-line-tests-middle-skips-nyan-bar-when-too-narrow ()
  (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
            ((symbol-function 'window-pixel-width) (lambda (&rest _) 20))
            ((symbol-function 'nyan-create) (lambda () (error "must not draw the bar"))))
    (test-helper-check "with under four bar cells left, fall back to the percentage"
      (equal (nth 1 (my--mode-line-middle)) '(-3 "%p")))))

;;; Repository color

(ert-deftest my-mode-line-tests-git-common-dir-is-nil-outside-a-repo ()
  (test-helper-with-plain-dir dir
    (test-helper-check-not "no repository, no common dir"
      (my--git-common-dir))))

(ert-deftest my-mode-line-tests-git-common-dir-finds-the-repository ()
  (test-helper-with-repo (dir nil)
    (test-helper-check "the common dir of a repository is its .git directory"
      (equal (my--git-common-dir) (concat dir ".git")))))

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
    (let* ((id (test-helper-random-string 1 20 "abcdefghijklmnopqrstuvwxyz0123456789-_."))
           (hue (my-mode-line-tests--applied-hue id))
           (count mode-line-repo-background-colors-count))
      (test-helper-check (format "hue for %S is one of the %d-1 repository slots" id count)
        (and (<= 1 (* hue count) (1- count))
             (< (abs (- (* hue count) (round (* hue count)))) 1e-9)))
      (test-helper-check "the same repository always gets the same hue"
        (= hue (my-mode-line-tests--applied-hue id))))))

(ert-deftest my-mode-line-tests-hue-never-collides-with-the-non-repository-hue ()
  (test-helper-seed "my-mode-line-hue-collision")
  (dotimes (_ 100)
    (let ((id (test-helper-random-string 1 20 "abcdefghijklmnopqrstuvwxyz0123456789")))
      (test-helper-check (format "repository %S doesn't share hue 0 with non-repository buffers" id)
        (/= 0.0 (my-mode-line-tests--applied-hue id))))))

(ert-deftest my-mode-line-tests-repo-id-is-the-repository-directory-name ()
  (dolist (case '(("/a/b/myrepo/.git" . "myrepo") ("/a/b/bare.git" . "bare.git")))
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

(ert-deftest my-mode-line-tests-background-hue-is-a-hex-color ()
  (test-helper-seed "my-mode-line-hex")
  (with-temp-buffer
    (dotimes (_ 20)
      (set-buffer-mode-line-background-hue (/ (random 100) 100.0))
      (test-helper-check "the remapped background is a valid color"
        (color-values (plist-get (car (my-mode-line-tests--background-specs)) :background))))))

(ert-deftest my-mode-line-tests-nil-hue-removes-the-remap ()
  (with-temp-buffer
    (set-buffer-mode-line-background-hue 0.5)
    (set-buffer-mode-line-background-hue nil)
    (test-helper-check-not "a nil hue clears the buffer's mode-line background"
      (my-mode-line-tests--background-specs))))

(ert-deftest my-mode-line-tests-hook-is-registered-for-major-mode-changes ()
  (test-helper-check "the repository color is applied whenever a major mode is set"
    (memq #'my--apply-mode-line-repo-background-hue (default-value 'after-change-major-mode-hook))))

(provide 'my-mode-line-tests)
;;; my-mode-line-tests.el ends here
