#!/bin/bash
# Create two public client archives using an explicit file list.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p dist
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
d=$tmp/b310-nuevo
mkdir -p "$d"/{configs,auto,licenses}
cp b310/{wstun,activar.sh,instalar.sh,perfil.sh} "$d/"
cp b310/auto/{arranque,control,operador,sesion}.sh "$d/auto/"
cp b310/licenses/{OpenSSL,musl}.txt "$d/licenses/"
(cd "$d";sha256sum wstun *.sh auto/*.sh >SHA256SUMS)
tar -C "$tmp" -czf dist/b310.tar.gz b310-nuevo
tar czf dist/archer-a7.tar.gz client/{install.sh,cliente.sh,cambiar.sh,estado.sh,wsnative43} client/bin/mips_24kc/{client-1.1,client-3,loader}
(cd dist; sha256sum archer-a7.tar.gz b310.tar.gz >SHA256SUMS)
echo 'Ready in dist/'
