#!/bin/sh
set -e
./Configure linux-armv4 --cross-compile-prefix=arm-openwrt-linux- no-shared no-tests no-module no-dso no-engine no-async no-asm no-apps no-docs no-legacy no-ssl3 no-comp no-zlib no-aria no-camellia no-idea no-bf no-cast no-rc2 no-rc4 no-rc5 no-seed no-sm2 no-sm3 no-sm4 no-sctp no-ktls no-ml-kem no-ml-dsa no-slh-dsa -march=armv7-a -mtune=cortex-a9 -mfpu=vfpv3-d16 -mfloat-abi=hard -O2 -ffunction-sections -fdata-sections
make -j9 build_libs
