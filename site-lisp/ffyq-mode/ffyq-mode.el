;;; ffyq-mode.el --- Personal PKM and task management on top of org-mode  -*- lexical-binding: t; -*-

;;; Commentary:

;; Layout under `ffyq-directory':
;;   inbox.org, misc.org      agenda files
;;   project/*.org            one file per project, also agenda files
;;   other folders            notes, searched but not part of the agenda

;;; Code:

(require 'org)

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

(provide 'ffyq-mode)
;;; ffyq-mode.el ends here
