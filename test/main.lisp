;;; SPDX-FileCopyrightText: © 2026 m-creations GmbH
;;; SPDX-License-Identifier: AGPL-3.0-or-later

(in-package #:exsimd/test)

(defsuite* (exsimd-tests :in root-suite))

(defun run-tests ()
  (let ((result (let ((hu.dwim.stefil::*debug-on-assertion-failure* nil)
                      (hu.dwim.stefil::*debug-on-unexpected-error* nil))
                  (exsimd-tests))))
    (when (plusp (length (hu.dwim.stefil::failure-descriptions-of result)))
      (error "exsimd test suite failed: ~a" result))
    result))
