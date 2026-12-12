;;; github-at-point-tests.el --- Tests for github-at-point. -*- lexical-binding: t -*-

;; Author: Shay Elkin <shay@elkin.io>
;; SPDX-License-Identifier: MIT

;; This file is not part of GNU Emacs.

;;; Commentary:

;;; Code:

(require 'test-helper)
(require 'github-at-point)

(defconst github-at-point-tests--github-templates
  '("git@github.com:%s/%s.git" "git@github.com:%s/%s" "github.com:%s/%s.git"
    "https://github.com/%s/%s.git" "https://github.com/%s/%s" "https://github.com/%s/%s/"
    "https://github.com/%s/%s.git/" "http://github.com/%s/%s.git"
    "https://user@github.com/%s/%s.git" "https://user:token@github.com/%s/%s"
    "ssh://git@github.com/%s/%s.git" "ssh://git@github.com:22/%s/%s.git"
    "git://github.com/%s/%s.git")
  "Ways a GitHub remote can be spelled.")

(defconst github-at-point-tests--other-templates
  '("git@gitlab.com:%s/%s.git" "https://example.org/%s/%s.git" "/srv/git/%s/%s" "ssh://host/%s/%s"
    ;; Hosts that merely contain "github.com".
    "https://github.com.evil.org/%s/%s.git" "https://evil.org/github.com/%s/%s.git"
    "https://evil.org/?u=github.com/%s/%s.git" "git@gitlab.com:github.com/%s/%s.git"
    "https://notgithub.com/%s/%s.git" "https://github.company.com/%s/%s.git"
    "https://githubXcom/%s/%s.git" "/srv/github.com/%s/%s")
  "Remotes that aren't hosted on GitHub.")

(defun github-at-point-tests--name ()
  "Random owner or repository name, possibly with dots, uppercase and digits."
  (concat (test-helper-random-string 1 1 "abcXYZ019")
          (test-helper-random-string 0 8 "abcdefghijklmnopqrstuvwxyzXYZ0123456789-_.")
          (test-helper-random-string 1 1 "abcXYZ019")))

(defun github-at-point-tests--url (templates)
  "A random URL from TEMPLATES with random owner and repository."
  (format (nth (random (length templates)) templates)
          (github-at-point-tests--name) (github-at-point-tests--name)))

(defun github-at-point-tests--remotes (urls)
  "Number URLS into an alist of (NAME . URL) remotes."
  (let ((i -1))
    (mapcar (lambda (url) (cons (format "r%d" (cl-incf i)) url)) urls)))

;;; Pure URL handling

(ert-deftest github-at-point-tests-base-url-for-known-spellings ()
  (dolist (case '(("git@github.com:o/r.git" . "https://github.com/o/r")
                  ("git@github.com:o/r" . "https://github.com/o/r")
                  ("github.com:o/r.git" . "https://github.com/o/r")
                  ("https://github.com/o/r" . "https://github.com/o/r")
                  ("https://github.com/o/r.git" . "https://github.com/o/r")
                  ("https://github.com/o/r/" . "https://github.com/o/r")
                  ("https://github.com/o/r.git/" . "https://github.com/o/r")
                  ("http://github.com/o/r.git" . "https://github.com/o/r")
                  ("https://user@github.com/o/r.git" . "https://github.com/o/r")
                  ("https://user:tok@github.com/o/r" . "https://github.com/o/r")
                  ("ssh://git@github.com/o/r.git" . "https://github.com/o/r")
                  ("ssh://git@github.com:22/o/r.git" . "https://github.com/o/r")
                  ("git://github.com/o/r.git" . "https://github.com/o/r")
                  ("git@GitHub.com:O/R.git" . "https://github.com/O/R")
                  ("git@github.com:o/x.github.io.git" . "https://github.com/o/x.github.io")
                  ("git@github.com:o/foo.git.git" . "https://github.com/o/foo.git")
                  ("git@github.com:o/r.js" . "https://github.com/o/r.js")
                  ("git@github.com:o/r-1_2.x" . "https://github.com/o/r-1_2.x")))
    (test-helper-check (format "%s maps to %s" (car case) (cdr case))
      (equal (github-at-point--base-url (car case)) (cdr case)))))

