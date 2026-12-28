#!/bin/zsh
# Makes this Mac's release identity: a self-signed certificate named "Q Releases" in a keychain of its own,
# beside the keychain's password, in ~/Library/Application Support/Q Signing. Run once.
#
# Every copy of Q accepts an update only from the identity that signed it. Keep that folder, and a copy of it somewhere safe:
# without it, people have to install the next version by hand. Anyone who has it can sign updates as you.
set -e
home="$HOME/Library/Application Support/Q Signing"
[[ -e $home/Q.keychain-db ]] && { echo "There is already an identity in $home" >&2; exit 1 }
mkdir -p "$home"; chmod 700 "$home"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/cert.cnf" <<'C'
[req]
distinguished_name=dn
x509_extensions=v3
prompt=no
[dn]
CN=Q Releases
[v3]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
C
ssl=/usr/bin/openssl        # the system's: macOS reads the files it writes
(umask 077; $ssl rand -hex 24 > "$home/password")
pw=$(<"$home/password")
$ssl req -x509 -newkey rsa:3072 -nodes -keyout "$tmp/key.pem" -out "$tmp/cert.pem" -days 10950 -config "$tmp/cert.cnf" 2>/dev/null
$ssl pkcs12 -export -inkey "$tmp/key.pem" -in "$tmp/cert.pem" -out "$tmp/identity.p12" -passout "pass:$pw" -name "Q Releases"
security create-keychain -p "$pw" "$home/Q.keychain-db"
security set-keychain-settings "$home/Q.keychain-db"
security unlock-keychain -p "$pw" "$home/Q.keychain-db"
security import "$tmp/identity.p12" -k "$home/Q.keychain-db" -P "$pw" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$pw" "$home/Q.keychain-db" >/dev/null
echo "Made the identity in $home"
