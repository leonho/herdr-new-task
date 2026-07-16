#!/usr/bin/env bash
# Compile the NLTagger noun extractor. No-op when swiftc is unavailable
# (the picker falls back to word heuristics).
set -euo pipefail
cd "$(dirname "$0")/.."

command -v swiftc >/dev/null 2>&1 || { echo "swiftc not found; skipping noun-extract build"; exit 0; }
mkdir -p bin
swiftc -O scripts/noun-extract.swift -o bin/noun-extract
echo "built bin/noun-extract"