(ert-deftest github-at-point-tests-base-url-is-https-github-for-any-spelling ()
  (test-helper-seed "github-at-point-base-url")
  (dotimes (_ 200)
    (let* ((owner (github-at-point-tests--name))
           (repo (github-at-point-tests--name))
           (template (nth (random (length github-at-point-tests--github-templates))
                          github-at-point-tests--github-templates))
           (remote (format template owner repo)))
      (test-helper-check (format "%s maps to the https URL of %s/%s" remote owner repo)
        (equal (github-at-point--base-url remote)
               (format "https://github.com/%s/%s" owner repo))))))

(ert-deftest github-at-point-tests-base-url-rejects-other-hosts-and-shapes ()
  (dolist (remote '("" " " "\n" "github.com" "github.com:" "github.com:o" "https://github.com/"
                    "https://github.com/o" "https://github.com//r" "git@github.com:o/r/extra.git"
                    "https://github.com/o/r.git?x=1" "https://github.com/o/r#frag"
                    " https://github.com/o/r" "https://github.com/o/r\n"
                    "https://github.com.evil.org/o/r.git" "https://gitlab.com/github.com/r.git"
                    "https://evil.org/?u=github.com/o/r.git" "https://notgithub.com/o/r"
                    "https://github.company.com/o/r" "git@gitlab.com:o/r.git"
                    "/srv/git/github.com/o/r" "file:///github.com/o/r" "ftp://github.com/o/r"
                    "https://evil@github.com@evil.org/o/r"))
    (test-helper-check-not (format "%S isn't a GitHub repository URL" remote)
      (github-at-point--base-url remote))))

(ert-deftest github-at-point-tests-base-url-rejects-every-other-host-template ()
  (test-helper-seed "github-at-point-other")
  (dotimes (_ 100)
    (let ((remote (github-at-point-tests--url github-at-point-tests--other-templates)))
      (test-helper-check-not (format "%s isn't hosted on GitHub" remote)
        (github-at-point--base-url remote)))))

;;; Running git

(ert-deftest github-at-point-tests-git-returns-output-lines ()
  (test-helper-with-repo (dir nil)
    (test-helper-check "output is split into non-empty lines"
      (equal (github-at-point--git "rev-parse" "--show-toplevel")
             (list (directory-file-name dir))))))

(ert-deftest github-at-point-tests-git-failure-is-nil ()
  (test-helper-with-plain-dir dir
    (test-helper-check-not "a failing git command outside a repository yields nil"
      (github-at-point--git "rev-parse" "HEAD"))))

(ert-deftest github-at-point-tests-git-failure-with-output-is-nil ()
  (test-helper-with-repo (dir nil)
    (with-temp-file (expand-file-name "f" dir) (insert "one\n"))
    (test-helper-git dir "add" "f")
    (test-helper-git dir "commit" "-q" "-m" "f")
    (with-temp-file (expand-file-name "f" dir) (insert "two\n"))
    (test-helper-check-not "a command that prints a diff but exits 1 is a failure, not output"
      (github-at-point--git "diff" "--exit-code"))))

(ert-deftest github-at-point-tests-git-missing-executable-is-nil ()
  (let ((exec-path nil))
    (test-helper-check-not "without git on `exec-path' the result is nil rather than an error"
      (github-at-point--git "rev-parse" "HEAD"))))

