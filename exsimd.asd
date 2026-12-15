;;; SPDX-FileCopyrightText: © 2026 m-creations GmbH
;;; SPDX-License-Identifier: AGPL-3.0-or-later

(defsystem "exsimd"
  :description "FHIR XML writer and parser for Common Lisp, SIMD where it pays, tape-based like jaysimd."
  :author "m-creations GmbH"
  :license "AGPL-3.0-or-later"
  :version "0.0.1"
  :depends-on ("jaysimd")
  :pathname "src"
  :serial t
  :components ((:file "package")
               (:file "model-r4")
               (:file "model")
               (:file "writer")
               (:file "parser"))
  :in-order-to ((test-op (test-op "exsimd/test"))))

(defsystem "exsimd/test"
  :description "Test suite for exsimd."
  :depends-on ("exsimd" "hu.dwim.stefil" "sb-posix")
  :pathname "test"
  :serial t
  :components ((:file "package")
               (:file "main")
               (:file "corpus")
               (:file "model")
               (:file "writer")
               (:file "parser"))
  :perform (test-op (op c)
             (uiop:symbol-call '#:exsimd/test '#:run-tests)))
