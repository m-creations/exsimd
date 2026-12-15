;;; SPDX-FileCopyrightText: © 2026 m-creations GmbH
;;; SPDX-License-Identifier: AGPL-3.0-or-later

(require :asdf)
(asdf:load-system "jaysimd")

(defpackage #:exsimd/model-generator
  (:use #:cl))

(in-package #:exsimd/model-generator)

(defparameter *default-package-directory*
  (merge-pathnames ".fhir/packages/hl7.fhir.r4.core#4.0.1/package/"
                   (user-homedir-pathname)))

(defparameter *default-output*
  (merge-pathnames "../src/model-r4.lisp" *load-truename*))

(defparameter *fhir-type-extension*
  "http://hl7.org/fhir/StructureDefinition/structuredefinition-fhir-type")

(defun file-octets (path)
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (let ((buffer (make-array (file-length in) :element-type '(unsigned-byte 8))))
      (read-sequence buffer in)
      buffer)))

(defun jref (object &rest keys)
  (dolist (key keys object)
    (setf object (and (hash-table-p object) (gethash key object)))))

(defun specializations (directory)
  (loop for path in (directory (merge-pathnames "StructureDefinition-*.json" directory))
        for json = (jaysimd:parse (file-octets path))
        when (and (equal (jref json "resourceType") "StructureDefinition")
                  (equal (jref json "derivation") "specialization"))
          collect json))

(defun fhir-type-name (type)
  (loop for extension across (or (gethash "extension" type) #())
        when (equal (gethash "url" extension) *fhir-type-extension*)
          return (gethash "valueUrl" extension)))

(defun capitalise (name)
  (if (zerop (length name))
      name
      (concatenate 'string
                   (string (char-upcase (char name 0)))
                   (subseq name 1))))

(defun system-type-p (code)
  (and (> (length code) 4) (string= "http" code :end2 4)))

(defun kind-row (member type path repeats primitives)
  (let ((code (gethash "code" type)))
    (cond ((equal code "xhtml") (list member :xhtml "xhtml" repeats))
          ((member code primitives :test #'equal) (list member :primitive code repeats))
          ((equal code "Resource") (list member :resource "Resource" repeats))
          ((member code '("Element" "BackboneElement") :test #'equal)
           (list member :backbone path repeats))
          ((system-type-p code)
           (list member :primitive (or (fhir-type-name type) "string") repeats))
          (t (list member :complex code repeats)))))

(defun element-rows (element path child primitives)
  (let ((repeats (not (member (gethash "max" element) '("0" "1") :test #'equal)))
        (reference (gethash "contentReference" element))
        (types (gethash "type" element))
        (choice (and (> (length child) 3)
                     (string= "[x]" child :start2 (- (length child) 3)))))
    (cond ((and (equal child "id") (equal (jref element "base" "path") "Element.id"))
           (list (list "id" :attribute "string" nil)))
          ((equal path "Extension.url")
           (list (list "url" :attribute "uri" nil)))
          (reference (list (list child :backbone (subseq reference 1) repeats)))
          ((or (null types) (zerop (length types))) '())
          (choice
           (let ((base (subseq child 0 (- (length child) 3))))
             (loop for type across types
                   collect (kind-row (concatenate 'string base
                                                  (capitalise (gethash "code" type)))
                                     type path repeats primitives))))
          (t (list (kind-row child (aref types 0) path repeats primitives))))))

(defun build-table (definitions primitives)
  (let ((rows (make-hash-table :test #'equal))
        (kinds (make-hash-table :test #'equal)))
    (dolist (definition definitions)
      (let ((resource (equal (gethash "kind" definition) "resource")))
        (loop for element across (jref definition "snapshot" "element")
              for path = (gethash "path" element)
              for dot = (position #\. path :from-end t)
              when (and dot (not (equal (gethash "max" element) "0")))
                do (let ((owner (subseq path 0 dot))
                         (child (subseq path (1+ dot))))
                     (setf (gethash owner kinds)
                           (if (and resource (not (find #\. owner))) :resource :element))
                     (setf (gethash owner rows)
                           (append (gethash owner rows)
                                   (element-rows element path child primitives)))))))
    (loop for owner in (sort (loop for key being the hash-keys of rows collect key) #'string<)
          collect (list* owner (gethash owner kinds) (gethash owner rows)))))

(defun check-descents (table)
  (let ((paths (make-hash-table :test #'equal))
        (missing '()))
    (dolist (entry table)
      (setf (gethash (first entry) paths) t))
    (dolist (entry table)
      (loop for (member kind type) in (cddr entry)
            when (and (member kind '(:complex :backbone))
                      (not (gethash type paths)))
              do (push (format nil "~a.~a -> ~a" (first entry) member type) missing)))
    (when missing
      (error "~d descents point at a path that is not in the table: ~{~a~^, ~}"
             (length missing) (subseq missing 0 (min 5 (length missing)))))))

(defun write-table (table stream)
  (format stream ";;; Generated by script/generate-model.lisp from ~
hl7.fhir.r4.core 4.0.1.~%~
;;; Owning path, :resource or :element, then one row per child element in~%~
;;; StructureDefinition order: JSON member name, kind, type, and * when the~%~
;;; element repeats. Re-run the generator; hand edits are lost.~%~%~
(in-package #:exsimd)~%~%(defparameter *model-r4*~%  '(")
  (loop for entry in table
        for first = t then nil
        do (unless first (format stream "~%    "))
           (format stream "(~s ~(~s~)" (first entry) (second entry))
           (loop for (member kind type repeats) in (cddr entry)
                 do (format stream "~%     (~s ~(~s~) ~s~@[ ~a~])"
                            member kind type (and repeats "*")))
           (format stream ")"))
  (format stream "))~%"))

(defun generate (&optional (directory *default-package-directory*)
                   (output *default-output*))
  (let* ((definitions (specializations directory))
         (primitives (loop for definition in definitions
                           when (equal (gethash "kind" definition) "primitive-type")
                             collect (gethash "type" definition)))
         (table (build-table
                 (remove-if-not (lambda (definition)
                                  (member (gethash "kind" definition)
                                          '("resource" "complex-type")
                                          :test #'equal))
                                definitions)
                 primitives)))
    (check-descents table)
    (with-open-file (out output :direction :output :if-exists :supersede
                                :external-format :utf-8)
      (write-table table out))
    (format t "~a: ~d paths, ~d rows, ~d bytes~%"
            (file-namestring output) (length table)
            (reduce #'+ table :key (lambda (entry) (length (cddr entry))))
            (with-open-file (in output) (file-length in)))))

(generate (or (second sb-ext:*posix-argv*) *default-package-directory*)
          (or (third sb-ext:*posix-argv*) *default-output*))
