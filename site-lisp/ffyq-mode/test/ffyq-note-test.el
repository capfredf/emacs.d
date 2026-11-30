;;; ffyq-note-test.el --- Tests for ffyq-create-note  -*- lexical-binding: t; -*-

;; Run from site-lisp/ffyq-mode/:
;;   emacs -Q --batch -L . -l test/ffyq-note-test.el -f ert-run-tests-batch-and-exit

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'ffyq-mode)

(ert-deftest ffyq-note-file-name ()
  (should (equal (ffyq--title-to-file-name "Hello World") "Hello-World"))
  (should (equal (ffyq--title-to-file-name "  What's new, Emacs?  ") "Whats-new-Emacs"))
  (should (equal (ffyq--title-to-file-name "C++ & Rust: a comparison") "C-Rust-a-comparison"))
  (should (equal (ffyq--title-to-file-name "type-theory notes_v2") "type-theory-notes_v2"))
  (should (equal (ffyq--title-to-file-name "a\t\tb") "a-b"))
  (should (equal (ffyq--title-to-file-name "类型 理论") "类型-理论"))
  (should (equal (ffyq--title-to-file-name "?!") "")))

(defun ffyq-test--read-tags (input)
  "Return `ffyq--read-tags' for the typed INPUT."
  (cl-letf (((symbol-function 'read-string) (lambda (&rest _) input)))
    (ffyq--read-tags "Tags: ")))

(ert-deftest ffyq-note-read-tags ()
  (should (equal (ffyq-test--read-tags "emacs #org, type-theory") '("emacs" "org" "type-theory")))
  (should (equal (ffyq-test--read-tags "") nil))
  (should-error (ffyq-test--read-tags "1abc") :type 'user-error)
  (should-error (ffyq-test--read-tags "a.b") :type 'user-error))

(defmacro ffyq-test--in-temp-dir (dir &rest body)
  "Run BODY with DIR bound to a fresh temporary directory."
  (declare (indent 1))
  `(let ((,dir (make-temp-file "ffyq-note" t)))
     (unwind-protect (progn ,@body)
       (dolist (b (buffer-list))
         (when (and (buffer-file-name b) (string-prefix-p ,dir (buffer-file-name b)))
           (kill-buffer b)))
       (delete-directory ,dir t))))

(defun ffyq-test--file-string (file)
  (with-temp-buffer (insert-file-contents file) (buffer-string)))

(ert-deftest ffyq-note-creates-file ()
  (ffyq-test--in-temp-dir dir
    (let ((sub (expand-file-name "notes/new/" dir)))
      (ffyq-create-note sub "What's new, Emacs?" '("emacs" "news"))
      (let ((file (expand-file-name "Whats-new-Emacs.org" sub)))
        (should (equal (buffer-file-name) file))
        (should-not (buffer-modified-p))
        (should (string-match-p
                 "\\`#\\+title: What's new, Emacs\\?\n#\\+created: \\[[0-9-]+ [^]]+\\]\n#emacs #news\n\n\\'"
                 (ffyq-test--file-string file)))))))

(ert-deftest ffyq-note-without-tags ()
  (ffyq-test--in-temp-dir dir
    (ffyq-create-note dir "Plain" nil)
    (should (string-match-p "\\]\n\n\\'"
                            (ffyq-test--file-string (expand-file-name "Plain.org" dir))))))

(ert-deftest ffyq-note-tags-are-searchable ()
  "The tag line is recognized by the inline-tag code."
  (ffyq-test--in-temp-dir dir
    (ffyq-create-note dir "Tagged" '("emacs"))
    (goto-char (point-min))
    (search-forward "#ema")
    (should (equal (ffyq-inline-tag-at-point) "emacs"))))

(ert-deftest ffyq-note-existing-file-is-not-overwritten ()
  (ffyq-test--in-temp-dir dir
    (let ((file (expand-file-name "Kept.org" dir))
          (inhibit-message t))
      (write-region "original\n" nil file)
      (ffyq-create-note dir "Kept" '("x"))
      (should (equal (buffer-file-name) file))
      (should (equal (ffyq-test--file-string file) "original\n")))))

(ert-deftest ffyq-note-empty-title-errors ()
  (should-error (ffyq-create-note temporary-file-directory "?!" nil) :type 'user-error))

(provide 'ffyq-note-test)
;;; ffyq-note-test.el ends here
