#!/bin/zsh
# Quits the running Photo Frame, copies dist/PhotoFrame.app to /Applications, relaunches.
set -e
cd "$(dirname "$0")"
[ -d dist/PhotoFrame.app ] || { echo "Run ./build.sh first"; exit 1; }
pkill -x PhotoFrame || true
sleep 1
rm -rf /Applications/PhotoFrame.app
cp -R dist/PhotoFrame.app /Applications/
open /Applications/PhotoFrame.app
echo "Installed and launched /Applications/PhotoFrame.app"
