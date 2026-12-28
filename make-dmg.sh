#!/bin/zsh
# Builds build/Q.dmg, the app beside a link to Applications, and build/notes.md, the release's notes from the changelogs.
# Needs the release identity (see build.sh): a copy signed any other way could not update itself.
set -e
cd "${0:a:h}"
key="$HOME/Library/Application Support/Q Signing/Q.keychain-db"
[[ -n $Q_SIGN || -f $key ]] || { echo "No release identity on this Mac. Run ./new-signing-identity.sh, or set Q_SIGN." >&2; exit 1 }
[[ $Q_SIGN != - ]] || { echo "Q_SIGN=- is an ad-hoc signature: no copy signed that way can update itself." >&2; exit 1 }
[[ -z $Q_SIGN || ! -f $key ]] || { echo "Q_SIGN is set, so this Mac's release identity would not be used. Unset it." >&2; exit 1 }
./build.sh
codesign --verify --strict build/Q.app
sign=$(codesign -dvv build/Q.app 2>&1)
[[ $sign != *Signature=adhoc* ]] || { echo "The app came out with an ad-hoc signature." >&2; exit 1 }
echo "Q $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' build/Q.app/Contents/Info.plist), signed by $(print -r -- "$sign" | awk -F= '/^Authority=/{print $2; exit}')"
dir=$(mktemp -d)
cp -R build/Q.app "$dir/"
ln -s /Applications "$dir/Applications"
rm -f build/Q.dmg
hdiutil create -quiet -volname Q -srcfolder "$dir" -fs HFS+ -format UDZO build/Q.dmg
rm -rf "$dir"
# the newest version's part of each changelog; Q reads the Arabic after the marker
newest() { awk '/^## /{n++; next} n==1' "$1" | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}' }
{ newest CHANGELOG.md; echo; echo "<!-- ar -->"; echo; newest CHANGELOG.ar.md; echo
  echo "**Install**: open Q.dmg and drag Q to Applications. Q is not notarized by Apple, so the first time go to System Settings > Privacy & Security and click Open Anyway. From 1.3 on, Q updates itself when you agree."
} > build/notes.md
echo "$PWD/build/Q.dmg"
