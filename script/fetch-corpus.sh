#!/bin/bash
# SPDX-FileCopyrightText: © 2026 m-creations GmbH
# SPDX-License-Identifier: AGPL-3.0-or-later

# Fetches the full FHIR R4 example set in both published forms and the
# HL7 validator jar, into directories git ignores.
set -euo pipefail
cd "$(dirname "$0")/.."

: "${VALIDATOR_VERSION:=6.10.4}"
corpus=test/data/corpus/full
mkdir -p "$corpus" tools

fetch() { # url target
  if [[ -s $2 ]]; then
    echo "have     $2"
    return
  fi
  echo "fetching $2"
  curl -fsSL --retry 3 -o "$2.part" "$1"
  mv "$2.part" "$2"
}

fetch https://hl7.org/fhir/R4/examples-json.zip "$corpus/examples-json.zip"
fetch https://hl7.org/fhir/R4/examples.zip "$corpus/examples.zip"
fetch "https://github.com/hapifhir/org.hl7.fhir.core/releases/download/$VALIDATOR_VERSION/validator_cli.jar" \
      tools/validator_cli.jar

unpack() { # directory archive
  mkdir -p "$1"
  (cd "$1" && unzip -qo "../$(basename "$2")")
}

unpack "$corpus/json" examples-json.zip
unpack "$corpus/xml" examples.zip

echo "json $(ls "$corpus/json" | wc -l) files, xml $(ls "$corpus/xml" | wc -l) files"
