#!/bin/zsh
set -eu
cd "${0:A:h}"
exec native/import.sh photos
