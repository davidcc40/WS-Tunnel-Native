#!/bin/sh
svc=/etc/init.d/wsnative43
"$svc" enabled && echo 'Autostart enabled' || echo 'Autostart disabled'
"$svc" status
ip -4 addr show dev wstun0 || exit 1
ip -4 route show table 39040
ip -4 rule show | grep 39040 || exit 1
rid=$(sed -n 's/^ID=//p' /root/ws-native43/configs/conexion.conf | tr -d '\r')
ping -I wstun0 -c 2 -W 3 "10.90.$rid.1"
