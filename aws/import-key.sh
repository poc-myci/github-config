#!/usr/bin/env bash
# usage: import-key.sh KEY_ID FILE.pem - puts the private key of the GitHub App in KMS, which never gives it back.
# Delete the file afterwards.
set -euo pipefail
key=$1 pem=$2
umask 077
work=$(mktemp -d)
trap 'shred -u "$work"/* 2>/dev/null || true; rmdir "$work"' EXIT
aws kms get-parameters-for-import --key-id "$key" --wrapping-algorithm RSA_AES_KEY_WRAP_SHA_256 --wrapping-key-spec RSA_4096 > "$work/parameters"
jq -r .ImportToken "$work/parameters" | base64 -d > "$work/token"
jq -r .PublicKey "$work/parameters" | base64 -d > "$work/wrapping.der"
openssl pkcs8 -topk8 -nocrypt -in "$pem" -outform DER -out "$work/key.der"
# The App's key is too long for RSA, so a random AES key wraps it, and RSA wraps the AES key.
openssl rand 32 > "$work/aes"
openssl enc -id-aes256-wrap-pad -iv A65959A6 -K "$(od -An -tx1 -v "$work/aes" | tr -d ' \n')" -in "$work/key.der" -out "$work/wrapped-key"
openssl pkeyutl -encrypt -pubin -keyform DER -inkey "$work/wrapping.der" -in "$work/aes" -out "$work/wrapped-aes" \
  -pkeyopt rsa_padding_mode:oaep -pkeyopt rsa_oaep_md:sha256 -pkeyopt rsa_mgf1_md:sha256
cat "$work/wrapped-aes" "$work/wrapped-key" > "$work/material"
aws kms import-key-material --key-id "$key" --encrypted-key-material "fileb://$work/material" --import-token "fileb://$work/token" --expiration-model KEY_MATERIAL_DOES_NOT_EXPIRE > /dev/null
# KMS must now have the same key as the file.
same() { openssl pkey "$@" -outform DER | sha256sum; }
[ "$(aws kms get-public-key --key-id "$key" --query PublicKey --output text | base64 -d | same -pubin -inform DER)" = "$(same -in "$pem" -pubout)" ]
echo "Imported. Now delete $pem"
