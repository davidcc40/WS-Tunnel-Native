#!/bin/bash
set -euo pipefail
[[ $EUID == 0 && -f /var/lib/wstunnel-panel/instalado ]] || exit 1
systemctl disable --now wstunnel-metricas.timer
systemctl stop wstunnel-metricas.service
rm -f /usr/local/sbin/wstunnel /etc/systemd/system/wstunnel-metricas.{service,timer} /var/lib/wstunnel-panel/instalado
systemctl daemon-reload
echo 'Panel removed. Accounts, Native services and database retained.'
