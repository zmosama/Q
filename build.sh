#!/bin/zsh
# Builds build/Q.app.
# Signed with this Mac's release identity when it has one (./new-signing-identity.sh makes it): only a copy signed that way
# can update itself, and it keeps its permissions from one version to the next. Without one: the first Apple Development
# identity, or ad-hoc. Q_SIGN=<identity> picks another; Q_SIGN=- is ad-hoc.
set -e
cd "${0:a:h}"
swift build -c release
app=build/Q.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/Q "$app/Contents/MacOS/"
strip -S "$app/Contents/MacOS/Q"      # the debug map names every source file by its full path on this Mac
cp Info.plist "$app/Contents/"
cp -R Icon/Q.icns Resources/*.lproj CHANGELOG.md CHANGELOG.ar.md "$app/Contents/Resources/"
home="$HOME/Library/Application Support/Q Signing"
if [[ -z $Q_SIGN && -f $home/Q.keychain-db ]]; then
  security unlock-keychain -p "$(<"$home/password")" "$home/Q.keychain-db"
  codesign --force --options runtime --entitlements Q.entitlements --keychain "$home/Q.keychain-db" --sign "Q Releases" "$app"
else
  id=${Q_SIGN:-$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')}
  codesign --force --options runtime --entitlements Q.entitlements --sign "${id:--}" "$app"
fi
echo "$PWD/$app"