(ert-deftest github-at-point-tests-git-unusable-executable-is-nil ()
  (test-helper-with-plain-dir dir
    (let ((exec-path (list dir)))
      (with-temp-file (expand-file-name "git" dir) (insert "#!/bin/sh\n"))
      (set-file-modes (expand-file-name "git" dir) #o644)
      (test-helper-check-not "a `git' that isn't executable gives nil rather than a permission error"
        (github-at-point--git "rev-parse" "HEAD")))))

(ert-deftest github-at-point-tests-git-in-a-missing-directory-is-nil ()
  (let ((default-directory (file-name-as-directory (expand-file-name "no-such-dir" temporary-file-directory))))
    (test-helper-check-not "running git where default-directory doesn't exist gives nil"
      (github-at-point--git "rev-parse" "HEAD"))))

(ert-deftest github-at-point-tests-ignores-git-variables-of-the-environment ()
  (let ((process-environment (append '("GIT_DIR=/nonexistent" "GIT_WORK_TREE=/nonexistent"
                                       "GIT_INDEX_FILE=/nonexistent")
                                     process-environment)))
    (test-helper-with-repo (dir '(("origin" . "https://github.com/a/b.git")))
      (test-helper-check "the helper isolates tests from GIT_DIR and friends"
        (equal (github-at-point--remote-url) "https://github.com/a/b.git")))))

;;; Choosing a remote

(ert-deftest github-at-point-tests-remote-url-nil-without-remotes ()
  (test-helper-with-repo (dir nil)
    (test-helper-check-not "a repository without remotes has no GitHub URL"
      (github-at-point--remote-url))))

(ert-deftest github-at-point-tests-remote-url-nil-outside-repo ()
  (test-helper-with-plain-dir dir
    (test-helper-check-not "outside a repository there is no GitHub URL"
      (github-at-point--remote-url))))

(ert-deftest github-at-point-tests-remote-url-skips-non-github-remotes ()
  (test-helper-seed "github-at-point-skip")
  (dotimes (_ 6)
    (let ((urls (cl-loop repeat (1+ (random 4))
                         collect (github-at-point-tests--url
                                  github-at-point-tests--other-templates))))
      (test-helper-with-repo (dir (github-at-point-tests--remotes urls))
        (test-helper-check-not (format "remotes %S contain no GitHub host" urls)
          (github-at-point--remote-url))))))

(ert-deftest github-at-point-tests-remote-url-picks-first-github-remote ()
  (test-helper-seed "github-at-point-first")
  (dotimes (_ 6)
    (let* ((before (cl-loop repeat (random 3)
                            collect (github-at-point-tests--url
                                     github-at-point-tests--other-templates)))
           (first-github (github-at-point-tests--url github-at-point-tests--github-templates))
           (after (cl-loop repeat (random 3)
                           collect (github-at-point-tests--url
                                    (append github-at-point-tests--github-templates
                                            github-at-point-tests--other-templates))))
           (urls (append before (list first-github) after)))
      (test-helper-with-repo (dir (github-at-point-tests--remotes urls))
        (test-helper-check (format "first GitHub remote of %S is %s" urls first-github)
          (equal (github-at-point--remote-url) first-github))))))

(ert-deftest github-at-point-tests-remote-url-handles-duplicates-and-dotted-names ()
  (test-helper-with-repo (dir '(("my.remote" . "https://example.org/a/b.git")
                                ("up.stream" . "git@github.com:a/b.git")
                                ("again" . "git@github.com:a/b.git")))
    (test-helper-check "remotes with dots in their names and duplicate URLs are fine"
      (equal (github-at-point--remote-url) "git@github.com:a/b.git"))))

;;; Links

(cl-defun github-at-point-tests--link (remote path &key (lines 3) (line lines) via-symlink narrow)
  "Link made for PATH in a repository whose origin is REMOTE; returns (REV . LINK-OR-NIL).

The file has LINES lines and point is in the middle of line LINE.  With VIA-SYMLINK the
file is visited through a symlink to the repository.  With NARROW the buffer is narrowed
to start at line LINE."
  (test-helper-with-repo (dir (list (cons "origin" remote)))
    (let ((file (expand-file-name path dir)))
      (make-directory (file-name-directory file) t)
      (with-temp-file file (dotimes (i lines) (insert (format "line %d\n" (1+ i)))))
      (test-helper-git dir "add" "--" path)
      (test-helper-git dir "commit" "-q" "-m" "file")
      (let* ((rev (car (github-at-point--git "rev-parse" "HEAD")))
             (link (concat (directory-file-name dir) "-link"))
             (visited (if via-symlink
                          (progn (make-symbolic-link dir link)
                                 (expand-file-name path link))
                        file)))
        (unwind-protect
            (with-current-buffer (find-file-noselect visited)
              (unwind-protect
                  (progn (goto-char (point-min))
                         (forward-line (1- line))
                         (forward-char 2)
                         (when narrow (narrow-to-region (line-beginning-position) (point-max)))
                         (cons rev (github-at-point)))
                (kill-buffer)))
          (when via-symlink (delete-file link)))))))

