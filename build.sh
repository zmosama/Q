#!/bin/zsh
# Builds build/Q.app, signed with the first Apple Development identity (ad-hoc when there is none, or with Q_SIGN=-).
set -e
cd "${0:a:h}"
swift build -c release
app=build/Q.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/Q "$app/Contents/MacOS/"
cp Info.plist "$app/Contents/"
cp -R Icon/Q.icns Resources/*.lproj "$app/Contents/Resources/"
id=${Q_SIGN:-$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')}
codesign --force --options runtime --entitlements Q.entitlements --sign "${id:--}" "$app"
echo "$PWD/$app"
