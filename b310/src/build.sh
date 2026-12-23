#!/bin/sh
set -eu
cd "$(dirname "$0")"
: "${SSL_DIR:?Directorio absoluto de OpenSSL compilado para ARM}"
cc=${CC:-arm-openwrt-linux-gcc}
"$cc" -O2 -static -march=armv7-a -mtune=cortex-a9 -mfpu=vfpv3-d16 -mfloat-abi=hard \
 -ffunction-sections -fdata-sections -Wl,--gc-sections -s -Wall \
 -I"$SSL_DIR/include" wstun.c "$SSL_DIR/libssl.a" "$SSL_DIR/libcrypto.a" -pthread -o ../wstun
