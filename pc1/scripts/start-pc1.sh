#!/usr/bin/env bash
# start-pc1.sh : start | stop | status
# Cœur 5G (Open5GS) de PC1 : démarrage, arrêt et contrôle.
set -u

SERVICES="open5gs-nrfd open5gs-scpd open5gs-udrd open5gs-udmd open5gs-ausfd open5gs-pcfd open5gs-nssfd open5gs-bsfd open5gs-amfd open5gs-smfd open5gs-upfd"

ensure_ogstun_addr() {
  ip -br a show ogstun 2>/dev/null | grep -q "$1" || sudo ip addr add "$1" dev ogstun
}

case "${1:-status}" in
  start)
    sudo sysctl -w net.ipv4.ip_forward=1 >/dev/null
    sudo systemctl start mongod
    for s in $SERVICES; do sudo systemctl start "$s"; done
    sleep 2
    ensure_ogstun_addr 10.45.1.1/24
    ensure_ogstun_addr 10.45.2.1/24
    echo "PC1 démarré"
    ;;
  stop)
    for s in $SERVICES; do sudo systemctl stop "$s"; done
    echo "PC1 arrêté (mongod laissé actif)"
    ;;
  status)
    for s in mongod $SERVICES; do printf "%-22s %s\n" "$s" "$(systemctl is-active "$s")"; done
    echo "ip_forward = $(sysctl -n net.ipv4.ip_forward)"
    if ss -lnp 2>/dev/null | grep -q 38412; then echo "AMF SCTP 38412 : OK"; else echo "AMF SCTP 38412 : absent"; fi
    ip -br a show ogstun
    ;;
  *)
    echo "Usage : $0 {start|stop|status}"
    exit 1
    ;;
esac
