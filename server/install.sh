#!/bin/bash
set -euo pipefail
umask 077
cd "$(dirname "$0")"
host=${1:?Run sudo bash server/install.sh vpn.example.org}
die(){ echo "$*" >&2;exit 1; }
[[ $EUID == 0 && -d /run/systemd/system && -c /dev/net/tun ]] || die 'Requires root, systemd and TUN'
for cmd in gcc ip iptables systemctl openssl python3 ss;do command -v "$cmd" >/dev/null || die "Missing $cmd";done
[[ $(cat /proc/sys/net/ipv4/ip_forward) == 1 ]] || die 'Check firewall and enable IPv4 forwarding'
python3 - "$host" <<'PY'
import re,sys,ipaddress
h=sys.argv[1]
if len(h)>64 or '.' not in h or not all(re.fullmatch('[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?',s) for s in h.split('.')):
    sys.exit('Use a valid DNS name up to 64 characters')
try:ipaddress.ip_address(h)
except ValueError:pass
else:sys.exit('DNS name required')
PY
for f in /opt/wnmulti /etc/wnmulti /usr/local/sbin/wnctl /etc/systemd/system/{wnmulti.socket,wnmulti@.service,wnred@.service};do
 [[ ! -e $f && ! -L $f ]] || die "Already exists $f. Install cancelled."
done
if id wnmulti >/dev/null 2>&1 || getent group wnmulti >/dev/null;then die 'Already exists wnmulti';fi
[[ -z $(ss -H -lnt 'sport = :18443') ]] || die '18443 in use'
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
gcc -DHOST="\"$host\"" -O2 -Wall -fstack-protector-strong -D_FORTIFY_SOURCE=2 -fPIE -pie -Wl,-z,relro,-z,now server.c -o "$tmp/server" -lssl -lcrypto
(cd "$tmp";bash "$OLDPWD/cert.sh" "$host")
python3 preflight.py "$tmp/server" "$tmp" "$host"
useradd --system --user-group --home-dir /nonexistent --shell /usr/sbin/nologin wnmulti
install -d -m 755 /opt/wnmulti
install -d -m 750 -g wnmulti /etc/wnmulti /etc/wnmulti/keys
install -m 640 -g wnmulti "$tmp"/{server.crt,server.key,domain} /etc/wnmulti/
install -m 755 "$tmp/server" red /opt/wnmulti/
install -m 644 preflight.py /opt/wnmulti/
install -m 755 wnctl /usr/local/sbin/
install -m 644 units/* /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now wnmulti.socket
echo 'Local socket ready on 127.0.0.1:18443.'
