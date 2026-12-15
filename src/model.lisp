;;; SPDX-FileCopyrightText: © 2026 m-creations GmbH
;;; SPDX-License-Identifier: AGPL-3.0-or-later

(in-package #:exsimd)

(defstruct (model-row (:constructor %model-row (member kind type ordinal repeats)))
  (member "" :type simple-string :read-only t)
  (kind :primitive :type keyword :read-only t)
  (type "" :type simple-string :read-only t)
  (ordinal 0 :type (unsigned-byte 16) :read-only t)
  (repeats nil :read-only t))

(defstruct (model-path (:constructor %model-path (name resource-p rows members)))
  (name "" :type simple-string :read-only t)
  (resource-p nil :read-only t)
  (rows #() :type simple-vector :read-only t)
  (members nil :type hash-table :read-only t))

(defvar *model* (make-hash-table :test #'equal :size 1024))

(defun load-model (source)
  (clrhash *model*)
  (dolist (entry source)
    (destructuring-bind (name kind . rows) entry
      (let* ((count (length rows))
             (vector (make-array count))
             (members (make-hash-table :test #'equal :size (max 8 count))))
        (loop for row in rows
              for ordinal from 0
              do (destructuring-bind (member row-kind type &optional repeats) row
                   (let ((model-row (%model-row member row-kind type ordinal
                                                (and repeats t))))
                     (setf (svref vector ordinal) model-row
                           (gethash member members) model-row))))
        (setf (gethash name *model*)
              (%model-path name (eq kind :resource) vector members)))))
  *model*)

(defun model-path (name)
  (gethash name *model*))

(defun model-row (path member)
  (gethash member (model-path-members path)))

(defun model-path-count ()
  (hash-table-count *model*))

(defun model-row-count ()
  (let ((total 0))
    (maphash (lambda (name path)
               (declare (ignore name))
               (incf total (length (model-path-rows path))))
             *model*)
    total))

(load-model *model-r4*)
