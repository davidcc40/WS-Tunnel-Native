# Build and test

[Home](../README.md) · [OpenWrt](ARCHER.md) · [B310](B310.md)

## Linux development machine

Use a clean Linux working copy. From the project root on a Debian or Ubuntu build host

```sh
sudo apt-get update
sudo apt-get install -y gcc libc6-dev libssl-dev openssl python3 make perl binutils
bash tests/check.sh
bash package.sh
```

The tests compile the server and OpenWrt client for the host and use temporary keys and loopback TCP 8443. They simulate TUN with sockets and test two users, a rejected key, packet handling, the OpenWrt watchdog, the B310 timer and monthly accounting. An authentication failure for the third client is expected. Exit code zero means success. This does not test live kernel routing or firmware boot.

package.sh creates public archives in dist from a fixed file list. It uses the existing binaries. It creates a fresh empty B310 configs folder. Keep credentials outside the source tree.

## OpenWrt on a different CPU

Get an SDK that matches the exact OpenWrt release, target and subtarget. On the router, run `ubus call system board`, `ls /lib/ld-musl-*` and `ls /usr/lib/libssl.so.* /usr/lib/libcrypto.so.*`. Identify the CPU, byte order, float ABI, loader, libc and OpenSSL ABI. Use the target headers and shared libraries from a prepared SDK. If missing, build the SDK's openssl package first. Never link host libraries into the client.

This Bash example uses AArch64. Replace paths and labels with the values from your SDK. Check that each wildcard matches one directory. Use ABI=1.1 only for compatible legacy firmware.

```sh
export STAGING_DIR=/opt/openwrt-sdk/staging_dir
export TARGET_DIR="$(echo "$STAGING_DIR"/target-aarch64_cortex-a53_musl)"
export CC="$(echo "$STAGING_DIR"/toolchain-aarch64*/bin/aarch64-openwrt-linux-gcc)"
export ARCH=aarch64_cortex-a53
export LOADER=/lib/ld-musl-aarch64.so.1
export ABI=3
sh client/build.sh
readelf -h -d "client/bin/$ARCH/client-$ABI"
```

Copy the updated client directory to /tmp/client on a compatible OpenWrt router. Copy the private profile separately into /tmp/perfil. Then run on that router

```sh
sh /tmp/client/install.sh /tmp/perfil aarch64_cortex-a53
```

The second argument selects the new directory. The Archer download stays MIPS only. Review br-lan, fw4, policy rules and procd. Other operating systems need their own network and boot scripts. A successful compile alone cannot establish device compatibility.

## Rebuild the static Huawei binary

Use a Linux cross-toolchain with arm-openwrt-linux-gcc, musl and hard-float ARMv7 support. The reference build used OpenWrt 23.05.5 mvebu/cortexa9 GCC 12.3.0 and OpenSSL 3.5.10. Supply an unpacked compatible OpenSSL source tree and check the version's available Configure flags. Use a clean working tree. This replaces b310/wstun.

```sh
export PATH=/opt/arm-toolchain/bin:$PATH
export STAGING_DIR=/opt/arm-toolchain
export SSL_DIR=/opt/openssl-source
repo=$PWD
(cd "$SSL_DIR" && sh "$repo/b310/src/openssl.sh")
sh b310/src/build.sh
readelf -h -A b310/wstun
(cd b310 && sha256sum wstun *.sh auto/*.sh > SHA256SUMS)
bash package.sh
```

Use b310/src/wstun.c for this target. The helper uses VFPv3-D16 and a static link. For another architecture, change the toolchain, OpenSSL target and compiler flags together. Review OS-specific calls and test the diagnostic on a spare device. Rebuild the static binary when updating its libraries.

## Release checks

After editing the panel, refresh its internal manifest before installing or testing. Use the following from the repository root.

```sh
(cd panel && sha256sum wstunnel *.sh *.py *.timer *.service > SHA256SUMS)
(cd b310 && sha256sum wstun *.sh auto/*.sh > SHA256SUMS)
bash tests/check.sh
bash package.sh
(cd dist && sha256sum -c SHA256SUMS)
```

Update VERSION and CHANGELOG.md. Review all files, including nested archives. Use a clean checkout to regenerate the root manifest. Do not include private profiles, logs, backup files, databases or private keys.
