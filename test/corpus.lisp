;;; SPDX-FileCopyrightText: © 2026 m-creations GmbH
;;; SPDX-License-Identifier: AGPL-3.0-or-later

(in-package #:exsimd/test)

(defsuite* (corpus-tests :in exsimd-tests))

(defparameter *repository* (asdf:system-source-directory "exsimd"))

(defparameter *expected-rows*
  '(("spec/json-to-xml" . 66)
    ("spec/xml-to-json" . 65)
    ("isik" . 33)
    ("uscore" . 12)))

(defun tab-fields (line)
  (loop with start = 0
        for tab = (position #\Tab line :start start)
        collect (subseq line start tab)
        while tab
        do (setf start (1+ tab))))

(defun manifest-rows ()
  (with-open-file (in (merge-pathnames "test/data/gold/manifest.tsv" *repository*)
                      :external-format :utf-8)
    (read-line in)
    (loop for line = (read-line in nil)
          while line
          unless (zerop (length line))
            collect (tab-fields line))))

;; one process for all 352 files
(defun sha256-table (paths)
  (let ((table (make-hash-table :test #'equal)))
    (with-input-from-string
        (in (uiop:run-program (cons "sha256sum" paths)
                              :directory *repository*
                              :output :string))
      (loop for line = (read-line in nil)
            while line
            for gap = (search "  " line)
            when gap
              do (setf (gethash (subseq line (+ gap 2)) table)
                       (subseq line 0 gap))))
    table))

(deftest manifest-has-the-expected-shape ()
  (let ((rows (manifest-rows)))
    (is (= (length rows) (reduce #'+ *expected-rows* :key #'cdr)))
    (loop for (set . count) in *expected-rows*
          do (is (= count (count set rows :key #'first :test #'string=))))
    (dolist (row rows)
      (is (= 6 (length row))))))

(deftest every-corpus-and-gold-file-exists ()
  (dolist (row (manifest-rows))
    (destructuring-bind (set source gold source-hash gold-hash note) row
      (declare (ignore set source-hash gold-hash note))
      (is (probe-file (merge-pathnames source *repository*)))
      (is (probe-file (merge-pathnames gold *repository*))))))

(deftest every-file-hashes-to-what-the-manifest-recorded ()
  (let* ((rows (manifest-rows))
         (paths (append (mapcar #'second rows) (mapcar #'third rows)))
         (hashes (sha256-table paths)))
    (is (= (length paths) (hash-table-count hashes)))
    (dolist (row rows)
      (destructuring-bind (set source gold source-hash gold-hash note) row
        (declare (ignore set note))
        (is (string= source-hash (gethash source hashes "")))
        (is (string= gold-hash (gethash gold hashes "")))))))
