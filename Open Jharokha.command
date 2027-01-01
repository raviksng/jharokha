#!/bin/zsh
set -eu
cd "${0:A:h}"
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
if /usr/sbin/lsof -nP -iTCP:8737 -sTCP:LISTEN >/dev/null; then
  echo 'Port 8737 is in use. Close the previous preview with Control-C before reopening.'
  exit 1
fi
echo 'Starting the offline preview. Keep this window open. Press Control-C to stop.'
exec uv run --offline --frozen jharokha review
