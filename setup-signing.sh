#!/bin/zsh
# Creates (once) a stable local code-signing certificate for Capt and Clip,
# in a dedicated keychain. Without it, macOS forgets the permissions
# (Screen Recording, Accessibility) every time the apps are rebuilt.
set -e
KC="$HOME/Library/Keychains/capt-signing.keychain-db"
CONF="$HOME/.config/capt"
NAME="Capt Local Signing"
if [[ -f "$KC" && -f "$CONF/keychain-pass" ]]; then echo "Local signing certificate already set up."; exit 0; fi
# orphaned keychain (password lost): start over
[[ -f "$KC" ]] && { security delete-keychain "$KC" 2>/dev/null || true; }
mkdir -p "$CONF"; chmod 700 "$CONF"
PW=$(/usr/bin/openssl rand -hex 24)
print -r -- "$PW" > "$CONF/keychain-pass"; chmod 600 "$CONF/keychain-pass"
TMP=$(mktemp -d)
cat > "$TMP/cfg" <<CFG
[req]
distinguished_name=dn
x509_extensions=ext
prompt=no
[dn]
CN=$NAME
[ext]
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
basicConstraints=critical,CA:false
CFG
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$TMP/cfg" -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
# /usr/bin/openssl (LibreSSL) writes a .p12 the macOS keychain can read; OpenSSL 3 would need -legacy
/usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -out "$TMP/capt.p12" -passout pass:"$PW" -name "$NAME"
security create-keychain -p "$PW" "$KC"
security set-keychain-settings "$KC"
security unlock-keychain -p "$PW" "$KC"
security import "$TMP/capt.p12" -k "$KC" -P "$PW" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$PW" "$KC" >/dev/null
rm -rf "$TMP"
# codesign only finds the identity if the keychain is in the search list
# (read line by line so paths with spaces work)
KCS=("${(@f)$(security list-keychains -d user | sed -e 's/^[[:space:]]*"//' -e 's/"[[:space:]]*$//')}")
security list-keychains -d user -s "${KCS[@]}" "$KC"
echo "Certificate \"$NAME\" created in $KC"
