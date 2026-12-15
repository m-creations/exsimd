;;; SPDX-FileCopyrightText: © 2026 m-creations GmbH
;;; SPDX-License-Identifier: AGPL-3.0-or-later

(in-package #:exsimd/test)

(defsuite* (model-tests :in exsimd-tests))

(deftest the-table-has-the-generated-counts ()
  (is (= 660 (exsimd:model-path-count)))
  (is (= 8201 (exsimd:model-row-count))))

(defun row (path member)
  (let ((model-path (exsimd:model-path path)))
    (is (not (null model-path)) "no owning path ~s" path)
    (and model-path (exsimd:model-row model-path member))))

(defun check-row (path member kind type repeats)
  (let ((row (row path member)))
    (is (not (null row)) "no row ~s.~s" path member)
    (when row
      (is (eq kind (exsimd:model-row-kind row)))
      (is (equal type (exsimd:model-row-type row)))
      (is (eq (and repeats t) (and (exsimd:model-row-repeats row) t))))))

(deftest spot-checks-of-every-kind ()
  (check-row "Patient" "name" :complex "HumanName" t)
  (check-row "Observation" "valueQuantity" :complex "Quantity" nil)
  (check-row "Patient" "birthDate" :primitive "date" nil)
  (check-row "Narrative" "div" :xhtml "xhtml" nil)
  (check-row "Patient" "contained" :resource "Resource" t)
  (check-row "Bundle.entry" "resource" :resource "Resource" nil)
  (check-row "Bundle.entry.response" "outcome" :resource "Resource" nil)
  (check-row "Patient" "contact" :backbone "Patient.contact" t)
  (check-row "Questionnaire.item" "item" :backbone "Questionnaire.item" t)
  (check-row "Patient" "id" :primitive "string" nil)
  (check-row "HumanName" "id" :attribute "string" nil)
  (check-row "Extension" "url" :attribute "uri" nil)
  (check-row "Binary" "data" :primitive "base64Binary" nil)
  (check-row "Patient" "deceasedBoolean" :primitive "boolean" nil)
  (check-row "Patient" "deceasedDateTime" :primitive "dateTime" nil)
  (check-row "Observation.component" "valueQuantity" :complex "Quantity" nil))

(deftest rows-are-in-document-order ()
  (let ((rows (exsimd:model-path-rows (exsimd:model-path "Patient"))))
    (is (equal '("id" "meta" "implicitRules" "language" "text" "contained"
                 "extension" "modifierExtension" "identifier" "active" "name"
                 "telecom" "gender" "birthDate" "deceasedBoolean"
                 "deceasedDateTime" "address" "maritalStatus"
                 "multipleBirthBoolean" "multipleBirthInteger" "photo" "contact"
                 "communication" "generalPractitioner" "managingOrganization"
                 "link")
               (map 'list #'exsimd:model-row-member rows)))
    (is (equal '(0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22
                 23 24 25)
               (map 'list #'exsimd:model-row-ordinal rows)))))

(deftest every-descent-target-is-an-owning-path ()
  (let ((missing 0))
    (maphash (lambda (name path)
               (declare (ignore name))
               (loop for row across (exsimd:model-path-rows path)
                     when (and (member (exsimd:model-row-kind row)
                                       '(:complex :backbone))
                               (null (exsimd:model-path (exsimd:model-row-type row))))
                       do (incf missing)))
             exsimd::*model*)
    (is (zerop missing))))

(deftest the-widest-path-is-elementdefinition ()
  (let ((widest 0) (name nil))
    (maphash (lambda (path model-path)
               (let ((count (length (exsimd:model-path-rows model-path))))
                 (when (> count widest)
                   (setf widest count name path))))
             exsimd::*model*)
    (is (= 200 widest))
    (is (equal "ElementDefinition" name))))
