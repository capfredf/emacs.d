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

(defcustom ffyq-directory "~/sync/new-brain/"
  "Root directory of notes and tasks."
  :type 'directory)

(defcustom ffyq-project-subdirectory "project/"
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
        (insert (format "#+title: %s\n#+created: %s\n\n"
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

(defcustom ffyq-journal-header "#+title: %m/%d/%Y, No Title\n#+created: %Y-%m-%d\n"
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

;;;###autoload
(defun ffyq-create-today-entry ()
  "Go to today's heading under Calendar > YYYY > YYYY/MM.
Create any missing level."
  (interactive)
  (goto-char (point-min))
  (let ((level 1)
        (end (point-max)))
    (dolist (heading (list "Calendar"
                           (format-time-string "%Y")
                           ;; Unique on its own; a bare month name would repeat yearly.
                           (format-time-string "%Y/%m")
                           (format-time-string "[%Y-%m-%d %a]")))
      (ffyq--go-or-create heading level end)
      (setq end (save-excursion (org-end-of-subtree t t) (point))
            level (1+ level)))))

;;;###autoload
(defun ffyq-insert-new-entry ()
  "Add a [HH:MM] interstitial entry as the last child of today's heading.
Today's heading is found or created as by `ffyq-create-today-entry'."
  (interactive)
  (ffyq-create-today-entry)
  (let ((level (1+ (org-current-level))))
    (org-end-of-subtree t t)
    (unless (bolp) (insert "\n"))
    (insert (make-string level ?*) " " (format-time-string "[%H:%M]") " ")
    (save-excursion (insert "\n"))))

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
   ("t" "Create an entry for today" ffyq-create-today-entry)
   ("n" "Create a new interstitial entry" ffyq-insert-new-entry)])

;;; Faces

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

(add-hook 'org-font-lock-set-keywords-hook #'ffyq--add-time-only-font-lock)

(provide 'ffyq-mode)
;;; ffyq-mode.el ends here
