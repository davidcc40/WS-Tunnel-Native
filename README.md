# WS-Tunnel Native

**Route a home router's IPv4 traffic through your own Linux VPS.** One small C client handles the tunnel for wired and Wi-Fi devices. No app is needed on phones or laptops. Run `wstunnel` on the server to add routers and check monthly traffic.

**Release 4.4.0** · Native protocol 4.3 · Console 1.1 · [Server](docs/SERVER.md) · [Archer A7](docs/ARCHER.md) · [Huawei B310](docs/B310.md) · [Build for another CPU](docs/BUILD.md)

## Is it for me?

| You have | What you get |
| --- | --- |
| A Linux VPS with root access, systemd and TUN | A TLS 1.3 endpoint, one profile per router and a terminal menu |
| TP-Link Archer A7 v5 running OpenWrt with firewall4 | Ready-to-run MIPS 24Kc binaries for musl and OpenSSL 1.1 or 3 |
| A rooted Huawei B310s-22 with the matching firmware | A static ARMv7 client, automatic reconnect and optional boot recovery |
| A different OpenWrt device | C source and a build helper. Check the firmware and network scripts before installing. |

The tunnel carries IPv4 TCP, UDP and ICMP inside a single TLS connection over TCP 443. It uses a WebSocket upgrade and a Native authentication exchange. Both ends need this software. Packet loss can delay all traffic on the connection.

In individual wired tests, the Archer reached about 26 Mbps and the B310 about 16 Mbps with peaks near 20 Mbps. These are field observations. CPU, signal quality, latency and the VPS all matter.

> [!IMPORTANT]
> **IPv4 only. No kill switch.** The LAN can use its regular connection during an outage. Router DNS and IPv6 may bypass the tunnel. Use only networks and domains you control or have permission to manage. Read [Security](SECURITY.md) before enabling forwarding.

## Quick start

### 1. Set up a fresh VPS

Point a DNS **A** record such as `vpn.example.org` at the VPS. Use your own domain below. Allow inbound TCP 443, keep SSH available and check the firewall before enabling IPv4 forwarding. Use a clean Ubuntu or Debian server with systemd, apt, Python 3.8+ and `/dev/net/tun`.

Download **Code → Download ZIP** on GitHub. Extract it, copy the project folder to the VPS over SSH and open that folder. Run these commands where you see `setup.sh`.

```sh
sudo bash setup.sh vpn.example.org
sudo wstunnel
```

The installer enables IPv4 forwarding, installs dependencies, builds the server, creates a private TLS certificate and starts the panel's traffic timer. If HAProxy already owns 443, use [shared port mode](docs/SERVER.md#share-port-443-with-haproxy) instead. Existing Native users can [install only the panel](docs/SERVER.md#existing-native-43-server).

### 2. Make one private profile per router

Choose **1 → 1** in the panel, enter a short name such as `home` and press Enter at the HOST prompt to use your server domain. The panel prints the private folder, for example `/root/wn-router-home/`. Copy its files privately. Keep the 32-byte `secret` binary unchanged.

| Menu | What it does |
| --- | --- |
| 1 · Manage accounts | Add, remove, rename or export a router |
| 2 · Online routers | Show attached tunnels, their names and IP addresses |
| 3 · Monthly traffic | Show upload, download and total for up to 24 months |
| 4 · Exit | Close the menu. Tunnels and accounting keep running. |

### 3. Install one client

Use a local connection to the router. The archives below are already in the downloaded project. Follow the linked guide for prerequisites, private file transfer and recovery.

**[Archer A7 v5](docs/ARCHER.md)** · Copy [archer-a7.tar.gz](dist/archer-a7.tar.gz) to `/tmp/` and the profile files to `/tmp/perfil/`. Run on OpenWrt as root.

```sh
cd /tmp && tar -xzf archer-a7.tar.gz
sh client/install.sh /tmp/perfil
sh /root/ws-native43/estado.sh
```

**[Huawei B310s-22](docs/B310.md)** · This requires a matching rooted firmware with a working autorun script. The installer edits that script after a successful test. Copy [b310.tar.gz](dist/b310.tar.gz) to `/online/` and run as root.

```sh
cd /online && busybox tar -xzf b310.tar.gz
busybox chmod 700 b310-nuevo b310-nuevo/configs
```

Copy the profile files into `/online/b310-nuevo/configs/`. Then run the installer and press Enter to keep the HOST.

```sh
sh /online/b310-nuevo/instalar.sh
sh /online/b310/auto/control.sh estado
```

### 4. Verify the result

Open a website from a LAN device and check that its public **IPv4** address matches the VPS. Check **Online routers** on the VPS. Reboot the router only after the first test works, then confirm it reconnects. Remove temporary profile copies. Keep your recovery access.

## Explore the project

- [VPS, shared HAProxy, accounts and counters](docs/SERVER.md)
- [Router prerequisites, troubleshooting and removal](docs/ARCHER.md) · [B310 boot recovery](docs/B310.md)
- [Compile, test and package](docs/BUILD.md) · [Sample profiles](examples/) · [Changes](CHANGELOG.md)
- [Security and limitations](SECURITY.md) · [Third-party notices](NOTICE.md)

The panel and guides are in English. Existing router command names, configuration keys and some diagnostic messages remain in Spanish for compatibility. The guides include the commands to copy.
