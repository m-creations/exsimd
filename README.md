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

## Licence

GNU Affero General Public License, version 3 or later; see `LICENCE`
and `NOTICE`. m-creations GmbH also offers the library under
commercial licences.

Contributions: see `CONTRIBUTING.org`.
