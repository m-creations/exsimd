;;; SPDX-FileCopyrightText: © 2026 m-creations GmbH
;;; SPDX-License-Identifier: AGPL-3.0-or-later

(in-package #:exsimd/test)

(defsuite* (writer-tests :in exsimd-tests))

(defparameter *json-to-xml-sets*
  '(("spec/json-to-xml" . 66)
    ("isik" . 33)
    ("uscore" . 12)))

(defun file-octets (path)
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (let ((octets (make-array (file-length in) :element-type '(unsigned-byte 8))))
      (read-sequence octets in)
      octets)))

(defun parse-corpus-file (relative)
  (jaysimd:parse-document
   (file-octets (merge-pathnames relative *repository*))))

(defun write-corpus-file (relative output)
  (with-open-file (out output :direction :output :element-type '(unsigned-byte 8)
                              :if-exists :supersede)
    (exsimd:write-xml (parse-corpus-file relative) :stream out :indent 2)))

(defun compare-directories (ours theirs)
  (let ((output (uiop:run-program
                 (list "python3" "script/canonical.py"
                       (uiop:native-namestring ours)
                       (uiop:native-namestring theirs))
                 :directory *repository* :output :string
                 :ignore-error-status t))
        (differences '())
        (compared 0))
    (with-input-from-string (in output)
      (loop for line = (read-line in nil)
            while line
            do (cond ((zerop (length line)))
                     ((char= (char line 0) #\Space))
                     ((char= (char line 0) #\#)
                      (let ((mark (search " files compared" line)))
                        (when mark
                          (setf compared (parse-integer line :start 2 :end mark)))))
                     (t (let* ((end (position #\Space line))
                               (rest (position #\Space line :start end :test #'char/=))
                               (gap (position #\Space line :start rest)))
                          (push (list (subseq line 0 end)
                                      (subseq line rest gap)
                                      (string-trim " " (subseq line gap)))
                                differences))))))
    (values (nreverse differences) compared)))

(defun tolerated-p (difference)
  (destructuring-bind (class file path) difference
    (and (string= file "json-edge-cases.xml")
         (>= (length path) 3)
         (string= "/id" path :start2 (- (length path) 3))
         (or (string= class "only-left-attribute")
             (string= class "only-right")))))

(defun writer-gate (&key (verbose t))
  (let ((root (uiop:ensure-directory-pathname
               (format nil "~aexsimd-gate-~d"
                       (uiop:temporary-directory) (sb-posix:getpid))))
        (files 0) (differing 0) (errors 0) (tolerated 0) (reasons '()))
    (unwind-protect
         (progn
           (dolist (set *json-to-xml-sets*)
             (let ((rows (remove (car set) (manifest-rows)
                                 :key #'first :test-not #'string=))
                   (ours (merge-pathnames (substitute #\- #\/ (car set)) root)))
               (ensure-directories-exist (uiop:ensure-directory-pathname ours))
               (dolist (row rows)
                 (incf files)
                 (handler-case
                     (write-corpus-file
                      (second row)
                      (merge-pathnames (pathname-name (third row))
                                       (make-pathname
                                        :type "xml"
                                        :defaults (uiop:ensure-directory-pathname ours))))
                   (error (condition)
                     (incf errors)
                     (push (format nil "~a: ~a" (second row) condition) reasons))))
               (let ((gold (merge-pathnames (third (first rows)) *repository*))
                     (bad (make-hash-table :test #'equal)))
                 (multiple-value-bind (differences compared)
                     (compare-directories (uiop:ensure-directory-pathname ours)
                                          (uiop:pathname-directory-pathname gold))
                   (unless (= compared (cdr set))
                     (push (format nil "~a: ~d files compared, expected ~d"
                                   (car set) compared (cdr set))
                           reasons)
                     (incf errors (abs (- compared (cdr set)))))
                   (dolist (difference differences)
                     (if (tolerated-p difference)
                         (incf tolerated)
                         (progn (setf (gethash (second difference) bad) t)
                                (push (format nil "~{~a ~a ~a~^ ~}" difference)
                                      reasons))))
                   (incf differing (hash-table-count bad))))))
           (when verbose
             (format t "writer: ~d/~d canonical-equal, ~d differing, ~d errors~%"
                     (- files differing errors) files differing errors)
             (format t "writer: ~d tolerated difference~:p, all of class ~
                        \"Element.id on a repeating primitive\"~%" tolerated)
             (dolist (reason (reverse reasons))
               (format t "  ~a~%" reason)))
           (values files differing errors tolerated))
      (uiop:delete-directory-tree root :validate t :if-does-not-exist :ignore))))

(deftest the-corpus-gate-is-green ()
  (multiple-value-bind (files differing errors tolerated) (writer-gate :verbose nil)
    (is (= 111 files))
    (is (zerop differing))
    (is (zerop errors))
    (is (= 2 tolerated))))

(defun full-corpus-pairs ()
  (let ((json (make-hash-table :test #'equal))
        (pairs '()))
    (dolist (path (directory (merge-pathnames "test/data/corpus/full/json/*.json"
                                              *repository*)))
      (setf (gethash (pathname-name path) json) path))
    (dolist (path (directory (merge-pathnames "test/data/corpus/full/xml/*.xml"
                                              *repository*)))
      (let* ((name (pathname-name path))
             (paren (position #\( name))
             (source (gethash (if paren (subseq name 0 paren) name) json)))
        (when source (push (cons source name) pairs))))
    (nreverse pairs)))

(defun full-tolerated-p (difference)
  (destructuring-bind (class path) difference
    (or (and (string= class "narrative-text") (search "/div" path))
        (and (or (string= class "only-left") (string= class "only-right"))
             (search "/meta" path))
        (string= class "decimal-format"))))

(defun writer-gate-full ()
  (let ((pairs (full-corpus-pairs))
        (out (uiop:ensure-directory-pathname
              (format nil "~aexsimd-full-~d"
                      (uiop:temporary-directory) (sb-posix:getpid))))
        (errors 0) (bytes 0) (tolerated 0) (classes (make-hash-table :test #'equal))
        (bad (make-hash-table :test #'equal)))
    (unless pairs
      (format t "writer: no full corpus under test/data/corpus/full; ~
                 run script/fetch-corpus.sh~%")
      (return-from writer-gate-full nil))
    (ensure-directories-exist out)
    (unwind-protect
         (let ((start (get-internal-real-time)))
           (loop for (source . name) in pairs
                 do (handler-case
                        (with-open-file (sink (merge-pathnames
                                               (concatenate 'string name ".xml") out)
                                              :direction :output
                                              :element-type '(unsigned-byte 8)
                                              :if-exists :supersede)
                          (exsimd:write-xml
                           (jaysimd:parse-document (file-octets source))
                           :stream sink)
                          (incf bytes (file-position sink)))
                      (error (condition)
                        (incf errors)
                        (format t "  ~a: ~a~%" name condition))))
           (format t "writer: ~d/~d wrote without error, ~,1f MB of XML in ~,1f s~%"
                   (- (length pairs) errors) (length pairs) (/ bytes 1d6)
                   (/ (float (- (get-internal-real-time) start) 1d0)
                      internal-time-units-per-second))
           (dolist (difference (compare-directories
                                out (merge-pathnames "test/data/corpus/full/xml/"
                                                     *repository*)))
             (destructuring-bind (class file path) difference
               (if (full-tolerated-p (list class path))
                   (progn (incf tolerated) (incf (gethash class classes 0)))
                   (setf (gethash file bad) t))))
           (format t "writer: ~d/~d canonical-equal, ~d differing, ~d tolerated~%"
                   (- (length pairs) (hash-table-count bad) errors)
                   (length pairs) (hash-table-count bad) tolerated)
           (let ((rows '()))
             (maphash (lambda (class count) (push (cons class count) rows)) classes)
             (dolist (row (sort rows #'> :key #'cdr))
               (format t "  ~a ~d~%" (car row) (cdr row)))))
      (uiop:delete-directory-tree out :validate t :if-does-not-exist :ignore))))

(defun written-string (relative)
  (sb-ext:octets-to-string
   (exsimd:write-xml (parse-corpus-file relative) :indent 2)
   :external-format :utf-8))

(deftest element-id-on-a-repeating-primitive-is-an-attribute ()
  (let ((xml (written-string "test/data/corpus/spec/json/json-edge-cases.json")))
    (is (search "<given id=\"a3\" value=\"Denise\">" xml))
    (is (not (search "<id value=\"a3\"/>" xml)))
    (is (search "<family value=\"du March" xml))
    (is (search "<active>" xml))
    (is (search "<multipleBirthInteger value=\"3\"/>" xml))
    (is (search "<deceasedBoolean value=\"true\"/>" xml))))

(defun narrative-octets (document)
  (let ((spans '()))
    (labels ((walk (node)
               (case (jaysimd:json-type node)
                 (:object (jaysimd:map-json-object
                           (lambda (key value)
                             (if (string= key "div")
                                 (multiple-value-bind (octets start end)
                                     (jaysimd:json-string-octets value)
                                   (push (subseq octets start end) spans))
                                 (walk value)))
                           node))
                 (:array (jaysimd:map-json-array #'walk node)))))
      (walk (jaysimd:document-root document)))
    (nreverse spans)))

(deftest every-narrative-survives-byte-for-byte ()
  (let ((narratives 0))
    (dolist (set *json-to-xml-sets*)
      (dolist (row (remove (car set) (manifest-rows)
                           :key #'first :test-not #'string=))
        (let* ((document (parse-corpus-file (second row)))
               (xml (exsimd:write-xml document)))
          (dolist (span (narrative-octets document))
            (incf narratives)
            (is (search span xml) "narrative not byte-identical in ~a"
                (second row))))))
    (is (= 99 narratives))))

(defun write-json (string &rest arguments)
  (apply #'exsimd:write-xml (jaysimd:parse-document string) arguments))

(deftest the-writer-refuses-what-it-cannot-place ()
  (signals exsimd:unknown-member
    (write-json "{\"resourceType\":\"Patient\",\"bogus\":\"x\"}"))
  (signals exsimd:unknown-member
    (write-json "{\"resourceType\":\"Patient\",\"name\":[{\"bogus\":1}]}"))
  (signals exsimd:unknown-member
    (write-json "{\"resourceType\":\"Patient\",\"_name\":[{}]}"))
  (signals exsimd:unknown-member
    (write-json "{\"resourceType\":\"Patient\",\"_gender\":{\"bogus\":1}}"))
  (signals exsimd:unknown-type
    (write-json "{\"resourceType\":\"Nonesuch\"}"))
  (signals exsimd:unsupported
    (write-json "{\"id\":\"x\"}"))
  (signals exsimd:unsupported
    (write-json "{\"resourceType\":\"Patient\",\"contained\":[{\"id\":\"c\"}]}"))
  (signals exsimd:unsupported
    (write-json "{\"resourceType\":\"Patient\",\"gender\":{}}"))
  (is (equal "<?xml version=\"1.0\" encoding=\"UTF-8\"?><Patient xmlns=\"http://hl7.org/fhir\"/>"
             (sb-ext:octets-to-string
              (write-json "{\"resourceType\":\"Patient\"}")
              :external-format :utf-8))))

(deftest the-five-entities-and-the-three-whitespace-references ()
  (is (search "value=\"&amp;&lt;&gt;&quot;&apos;\""
              (sb-ext:octets-to-string
               (write-json "{\"resourceType\":\"Patient\",\"gender\":\"&<>\\\"'\"}")
               :external-format :utf-8)))
  (is (search "value=\"a&#x9;b&#xA;c&#xD;d\""
              (sb-ext:octets-to-string
               (write-json "{\"resourceType\":\"Patient\",\"gender\":\"a\\tb\\nc\\rd\"}")
               :external-format :utf-8)))
  (is (search "value=\"1.00\""
              (sb-ext:octets-to-string
               (write-json "{\"resourceType\":\"Observation\",\"valueQuantity\":{\"value\":1.00}}")
               :external-format :utf-8))))

(defun corpus-documents ()
  (loop for set in *json-to-xml-sets*
        nconc (loop for row in (remove (car set) (manifest-rows)
                                       :key #'first :test-not #'string=)
                    collect (parse-corpus-file (second row)))))

(defun time-pass (documents function writer rounds)
  (let ((start (get-internal-real-time))
        (bytes 0))
    (dotimes (round rounds)
      (setf bytes 0)
      (dolist (document documents)
        (incf bytes (nth-value 1 (funcall function document writer)))))
    (values (/ (float (- (get-internal-real-time) start) 1d0)
               internal-time-units-per-second)
            bytes)))

(defun median (numbers)
  (nth (floor (length numbers) 2) (sort (copy-list numbers) #'<)))

(defun bench-writer (&key (passes 5) (rounds 40))
  (let ((documents (corpus-documents))
        (writer (jaysimd:make-json-writer)))
    (dolist (pair (list (cons "exsimd:write-xml"
                              (lambda (document writer)
                                (exsimd:write-xml document :writer writer)))
                        (cons "jaysimd:serialize"
                              (lambda (document writer)
                                (jaysimd:serialize document :writer writer)))))
      (destructuring-bind (label . function) pair
        (time-pass documents function writer 1)
        (let ((rates '()) (bytes 0))
          (dotimes (pass passes)
            (multiple-value-bind (elapsed written)
                (time-pass documents function writer rounds)
              (setf bytes written)
              (push (/ (* rounds (/ written 1d6)) elapsed) rates)))
          (format t "~a: ~d documents, ~,2f MB out, ~,1f MB/s ~
                     (~,1f to ~,1f over ~d passes of ~d rounds), ~,1f us/resource~%"
                  label (length documents) (/ bytes 1d6)
                  (median rates) (reduce #'min rates) (reduce #'max rates)
                  passes rounds
                  (/ (* 1d6 (/ bytes 1d6) (/ 1 (median rates)))
                     (length documents))))))))
