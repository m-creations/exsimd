;;; SPDX-FileCopyrightText: © 2026 m-creations GmbH
;;; SPDX-License-Identifier: AGPL-3.0-or-later

(require :asdf)
(asdf:load-system "exsimd/test")
(uiop:symbol-call '#:exsimd/test '#:parser-gate-full)
