;;; ffyq-mode.el --- Personal PKM and task management on top of org-mode  -*- lexical-binding: t; -*-

;;; Commentary:

;; Layout under `ffyq-directory':
;;   inbox.org, misc.org      agenda files
;;   project/*.org            one file per project, also agenda files
;;   other folders            notes, searched but not part of the agenda

;;; Code:

(require 'org)
(require 'transient)

(defgroup ffyq nil
  "Personal PKM and task management."
  :group 'org)

(defcustom ffyq-directory "~/notes/"
  "Root directory of notes and tasks."
  :type 'directory)

(defcustom ffyq-project-subdirectory "projects/"
  "Subdirectory of `ffyq-directory' holding project files."
  :type 'string)

(defun ffyq-project-directory ()
  "Return the absolute directory holding project files."
  (file-name-as-directory
   (expand-file-name ffyq-project-subdirectory ffyq-directory)))

(defun ffyq--slugify (name)
  "Turn NAME into a file-name-friendly slug."
  (let ((slug (downcase (replace-regexp-in-string "[^[:alnum:]]+" "-" name))))
    (string-trim slug "-+" "-+")))

;;;###autoload
(defun ffyq-create-project (name)
  "Create a project file for NAME under `ffyq-project-directory' and visit it.
If the file already exists, just visit it."
  (interactive "sProject name: ")
  (let ((slug (ffyq--slugify name)))
    (when (string-empty-p slug)
      (user-error "Project name must contain letters or digits"))
    (let* ((dir (ffyq-project-directory))
           (file (expand-file-name (concat slug ".org") dir)))
      (make-directory dir t)
      (if (file-exists-p file)
          (progn (find-file file)
                 (message "Project already exists: %s" (abbreviate-file-name file)))
        (find-file file)
        (insert (format "#+title: 🔨 %s\n#+created: %s\n\n"
                        name
                        (format-time-string (org-time-stamp-format nil t))))
        (save-buffer)))))

;;; Journal

