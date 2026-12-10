#!/usr/bin/env bash
# N8 wrapper: scan frontend source and build output for privileged credential values.
# Usage: tests/secret-scan/n8_frontend_secret_scan.sh <frontend-dir>   (scans src, public, index.html, out, dist)
set -uo pipefail
DIR="${1:?frontend dir}"
TARGETS=()
for t in src public index.html out dist .; do [[ -e "$DIR/$t" ]] && TARGETS+=("$DIR/$t"); done
exec python3 "$(dirname "$0")/scan_frontend.py" "${TARGETS[@]}"
