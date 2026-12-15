;;; SPDX-FileCopyrightText: © 2026 m-creations GmbH
;;; SPDX-License-Identifier: AGPL-3.0-or-later

(require :asdf)
(asdf:load-system "exsimd/test")
(let ((paths (uiop:symbol-call '#:exsimd/test '#:full-corpus-xml)))
  (if paths
      (uiop:symbol-call '#:exsimd/test '#:roundtrip-gate paths)
      (format t "roundtrip: no full corpus under test/data/corpus/full; ~
                 run script/fetch-corpus.sh~%")))
