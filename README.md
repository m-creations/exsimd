# exsimd

FHIR XML writer and parser for Common Lisp (SBCL), tape-based in the
manner of jaysimd. Scope: the XML form of FHIR R4.

```lisp
;; JSON to XML: a jaysimd document in, octets or a stream out
(exsimd:write-xml (jaysimd:parse-document json-octets))

;; XML to the jaysimd tape: the result is what jaysimd makes of the
;; equivalent JSON
(exsimd:parse-xml xml-octets)
```

`write-xml` takes `:stream`, `:indent` and a reusable `:writer`;
`parse-xml` takes a string or an octet vector and a reusable
`:parser`. Both signal a condition that names the place of the fault:
`exsimd:write-error` with its path, `exsimd:xml-error` with its
position.

The element table of FHIR R4 that both directions consult is generated
from the package `hl7.fhir.r4.core` 4.0.1 by
`script/generate-model.lisp`.

## Tests

```lisp
(asdf:test-system "exsimd")
```

The suite compares both directions with a corpus of FHIR R4, US Core
and ISiK examples in `test/data/` and with the conversions the HL7
validator makes of them. `script/fetch-corpus.sh` fetches the full
example set of FHIR R4 for the larger checks; `script/make-gold.sh`
makes the conversions again.

## Contributions

See [CONTRIBUTING.org](./CONTRIBUTING.org).

## Licence

The software in this project is published under [GNU Affero General Public License, version 3 or later](./LICENSES/AGPL-3.0-or-later.txt). m-creations GmbH also offers the library under commercial licences.

Third-party material in this project keeps its own licence; see `NOTICE`.

We use the [REUSE specification](https://reuse.software/) to specify the licence of each file.

SPDX-License-Identifier: AGPL-3.0-or-later

SPDX-FileCopyrightText: © 2026 m-creations GmbH
