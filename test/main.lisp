;;;; SPDX-License-Identifier: AGPL-3.0-or-later

(in-package #:exsimd/test)

(defsuite* (exsimd-tests :in root-suite))

(defun run-tests ()
  (let ((result (exsimd-tests)))
    (when (plusp (hu.dwim.stefil::failure-count-of result))
      (error "exsimd test suite failed: ~a" result))
    result))
