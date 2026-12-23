# TP-Link Archer A7 v5 · OpenWrt

[Home](../README.md) · [Server](SERVER.md) · [Other CPUs](BUILD.md)

Use a wired LAN connection and keep a recovery session. The supplied clients target ath79, MIPS 24Kc big-endian, soft float and musl. They need firewall4, procd, nft, ip-full, kmod-tun, ping, nslookup, libgcc and matching OpenSSL libraries. Use packages for your installed firmware. A router model alone does not guarantee a match.

## Check the router

```sh
ubus call system board
ls /lib/ld-musl-* /usr/lib/libssl.so.* /usr/lib/libcrypto.so.*
ip -4 route
nft list chain inet fw4 forward
df -h /overlay /tmp
date
```

Expect /lib/ld-musl-mips-sf.so.1, libssl and libcrypto with the same suffix (3 or 1.1), an IPv4 WAN default route and br-lan. Check the clock before TLS. On an opkg firmware missing TUN and ip-full, run `opkg update && opkg install kmod-tun ip-full`. If kernel packages do not match, stop. Do not force them.

## Install

1. Create an account in the [VPS panel](SERVER.md#accounts). Keep its ID. The panel uses IDs 2–32 even for an Archer.
2. Run `mkdir -p /tmp/perfil && chmod 700 /tmp/perfil` on OpenWrt. Transfer dist/archer-a7.tar.gz into /tmp/ and the contents of your private export into /tmp/perfil/ over SSH. The installer uses server.crt, secret, absoluto.json and conexion.conf.
3. If the old wsnative service is running, stop it from the LAN first. The installer refuses to overwrite ws-native43. Run on the router as root.

```sh
cd /tmp && tar -xzf archer-a7.tar.gz
sh client/install.sh /tmp/perfil
sh /root/ws-native43/estado.sh
```

Example transfer from a trusted workstation with OpenSSH and a private copy of the profile in ./home. Change ROUTER to your LAN address. Use legacy SCP mode only if the router needs it.

```sh
scp -O dist/archer-a7.tar.gz root@ROUTER:/tmp/
scp -O home/absoluto.json home/conexion.conf home/secret home/server.crt root@ROUTER:/tmp/perfil/
```

The service is /etc/init.d/wsnative43. Configuration lives in /root/ws-native43/configs. If the older wsnative service exists, the migration helper tries the new one, preserves the old service and disables its known boot entries on success. Back up custom rc.local entries before switching.

## Check or stop

```sh
/etc/init.d/wsnative43 status
logread | grep -E 'wsnative43|AUTH|TLS|VPN' | tail -40
sh /root/ws-native43/estado.sh
```

The status script checks wstun0, routing table 39040 and the remote gateway. A successful connection prints AUTH OK and VPN ACTIVA. Verify a LAN device's public IPv4, then delete temporary private copies and test a reboot.

The supervisor checks the process, TUN, fw4 tag, NAT and gateway about every 10 seconds. Three missed pings end the session. procd restarts the client. Reserve nft table native40 and priorities 11040 and 11041. If the tunnel comes up but LAN traffic fails, check br-lan, fw4 and any competing policy routing or flow offload.

To suspend the service, run both commands locally.

```sh
/etc/init.d/wsnative43 disable
/etc/init.d/wsnative43 stop
```

If you migrated from the previous service, use `sh /root/ws-native43/cambiar.sh anterior` to switch back instead. Keep a private backup before removing the installed directory and init script.
