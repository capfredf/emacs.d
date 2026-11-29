;;; ffyq-inline-tag-test.el --- Tests for ffyq inline tags  -*- lexical-binding: t; -*-

;; Run from site-lisp/ffyq-mode/:
;;   emacs -Q --batch -L . -l test/ffyq-inline-tag-test.el -f ert-run-tests-batch-and-exit
;; The rg test needs consult (via package.el) and the rg executable; it is
;; skipped when either is missing.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'ffyq-mode)

(defun ffyq-test--tag-at (content marker)
  "Return the inline tag at the first occurrence of MARKER in CONTENT.
Point is placed at the start of MARKER, which is removed from the buffer."
  (with-temp-buffer
    (insert content)
    (org-mode)
    (goto-char (point-min))
    (search-forward marker)
    (replace-match "")
    (ffyq-inline-tag-at-point)))

;;; Tag at point

(ert-deftest ffyq-inline-tag-detected ()
  (should (equal (ffyq-test--tag-at "|#emacs at line start\n" "|") "emacs"))
  (should (equal (ffyq-test--tag-at "some text #em|acs here\n" "|") "emacs"))
  (should (equal (ffyq-test--tag-at "* Heading #type-the|ory\n" "|") "type-theory"))
  (should (equal (ffyq-test--tag-at "x\t#a_b|2\n" "|") "a_b2")))

(ert-deftest ffyq-inline-tag-picks-the-tag-under-point ()
  (should (equal (ffyq-test--tag-at "#first and #sec|ond\n" "|") "second"))
  (should (equal (ffyq-test--tag-at "#fi|rst and #second\n" "|") "first")))

(ert-deftest ffyq-inline-tag-point-just-off-the-tag ()
  (should (equal (ffyq-test--tag-at "text |#emacs\n" "|") "emacs")) ; on the #
  (should-not (ffyq-test--tag-at "text| #emacs\n" "|"))   ; on the space before
  (should-not (ffyq-test--tag-at "text #emacs| more\n" "|")))

(ert-deftest ffyq-inline-tag-not-a-tag ()
  (should-not (ffyq-test--tag-at "#+ti|tle: Notes\n" "|"))
  (should-not (ffyq-test--tag-at "# a com|ment\n" "|"))
  (should-not (ffyq-test--tag-at "see a#b|c\n" "|"))
  (should-not (ffyq-test--tag-at "go [[file:x.org::#cus|tom-id]]\n" "|"))
  (should-not (ffyq-test--tag-at "#1|23 is a number\n" "|")))

(ert-deftest ffyq-inline-tag-ignored-in-code-blocks ()
  (should-not (ffyq-test--tag-at "#+begin_src c\n#incl|ude <stdio.h>\n#+end_src\n" "|"))
  (should-not (ffyq-test--tag-at "#+begin_example\n#exa|mple\n#+end_example\n" "|"))
  (should (equal (ffyq-test--tag-at "#+begin_quote\n#quo|ted\n#+end_quote\n" "|")
                 "quoted")))

;;; C-c C-o

(defvar consult-ripgrep-args)
(defvar consult-async-split-style)
(defvar consult-async-split-styles-alist)

(defmacro ffyq-test--capturing-search (var &rest body)
  "Run BODY with `consult-ripgrep' stubbed; collect its calls in VAR."
  (declare (indent 1))
  `(let ((,var '())
         (consult-ripgrep-args "rg"))
     (cl-letf (((symbol-function 'require)
                (let ((orig (symbol-function 'require)))
                  (lambda (feature &rest args)
                    (unless (eq feature 'consult) (apply orig feature args)))))
               ((symbol-function 'consult-ripgrep)
                (lambda (dir input)
                  (push (list dir input default-directory
                              consult-async-split-style)
                        ,var))))
       ,@body)))

(ert-deftest ffyq-inline-tag-open-searches-the-tag ()
  (let ((ffyq-directory "/tmp/brain/"))
    (ffyq-test--capturing-search calls
      (with-temp-buffer
        (insert "Look at #emacs here\n")
        (org-mode)
        (goto-char (point-min))
        (search-forward "#em")
        (org-open-at-point)
        (should (equal calls
                       `(("/tmp/brain/"
                          ,(ffyq--inline-tag-search-input "emacs")
                          "/tmp/brain/"
                          none))))))))

(ert-deftest ffyq-inline-tag-open-falls-through-off-tag ()
  (ffyq-test--capturing-search calls
    (with-temp-buffer
      (insert "plain text\n")
      (org-mode)
      (goto-char (point-min))
      (should-not (ffyq--open-inline-tag))
      (should-not calls))))

(ert-deftest ffyq-inline-tag-search-input-shape ()
  (should (equal (ffyq--inline-tag-search-input "type-theory")
                 "\\(^\\|[[:space:]]\\)#type-theory\\([^[:alnum:]_-]\\|$\\)")))

;;; The regexp as rg sees it

(ert-deftest ffyq-inline-tag-consult-sends-whole-pattern ()
  "Consult's input splitting, under the style the search binds, keeps the
pattern intact.  (With the default perl style consult prefixes `#' and
cuts the pattern at the tag's own `#'.)"
  (package-initialize)
  (skip-unless (require 'consult nil t))
  (let (style)
    (ffyq-test--capturing-search calls
      (ffyq-search-inline-tag "hello")
      (setq style (nth 3 (car calls))))
    (let* ((input (ffyq--inline-tag-search-input "hello"))
           (plist (alist-get style consult-async-split-styles-alist))
           (initial (plist-get plist :initial))
           (shown (if initial (concat (string initial) input) input)))
      (should (equal (car (funcall (plist-get plist :function) shown plist))
                     input)))))

(ert-deftest ffyq-inline-tag-rg-matches-exact-tag ()
  (skip-unless (executable-find "rg"))
  (package-initialize)
  (skip-unless (require 'consult nil t))
  (let* ((rg-re (consult--convert-regexp (ffyq--inline-tag-search-input "type")
                                         'extended))
         (file (make-temp-file "ffyq-tag" nil ".org"
                               (concat "#type at start\n"
                                       "middle #type, then punctuation\n"
                                       "end #type\n"
                                       "longer #type-theory\n"
                                       "glued a#type\n"
                                       "other #types\n"))))
    (unwind-protect
        (should (equal (process-lines "rg" "--no-filename" "-e" rg-re file)
                       '("#type at start"
                         "middle #type, then punctuation"
                         "end #type")))
      (delete-file file))))

(provide 'ffyq-inline-tag-test)
;;; ffyq-inline-tag-test.el ends here
