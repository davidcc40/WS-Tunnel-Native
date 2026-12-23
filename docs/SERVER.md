# VPS setup and daily use

[Home](../README.md) · [Security](../SECURITY.md)

## Before you install

The reference VPS ran Ubuntu 20.04 with WS Native Multi. Use a maintained OS with systemd, Python 3.8 or later, SQLite 3.24+, OpenSSL with TLS 1.3, iptables, a public IPv4 address and root access. A VPS without TUN or permission to manage routes cannot run this server.

Run from the extracted project root. Replace vpn.example.org everywhere with your DNS name. Use a direct A record. A web proxy that terminates TLS can change the upgrade request.

```sh
ls -l /dev/net/tun
getent ahostsv4 vpn.example.org
sudo ss -lntp 'sport = :443'
ip -4 route
```

Keep SSH open and check your provider firewall too. The installer turns on forwarding with /etc/sysctl.d/90-wstunnel.conf. Native adds per-router iptables rules and NAT. Reserve 10.90.N.0/30 for each ID N. Do not run a second copy of setup on an existing installation.

## Dedicated TCP 443

```sh
sudo bash setup.sh vpn.example.org
sudo systemctl status wnmulti.socket --no-pager
sudo wstunnel
```

systemd listens on IPv4 port 443 and on 127.0.0.1:18443. It starts an unprivileged server process per connection. TCP 443 is the only public port this software needs. The console runs over your existing SSH session. Leave 18443 private. You can limit sources and connection rates with your firewall.

## Share port 443 with HAProxy

This path requires an existing TCP passthrough frontend that can read the client's TLS SNI. It leaves public port 443 alone.

```sh
sudo bash setup.sh vpn.example.org --shared
sudo cp -p /etc/haproxy/haproxy.cfg /etc/haproxy/haproxy.cfg.before-native
```

Edit your active HAProxy configuration. In the frontend that already binds 443, keep the existing inspection settings or add the first two lines if missing. Put the Native route before broader matches. Keep all other routes and the existing default backend. Add the backend as its own section.

```haproxy
    tcp-request inspect-delay 5s
    tcp-request content accept if { req.ssl_hello_type 1 }
    use_backend ws_native if { req.ssl_sni -i vpn.example.org }

backend ws_native
    mode tcp
    server native 127.0.0.1:18443
```

```sh
sudo haproxy -c -f /etc/haproxy/haproxy.cfg && sudo systemctl reload haproxy
sudo wstunnel
```

Check your previous services and the new router. If needed, restore the backup, validate and reload again. The [standalone sample](../examples/haproxy.cfg.example) is a reference for an empty proxy. Do not overwrite a shared configuration with it.

## Existing Native 4.3 server

If /usr/local/sbin/wnctl, /etc/wnmulti/keys and /opt/wnmulti/server already exist, install just the panel. Back up the keys and database privately. Close the old menu first.

```sh
sudo bash panel/instalar.sh
sudo wstunnel
```

The panel imports existing IDs as router-N. Choose **1 → 3** to give them names. The server, HAProxy and active clients keep their configuration. If setup stopped halfway, inspect the installed services before retrying.

## Accounts

- **1 → 1** creates a profile. Use a name like home-2. The panel selects an available ID in 2–32. Both routers can use this range. ID 1 has special permissions and is reserved. See [Security](../SECURITY.md).
- **1 → 4** exports an existing account. Enter the same entry HOST again if you customized it. Files go to /root/wn-router-NAME. Re-exporting replaces the five managed files. A renamed account uses its new name on the next export. Remove old exports privately.
- **1 → 2** revokes an account. First turn off automatic reboot on the B310 and stop that client. Type DELETE to confirm. If the active server process cannot be identified safely, disconnect the router first. Delete other copies of the profile.
- **2** reads the carrier flag on wnrN. A frozen connection can still look online. Test traffic separately.
- **3** shows the current month and earlier months with traffic, newest first. The current month plus 23 previous calendar months are retained. Older measurements are removed automatically. An asterisk means a deleted account. Reusing an ID starts a separate history.

A private profile contains conexion.conf, absoluto.json, secret, server.crt and ca-bundle.pem. Leave HOST at its default for a direct deployment. The JSON host and HTTP Host must agree. DOMINIO, sni, the certificate name and the absolute GET destination must agree. The internal wnctl tool generates a temporary folder. Use the panel for named folders and complete profiles.

## Checks and maintenance

```sh
sudo wnctl estado
sudo journalctl -u 'wnmulti@*' -n 30 --no-pager
sudo systemctl list-timers wstunnel-metricas.timer
sudo journalctl -u wstunnel-metricas.service -n 15 --no-pager
sudo openssl x509 -in /etc/wnmulti/server.crt -noout -dates
```

For ID 2, check `ip -s link show wnr2` and `sudo systemctl status wnred@2`. The interface itself can exist while the router is offline. An empty TLS health check can produce a failed session in the journal.

The timer samples kernel RX and TX bytes about every 30 seconds, starting at installation. RX is the router's upload and TX its download. Counters include internal pings but exclude outer TLS and TCP overhead. A reset between samples may lose some bytes. Deltas use VPS local time at collection. Data lives in /var/lib/wstunnel-panel/datos.sqlite.

To remove only the menu and timer, run `sudo bash panel/desinstalar.sh`. To suspend incoming Native connections, stop wnmulti.socket. Established sessions run separately. To retire the deployment, stop clients and remove accounts before disabling the socket. Remove your own HAProxy rule if used. Review other networking services before undoing forwarding. Keep private backups of /etc/wnmulti and the panel database outside the project.
