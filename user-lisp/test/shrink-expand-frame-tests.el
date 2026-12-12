;;; shrink-expand-frame-tests.el --- Tests for shrink-expand-frame. -*- lexical-binding: t -*-

;; Author: Shay Elkin <shay@elkin.io>
;; SPDX-License-Identifier: MIT

;; This file is not part of GNU Emacs.

;;; Commentary:

;; Batch Emacs has no window system, so frame geometry (`set-frame-width',
;; `set-frame-position', `frame-position', display and frame pixel sizes) is stubbed and the
;; tests check the decisions `shrink-expand-frame' makes from it.  Window deletion and
;; splitting are real unless a test says otherwise.

;;; Code:

(require 'test-helper)
(require 'shrink-expand-frame)

(defmacro shrink-expand-frame-tests--with-windows (count &rest body)
  "Run BODY in a frame with COUNT side by side windows, the first one selected."
  (declare (indent 1))
  `(save-window-excursion
     (delete-other-windows)
     (dotimes (_ (1- ,count)) (split-window-right))
     (select-window (frame-first-window))
     ,@body))

(defun shrink-expand-frame-tests--layout ()
  "The live windows with their widths, to compare layouts."
  (mapcar (lambda (window) (cons window (window-total-width window))) (window-list)))

;;; shrink-frame-horizontally

