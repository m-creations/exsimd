#!/bin/bash
# SPDX-FileCopyrightText: © 2026 m-creations GmbH
# SPDX-License-Identifier: AGPL-3.0-or-later

# Regenerate test/data/gold/ from the committed corpus with the HL7
# validator, then write the manifest. Needs tools/validator_cli.jar
# (script/fetch-corpus.sh) and a Java 17 runtime in $JAVA.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
jar=$root/tools/validator_cli.jar
: "${JAVA:=java}"

[[ -s $jar ]] || { echo "no $jar; run script/fetch-corpus.sh" >&2; exit 1; }

convert() { # sourcedir sourceext golddir goldext
  local src=$1 from=$2 dst=$3 to=$4 tmp
  tmp=$(mktemp -d)
  cp "$src"/*."$from" "$tmp/"
  # -outputSuffix writes next to its input: convert a copy
  (cd "$tmp" && "$JAVA" -jar "$jar" convert -version 4.0.1 -outputSuffix "$to" ./*."$from")
  mkdir -p "$dst"
  rm -f "$dst"/*."$to"
  local f base
  for f in "$tmp"/*."$from"."$to"; do
    base=$(basename "$f" ".$from.$to")
    mv "$f" "$dst/$base.$to"
  done
  rm -rf "$tmp"
  echo "$dst: $(ls "$dst" | wc -l) files"
}

convert test/data/corpus/spec/json json test/data/gold/spec/json-to-xml xml
convert test/data/corpus/spec/xml  xml  test/data/gold/spec/xml-to-json json
convert test/data/corpus/isik      json test/data/gold/isik             xml
convert test/data/corpus/uscore    json test/data/gold/uscore           xml

note() { # set basename
  case "$1/$2" in
    spec/json-to-xml/json-edge-cases)
      echo "Element.id on a repeating primitive written as a child element, not an attribute" ;;
    *) echo "-" ;;
  esac
}

rows() { # set sourcedir sourceext golddir goldext
  local set=$1 src=$2 from=$3 dst=$4 to=$5 g base source
  for g in "$dst"/*."$to"; do
    base=$(basename "$g" ".$to")
    source=$src/$base.$from
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$set" "$source" "$g" \
      "$(sha256sum <"$source" | cut -d' ' -f1)" \
      "$(sha256sum <"$g" | cut -d' ' -f1)" \
      "$(note "$set" "$base")"
  done
}

{
  printf 'set\tsource\tgold\tsource_sha256\tgold_sha256\tnote\n'
  rows spec/json-to-xml test/data/corpus/spec/json json test/data/gold/spec/json-to-xml xml
  rows spec/xml-to-json test/data/corpus/spec/xml  xml  test/data/gold/spec/xml-to-json json
  rows isik             test/data/corpus/isik      json test/data/gold/isik             xml
  rows uscore           test/data/corpus/uscore    json test/data/gold/uscore           xml
} > test/data/gold/manifest.tsv
echo "manifest: $(($(wc -l < test/data/gold/manifest.tsv) - 1)) rows"

if [[ ${1:-} == check ]]; then
  back=$(mktemp -d)
  for set in spec:test/data/gold/spec/json-to-xml:test/data/corpus/spec/json \
             isik:test/data/gold/isik:test/data/corpus/isik \
             uscore:test/data/gold/uscore:test/data/corpus/uscore; do
    IFS=: read -r name gold source <<<"$set"
    mkdir -p "$back/$name"
    cp "$gold"/*.xml "$back/$name/"
    (cd "$back/$name" && "$JAVA" -jar "$jar" convert -version 4.0.1 -outputSuffix json ./*.xml)
    for f in "$back/$name"/*.xml.json; do mv "$f" "${f%.xml.json}.json"; done
    rm -f "$back/$name"/*.xml
    echo "### $name: gold XML converted back to JSON, against the corpus JSON"
    python3 script/canonical.py -q "$back/$name" "$source" || true
  done
  rm -rf "$back"
  echo "### the gold conversion against the published examples"
  python3 script/canonical.py -q test/data/gold/spec/json-to-xml test/data/corpus/spec/xml || true
  python3 script/canonical.py -q test/data/gold/spec/xml-to-json test/data/corpus/spec/json || true
fi
