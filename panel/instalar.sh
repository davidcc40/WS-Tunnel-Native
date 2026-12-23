#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
umask 077
[[ $EUID == 0 ]] || { echo 'Run sudo bash instalar.sh'; exit 1; }
sha256sum -c SHA256SUMS
[[ -x /usr/local/sbin/wnctl && -x /opt/wnmulti/server && -d /etc/wnmulti/keys && -s /etc/wnmulti/server.crt ]] || { echo 'Install WS Native Multi first';exit 1; }
[[ -s /etc/ssl/certs/ca-certificates.crt ]] || { echo 'Install ca-certificates first';exit 1; }
/usr/bin/python3 -I -c 'import sys,sqlite3; assert sys.version_info >= (3,8) and sqlite3.sqlite_version_info >= (3,24)'
d=/var/lib/wstunnel-panel
[[ ! -L "$d" ]] || exit 1
if [[ ! -f "$d/instalado" ]]; then
 for f in /usr/local/sbin/wstunnel /etc/systemd/system/wstunnel-metricas.{service,timer};do
  if [[ -e $f || -L $f ]];then echo "Existing file $f. No changes.";exit 1;fi
 done
fi
install -d -o root -g root -m 700 "$d"
touch "$d/instalado"
install -o root -g root -m 755 wstunnel /usr/local/sbin/wstunnel
install -o root -g root -m 644 wstunnel-metricas.{service,timer} /etc/systemd/system/
/usr/local/sbin/wstunnel --medir
systemctl daemon-reload
systemctl enable --now wstunnel-metricas.timer
systemctl start wstunnel-metricas.service
systemctl is-active --quiet wstunnel-metricas.timer
echo 'Panel installed. Run sudo wstunnel'
