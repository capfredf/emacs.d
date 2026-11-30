;;; ffyq-project-test.el --- Tests for ffyq-create-project  -*- lexical-binding: t; -*-

;; Run from site-lisp/ffyq-mode/:
;;   emacs -Q --batch -L . -l test/ffyq-project-test.el -f ert-run-tests-batch-and-exit

;;; Code:

(require 'ert)
(require 'ffyq-mode)

(defmacro ffyq-test--with-brain (&rest body)
  "Run BODY with `ffyq-directory' set to a fresh temporary directory."
  (declare (indent 0))
  `(let ((ffyq-directory (file-name-as-directory (make-temp-file "ffyq-brain" t))))
     (unwind-protect (progn ,@body)
       (dolist (b (buffer-list))
         (when (and (buffer-file-name b)
                    (string-prefix-p ffyq-directory (buffer-file-name b)))
           (kill-buffer b)))
       (delete-directory ffyq-directory t))))

(defun ffyq-test--file-string (file)
  (with-temp-buffer (insert-file-contents file) (buffer-string)))

(ert-deftest ffyq-project-creates-file-with-hammer-title ()
  (ffyq-test--with-brain
    (ffyq-create-project "My Cool Project!")
    (let ((file (expand-file-name "project/my-cool-project.org" ffyq-directory)))
      (should (equal (buffer-file-name) file))
      (should-not (buffer-modified-p))
      (should (string-match-p
               "\\`#\\+title: 🔨 My Cool Project!\n#\\+created: \\[[0-9-]+ [^]]+\\]\n\n\\'"
               (ffyq-test--file-string file))))))

(ert-deftest ffyq-project-title-keyword-is-read-by-org ()
  (ffyq-test--with-brain
    (ffyq-create-project "Rebuild")
    (should (equal (cadr (assoc "TITLE" (org-collect-keywords '("TITLE"))))
                   "🔨 Rebuild"))))

(ert-deftest ffyq-project-existing-file-is-not-overwritten ()
  (ffyq-test--with-brain
    (let ((file (expand-file-name "project/kept.org" ffyq-directory))
          (inhibit-message t))
      (make-directory (file-name-directory file) t)
      (write-region "original\n" nil file)
      (ffyq-create-project "Kept")
      (should (equal (buffer-file-name) file))
      (should (equal (ffyq-test--file-string file) "original\n")))))

(ert-deftest ffyq-project-empty-name-errors ()
  (ffyq-test--with-brain
    (should-error (ffyq-create-project "?!") :type 'user-error)))

(provide 'ffyq-project-test)
;;; ffyq-project-test.el ends here
