#!/bin/bash
set -euo pipefail
root="$HOME/Library/Application Support/Passage/Runtime"
export HOME="$root" TMPDIR="$root/tmp" HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1 HF_HUB_DISABLE_TELEMETRY=1 HF_HOME="$root/hfcache" TOKENIZERS_PARALLELISM=false
exec /usr/bin/sandbox-exec -p '(version 1)(allow default)(deny network*)' "$root/venv/bin/python" -I -B "$@"