(defcustom ffyq-journal-subdirectory "journals/"
  "Subdirectory of `ffyq-directory' holding daily journals."
  :type 'string)

(defcustom ffyq-journal-file-format "%Y-W%V-%m%d.org"
  "`format-time-string' format for journal file names."
  :type 'string)

(defcustom ffyq-journal-header "#+title: %m/%d/%Y \n#+created: %Y-%m-%d\n"
  "`format-time-string' format for the header of a new journal file."
  :type 'string)

(defcustom ffyq-journal-template "daily-journal-template.org"
  "Template inserted after the header of a new journal file.
Relative to the journal directory.  Nil or a missing file means no template."
  :type '(choice (const :tag "None" nil) file))

(defun ffyq-journal-directory ()
  "Return the absolute directory holding journal files."
  (file-name-as-directory
   (expand-file-name ffyq-journal-subdirectory ffyq-directory)))

(defvar-local ffyq-journal--time nil
  "Date of the journal in the current buffer, set when visited via ffyq.")

(defun ffyq-journal--visit (time save)
  "Visit the journal for TIME, filling in header and template if it is new.
If SAVE is non-nil, write a new file to disk right away; otherwise leave
it unmodified, so it only reaches disk once you edit and save it."
  (let* ((dir (ffyq-journal-directory))
         (file (expand-file-name (format-time-string ffyq-journal-file-format time) dir))
         (template (and ffyq-journal-template
                        (expand-file-name ffyq-journal-template dir))))
    (make-directory dir t)
    (find-file file)
    (setq ffyq-journal--time time)
    (when (= (buffer-size) 0)
      (insert (format-time-string ffyq-journal-header time))
      (when (and template (file-readable-p template))
        (insert-file-contents template)
        (goto-char (point-max)))
      (if save
          (save-buffer)
        (set-buffer-modified-p nil)))))

(defun ffyq-journal--current-time ()
  "Return the date of the journal in the current buffer.
Use the date ffyq recorded when visiting it, else the #+created keyword."
  (or ffyq-journal--time
      (when-let* ((created (cadr (assoc "CREATED" (org-collect-keywords '("CREATED"))))))
        (org-time-string-to-time created))
      (user-error "Not a journal buffer (no #+created: keyword)")))

;;;###autoload
(defun ffyq-journal (&optional time)
  "Visit the daily journal for TIME, creating it if needed.
Interactively, use today; with a prefix argument, prompt for a date."
  (interactive (list (and current-prefix-arg (org-read-date nil t))))
  (ffyq-journal--visit (or time (current-time)) t))

;;;###autoload
(defun ffyq-journal-next (&optional n)
  "Visit the journal N days after the current one (default 1).
A day without a journal opens with the header and template, but is
only written to disk once you edit and save it."
  (interactive "p")
  (let ((d (decode-time (ffyq-journal--current-time))))
    ;; Step by calendar days rather than 86400 seconds, so DST can't skip a day.
    (setf (decoded-time-day d) (+ (decoded-time-day d) (or n 1))
          (decoded-time-hour d) 12)
    (ffyq-journal--visit (encode-time d) nil)))

;;;###autoload
(defun ffyq-journal-previous (&optional n)
  "Visit the journal N days before the current one (default 1)."
  (interactive "p")
  (ffyq-journal-next (- (or n 1))))

;;; Calendar entries

(defun ffyq--go-or-create (heading level end)
  "Go to a level-LEVEL heading titled HEADING between point and END.
If there is none, append it at END.  Leave point at its beginning."
  (let (found)
    (while (and (not found)
                (re-search-forward (format "^\\*\\{%d\\} " level) end t))
      (when (equal (org-get-heading t t t t) heading)
        (setq found (line-beginning-position))))
    (if found
        (goto-char found)
      (goto-char end)
      (unless (bolp) (insert "\n"))
      (insert (make-string level ?*) " " heading "\n")
      (forward-line -1))))


;; ;;;###autoload
;; (defun ffyq-insert-new-entry ()
;;   "Append a level-1 [HH:MM] interstitial entry to today's journal."
;;   (interactive)
;;   (ffyq-journal)
;;   (goto-char (point-max))
;;   (unless (bolp) (insert "\n"))
;;   (insert "* " (format-time-string "[%H:%M]") " ")
;;   (save-excursion (insert "\n")))

;;; Hide done

;; Done subtrees are covered by overlays whose `invisible' property is our
;; own symbol.  Org's folding only shows and hides its own invisibility
;; specs, so cycling a parent heading never reveals them; only turning the
;; mode off does.

(defun ffyq--hide-done-remove ()
  "Remove all hide-done overlays in the current buffer."
  (remove-overlays (point-min) (point-max) 'ffyq-done t))

(defun ffyq--hide-done-at-heading ()
  "Hide the subtree at point if its heading is in a done state.
Called by `org-map-entries' with point at the beginning of a heading."
  (when (org-entry-is-done-p)
    (let* ((bol (point))
           (next (save-excursion (org-end-of-subtree t t) (point)))
           ;; Hide the newline before the heading rather than the one
           ;; after the subtree, so no blank line is left behind.  A
           ;; heading at the very top has no newline before it.
           (beg (if (> bol (point-min)) (1- bol) bol))
           (end (if (and (> bol (point-min))
                         (eq (char-before next) ?\n))
                    (1- next)
                  next))
           (ov (make-overlay beg end nil t nil)))
      (overlay-put ov 'ffyq-done t)
      (overlay-put ov 'invisible 'ffyq-done)
      ;; automatically remove the overlay once this entry becomes empty.
      (overlay-put ov 'evaporate t)
      ;; Done children are already covered by their parent's overlay.
      (setq org-map-continue-from next))))

(defun ffyq-hide-done-refresh ()
  "Re-hide every done subtree in the current buffer."
  (interactive)
  (ffyq--hide-done-remove)
  ;; Scope `file' only works in file-visiting buffers, so widen ourselves
  ;; and use the default scope, which covers the current restriction.
  (org-with-wide-buffer
   (org-map-entries #'ffyq--hide-done-at-heading)))

(defvar ffyq-hide-done-mode)

(defun ffyq--hide-done-after-state-change ()
  "Refresh hidden done subtrees after a TODO state change."
  (when ffyq-hide-done-mode
    (ffyq-hide-done-refresh)))

;;;###autoload
(define-minor-mode ffyq-hide-done-mode
  "Persistently hide subtrees whose heading is in a done state.
Unlike `org-sparse-tree', hidden entries stay hidden when you fold and
unfold their parents.  Marking an entry done hides it right away.  Run
`ffyq-hide-done-refresh' after editing a keyword by hand."
  :lighter " ¬Done"
  (if ffyq-hide-done-mode
      (progn
        (add-to-invisibility-spec 'ffyq-done)
        (add-hook 'org-after-todo-state-change-hook
                  #'ffyq--hide-done-after-state-change nil t)
        (ffyq-hide-done-refresh))
    (remove-hook 'org-after-todo-state-change-hook
                 #'ffyq--hide-done-after-state-change t)
    (ffyq--hide-done-remove)
    (remove-from-invisibility-spec 'ffyq-done)))

;;; Agenda files

(defun ffyq--month-journal-files (&optional time)
  "Return the existing journal files for the month of TIME (default now)."
  (let* ((now (decode-time time))
         (month (decoded-time-month now))
         (year (decoded-time-year now))
         files)
    (dotimes (i 31)
      ;; Day 31 of a shorter month rolls over into the next one; skip it.
      ;; Noon, so a DST change cannot shift the date.
      (let ((day (encode-time (list 0 0 12 (1+ i) month year nil -1 nil))))
        (when (= (decoded-time-month (decode-time day)) month)
          (let ((file (expand-file-name
                       (format-time-string ffyq-journal-file-format day)
                       (ffyq-journal-directory))))
            (when (file-exists-p file)
              (push file files))))))
    (nreverse files)))

(defun ffyq--agenda-files-add-journals (orig &optional unrestricted archives)
  "Around advice for `org-agenda-files': add this month's journals.
ORIG is called with UNRESTRICTED and ARCHIVES.  A restricted agenda
\(e.g. `C-c a <') is left as is."
  (let ((files (funcall orig unrestricted archives)))
    (if (and (not unrestricted) (get 'org-agenda-files 'org-restrict))
        files
      (delete-dups (append files (ffyq--month-journal-files))))))

;;; Task views

(declare-function org-ql-search "org-ql-search")

;;;###autoload
(defun ffyq-show-scheduled ()
  "Show today's tasks: in progress, habits, scheduled and deadlined."
  (interactive)
  (require 'org-ql-search)
  (org-ql-search (org-agenda-files)
    '(and (not (tags "ARCHIVE"))
          (or (and (not (blocked)) (scheduled :to today) (todo "TODO" "WAITING"))
              (and (deadline) (todo "TODO" "WAITING"))
              (habit)
              (todo "DOING")))
    :sort '(todo date)
    :title "Today's View"
    :super-groups '((:name "In-Progress" :todo "DOING")
                    (:name "Habit" :habit t)
                    (:name "Waiting" :and (:scheduled today :todo "WAITING"))
                    (:name "Fitness" :and (:scheduled today :category "workout"))
                    (:name "Daily" :and (:scheduled today :category "daily"))
                    (:name "Available"
                           :and (:scheduled t
                                 :not (:and (:category "daily" :category "workout"))
                                 :todo "TODO"))
                    (:name "Deadlined" :deadline future))))

;;;###autoload
(defun ffyq-show-available-tasks ()
  "Show open tasks that are not in progress, on hold, blocked or scheduled."
  (interactive)
  (require 'org-ql-search)
  (org-ql-search (org-agenda-files)
    '(and (todo) (not (todo "DOING")) (not (tags "ARCHIVE")) (not (tags "onhold"))
          (not (scheduled :to today)) (not (blocked)))
    :sort '(todo date)
    :title "Available View"
    :super-groups '((:name "everything" :auto-category t :todo "TODO"))))

;;;###autoload (autoload 'ffyq-dispatch "ffyq-mode" nil t)
(transient-define-prefix ffyq-dispatch ()
  "Menu of ffyq commands."
  [("s" "Today's tasks" ffyq-show-scheduled)
   ("a" "Available tasks" ffyq-show-available-tasks)
   ("g" "org-goto" org-goto)
   ("l" "Insert a link to a heading (agenda files)" ffyq-insert-link-to-heading)
   ("h" "Toggle hiding done entries" ffyq-hide-done-mode)
   ;; ("n" "Create a new interstitial entry" ffyq-insert-new-entry)
   ("c" "Create a note" ffyq-create-note)
   ("p" "Create a project" ffyq-create-project)])

;;; Inline tags

;; A #tag in body text: `#' at line start or after whitespace, then a
;; letter, then letters, digits, `_' or `-'.  This leaves alone #+keyword
;; lines, "# comment" lines, url#anchor and file::#custom-id links.
;; C-c C-o on a tag ripgreps every org file under `ffyq-directory' for it.

(defconst ffyq-inline-tag-regexp
  "\\(?:^\\|[[:space:]]\\)\\(#\\([[:alpha:]][[:alnum:]_-]*\\)\\)"
  "Regexp matching an inline tag.
Group 1 is the tag including `#', group 2 its name.")

(defun ffyq--in-code-block-p ()
  "Non-nil if point is inside a src or example block."
  (org-in-block-p '("src" "example")))

(defun ffyq-inline-tag-at-point ()
  "Return the name of the inline tag at point, or nil."
  (unless (ffyq--in-code-block-p)
    (let ((pos (point)) tag)
      (save-excursion
        (beginning-of-line)
        (while (and (not tag)
                    (re-search-forward ffyq-inline-tag-regexp (line-end-position) t))
          (when (and (>= pos (match-beginning 1)) (< pos (match-end 1)))
            (setq tag (match-string-no-properties 2)))))
      tag)))

(defun ffyq--inline-tag-search-input (tag)
  "Return consult-ripgrep input (an Emacs regexp) matching TAG and nothing longer."
  (format "\\(^\\|[[:space:]]\\)#%s\\([^[:alnum:]_-]\\|$\\)" (regexp-quote tag)))

(declare-function consult-ripgrep "consult")
(defvar consult-ripgrep-args)
(defvar consult-async-split-style)

;;;###autoload
(defun ffyq-search-inline-tag (tag)
  "Ripgrep all org files under `ffyq-directory' for the inline tag TAG.
Interactively, use the tag at point or prompt for one."
  (interactive (list (or (ffyq-inline-tag-at-point)
                         (string-remove-prefix "#" (read-string "Tag: ")))))
  (require 'consult)
  (let ((default-directory (file-name-as-directory (expand-file-name ffyq-directory)))
        ;; With the default perl style consult prefixes the input with `#'
        ;; and splits at the next `#', which would cut the tag pattern in
        ;; half.  Without splitting, the whole input goes to rg; extra
        ;; words you type are still ANDed as further regexps.
        (consult-async-split-style 'none)
        (consult-ripgrep-args (list consult-ripgrep-args "--type=org")))
    (consult-ripgrep default-directory (ffyq--inline-tag-search-input tag))))

(defun ffyq--open-inline-tag ()
  "Search for the inline tag at point; for `org-open-at-point-functions'.
Return t if there was a tag, so `org-open-at-point' stops there."
  (when-let* ((tag (ffyq-inline-tag-at-point)))
    (ffyq-search-inline-tag tag)
    t))

;;; Notes

(defun ffyq--title-to-file-name (title)
  "Turn TITLE into a file name (without extension).
Whitespace becomes `-'; punctuation other than `-' and `_' is dropped.
Letters keep their case, and non-ASCII letters are kept."
  (let* ((name (replace-regexp-in-string "[^[:alnum:][:space:]_-]" "" title))
         (name (replace-regexp-in-string "[[:space:]]+" "-" (string-trim name)))
         (name (replace-regexp-in-string "--+" "-" name)))
    (string-trim name "-+" "-+")))

(defun ffyq--read-tags (prompt)
  "Read space- or comma-separated tags with PROMPT; a leading `#' is optional.
Signal an error for anything that would not be recognized as an inline tag."
  (let ((tags (split-string (read-string prompt) "[[:space:],]+" t "#+")))
    (dolist (tag tags tags)
      (unless (string-match-p "\\`[[:alpha:]][[:alnum:]_-]*\\'" tag)
        (user-error "Invalid tag %S: start with a letter, then letters, digits, _ or -"
                    tag)))))

;;;###autoload
(defun ffyq-create-note (dir title tags)
  "Create a note titled TITLE in DIR with inline TAGS, and visit it.
The file name is TITLE with spaces turned into `-' and other punctuation
removed.  If the file already exists, just visit it."
  (interactive
   (list (read-directory-name "Directory: " (file-name-as-directory ffyq-directory))
         (read-string "Title: ")
         (ffyq--read-tags "Tags (space separated, optional): ")))
  (let ((name (ffyq--title-to-file-name title)))
    (when (string-empty-p name)
      (user-error "Title must contain letters or digits"))
    (let ((file (expand-file-name (concat name ".org") dir)))
      (make-directory (file-name-directory file) t)
      (if (file-exists-p file)
          (progn (find-file file)
                 (message "Note already exists: %s" (abbreviate-file-name file)))
        (find-file file)
        (insert (format "#+title: %s\n#+created: %s\n"
                        title (format-time-string (org-time-stamp-format nil t))))
        (when tags
          (insert (mapconcat (lambda (tag) (concat "#" tag)) tags " ") "\n"))
        (insert "\n")
        (save-buffer)))))

;;; IDs

(defconst ffyq--org-id-settings
  '((org-id-method . ts)
    (org-id-ts-format . "%Y%m%dT%H%M%S.%3N")
    (org-id-prefix . "ffyq"))
  "Org ID settings applied by `ffyq-mode'.
They give timestamp IDs, e.g. \"ffyq:20261202T101530.123\".")

(defvar ffyq--saved-org-id-settings nil
  "Values of `ffyq--org-id-settings' variables before `ffyq-mode' was enabled.")

;; make the bytecode compiler happy
(declare-function org-ql-completing-read "org-ql-completing-read")

;;;###autoload
(defun ffyq-insert-link-to-heading ()
  "Pick a heading in `org-agenda-files' and insert an id: link to it at point.
Prompt for the link description, defaulting to the heading text.
The heading gets an ID first if it has none, and its buffer is saved,
so the link does not dangle."
  (interactive)
  (require 'org-ql-completing-read)
  (let ((marker (org-ql-completing-read (org-agenda-files)
                  :prompt "Link to heading: ")))
    (pcase-let ((`(,id . ,title)
                 (org-with-point-at marker
                   (let ((id (org-id-get-create)))
                     (save-buffer)
                     (cons id (org-get-heading t t t t))))))
      (let ((description (read-string (format-prompt "Description" title)
                                      nil nil title)))
        (insert (org-link-make-string (concat "id:" id) description))))))

;;; Faces

(defface ffyq-inline-tag
  '((t :inherit org-tag))
  "Face for inline #tags.")

(defun ffyq--inline-tag-matcher (limit)
  "Font-lock matcher for inline tags before LIMIT, skipping code blocks."
  (let (found)
    (while (and (not found)
                (re-search-forward ffyq-inline-tag-regexp limit t))
      (unless (save-excursion
                (goto-char (match-beginning 1))
                (save-match-data (ffyq--in-code-block-p)))
        (setq found t)))
    found))

(defun ffyq--add-inline-tag-font-lock ()
  "Highlight inline #tags in org buffers.
Run from `org-font-lock-set-keywords-hook'."
  (add-to-list 'org-font-lock-extra-keywords
               '(ffyq--inline-tag-matcher (1 'ffyq-inline-tag prepend))))

(defface ffyq-time-only
  '((t :inherit org-modern-date-inactive :weight semi-bold))
  "Face for time-only pseudo-timestamps like [14:30].")

(defun ffyq--add-time-only-font-lock ()
  "Highlight [hh:mm] in org buffers.
Run from `org-font-lock-set-keywords-hook'."
  (add-to-list
   'org-font-lock-extra-keywords
   ;; OVERRIDE=t so it wins over the headline face.
   '("\\(\\[[0-2]?[0-9]:[0-5][0-9]\\]\\)" (1 'ffyq-time-only t))))

;;; Minor mode

(defun ffyq--refontify-org-buffers ()
  "Rebuild font-lock keywords in every org buffer."
  (dolist (buf (buffer-list))
    (with-current-buffer buf
      (when (derived-mode-p 'org-mode)
        (org-set-font-lock-defaults)
        (font-lock-refresh-defaults)))))

;;;###autoload
(define-minor-mode ffyq-mode
  "Global minor mode for ffyq's integration with Org.
When enabled:
- `org-agenda-files' also returns this month's journals;
- \\[org-open-at-point] on an inline #tag searches for it;
- inline #tags and [hh:mm] times are highlighted;
- new Org IDs are timestamps, as set in `ffyq--org-id-settings'.
Disabling it undoes all of these and restores the previous ID settings.
The ffyq commands themselves work either way."
  :global t
  :group 'ffyq
  (require 'org-id)
  (if ffyq-mode
      (progn
        (advice-add 'org-agenda-files :around #'ffyq--agenda-files-add-journals)
        (add-hook 'org-open-at-point-functions #'ffyq--open-inline-tag)
        (add-hook 'org-font-lock-set-keywords-hook #'ffyq--add-inline-tag-font-lock)
        (add-hook 'org-font-lock-set-keywords-hook #'ffyq--add-time-only-font-lock)
        (unless ffyq--saved-org-id-settings
          (setq ffyq--saved-org-id-settings
                (mapcar (lambda (s) (cons (car s) (symbol-value (car s))))
                        ffyq--org-id-settings)))
        (pcase-dolist (`(,var . ,val) ffyq--org-id-settings)
          (set var val)))
    (advice-remove 'org-agenda-files #'ffyq--agenda-files-add-journals)
    (remove-hook 'org-open-at-point-functions #'ffyq--open-inline-tag)
    (remove-hook 'org-font-lock-set-keywords-hook #'ffyq--add-inline-tag-font-lock)
    (remove-hook 'org-font-lock-set-keywords-hook #'ffyq--add-time-only-font-lock)
    (pcase-dolist (`(,var . ,val) ffyq--saved-org-id-settings)
      (set var val))
    (setq ffyq--saved-org-id-settings nil))
  (ffyq--refontify-org-buffers))

(provide 'ffyq-mode)
;;; ffyq-mode.el ends here