(defun github-at-point-tests--expect (result owner repo path line)
  "The link expected in RESULT, a (REV . LINK) pair, for OWNER/REPO, PATH and LINE."
  (format "https://github.com/%s/%s/blob/%s/%s#L%d" owner repo (car result) path line))

(ert-deftest github-at-point-tests-link-for-every-remote-spelling ()
  (test-helper-seed "github-at-point-link")
  (dolist (template github-at-point-tests--github-templates)
    (let* ((owner (github-at-point-tests--name))
           (repo (github-at-point-tests--name))
           (lines (1+ (random 20)))
           (result (github-at-point-tests--link (format template owner repo) "sub/file.txt"
                                                :lines lines)))
      (test-helper-check (format "%s gives an https link with commit, path and line %d" template lines)
        (equal (cdr result) (github-at-point-tests--expect result owner repo "sub/file.txt" lines))))))

(ert-deftest github-at-point-tests-link-line-is-point-line ()
  (test-helper-seed "github-at-point-line")
  (dotimes (_ 4)
    (let* ((lines (+ 2 (random 30)))
           (line (1+ (random lines)))
           (result (github-at-point-tests--link "git@github.com:o/r.git" "f.txt"
                                                :lines lines :line line)))
      (test-helper-check (format "point on line %d of %d, mid-line, gives #L%d" line lines line)
        (equal (cdr result) (github-at-point-tests--expect result "o" "r" "f.txt" line))))))

(ert-deftest github-at-point-tests-link-line-ignores-narrowing ()
  (let ((result (github-at-point-tests--link "git@github.com:o/r.git" "f.txt"
                                             :lines 9 :line 4 :narrow t)))
    (test-helper-check "a narrowed buffer still links to the real line number"
      (equal (cdr result) (github-at-point-tests--expect result "o" "r" "f.txt" 4)))))

(ert-deftest github-at-point-tests-link-escapes-special-characters-in-the-path ()
  (dolist (case '(("a b.txt" . "a%20b.txt")
                  ("a#b.txt" . "a%23b.txt")
                  ("100%.txt" . "100%25.txt")
                  ("dir with space/x?y.txt" . "dir%20with%20space/x%3Fy.txt")
                  ("é日.txt" . "%C3%A9%E6%97%A5.txt")
                  ("a+b&c=d.txt" . "a%2Bb%26c%3Dd.txt")))
    (let ((result (github-at-point-tests--link "git@github.com:o/r.git" (car case))))
      (test-helper-check (format "file %S is linked as %s" (car case) (cdr case))
        (equal (cdr result) (github-at-point-tests--expect result "o" "r" (cdr case) 3))))))

(ert-deftest github-at-point-tests-link-through-symlinked-directory ()
  (let ((result (github-at-point-tests--link "git@github.com:o/r.git" "sub/f.txt"
                                             :via-symlink t)))
    (test-helper-check "visiting the file through a symlink to the repository gives the same link"
      (equal (cdr result) (github-at-point-tests--expect result "o" "r" "sub/f.txt" 3)))))

