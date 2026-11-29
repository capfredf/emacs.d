;;; ffyq-hide-done-test.el --- Tests for ffyq-hide-done-mode  -*- lexical-binding: t; -*-

;; Run from site-lisp/ffyq-mode/:
;;   emacs -Q --batch -L . -l test/ffyq-hide-done-test.el -f ert-run-tests-batch-and-exit

;;; Code:

(require 'ert)
(require 'ffyq-mode)

(defun ffyq-test--visible ()
  "Return the visible text of the current buffer."
  (let ((pos (point-min)) (out '()))
    (while (< pos (point-max))
      (let ((next (next-single-char-property-change pos 'invisible nil (point-max))))
        (unless (invisible-p pos)
          (push (buffer-substring-no-properties pos next) out))
        (setq pos next)))
    (apply #'concat (nreverse out))))

(defmacro ffyq-test--with-org (content &rest body)
  "Run BODY in an org buffer holding CONTENT, fully unfolded."
  (declare (indent 1))
  `(with-temp-buffer
     (insert ,content)
     (org-mode)
     (org-fold-show-all)
     (goto-char (point-min))
     ,@body))

(defun ffyq-test--goto (heading)
  "Move point to the heading line that is exactly HEADING."
  (goto-char (point-min))
  (re-search-forward (concat "^" (regexp-quote heading) "$")))

(defconst ffyq-test--doc
  "* Project
** TODO a
** DONE b
CLOSED: [2026-11-29 Sun]
*** TODO child of b
** TODO c
* Last
")

(ert-deftest ffyq-hide-done-hides-done-subtrees ()
  (ffyq-test--with-org ffyq-test--doc
    (ffyq-hide-done-mode 1)
    (should (equal (ffyq-test--visible)
                   "* Project\n** TODO a\n** TODO c\n* Last\n"))))

(ert-deftest ffyq-hide-done-survives-folding ()
  (ffyq-test--with-org ffyq-test--doc
    (ffyq-hide-done-mode 1)
    (let ((expected (ffyq-test--visible)))
      (ffyq-test--goto "* Project")
      (org-fold-hide-subtree)
      (org-fold-show-subtree)
      (should (equal (ffyq-test--visible) expected))
      (org-cycle-overview)
      (org-fold-show-all)
      (should (equal (ffyq-test--visible) expected)))))

(ert-deftest ffyq-hide-done-mode-off-restores-everything ()
  (ffyq-test--with-org ffyq-test--doc
    (ffyq-hide-done-mode 1)
    (ffyq-hide-done-mode -1)
    (should (equal (ffyq-test--visible) ffyq-test--doc))
    (should-not (seq-some (lambda (ov) (overlay-get ov 'ffyq-done))
                          (overlays-in (point-min) (point-max))))
    (should-not (memq 'ffyq-done buffer-invisibility-spec))))

(ert-deftest ffyq-hide-done-hides-on-state-change ()
  (ffyq-test--with-org ffyq-test--doc
    (ffyq-hide-done-mode 1)
    (ffyq-test--goto "** TODO c")
    (let ((inhibit-message t))
      (org-todo "DONE"))
    (should (equal (ffyq-test--visible) "* Project\n** TODO a\n* Last\n"))))

(ert-deftest ffyq-hide-done-no-update-after-mode-off ()
  (ffyq-test--with-org ffyq-test--doc
    (ffyq-hide-done-mode 1)
    (ffyq-hide-done-mode -1)
    (ffyq-test--goto "** TODO c")
    (let ((inhibit-message t))
      (org-todo "DONE"))
    (should (string-match-p "^\\*\\* DONE c$" (ffyq-test--visible)))))

(ert-deftest ffyq-hide-done-buffer-edges ()
  "A done heading at the very top, and one at the end without a newline."
  (ffyq-test--with-org "* DONE first\nbody\n* Middle\n* DONE last\nno newline"
    (ffyq-hide-done-mode 1)
    ;; The top heading takes its trailing newline; the last one takes the
    ;; newline before it.  Either way no blank line is left.
    (should (equal (ffyq-test--visible) "* Middle"))))

(ert-deftest ffyq-hide-done-custom-done-keywords ()
  (ffyq-test--with-org
      "#+TODO: TODO | DONE CANCELED\n* TODO keep\n* CANCELED drop\n* DONE drop too\n* TODO keep too\n"
    (ffyq-hide-done-mode 1)
    (should (equal (ffyq-test--visible)
                   "#+TODO: TODO | DONE CANCELED\n* TODO keep\n* TODO keep too\n"))))

(ert-deftest ffyq-hide-done-keyword-must-be-whole-word ()
  (ffyq-test--with-org "* DONEISH not done\n* DONE\n* TODO x\n"
    (ffyq-hide-done-mode 1)
    (should (equal (ffyq-test--visible) "* DONEISH not done\n* TODO x\n"))))

(ert-deftest ffyq-hide-done-refresh-picks-up-manual-edits ()
  (ffyq-test--with-org ffyq-test--doc
    (ffyq-hide-done-mode 1)
    (ffyq-test--goto "** TODO a")
    (replace-match "** DONE a")
    (ffyq-hide-done-refresh)
    (should (equal (ffyq-test--visible) "* Project\n** TODO c\n* Last\n"))))

(ert-deftest ffyq-hide-done-refresh-does-not-stack-overlays ()
  (ffyq-test--with-org ffyq-test--doc
    (ffyq-hide-done-mode 1)
    (ffyq-hide-done-refresh)
    (ffyq-hide-done-refresh)
    (should (= 1 (seq-count (lambda (ov) (overlay-get ov 'ffyq-done))
                            (overlays-in (point-min) (point-max)))))))

(ert-deftest ffyq-hide-done-respects-narrowing ()
  "Refreshing inside a narrowed buffer still covers the whole buffer."
  (ffyq-test--with-org ffyq-test--doc
    (ffyq-test--goto "* Last")
    (org-narrow-to-subtree)
    (ffyq-hide-done-mode 1)
    (widen)
    (should (equal (ffyq-test--visible)
                   "* Project\n** TODO a\n** TODO c\n* Last\n"))))

(provide 'ffyq-hide-done-test)
;;; ffyq-hide-done-test.el ends here
