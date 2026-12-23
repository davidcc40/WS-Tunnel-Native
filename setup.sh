#!/bin/bash
# Clean systemd VPS. Use --shared for an existing TCP proxy.
set -euo pipefail
cd "$(dirname "$0")"
[[ $EUID == 0 && $# -ge 1 && $# -le 2 ]] || { echo 'Run sudo bash setup.sh vpn.example.org [--shared]'; exit 1; }
case ${2:-} in --shared|'') ;; *) echo 'Unknown option'; exit 1;; esac
[[ -d /run/systemd/system && -c /dev/net/tun ]] || { echo 'Requires systemd and TUN.'; exit 1; }
for path in /opt/wnmulti /etc/wnmulti /usr/local/sbin/wnctl /usr/local/sbin/wstunnel /etc/systemd/system/wnmulti.socket.d /etc/sysctl.d/90-wstunnel.conf; do
 [[ ! -e $path && ! -L $path ]] || { echo "Existing $path. See docs/SERVER.md";exit 1; }
done
apt-get update
apt-get install -y gcc libc6-dev libssl-dev openssl iproute2 iptables python3 ca-certificates procps
if [[ -z ${2:-} && -n $(ss -H -lnt 'sport = :443') ]];then
 echo 'TCP 443 is busy. Use --shared and configure your TCP proxy.'; exit 1
fi
if [[ $(cat /proc/sys/net/ipv4/ip_forward) != 1 ]];then
 sysctl -w net.ipv4.ip_forward=1
fi
printf 'net.ipv4.ip_forward=1\n' >/etc/sysctl.d/90-wstunnel.conf
bash server/install.sh "$1"
bash panel/instalar.sh
if [[ -z ${2:-} ]];then
 install -d /etc/systemd/system/wnmulti.socket.d
 printf '[Socket]\nListenStream=0.0.0.0:443\n' >/etc/systemd/system/wnmulti.socket.d/443.conf
 systemctl daemon-reload
 systemctl restart wnmulti.socket
 ss -H -lnt 'sport = :443' | grep -q '0.0.0.0:443' || { echo 'Check wnmulti.socket'; exit 1; }
 echo 'Allow inbound TCP 443. Run sudo wstunnel.'
else
 echo 'Route your SNI to 127.0.0.1:18443. See docs/SERVER.md. Run sudo wstunnel.'
fi