(ert-deftest github-at-point-tests-link-uses-the-files-repository-not-default-directory ()
  (test-helper-with-repo (other '(("origin" . "git@github.com:other/other.git")))
    (let ((result (github-at-point-tests--link "git@github.com:o/r.git" "f.txt")))
      (test-helper-check "the repository of the file decides, whatever default-directory the caller has"
        (equal (cdr result) (github-at-point-tests--expect result "o" "r" "f.txt" 3))))
    (test-helper-with-repo (dir '(("origin" . "git@github.com:o/r.git")))
      (let ((file (expand-file-name "f.txt" dir)))
        (with-temp-file file (insert "x\n"))
        (test-helper-git dir "add" "f.txt")
        (test-helper-git dir "commit" "-q" "-m" "f")
        (with-current-buffer (find-file-noselect file)
          (unwind-protect
              (let ((default-directory other))
                (test-helper-check "a buffer whose default-directory is another repository still works"
                  (string-prefix-p "https://github.com/o/r/blob/" (github-at-point))))
            (kill-buffer)))))))

(ert-deftest github-at-point-tests-link-nil-without-github-remote ()
  (dolist (remote '("https://example.org/a/b.git" "https://github.com.evil.org/a/b.git"
                    "https://evil.org/?u=github.com/a/b.git"))
    (test-helper-check-not (format "remote %s is not GitHub, so there is no link" remote)
      (cdr (github-at-point-tests--link remote "f.txt")))))

(ert-deftest github-at-point-tests-link-nil-for-file-outside-a-repository ()
  (test-helper-with-plain-dir dir
    (let ((file (expand-file-name "f.txt" dir)))
      (with-temp-file file (insert "x\n"))
      (with-current-buffer (find-file-noselect file)
        (unwind-protect
            (test-helper-check-not "a file that isn't in a repository has no link"
              (github-at-point))
          (kill-buffer))))))

(ert-deftest github-at-point-tests-link-nil-for-non-file-buffer ()
  (test-helper-with-repo (dir '(("origin" . "https://github.com/a/b.git")))
    (with-temp-buffer
      (test-helper-check-not "a buffer without a file has no link"
        (github-at-point)))))

(ert-deftest github-at-point-tests-link-nil-without-git ()
  (test-helper-with-repo (dir '(("origin" . "https://github.com/a/b.git")))
    (let ((file (expand-file-name "f.txt" dir)))
      (with-temp-file file (insert "x\n"))
      (with-current-buffer (find-file-noselect file)
        (unwind-protect
            (let ((exec-path nil))
              (test-helper-check-not "without git there is no link, and no error"
                (github-at-point)))
          (kill-buffer))))))

;;; Interactive use

(defun github-at-point-tests--call-interactively (remote)
  "Call `github-at-point' interactively in a file of a repository with REMOTE.

Returns (BROWSED . MESSAGES): the URLs given to `browse-url' and the messages shown."
  (let ((browsed nil) (messages nil))
    (test-helper-with-repo (dir (list (cons "origin" remote)))
      (let ((file (expand-file-name "f.txt" dir)))
        (with-temp-file file (insert "x\n"))
        (test-helper-git dir "add" "f.txt")
        (test-helper-git dir "commit" "-q" "-m" "f")
        (with-current-buffer (find-file-noselect file)
          (unwind-protect
              (cl-letf (((symbol-function 'browse-url) (lambda (url &rest _) (push url browsed)))
                        ((symbol-function 'message)
                         (lambda (format &rest args) (push (apply #'format format args) messages)))
                        (noninteractive nil))
                (call-interactively #'github-at-point))
            (kill-buffer)))))
    (cons (reverse browsed) (reverse messages))))

(ert-deftest github-at-point-tests-interactive-call-opens-the-link ()
  (let ((result (github-at-point-tests--call-interactively "git@github.com:o/r.git")))
    (test-helper-check "the link is opened in a browser exactly once"
      (and (= (length (car result)) 1)
           (string-prefix-p "https://github.com/o/r/blob/" (caar result))))
    (test-helper-check-not "no failure message is shown"
      (cdr result))))

(ert-deftest github-at-point-tests-interactive-call-reports-failure ()
  (let ((result (github-at-point-tests--call-interactively "https://example.org/a/b.git")))
    (test-helper-check-not "nothing is opened when there is no GitHub remote"
      (car result))
    (test-helper-check "the user is told why"
      (equal (cdr result) '("Can't find a GitHub hosted remote for the current buffer")))))

(ert-deftest github-at-point-tests-non-interactive-call-does-not-browse ()
  (let ((browsed nil))
    (cl-letf (((symbol-function 'browse-url) (lambda (&rest _) (setq browsed t))))
      (github-at-point-tests--link "git@github.com:o/r.git" "f.txt"))
    (test-helper-check-not "calling from Lisp only returns the URL"
      browsed)))

(provide 'github-at-point-tests)
;;; github-at-point-tests.el ends here
