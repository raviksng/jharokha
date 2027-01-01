#!/bin/zsh
set -eu
cd "${0:A:h}"
folder=$(/usr/bin/osascript -e 'POSIX path of (choose folder with prompt "Choose your extracted Google Photos export")')
exec native/import.sh folder "$folder"