(ert-deftest shrink-expand-frame-tests-shrink-deletes-exactly-one-window ()
  (test-helper-seed "shrink-expand-frame-delete")
  (dotimes (_ 20)
    (let ((count (+ 2 (random 2))))
      (shrink-expand-frame-tests--with-windows count
        (shrink-frame-horizontally (nth (random 2) '(left right)))
        (test-helper-check (format "from %d windows one is deleted" count)
          (= (length (window-list)) (1- count)))))))

(ert-deftest shrink-expand-frame-tests-shrink-keeps-the-window-it-is-called-on ()
  (test-helper-seed "shrink-expand-frame-keep")
  (dotimes (_ 20)
    (shrink-expand-frame-tests--with-windows (+ 2 (random 2))
      (let ((window (nth (random (length (window-list))) (window-list))))
        (shrink-frame-horizontally (nth (random 2) '(left right)) window)
        (test-helper-check "the window shrink is called on survives"
          (window-live-p window))))))

(ert-deftest shrink-expand-frame-tests-shrink-defaults-to-left ()
  (shrink-expand-frame-tests--with-windows 3
    (let ((windows (window-list nil nil (frame-first-window))))
      (shrink-frame-horizontally nil (nth 1 windows))
      (test-helper-check "with no direction the window on the left is deleted"
        (not (window-live-p (nth 0 windows))))
      (test-helper-check "the window on the right remains"
        (window-live-p (nth 2 windows))))))

(ert-deftest shrink-expand-frame-tests-shrink-right-deletes-right-neighbour ()
  (shrink-expand-frame-tests--with-windows 3
    (let ((windows (window-list nil nil (frame-first-window))))
      (shrink-frame-horizontally 'right (nth 1 windows))
      (test-helper-check "the window on the right of the middle one is gone"
        (not (window-live-p (nth 2 windows))))
      (test-helper-check "the window on the left remains"
        (window-live-p (nth 0 windows))))))

(ert-deftest shrink-expand-frame-tests-shrink-wraps-around-the-edge ()
  (shrink-expand-frame-tests--with-windows 3
    (let* ((windows (window-list nil nil (frame-first-window)))
           (first (nth 0 windows))
           (last (nth 2 windows)))
      (shrink-frame-horizontally 'left first)
      (test-helper-check "left of the left-most window deletes the right-most window"
        (not (window-live-p last)))
      (test-helper-check "the left-most and middle windows survive"
        (and (window-live-p first) (window-live-p (nth 1 windows)))))))

(ert-deftest shrink-expand-frame-tests-shrink-right-wraps-to-left-most ()
  (shrink-expand-frame-tests--with-windows 3
    (let* ((windows (window-list nil nil (frame-first-window)))
           (last (nth 2 windows)))
      (shrink-frame-horizontally 'right last)
      (test-helper-check "right of the right-most window deletes the left-most window"
        (not (window-live-p (nth 0 windows))))
      (test-helper-check "the right-most window survives"
        (window-live-p last)))))

(ert-deftest shrink-expand-frame-tests-shrink-stays-within-the-row ()
  (save-window-excursion
    (delete-other-windows)
    (let* ((top-left (selected-window))
           (right (split-window-right))
           (bottom-left (split-window top-left nil 'below)))
      (shrink-frame-horizontally 'right top-left)
      (test-helper-check "in a 2x2 layout only the window to the right is deleted"
        (not (window-live-p right)))
      (test-helper-check "the windows above and below each other are untouched"
        (and (window-live-p top-left) (window-live-p bottom-left))))))

(ert-deftest shrink-expand-frame-tests-shrink-single-window-is-a-noop ()
  (shrink-expand-frame-tests--with-windows 1
    (let ((messages nil)
          (window (selected-window)))
      (cl-letf (((symbol-function 'message)
                 (lambda (format &rest args) (push (apply #'format format args) messages))))
        (shrink-frame-horizontally 'left))
      (test-helper-check "the only window is never deleted"
        (and (window-live-p window) (= (length (window-list)) 1)))
      (test-helper-check "the user is told there is nothing to delete"
        (equal messages '("There is no other window in the row to delete."))))))

(ert-deftest shrink-expand-frame-tests-shrink-rejects-invalid-directions ()
  (dolist (direction '(up down above foo "left" 1))
    (shrink-expand-frame-tests--with-windows 2
      (test-helper-check (format "direction %S is a user error" direction)
        (should-error (shrink-frame-horizontally direction) :type 'user-error))
      (test-helper-check (format "nothing is deleted for direction %S" direction)
        (= (length (window-list)) 2)))))

(ert-deftest shrink-expand-frame-tests-shrink-resizes-frame-on-graphic-displays ()
  (test-helper-seed "shrink-expand-frame-width")
  (dotimes (_ 20)
    (shrink-expand-frame-tests--with-windows (+ 2 (random 2))
      (let* ((direction (nth (random 2) '(left right)))
             (window (selected-window))
             (frame (selected-frame))
             (deleted-width (window-total-width
                             (window-in-direction direction window nil nil t)))
             (frame-width (frame-width))
             (calls nil))
        (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
                  ((symbol-function 'set-frame-width)
                   (lambda (frame width &rest _) (push (cons frame width) calls))))
          (shrink-frame-horizontally direction window))
        (test-helper-check (format "the frame loses the %d columns of the window deleted (%s)"
                                   deleted-width direction)
          (equal calls (list (cons frame (- frame-width deleted-width)))))))))

(ert-deftest shrink-expand-frame-tests-shrink-keeps-frame-width-on-text-terminals ()
  (dolist (direction '(left right))
    (shrink-expand-frame-tests--with-windows 2
      (let ((calls nil))
        (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) nil))
                  ((symbol-function 'set-frame-width) (lambda (&rest args) (push args calls))))
          (shrink-frame-horizontally direction))
        (test-helper-check-not (format "a tty frame is not resized (%s)" direction)
          calls)))))

;;; Moving the frame

(defun shrink-expand-frame-tests--move (left top frame-width display-width &optional frame)
  "Run the move helper on a fake frame at LEFT, TOP; return what it did.

The result is nil when the frame wasn't moved, else (FRAME X Y).  FRAME is passed to the
helper, and is also checked to be the frame whose size and position are asked for."
  (let ((moved nil))
    (cl-letf (((symbol-function 'frame-pixel-width)
               (lambda (queried &rest _)
                 (unless (eq queried (or frame (selected-frame))) (error "wrong frame %S" queried))
                 frame-width))
              ((symbol-function 'display-pixel-width) (lambda (&rest _) display-width))
              ((symbol-function 'frame-position)
               (lambda (queried &rest _)
                 (unless (eq queried (or frame (selected-frame))) (error "wrong frame %S" queried))
                 (cons left top)))
              ((symbol-function 'set-frame-position)
               (lambda (target x y) (setq moved (list target x y)))))
      (shrink-expand-frame--move-frame-left-if-needed frame))
    moved))

(ert-deftest shrink-expand-frame-tests-move-left-leaves-contained-frames-alone ()
  (test-helper-seed "shrink-expand-frame-move-noop")
  (dotimes (_ 100)
    (let* ((display (+ 100 (random 3000)))
           (width (1+ (random display)))
           (left (- (random (+ (- display width) 500)) 500)))
      (test-helper-check (format "frame at %d (width %d) inside a display of %d isn't moved"
                                 left width display)
        (null (shrink-expand-frame-tests--move left 7 width display))))))

(ert-deftest shrink-expand-frame-tests-move-left-boundary-is-exclusive ()
  (test-helper-check "a frame whose right edge is exactly the display's edge isn't moved"
    (null (shrink-expand-frame-tests--move 100 0 300 400)))
  (test-helper-check "a frame one pixel past the edge is moved"
    (equal (cdr (shrink-expand-frame-tests--move 101 0 300 400)) '(100 0))))

(ert-deftest shrink-expand-frame-tests-move-left-pulls-frame-into-display ()
  (test-helper-seed "shrink-expand-frame-move")
  (dotimes (_ 100)
    (let* ((display (+ 100 (random 3000)))
           (width (1+ (random display)))
           (left (+ (- display width) 1 (random 500)))
           (top (- (random 500) 100))
           (moved (shrink-expand-frame-tests--move left top width display)))
      (ert-info ((format "left %d, top %d, width %d, display %d" left top width display))
        (test-helper-check "an overflowing frame is moved"
          moved)
        (test-helper-check "the moved frame's right edge is at the display's right edge"
          (= (+ (nth 1 moved) width) display))
        (test-helper-check "the frame never moves right"
          (<= (nth 1 moved) left))
        (test-helper-check "the vertical position is preserved, whatever its sign"
          (= (nth 2 moved) top))))))

(ert-deftest shrink-expand-frame-tests-move-left-never-goes-off-screen-left ()
  (test-helper-seed "shrink-expand-frame-move-wide")
  (dotimes (_ 50)
    (let* ((display (+ 100 (random 1000)))
           (width (+ display 1 (random 500)))
           (moved (shrink-expand-frame-tests--move (random 200) 5 width display)))
      (test-helper-check (format "frame wider (%d) than the display (%d) is pinned at 0" width display)
        (equal (cdr moved) '(0 5))))))

(ert-deftest shrink-expand-frame-tests-move-left-acts-on-the-given-frame ()
  (let ((moved (shrink-expand-frame-tests--move 500 0 300 400 'other-frame)))
    (test-helper-check "the frame argument is the one measured and moved"
      (eq (car moved) 'other-frame))))

(ert-deftest shrink-expand-frame-tests-move-left-defaults-to-selected-frame ()
  (let ((moved (shrink-expand-frame-tests--move 500 0 300 400)))
    (test-helper-check "with no argument the selected frame is moved"
      (eq (car moved) (selected-frame)))))

;;; Full-width frames

(ert-deftest shrink-expand-frame-tests-is-fullwidth-by-fullscreen-state ()
  (dolist (case '((fullboth . t) (fullwidth . t) (maximized . t)
                  (fullheight . nil) (nil . nil) (other . nil)))
    (cl-letf (((symbol-function 'frame-parameter)
               (lambda (_frame parameter) (and (eq parameter 'fullscreen) (car case)))))
      (test-helper-check (format "fullscreen state %s gives %s" (car case) (cdr case))
        (eq (and (shrink-expand-frame--is-fullwidth) t) (cdr case))))))

(ert-deftest shrink-expand-frame-tests-is-fullwidth-asks-the-given-frame ()
  (let ((asked nil))
    (cl-letf (((symbol-function 'frame-parameter)
               (lambda (frame parameter) (push (cons frame parameter) asked) nil)))
      (shrink-expand-frame--is-fullwidth 'other-frame))
    (test-helper-check "the fullscreen parameter of the given frame is read"
      (equal asked '((other-frame . fullscreen))))))

;;; expand-frame-horizontally

(defmacro shrink-expand-frame-tests--expanding (graphic fullscreen split &rest body)
  "Run BODY with fake frame state, and return what happened, in order.

GRAPHIC and FULLSCREEN fake the frame.  SPLIT is a function of the window and side
`split-window' got; its result is what `split-window' returns.  The events are
\(width FRAME WIDTH), (move FRAME) and (split WINDOW SIDE)."
  (declare (indent 3))
  `(let ((events nil))
     (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) ,graphic))
               ((symbol-function 'frame-parameter)
                (lambda (_frame parameter) (and (eq parameter 'fullscreen) ,fullscreen)))
               ((symbol-function 'set-frame-width)
                (lambda (frame width &rest _) (push (list 'width frame width) events)))
               ((symbol-function 'shrink-expand-frame--move-frame-left-if-needed)
                (lambda (&optional frame) (push (list 'move frame) events)))
               ((symbol-function 'split-window)
                (lambda (window _size side)
                  (push (list 'split window side) events)
                  (funcall ,split window side))))
       (unwind-protect (progn ,@body)
         (setq events (nreverse events))))
     events))

(ert-deftest shrink-expand-frame-tests-expand-widens-frame-then-moves-then-splits ()
  (test-helper-seed "shrink-expand-frame-expand")
  (dotimes (_ 20)
    (shrink-expand-frame-tests--with-windows (1+ (random 2))
      (let* ((window (selected-window))
             (frame (window-frame window))
             (original (frame-width frame))
             (direction (nth (random 2) '(left right)))
             (events (shrink-expand-frame-tests--expanding t nil (lambda (&rest _) t)
                       (expand-frame-horizontally direction window))))
        (test-helper-check "the frame is widened first, then moved into the display, then split"
          (equal (mapcar #'car events) '(width move split)))
        (test-helper-check "it is the window's frame that is widened and moved"
          (and (eq (nth 1 (nth 0 events)) frame) (eq (nth 1 (nth 1 events)) frame)))
        (test-helper-check "the frame becomes wider"
          (> (nth 2 (nth 0 events)) original))
        (test-helper-check "the given window is split on the given side"
          (equal (nth 2 events) (list 'split window direction)))))))

(ert-deftest shrink-expand-frame-tests-expand-defaults-to-right-and-selected-window ()
  (shrink-expand-frame-tests--with-windows 1
    (let ((events (shrink-expand-frame-tests--expanding t nil (lambda (&rest _) t)
                    (expand-frame-horizontally))))
      (test-helper-check "with no arguments the selected window is split on the right"
        (equal (car (last events)) (list 'split (selected-window) 'right))))))

(ert-deftest shrink-expand-frame-tests-expand-restores-width-when-split-returns-nil ()
  (shrink-expand-frame-tests--with-windows 1
    (let* ((original (frame-width))
           (events (shrink-expand-frame-tests--expanding t nil (lambda (&rest _) nil)
                     (expand-frame-horizontally 'right))))
      (test-helper-check "a split that yields no window puts the original frame width back"
        (equal (car (last events)) (list 'width (selected-frame) original))))))

(ert-deftest shrink-expand-frame-tests-expand-restores-width-when-split-signals ()
  (shrink-expand-frame-tests--with-windows 1
    (let ((original (frame-width))
          (widths nil))
      (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
                ((symbol-function 'shrink-expand-frame--move-frame-left-if-needed) #'ignore)
                ((symbol-function 'set-frame-width)
                 (lambda (_frame width &rest _) (push width widths)))
                ((symbol-function 'split-window)
                 (lambda (&rest _) (error "Window too small for splitting"))))
        (test-helper-check "the split error still reaches the caller"
          (should-error (expand-frame-horizontally 'right) :type 'error))
        (test-helper-check "yet the frame is back at its original width"
          (equal widths (list original (+ original (window-total-width)))))))))

(ert-deftest shrink-expand-frame-tests-expand-only-splits-without-graphics ()
  (shrink-expand-frame-tests--with-windows 1
    (let* ((window (selected-window))
           (events (shrink-expand-frame-tests--expanding nil nil (lambda (&rest _) t)
                     (expand-frame-horizontally 'left window))))
      (test-helper-check "on a tty the frame is left alone and the window is just split"
        (equal events (list (list 'split window 'left)))))))

(ert-deftest shrink-expand-frame-tests-expand-only-splits-full-width-frames ()
  (dolist (state '(fullboth fullwidth maximized))
    (shrink-expand-frame-tests--with-windows 1
      (let* ((window (selected-window))
             (events (shrink-expand-frame-tests--expanding t state (lambda (&rest _) t)
                       (expand-frame-horizontally 'right window))))
        (test-helper-check (format "a %s frame is not resized" state)
          (equal events (list (list 'split window 'right))))))))

(ert-deftest shrink-expand-frame-tests-expand-widens-frames-that-are-not-full-width ()
  (dolist (state '(nil fullheight))
    (shrink-expand-frame-tests--with-windows 1
      (let ((events (shrink-expand-frame-tests--expanding t state (lambda (&rest _) t)
                      (expand-frame-horizontally 'right))))
        (test-helper-check (format "a %s frame is widened" state)
          (eq (car (car events)) 'width))))))

(ert-deftest shrink-expand-frame-tests-expand-rejects-invalid-directions ()
  (dolist (direction '(up down above foo "right" 1))
    (shrink-expand-frame-tests--with-windows 1
      (let ((events nil))
        (test-helper-check (format "direction %S is a user error" direction)
          (should-error
           (setq events (shrink-expand-frame-tests--expanding t nil (lambda (&rest _) t)
                          (expand-frame-horizontally direction)))
           :type 'user-error))
        (test-helper-check "no window was split and the frame wasn't resized"
          (and (null events) (= (length (window-list)) 1)))))))

(ert-deftest shrink-expand-frame-tests-expand-then-shrink-is-a-round-trip ()
  (test-helper-seed "shrink-expand-frame-roundtrip")
  (dotimes (_ 20)
    (shrink-expand-frame-tests--with-windows (1+ (random 2))
      (let ((direction (nth (random 2) '(left right)))
            (before (shrink-expand-frame-tests--layout)))
        (expand-frame-horizontally direction)
        (test-helper-check "expanding adds a window"
          (= (length (window-list)) (1+ (length before))))
        (shrink-frame-horizontally direction)
        (test-helper-check (format "shrinking after expanding %s restores the same windows and widths"
                                   direction)
          (equal (shrink-expand-frame-tests--layout) before))))))

(provide 'shrink-expand-frame-tests)
;;; shrink-expand-frame-tests.el ends here
