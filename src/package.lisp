;;; SPDX-FileCopyrightText: © 2026 m-creations GmbH
;;; SPDX-License-Identifier: AGPL-3.0-or-later

(defpackage #:exsimd
  (:use #:cl)
  (:export
   ;; model.lisp - the generated FHIR R4 element table
   #:model-path
   #:model-path-name
   #:model-path-resource-p
   #:model-path-rows
   #:model-path-count
   #:model-row
   #:model-row-member
   #:model-row-kind
   #:model-row-type
   #:model-row-ordinal
   #:model-row-repeats
   #:model-row-count
   ;; writer.lisp - JSON document to FHIR XML
   #:write-xml
   #:write-error
   #:write-error-path
   #:unknown-member
   #:unknown-member-name
   #:unknown-type
   #:unsupported
   #:unsupported-detail
   ;; parser.lisp - FHIR XML to the jaysimd tape
   #:parse-xml
   #:xml-error
   #:xml-error-position
   #:xml-error-detail
   #:unknown-element
   #:unknown-element-path
   #:unknown-element-name))
