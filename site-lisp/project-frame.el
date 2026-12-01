;;; project-frame.el --- One frame per project -*- lexical-binding: t; -*-

;;; Commentary:

;; Frame-based project switching.  Each project gets its own frame,
;; tagged with the `ff/project-root' frame parameter and titled with the
;; project's (abbreviated) root directory.  `ff/project-frame-switch'
;; raises the project's frame if one exists, otherwise creates it.
;;
;; Under pgtk on GNOME/Wayland, `select-frame-set-input-focus' cannot
;; raise windows by itself, so `ff/project-frame-mode' advises it to
;; activate the frame by title through the "Activate Window By Title"
;; GNOME Shell extension over D-Bus.

;;; Code:

(require 'project)
(require 'dbus)
(require 'dired)

;;;; GNOME focus

(defun ff/gnome-activate-frame (frame)
  "Ask GNOME Shell to activate the window of FRAME, matched by title."
  (let ((title (or (frame-parameter frame 'title)
                   (frame-parameter frame 'name))))
    (ignore-errors
      (dbus-call-method
       :session
       "org.gnome.Shell"
       "/de/lucaswerkmeister/ActivateWindowByTitle"
       "de.lucaswerkmeister.ActivateWindowByTitle"
       "activateByTitle"
       title))))

(defun ff/pgtk-focus-advice (frame &rest _)
  "Raise FRAME through GNOME Shell when it is a pgtk frame."
  (when (eq (framep frame) 'pgtk)
    (ff/gnome-activate-frame frame)))

;;;; Project frames

(defun ff/project-frame--normalize (dir)
  "Return DIR as an absolute directory name."
  (file-name-as-directory (expand-file-name dir)))

(defun ff/project-frame-find (root)
  "Return the live frame for project ROOT, or nil."
  (let ((root (ff/project-frame--normalize root)))
    (seq-find (lambda (f) (equal (frame-parameter f 'ff/project-root) root))
              (frame-list))))

(defun ff/project-frame-title (root)
  "Return the frame title used for project ROOT."
  (abbreviate-file-name (ff/project-frame--normalize root)))

(defun ff/project-frame--frames ()
  "Return all live frames that belong to a project."
  (seq-filter (lambda (f) (frame-parameter f 'ff/project-root))
              (frame-list)))

(defcustom ff/project-frame-default-root "~/"
  "Root assigned to frames that have none when `ff/project-frame-mode' is enabled.
This is typically the initial frame."
  :type 'directory
  :group 'project)

(defun ff/project-frame--tag (frame root)
  "Mark FRAME as belonging to project ROOT and title it accordingly."
  (let ((root (ff/project-frame--normalize root)))
    (modify-frame-parameters frame `((ff/project-root . ,root)
                                     (title . ,(ff/project-frame-title root))))))

;;;###autoload
(define-minor-mode ff/project-frame-mode
  "One frame per project; raise frames via GNOME Shell under pgtk.
When enabled, every existing frame without a project root (e.g. the
initial frame) is assigned `ff/project-frame-default-root'."
  :global t
  :group 'project
  (if ff/project-frame-mode
      (progn
        (advice-add 'select-frame-set-input-focus :after #'ff/pgtk-focus-advice)
        (dolist (f (frame-list))
          (unless (frame-parameter f 'ff/project-root)
            (ff/project-frame--tag f ff/project-frame-default-root))))
    (advice-remove 'select-frame-set-input-focus #'ff/pgtk-focus-advice)))

;;;###autoload
(defun ff/project-frame-switch (dir)
  "Switch to the frame of project DIR, creating it if necessary.
If the selected frame still has `ff/project-frame-default-root', it is
reused for DIR instead of creating a new frame.  A newly claimed frame
shows DIR in Dired."
  (interactive (list (project-prompt-project-dir)))
  (let* ((root (ff/project-frame--normalize dir))
         (frame (ff/project-frame-find root)))
    (if frame
        (select-frame-set-input-focus frame)
      (setq frame
            (if (equal (frame-parameter nil 'ff/project-root)
                       (ff/project-frame--normalize ff/project-frame-default-root))
                (selected-frame)
              (make-frame '((fullscreen . maximized)))))
      (ff/project-frame--tag frame root)
      (with-selected-frame frame
        (delete-other-windows)
        (switch-to-buffer (dired-noselect root)))
      (select-frame-set-input-focus frame))))

;;;###autoload
(defun ff/project-frame-select ()
  "Select one of the open project frames."
  (interactive)
  (let* ((frames (mapcar (lambda (f) (cons (frame-parameter f 'title) f))
                         (ff/project-frame--frames)))
         (choice (if frames
                     (completing-read "Project frame: " frames nil t)
                   (user-error "No project frames"))))
    (select-frame-set-input-focus (cdr (assoc choice frames)))))

(provide 'project-frame)
;;; project-frame.el ends here
