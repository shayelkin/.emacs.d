;;; github-at-point-tests.el --- Tests for github-at-point. -*- lexical-binding: t -*-

;;; Commentary:

;;; Code:

(require 'test-helper)
(require 'github-at-point)

(defconst github-at-point-tests--github-url-templates
  '("git@github.com:%s/%s.git" "https://github.com/%s/%s.git"
    "git@github.com:%s/%s" "https://github.com/%s/%s")
  "Ways a GitHub remote can be spelled.")

(defconst github-at-point-tests--other-url-templates
  '("git@gitlab.com:%s/%s.git" "https://example.org/%s/%s.git" "/srv/git/%s/%s" "ssh://host/%s/%s")
  "Remotes that aren't hosted on GitHub.")

(defun github-at-point-tests--name ()
  "Random owner or repository name."
  (test-helper-random-string 1 8 "abcdefghijklmnopqrstuvwxyz0123456789-_"))

(defun github-at-point-tests--url (templates)
  "A random URL from TEMPLATES with random owner and repository."
  (format (nth (random (length templates)) templates)
          (github-at-point-tests--name) (github-at-point-tests--name)))

(defun github-at-point-tests--remotes (urls)
  "Number URLS into an alist of (NAME . URL) remotes."
  (let ((i -1))
    (mapcar (lambda (url) (cons (format "r%d" (cl-incf i)) url)) urls)))

(ert-deftest github-at-point-tests-git-returns-output-lines ()
  (test-helper-with-repo (dir nil)
    (test-helper-check "output is split into non-empty lines"
      (equal (github-at-point--git "rev-parse" "--show-toplevel")
             (list (directory-file-name dir))))))

(ert-deftest github-at-point-tests-git-failure-is-nil ()
  (test-helper-with-plain-dir dir
    (test-helper-check-not "a failing git command outside a repository yields nil"
      (github-at-point--git "rev-parse" "HEAD"))))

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
                                  github-at-point-tests--other-url-templates))))
      (test-helper-with-repo (dir (github-at-point-tests--remotes urls))
        (test-helper-check-not (format "remotes %S contain no GitHub host" urls)
          (github-at-point--remote-url))))))

(ert-deftest github-at-point-tests-remote-url-picks-first-github-remote ()
  (test-helper-seed "github-at-point-first")
  (dotimes (_ 6)
    (let* ((before (cl-loop repeat (random 3)
                            collect (github-at-point-tests--url
                                     github-at-point-tests--other-url-templates)))
           (first-github (github-at-point-tests--url github-at-point-tests--github-url-templates))
           (after (cl-loop repeat (random 3)
                           collect (github-at-point-tests--url
                                    (append github-at-point-tests--github-url-templates
                                            github-at-point-tests--other-url-templates))))
           (urls (append before (list first-github) after)))
      (test-helper-with-repo (dir (github-at-point-tests--remotes urls))
        (test-helper-check (format "first GitHub remote of %S is %s" urls first-github)
          (equal (github-at-point--remote-url) first-github))))))

(defun github-at-point-tests--link (remote lines)
  "Link generated for a file with LINES lines in a repo with REMOTE, point at its last line."
  (test-helper-with-repo (dir (list (cons "origin" remote)))
    (let ((file (expand-file-name "sub/file.txt" dir)))
      (make-directory (file-name-directory file))
      (with-temp-file file (dotimes (_ lines) (insert "x\n")))
      (test-helper-git dir "add" "sub/file.txt")
      (test-helper-git dir "commit" "-q" "-m" "file")
      (let ((rev (car (github-at-point--git "rev-parse" "HEAD"))))
        (with-current-buffer (find-file-noselect file)
          (unwind-protect
              (progn (goto-char (point-min))
                     (forward-line (1- lines))
                     (cons rev (github-at-point)))
            (kill-buffer)))))))

(ert-deftest github-at-point-tests-link-for-dot-git-remotes ()
  (test-helper-seed "github-at-point-link")
  (dolist (template '("git@github.com:%s/%s.git" "https://github.com/%s/%s.git"))
    (dotimes (_ 3)
      (let* ((owner (github-at-point-tests--name))
             (repo (github-at-point-tests--name))
             (lines (1+ (random 20)))
             (result (github-at-point-tests--link (format template owner repo) lines)))
        (test-helper-check (format "%s link uses https URL, commit, path and line %d" template lines)
          (equal (cdr result)
                 (format "https://github.com/%s/%s/blob/%s/sub/file.txt#L%d"
                         owner repo (car result) lines)))))))

(ert-deftest github-at-point-tests-link-for-remotes-without-dot-git ()
  (test-helper-seed "github-at-point-nogit")
  (dolist (template '("git@github.com:%s/%s" "https://github.com/%s/%s"))
    (let* ((owner (github-at-point-tests--name))
           (repo (github-at-point-tests--name))
           (result (github-at-point-tests--link (format template owner repo) 3)))
      (test-helper-check (format "%s remote still produces an https GitHub link" template)
        (equal (cdr result)
               (format "https://github.com/%s/%s/blob/%s/sub/file.txt#L3"
                       owner repo (car result)))))))

(ert-deftest github-at-point-tests-link-nil-without-github-remote ()
  (test-helper-with-repo (dir '(("origin" . "https://example.org/a/b.git")))
    (let ((file (expand-file-name "f.txt" dir)))
      (with-temp-file file (insert "x\n"))
      (with-current-buffer (find-file-noselect file)
        (unwind-protect
            (test-helper-check-not "no GitHub remote means no link"
              (github-at-point))
          (kill-buffer))))))

(ert-deftest github-at-point-tests-link-nil-for-non-file-buffer ()
  (test-helper-with-repo (dir '(("origin" . "https://github.com/a/b.git")))
    (with-temp-buffer
      (test-helper-check-not "a buffer without a file has no link"
        (github-at-point)))))

(provide 'github-at-point-tests)
;;; github-at-point-tests.el ends here
