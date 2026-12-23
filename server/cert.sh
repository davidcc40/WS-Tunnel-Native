#!/bin/bash
set -euo pipefail
umask 077
host=${1:?Indica el dominio TLS}
[[ $host =~ ^[a-zA-Z0-9.-]+$ && ${#host} -le 127 && $host == *.* ]]
[[ ! -e server.key && ! -e server.crt && ! -e domain ]]
cfg=$(mktemp)
trap 'rm -f "$cfg"' EXIT
cat >"$cfg" <<CONF
[req]
prompt=no
distinguished_name=dn
x509_extensions=leaf
[dn]
CN=$host
[leaf]
basicConstraints=critical,CA:FALSE
subjectAltName=DNS:$host
extendedKeyUsage=serverAuth
subjectKeyIdentifier=hash
CONF
openssl req -new -x509 -config "$cfg" -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -sha256 -days 730 -keyout server.key -out server.crt
openssl verify -purpose sslserver -verify_hostname "$host" -CAfile server.crt server.crt
printf '%s\n' "$host" >domain
