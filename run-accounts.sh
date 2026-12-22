#!/bin/sh
set -eu
umask 077
dir=$(mktemp -d)
trap 'rm -f "$dir/key.pem" "$dir/cert.pem" "$dir/accounts"; rmdir "$dir"' EXIT
export CERT="$dir/cert.pem" KEY="$dir/key.pem"
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -keyout "$KEY" -out "$CERT" -subj /CN=127.0.0.1 -addext subjectAltName=IP:127.0.0.1 2>/dev/null
go build -o "$dir/accounts" ./cmd/accounts
"$dir/accounts"
