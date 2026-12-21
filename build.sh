#!/bin/zsh
# Builds dist/PhotoFrame.app. Does NOT quit, replace, or launch the copy you are using.
set -e
cd "$(dirname "$0")"
swift build -c release
APP=dist/PhotoFrame.app
rm -rf $APP
mkdir -p $APP/Contents/MacOS
cp .build/release/PhotoFrame $APP/Contents/MacOS/
cp Info.plist $APP/Contents/
codesign --force --sign - $APP
xattr -cr $APP
echo "Built $(pwd)/$APP  (run ./install.sh when you want to switch to it)"
