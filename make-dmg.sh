#!/bin/zsh
# Builds build/Q.dmg: the app beside a link to Applications.
# Ad-hoc signed: an Apple Development certificate would not satisfy Gatekeeper either, and it carries its owner's email.
set -e
cd "${0:a:h}"
Q_SIGN=- ./build.sh
dir=$(mktemp -d)
cp -R build/Q.app "$dir/"
ln -s /Applications "$dir/Applications"
rm -f build/Q.dmg
hdiutil create -quiet -volname Q -srcfolder "$dir" -fs HFS+ -format UDZO build/Q.dmg
rm -rf "$dir"
echo "$PWD/build/Q.dmg"
