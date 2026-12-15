;;; SPDX-FileCopyrightText: © 2026 m-creations GmbH
;;; SPDX-License-Identifier: AGPL-3.0-or-later

(in-package #:exsimd/test)

(defsuite* (parser-tests :in exsimd-tests))

(defparameter *parser-sets*
  '(("spec/json-to-xml" . "test/data/corpus/spec/json/")
    ("spec/xml-to-json" . "test/data/gold/spec/xml-to-json/")
    ("isik" . "test/data/corpus/isik/")
    ("uscore" . "test/data/corpus/uscore/")))

(defun xml-rows ()
  (loop for (set source gold) in (manifest-rows)
        collect (if (string= "xml" (pathname-type (pathname source)))
                    (list set source gold)
                    (list set gold source))))

(defun parse-xml-file (relative)
  (exsimd:parse-xml (file-octets (merge-pathnames relative *repository*))))

(defun parser-gate (&key (verbose t))
  (let ((root (uiop:ensure-directory-pathname
               (format nil "~aexsimd-parser-~d"
                       (uiop:temporary-directory) (sb-posix:getpid))))
        (files 0) (differing 0) (errors 0) (reasons '()))
    (unwind-protect
         (progn
           (dolist (set *parser-sets*)
             (let ((rows (remove (car set) (xml-rows) :key #'first :test-not #'string=))
                   (ours (uiop:ensure-directory-pathname
                          (merge-pathnames (substitute #\- #\/ (car set)) root))))
               (ensure-directories-exist ours)
               (dolist (row rows)
                 (incf files)
                 (handler-case
                     (with-open-file (out (merge-pathnames
                                           (make-pathname
                                            :name (pathname-name (second row))
                                            :type "json")
                                           ours)
                                          :direction :output
                                          :element-type '(unsigned-byte 8)
                                          :if-exists :supersede)
                       (write-sequence (jaysimd:serialize (parse-xml-file (second row)))
                                       out))
                   (error (condition)
                     (incf errors)
                     (push (format nil "~a: ~a" (second row) condition) reasons))))
               (let ((bad (make-hash-table :test #'equal)))
                 (multiple-value-bind (differences compared)
                     (compare-directories ours (merge-pathnames (cdr set) *repository*))
                   (unless (= compared (length rows))
                     (push (format nil "~a: ~d files compared, expected ~d"
                                   (car set) compared (length rows))
                           reasons)
                     (incf errors (abs (- compared (length rows)))))
                   (dolist (difference differences)
                     (setf (gethash (second difference) bad) t)
                     (push (format nil "~{~a ~a ~a~^ ~}" difference) reasons))
                   (incf differing (hash-table-count bad))))))
           (when verbose
             (format t "parser: ~d/~d canonical-equal, ~d differing, ~d errors~%"
                     (- files differing errors) files differing errors)
             (dolist (reason (reverse reasons))
               (format t "  ~a~%" reason)))
           (values files differing errors))
      (uiop:delete-directory-tree root :validate t :if-does-not-exist :ignore))))

(deftest the-corpus-gate-is-green ()
  (multiple-value-bind (files differing errors) (parser-gate :verbose nil)
    (is (= 176 files))
    (is (zerop differing))
    (is (zerop errors))))

(defun same-tape-p (ours theirs)
  (let ((a (jaysimd:document-tape ours))
        (b (jaysimd:document-tape theirs)))
    (and (= (jaysimd:tape-word-count a) (jaysimd:tape-word-count b))
         (loop for i below (jaysimd:tape-word-count a)
               always (= (aref (jaysimd:tape-words a) i)
                         (aref (jaysimd:tape-words b) i)))
         (= (jaysimd::tape-strings-end a) (jaysimd::tape-strings-end b))
         (loop for i below (jaysimd::tape-strings-end a)
               always (= (aref (jaysimd:tape-strings a) i)
                         (aref (jaysimd:tape-strings b) i))))))

(deftest the-tape-is-the-tape-jaysimd-would-build ()
  (let ((files 0))
    (dolist (row (xml-rows))
      (incf files)
      (let ((ours (parse-xml-file (second row))))
        (is (same-tape-p ours (jaysimd:parse-document (jaysimd:serialize ours)))
            "the tape of ~a is not the tape jaysimd builds" (second row))))
    (is (= 176 files))))

(defparameter *patient* "<Patient xmlns=\"http://hl7.org/fhir\">")

(defun cat (&rest parts)
  (apply #'concatenate 'string parts))

(defun parse-to-json (&rest xml)
  (sb-ext:octets-to-string (jaysimd:serialize (exsimd:parse-xml (apply #'cat xml)))
                           :external-format :utf-8))

(defun patient-json (&rest body)
  (parse-to-json *patient* (apply #'cat body) "</Patient>"))

(deftest the-four-primitive-extension-shapes ()
  ;; a single primitive with an id
  (is (equal (cat "{\"resourceType\":\"Patient\",\"name\":"
                  "[{\"family\":\"v\",\"_family\":{\"id\":\"x\"}}]}")
             (patient-json "<name><family id=\"x\" value=\"v\"/></name>")))
  ;; a single primitive with an extension and no value
  (is (equal (cat "{\"resourceType\":\"Patient\",\"_active\":"
                  "{\"extension\":[{\"url\":\"u\",\"valueCode\":\"c\"}]}}")
             (patient-json "<active><extension url=\"u\">"
                           "<valueCode value=\"c\"/></extension></active>")))
  ;; a repeating primitive, mixed: nulls fill both arrays
  (is (equal (cat "{\"resourceType\":\"Patient\",\"name\":[{"
                  "\"given\":[\"a\",\"b\",\"c\"],"
                  "\"_given\":[null,{\"id\":\"g\"},null]}]}")
             (patient-json "<name><given value=\"a\"/>"
                           "<given id=\"g\" value=\"b\"/>"
                           "<given value=\"c\"/></name>")))
  ;; a repeating primitive where no occurrence has a value: no first array
  (is (equal (cat "{\"resourceType\":\"Patient\",\"name\":[{\"_given\":"
                  "[{\"extension\":[{\"url\":\"u\",\"valueCode\":\"c\"}]}]}]}")
             (patient-json "<name><given><extension url=\"u\">"
                           "<valueCode value=\"c\"/></extension></given></name>")))
  ;; and the mixed case where the valueless occurrence comes first
  (is (equal (cat "{\"resourceType\":\"Patient\",\"name\":[{"
                  "\"given\":[null,\"b\"],"
                  "\"_given\":[{\"id\":\"g1\"},null]}]}")
             (patient-json "<name><given id=\"g1\"/>"
                           "<given value=\"b\"/></name>"))))

(deftest element-id-on-a-primitive-is-read-in-both-spellings ()
  (let ((attribute (patient-json "<name><given value=\"a\"/>"
                                 "<given id=\"a3\" value=\"b\"/></name>"))
        (element (patient-json "<name><given value=\"a\"/>"
                               "<given value=\"b\"><id value=\"a3\"/>"
                               "</given></name>")))
    (is (equal attribute element))
    (is (search "\"_given\":[null,{\"id\":\"a3\"}]" attribute)))
  (let ((gold (sb-ext:octets-to-string
               (jaysimd:serialize
                (parse-xml-file "test/data/gold/spec/json-to-xml/json-edge-cases.xml"))
               :external-format :utf-8)))
    (is (search "\"_given\":[null,{\"id\":\"a3\"" gold))
    (is (search "\"given\":[\"B" gold))))

(deftest references-are-decoded ()
  (is (equal "{\"resourceType\":\"Patient\",\"gender\":\"a&b<c>d\\\"e'f@gAh\"}"
             (patient-json
              "<gender value=\"a&amp;b&lt;c&gt;d&quot;e&apos;f&#64;g&#x41;h\"/>")))
  ;; a reference in the narrative is the xhtml's and stays as it stands
  (is (search "&amp;"
              (patient-json "<text><status value=\"generated\"/>"
                            "<div xmlns=\"http://www.w3.org/1999/xhtml\">"
                            "a &amp; b</div></text>"))))

(deftest a-value-becomes-the-right-tape-word ()
  (is (equal (cat "{\"resourceType\":\"Patient\",\"deceasedBoolean\":true,"
                  "\"multipleBirthInteger\":3}")
             (patient-json "<deceasedBoolean value=\"true\"/>"
                           "<multipleBirthInteger value=\"3\"/>")))
  ;; FHIR decimal precision is significant and rides in the raw token
  (is (equal "{\"resourceType\":\"Observation\",\"valueQuantity\":{\"value\":1.00}}"
             (parse-to-json "<Observation xmlns=\"http://hl7.org/fhir\">"
                            "<valueQuantity><value value=\"1.00\"/>"
                            "</valueQuantity></Observation>")))
  (is (equal (cat "{\"resourceType\":\"Observation\",\"valueQuantity\":"
                  "{\"value\":1.000000000000000000E-245}}")
             (parse-to-json "<Observation xmlns=\"http://hl7.org/fhir\">"
                            "<valueQuantity>"
                            "<value value=\"1.000000000000000000E-245\"/>"
                            "</valueQuantity></Observation>")))
  ;; comments outside the narrative are skipped wherever they stand
  (is (equal (cat "{\"resourceType\":\"Patient\",\"id\":\"x\",\"contained\":"
                  "[{\"resourceType\":\"Binary\",\"contentType\":\"image/gif\"}]}")
             (parse-to-json "<?xml version=\"1.0\" encoding=\"UTF-8\"?>"
                            "<!-- lead --><Patient xmlns=\"http://hl7.org/fhir\">"
                            "<!-- a --><id value=\"x\"/><!-- b -->"
                            "<contained><Binary xmlns=\"http://hl7.org/fhir\">"
                            "<contentType value=\"image/gif\"/></Binary>"
                            "</contained></Patient><!-- tail -->"))))

(defun roundtrip-gate (paths &key (verbose t))
  (let ((files 0) (identical 0) (narratives 0) (errors 0) (reasons '()))
    (dolist (path paths)
      (incf files)
      (handler-case
          (let* ((document (exsimd:parse-xml (file-octets path)))
                 (xml (exsimd:write-xml document))
                 (good t))
            (dolist (span (narrative-octets document))
              (incf narratives)
              (unless (search span xml)
                (setf good nil)
                (push (format nil "~a: a narrative is not byte-identical"
                              (pathname-name path))
                      reasons)))
            (when good (incf identical)))
        (error (condition)
          (incf errors)
          (push (format nil "~a: ~a" (pathname-name path) condition) reasons))))
    (when verbose
      (format t "roundtrip: ~d/~d narrative byte-identical~%" identical files)
      (format t "roundtrip: ~d narratives, ~d errors~%" narratives errors)
      (dolist (reason (reverse reasons))
        (format t "  ~a~%" reason)))
    (values files identical narratives errors)))

(defun full-corpus-xml ()
  (let ((json (make-hash-table :test #'equal))
        (paths '()))
    (dolist (path (directory (merge-pathnames "test/data/corpus/full/json/*.json"
                                              *repository*)))
      (setf (gethash (pathname-name path) json) t))
    (dolist (path (directory (merge-pathnames "test/data/corpus/full/xml/*.xml"
                                              *repository*)))
      (let* ((name (pathname-name path))
             (paren (position #\( name)))
        (when (gethash (if paren (subseq name 0 paren) name) json)
          (push path paths))))
    (nreverse paths)))

(deftest every-narrative-round-trips-byte-for-byte ()
  (let ((paths (mapcar (lambda (row) (merge-pathnames (second row) *repository*))
                       (xml-rows))))
    (multiple-value-bind (files identical narratives errors)
        (roundtrip-gate paths :verbose nil)
      (is (= 176 files))
      (is (= 176 identical))
      (is (= 185 narratives))
      (is (zerop errors)))))

(defun full-parser-tolerated-p (class path)
  (or (and (string= class "narrative-text") (search "/div" path))
      (and (member class '("only-left" "only-right"
                           "only-left-property" "only-right-property")
                   :test #'string=)
           (search "/meta" path))
      (string= class "decimal-format")))

(defun parser-gate-full ()
  (let ((paths (full-corpus-xml))
        (out (uiop:ensure-directory-pathname
              (format nil "~aexsimd-parser-full-~d"
                      (uiop:temporary-directory) (sb-posix:getpid))))
        (errors 0) (bytes 0) (tolerated 0)
        (classes (make-hash-table :test #'equal))
        (bad (make-hash-table :test #'equal)))
    (unless paths
      (format t "parser: no full corpus under test/data/corpus/full; ~
                 run script/fetch-corpus.sh~%")
      (return-from parser-gate-full nil))
    (ensure-directories-exist out)
    (unwind-protect
         (let ((start (get-internal-real-time))
               (parser (jaysimd:make-parser)))
           (dolist (path paths)
             (let* ((name (pathname-name path))
                    (paren (position #\( name))
                    (stem (if paren (subseq name 0 paren) name)))
               (handler-case
                   (let ((octets (file-octets path)))
                     (incf bytes (length octets))
                     (with-open-file (sink (merge-pathnames
                                            (make-pathname :name stem :type "json")
                                            out)
                                           :direction :output
                                           :element-type '(unsigned-byte 8)
                                           :if-exists :supersede)
                       (write-sequence
                        (jaysimd:serialize (exsimd:parse-xml octets :parser parser))
                        sink)))
                 (error (condition)
                   (incf errors)
                   (format t "  ~a: ~a~%" name condition)))))
           (format t "parser: ~d/~d parsed without error, ~,1f MB of XML in ~,1f s~%"
                   (- (length paths) errors) (length paths) (/ bytes 1d6)
                   (/ (float (- (get-internal-real-time) start) 1d0)
                      internal-time-units-per-second))
           (dolist (difference (compare-directories
                                out (merge-pathnames "test/data/corpus/full/json/"
                                                     *repository*)))
             (destructuring-bind (class file path) difference
               (if (full-parser-tolerated-p class path)
                   (progn (incf tolerated) (incf (gethash class classes 0)))
                   (setf (gethash file bad) t))))
           (format t "parser: ~d/~d canonical-equal, ~d differing, ~d tolerated~%"
                   (- (length paths) (hash-table-count bad) errors)
                   (length paths) (hash-table-count bad) tolerated)
           (let ((rows '()))
             (maphash (lambda (class count) (push (cons class count) rows)) classes)
             (dolist (row (sort rows #'> :key #'cdr))
               (format t "  ~a ~d~%" (car row) (cdr row)))))
      (uiop:delete-directory-tree out :validate t :if-does-not-exist :ignore))))

(deftest the-parser-refuses-what-is-outside-the-subset ()
  ;; the subset boundary
  (signals exsimd:xml-error (parse-to-json "<!DOCTYPE Patient>"
                                           *patient* "</Patient>"))
  (signals exsimd:xml-error (patient-json "<![CDATA[x]]>"))
  (signals exsimd:xml-error (patient-json "<?pi x?>"))
  (signals exsimd:xml-error (parse-to-json "<?xml-stylesheet x?>"
                                           *patient* "</Patient>"))
  (signals exsimd:xml-error
    (parse-to-json "<fhir:Patient xmlns:fhir=\"http://hl7.org/fhir\"/>"))
  (signals exsimd:xml-error (parse-to-json "<Patient xmlns=\"http://example.org/\"/>"))
  (signals exsimd:xml-error (parse-to-json "<Patient><id value=\"x\"/></Patient>"))
  (signals exsimd:xml-error (parse-to-json "<Nonesuch xmlns=\"http://hl7.org/fhir\"/>"))
  (signals exsimd:xml-error
    (exsimd:parse-xml (make-array 4 :element-type '(unsigned-byte 8)
                                    :initial-contents '(#x3C #xFF #xFE #x3E))))
  ;; what the model table refuses
  (signals exsimd:unknown-element (patient-json "<bogus value=\"x\"/>"))
  (signals exsimd:unknown-element (patient-json "<gender><bogus value=\"x\"/></gender>"))
  (signals exsimd:xml-error (patient-json "<gender bogus=\"x\"/>"))
  (signals exsimd:xml-error (patient-json "<name value=\"x\"/>"))
  ;; document order, and a repeat in two runs
  (signals exsimd:xml-error (patient-json "<gender value=\"male\"/><active value=\"true\"/>"))
  (signals exsimd:xml-error (patient-json "<name><given value=\"a\"/>"
                                          "<family value=\"f\"/>"
                                          "<given value=\"b\"/></name>"))
  ;; values
  (signals exsimd:xml-error (patient-json "<deceasedBoolean value=\"yes\"/>"))
  (signals exsimd:xml-error (patient-json "<multipleBirthInteger value=\"x\"/>"))
  (signals exsimd:xml-error (patient-json "<gender value=\"a&bogus;b\"/>"))
  ;; character data outside the narrative
  (signals exsimd:xml-error (patient-json "<gender value=\"male\"/>text"))
  ;; an empty Patient is the smallest legal document
  (is (equal "{\"resourceType\":\"Patient\"}"
             (parse-to-json "<Patient xmlns=\"http://hl7.org/fhir\"/>"))))

(defun bench-inputs ()
  (loop for (set xml json) in (xml-rows)
        collect (cons (file-octets (merge-pathnames xml *repository*))
                      (file-octets (merge-pathnames json *repository*)))))

(defun parse-pass (inputs function rounds)
  (let ((start (get-internal-real-time))
        (bytes 0))
    (dotimes (round rounds)
      (setf bytes 0)
      (dolist (input inputs)
        (funcall function input)
        (incf bytes (length input))))
    (values (/ (float (- (get-internal-real-time) start) 1d0)
               internal-time-units-per-second)
            bytes)))

(defun bench-one (label inputs function passes rounds)
  (parse-pass inputs function 1)
  (let ((rates '()) (bytes 0))
    (dotimes (pass passes)
      (multiple-value-bind (seconds read) (parse-pass inputs function rounds)
        (setf bytes read)
        (push (/ (* rounds (/ read 1d6)) seconds) rates)))
    (format t "~a: ~d documents, ~,2f MB in, ~,1f MB/s ~
               (~,1f to ~,1f over ~d passes of ~d rounds), ~
               ~,3f bytes/cycle at 4.0 GHz, ~,1f us/resource~%"
            label (length inputs) (/ bytes 1d6)
            (median rates) (reduce #'min rates) (reduce #'max rates)
            passes rounds
            (/ (* (median rates) 1d6) 4d9)
            (/ (* 1d6 (/ bytes 1d6) (/ 1 (median rates))) (length inputs)))))

(defun bench-parser (&key (passes 5) (rounds 10))
  (let ((inputs (bench-inputs))
        (parser (jaysimd:make-parser)))
    (bench-one "exsimd:parse-xml      " (mapcar #'car inputs)
               (lambda (octets) (exsimd:parse-xml octets :parser parser))
               passes rounds)
    (bench-one "jaysimd:parse-document" (mapcar #'cdr inputs)
               (lambda (octets) (jaysimd:parse-document octets :parser parser))
               passes rounds)))
