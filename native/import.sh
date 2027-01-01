#!/bin/zsh
set -eu
umask 077
cd "${0:A:h}/.."
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
if ! /usr/bin/fdesetup status | grep -q '^FileVault is On'; then
 echo 'Import paused. FileVault could not be verified.'; exit 1
fi
if (( $(df -k "$HOME" | awk 'END{print $4}') < 52428800 )); then
 echo 'Import paused. Less than 50 GB free.'; exit 1
fi
uv run --offline --frozen jharokha setup
if [[ ! -x .local/vision || native/LocalVision.swift -nt .local/vision ]]; then native/build.sh; fi
if [[ "$1" == collection ]]; then
 echo 'Sampling up to 500 local photos, including undated images.'
else
 echo 'Sampling up to 500 local images from 48 calendar months. Hidden Apple Photos assets and cloud-only originals are excluded.'
fi
echo 'Apple Vision runs on this Mac. No uploads or paid services.'
if [[ "$1" == photos ]]; then
  log=$(mktemp "$HOME/JharokhaPreview/logs/import.XXXXXXXX")
  /usr/bin/open -W -n --stdout "$log" --stderr /dev/null ".local/Jharokha Import.app" --args photos
  grep -E '^(Library images|Eligible assets|Completed|Analyzed|Photos permission|Photos consent|Private root)' "$log" || true
  if ! grep -q '^Completed: [1-9]' "$log"; then
    echo 'Photos access or local images unavailable. No collection opened.'
    exit 1
  fi
elif ! .local/vision "$@"; then
 echo 'No new collection opened. Check Photos permission or select a folder with dated originals.'; exit 1
fi
if [[ -f "$HOME/JharokhaPreview/models/google/siglip2-so400m-patch14-384/model.safetensors" && -f "$HOME/JharokhaPreview/models/immich-app/buffalo_l/recognition/model.onnx" ]]; then
 uv run --offline --frozen python -m jharokha.search.index faces
 uv run --offline --frozen python -m jharokha.search.index images
fi
if /usr/sbin/lsof -nP -iTCP:8737 -sTCP:LISTEN >/dev/null; then
 echo 'Sample saved. Stop the existing preview with Control-C, then open Jharokha again.'
 exit 0
fi
exec "./Open Jharokha.command"
