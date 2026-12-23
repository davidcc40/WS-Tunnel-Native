#!/bin/sh
# Compilar con un SDK OpenWrt ya preparado con cabeceras y bibliotecas de OpenSSL.
set -eu
cd "$(dirname "$0")"
: "${CC:?compilador cruzado}" "${STAGING_DIR:?staging_dir del SDK}" "${TARGET_DIR:?target del SDK}"
: "${ARCH:?arquitectura OpenWrt}" "${LOADER:?ruta musl del router}" "${ABI:?3 o 1.1}"
case "$ABI" in 3|1.1) ;; *) exit 1;; esac
case "$ARCH" in ''|*[!A-Za-z0-9_-]*) exit 1;;esac
lib=$TARGET_DIR/usr/lib
out=bin/$ARCH
mkdir -p "$out"
[ ! -f "$out/loader" ] || [ "$(cat "$out/loader")" = "$LOADER" ] || exit 1
# CFLAGS y LDFLAGS son listas de argumentos del SDK.
"$CC" -O2 ${CFLAGS:-} -fPIE -pie -Wall -Wl,-z,relro,-z,now -s \
 -I"$TARGET_DIR/usr/include" wstun.c ${LDFLAGS:-} -L"$lib" \
 "$lib/libssl.so.$ABI" "$lib/libcrypto.so.$ABI" -o "$out/client-$ABI"
printf '%s\n' "$LOADER" >"$out/loader"
