;;; SPDX-FileCopyrightText: © 2026 m-creations GmbH
;;; SPDX-License-Identifier: AGPL-3.0-or-later

(require :asdf)
(require :sb-sprof)
(asdf:load-system "exsimd/test")

;; the corpus is read into memory first: the profile is of the parser
(let* ((paths (uiop:symbol-call '#:exsimd/test '#:full-corpus-xml))
       (inputs (mapcar (lambda (path)
                         (uiop:symbol-call '#:exsimd/test '#:file-octets path))
                       paths))
       (parser (jaysimd:make-parser))
       (bytes (reduce #'+ inputs :key #'length)))
  (unless inputs
    (format t "profile: no full corpus under test/data/corpus/full; ~
               run script/fetch-corpus.sh~%")
    (uiop:quit 0))
  (dolist (input inputs) (exsimd:parse-xml input :parser parser))
  (let ((rates '()))
    (dotimes (pass 5)
      (let ((start (get-internal-real-time)))
        (dolist (input inputs) (exsimd:parse-xml input :parser parser))
        (push (/ (/ bytes 1d6)
                 (/ (float (- (get-internal-real-time) start) 1d0)
                    internal-time-units-per-second))
              rates)))
    (format t "full corpus: ~,1f MB, ~,1f MB/s (~,1f to ~,1f over 5 passes), ~
               ~,3f bytes/cycle~%"
            (/ bytes 1d6)
            (uiop:symbol-call '#:exsimd/test '#:median rates)
            (reduce #'min rates) (reduce #'max rates)
            (/ (* (uiop:symbol-call '#:exsimd/test '#:median rates) 1d6) 4d9)))
  (sb-sprof:with-profiling (:max-samples 40000 :sample-interval 0.0005
                            :report :flat :mode :cpu)
    (dotimes (pass 2)
      (dolist (input inputs) (exsimd:parse-xml input :parser parser)))))
