;;; shrink-expand-frame-tests.el --- Tests for shrink-expand-frame. -*- lexical-binding: t -*-

;;; Commentary:

;; Batch Emacs has no window system, so frame geometry (`set-frame-width',
;; `set-frame-position', display and frame pixel sizes) is stubbed and the tests check the
;; decisions `shrink-expand-frame' makes from it.  Window deletion and splitting are real.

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

(defmacro shrink-expand-frame-tests--recording-frame-width (var &rest body)
  "Run BODY with `set-frame-width' recording its WIDTH arguments into VAR, oldest first."
  (declare (indent 1))
  `(let ((,var nil))
     (cl-letf (((symbol-function 'set-frame-width)
                (lambda (_frame width &rest _) (setq ,var (append ,var (list width))))))
       ,@body)))

(ert-deftest shrink-expand-frame-tests-shrink-deletes-exactly-one-window ()
  (test-helper-seed "shrink-expand-frame-delete")
  (dotimes (_ 20)
    (let ((count (+ 2 (random 2))))
      (shrink-expand-frame-tests--with-windows count
        (shrink-frame-horizontally (nth (random 2) '(left right)))
        (test-helper-check (format "from %d windows one is deleted" count)
          (= (length (window-list)) (1- count)))))))

(ert-deftest shrink-expand-frame-tests-shrink-keeps-the-selected-window ()
  (test-helper-seed "shrink-expand-frame-keep")
  (dotimes (_ 20)
    (shrink-expand-frame-tests--with-windows (+ 2 (random 2))
      (let ((window (selected-window)))
        (shrink-frame-horizontally (nth (random 2) '(left right)) window)
        (test-helper-check "the window shrink is called on survives"
          (window-live-p window))))))

(ert-deftest shrink-expand-frame-tests-shrink-left-deletes-left-neighbour ()
  (shrink-expand-frame-tests--with-windows 3
    (let* ((windows (window-list nil nil (frame-first-window)))
           (middle (nth 1 windows)))
      (shrink-frame-horizontally 'left middle)
      (test-helper-check "the window to the left of the middle one is gone"
        (not (window-live-p (nth 0 windows))))
      (test-helper-check "the window to the right of the middle one remains"
        (window-live-p (nth 2 windows))))))

(ert-deftest shrink-expand-frame-tests-shrink-wraps-around-the-edge ()
  (shrink-expand-frame-tests--with-windows 3
    (let* ((windows (window-list nil nil (frame-first-window)))
           (first (nth 0 windows))
           (last (nth 2 windows)))
      (shrink-frame-horizontally 'left first)
      (test-helper-check "left of the left-most window deletes the right-most window"
        (not (window-live-p last)))
      (test-helper-check "the left-most window survives"
        (window-live-p first))
      (test-helper-check "the middle window survives"
        (window-live-p (nth 1 windows))))))

(ert-deftest shrink-expand-frame-tests-shrink-right-wraps-to-left-most ()
  (shrink-expand-frame-tests--with-windows 3
    (let* ((windows (window-list nil nil (frame-first-window)))
           (last (nth 2 windows)))
      (shrink-frame-horizontally 'right last)
      (test-helper-check "right of the right-most window deletes the left-most window"
        (not (window-live-p (nth 0 windows))))
      (test-helper-check "the right-most window survives"
        (window-live-p last)))))

(ert-deftest shrink-expand-frame-tests-shrink-single-window-is-a-noop ()
  (shrink-expand-frame-tests--with-windows 1
    (let ((inhibit-message t))
      (shrink-frame-horizontally 'left)
      (test-helper-check "the only window is never deleted"
        (= (length (window-list)) 1)))))

(ert-deftest shrink-expand-frame-tests-shrink-frame-by-deleted-window-width-on-window-system ()
  (test-helper-seed "shrink-expand-frame-width")
  (dotimes (_ 20)
    (shrink-expand-frame-tests--with-windows (+ 2 (random 2))
      (let* ((window (selected-window))
             (neighbour (window-in-direction 'right window nil nil t))
             (deleted-width (window-total-width neighbour))
             (frame-width (frame-width))
             (window-system 'ns))
        (shrink-expand-frame-tests--recording-frame-width widths
          (shrink-frame-horizontally 'right window)
          (test-helper-check (format "frame shrinks by the %d columns of the deleted window"
                                     deleted-width)
            (equal widths (list (- frame-width deleted-width)))))))))

(ert-deftest shrink-expand-frame-tests-shrink-keeps-frame-width-without-window-system ()
  (shrink-expand-frame-tests--with-windows 2
    (let ((window-system nil))
      (shrink-expand-frame-tests--recording-frame-width widths
        (shrink-frame-horizontally 'right)
        (test-helper-check-not "without a window system the frame is not resized"
          widths)))))

(ert-deftest shrink-expand-frame-tests-is-fullwidth-recognises-fullscreen-states ()
  (dolist (state '(fullboth fullwidth maximized fullheight nil))
    (cl-letf (((symbol-function 'frame-parameter)
               (lambda (_frame parameter) (and (eq parameter 'fullscreen) state))))
      (test-helper-check (format "fullscreen state %s is classified correctly" state)
        (eq (and (shrink-expand-frame--is-fullwidth) t)
            (and (memq state '(fullboth fullwidth maximized)) t))))))

(defun shrink-expand-frame-tests--move (left top frame-width display-width)
  "Run the move helper on a fake frame; return the position it set, or nil if none."
  (let ((position nil))
    (cl-letf (((symbol-function 'frame-pixel-width) (lambda (&rest _) frame-width))
              ((symbol-function 'display-pixel-width) (lambda (&rest _) display-width))
              ((symbol-function 'frame-parameter)
               (lambda (_frame parameter) (pcase parameter ('left left) ('top top))))
              ((symbol-function 'set-frame-position)
               (lambda (_frame x y) (setq position (list x y)))))
      (shrink-expand-frame--move-frame-left-if-needed))
    position))

(ert-deftest shrink-expand-frame-tests-move-left-leaves-contained-frames-alone ()
  (test-helper-seed "shrink-expand-frame-move-noop")
  (dotimes (_ 50)
    (let* ((display (+ 100 (random 3000)))
           (width (1+ (random display)))
           (left (random (1+ (- display width)))))
      (test-helper-check (format "frame at %d (width %d) inside a display of %d isn't moved"
                                 left width display)
        (null (shrink-expand-frame-tests--move left 7 width display))))))

(ert-deftest shrink-expand-frame-tests-move-left-pulls-frame-into-display ()
  (test-helper-seed "shrink-expand-frame-move")
  (dotimes (_ 50)
    (let* ((display (+ 100 (random 3000)))
           (width (1+ (random display)))
           (left (+ (- display width) 1 (random 500)))
           (top (random 500))
           (position (shrink-expand-frame-tests--move left top width display)))
      (test-helper-check (format "overflowing frame at %d (width %d, display %d) is moved"
                                 left width display)
        position)
      (test-helper-check "the moved frame's right edge is at the display's right edge"
        (= (+ (car position) width) display))
      (test-helper-check "the frame never moves right"
        (<= (car position) left))
      (test-helper-check "the vertical position is preserved"
        (= (cadr position) top)))))

(ert-deftest shrink-expand-frame-tests-move-left-never-goes-off-screen-left ()
  (test-helper-seed "shrink-expand-frame-move-wide")
  (dotimes (_ 50)
    (let* ((display (+ 100 (random 1000)))
           (width (+ display 1 (random 500)))
           (position (shrink-expand-frame-tests--move (random 200) 0 width display)))
      (test-helper-check (format "frame wider (%d) than the display (%d) is pinned at 0" width display)
        (equal position '(0 0))))))

(defmacro shrink-expand-frame-tests--expanding (graphic fullscreen split-result &rest body)
  "Run BODY with fake frame state; `events' collects what happened, in order.

GRAPHIC and FULLSCREEN fake the frame, SPLIT-RESULT is what `split-window' returns."
  (declare (indent 3))
  `(let ((events nil))
     (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) ,graphic))
               ((symbol-function 'frame-parameter)
                (lambda (_frame parameter) (and (eq parameter 'fullscreen) ,fullscreen)))
               ((symbol-function 'set-frame-width)
                (lambda (_frame width &rest _) (setq events (append events (list (list 'width width))))))
               ((symbol-function 'shrink-expand-frame--move-frame-left-if-needed)
                (lambda (&rest _) (setq events (append events (list '(move))))))
               ((symbol-function 'split-window)
                (lambda (&rest _) (setq events (append events (list '(split))))
                  ,split-result)))
       ,@body)
     events))

(ert-deftest shrink-expand-frame-tests-expand-widens-frame-before-splitting ()
  (test-helper-seed "shrink-expand-frame-expand")
  (dotimes (_ 20)
    (shrink-expand-frame-tests--with-windows (1+ (random 2))
      (let* ((window (selected-window))
             (expected (+ (frame-width) (window-total-width window)))
             (events (shrink-expand-frame-tests--expanding t nil t
                       (expand-frame-horizontally 'right window))))
        (test-helper-check "frame is widened by the window's width, then moved, then split"
          (equal events `((width ,expected) (move) (split))))))))

(ert-deftest shrink-expand-frame-tests-expand-restores-width-when-split-fails ()
  (shrink-expand-frame-tests--with-windows 1
    (let* ((window (selected-window))
           (original (frame-width))
           (events (shrink-expand-frame-tests--expanding t nil nil
                     (expand-frame-horizontally 'right window))))
      (test-helper-check "a failed split puts the original frame width back"
        (equal (car (last events)) (list 'width original))))))

(ert-deftest shrink-expand-frame-tests-expand-only-splits-without-graphics ()
  (shrink-expand-frame-tests--with-windows 1
    (test-helper-check "on a tty the frame is left alone and the window is just split"
      (equal (shrink-expand-frame-tests--expanding nil nil t
               (expand-frame-horizontally 'right (selected-window)))
             '((split))))))

(ert-deftest shrink-expand-frame-tests-expand-only-splits-full-width-frames ()
  (test-helper-seed "shrink-expand-frame-fullwidth")
  (dolist (state '(fullboth fullwidth maximized))
    (shrink-expand-frame-tests--with-windows 1
      (test-helper-check (format "a %s frame is not resized" state)
        (equal (shrink-expand-frame-tests--expanding t state t
                 (expand-frame-horizontally 'right (selected-window)))
               '((split)))))))

(ert-deftest shrink-expand-frame-tests-expand-then-shrink-restores-window-count ()
  (test-helper-seed "shrink-expand-frame-roundtrip")
  (dotimes (_ 20)
    (let ((count (1+ (random 2))))
      (shrink-expand-frame-tests--with-windows count
        (let ((direction (nth (random 2) '(left right))))
          (expand-frame-horizontally direction)
          (shrink-frame-horizontally direction)
          (test-helper-check (format "expanding then shrinking %d windows is a round trip" count)
            (= (length (window-list)) count)))))))

(provide 'shrink-expand-frame-tests)
;;; shrink-expand-frame-tests.el ends here
