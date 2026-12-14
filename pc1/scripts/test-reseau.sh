#!/usr/bin/env bash
# test-reseau.sh : tests réseau PC1 <-> PC3 (ping, MTU, SCTP 38412, GTP-U 2152)
#  Sur PC3 : ./test-reseau.sh client [IP_PC1]            (défaut 100.127.29.93)
#  Sur PC1 : ./test-reseau.sh capture [durée_s] [IP_PC3] (défaut 120 s, interface tailscale0)
#            IFACE=lo ./test-reseau.sh capture 30        (test local)
set -u
IP_PC1_DEFAUT="100.127.29.93"
ECHECS=0
ok()   { printf '  [OK]    %s\n' "$*"; }
ko()   { printf '  [ECHEC] %s\n' "$*"; ECHECS=$((ECHECS+1)); }
info() { printf '  [INFO]  %s\n' "$*"; }

case "${1:-}" in
client)
  IP="${2:-$IP_PC1_DEFAUT}"
  for c in ncat python3 ping; do
    command -v "$c" >/dev/null || { echo "Manque $c : sudo apt install -y ncat python3 iputils-ping"; exit 2; }
  done
  echo "== Tests depuis $(hostname) vers PC1 ($IP) =="
  echo "1. Ping"
  if out=$(ping -c 4 -W 2 "$IP" 2>&1); then ok "$(echo "$out" | tail -1)"; else ko "ping sans réponse"; fi
  echo "2. MTU (sans fragmentation)"
  for s in 1252 1372; do
    if ping -c 2 -W 2 -M do -s "$s" "$IP" >/dev/null 2>&1; then ok "paquet de $((s+28)) octets : passe"
    else info "paquet de $((s+28)) octets : ne passe pas"; fi
  done
  echo "3. SCTP 38412 (N2 -> AMF)"
  if ncat --sctp --send-only -w 3 "$IP" 38412 </dev/null >/dev/null 2>&1; then ok "association SCTP établie avec l'AMF"
  else ko "SCTP 38412 injoignable"; fi
  echo "4. UDP 2152 (N3 -> UPF) : GTP-U Echo Request"
  if python3 - "$IP" <<'PY'
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.settimeout(3)
s.sendto(bytes.fromhex("320100040000000000010000"), (sys.argv[1], 2152))
try:
    data, _ = s.recvfrom(2048)
    sys.exit(0 if len(data) >= 2 and data[1] == 2 else 1)
except socket.timeout:
    sys.exit(1)
PY
  then ok "l'UPF a répondu (GTP-U Echo Response)"
  else ko "pas de réponse GTP-U sur UDP 2152"; fi
  echo "== Résultat : $ECHECS échec(s) =="
  exit "$ECHECS"
  ;;
capture)
  DUREE="${2:-120}"; IP3="${3:-}"; IFACE="${IFACE:-tailscale0}"
  DIR="$(cd "$(dirname "$0")/.." && pwd)/captures"; mkdir -p "$DIR"
  F="$DIR/phase1-tests-reseau-$(date +%Y%m%d-%H%M).pcap"
  sudo -v || exit 1
  echo "== Capture sur $IFACE pendant ${DUREE} s -> $F =="
  echo "   Le Membre 3 peut lancer maintenant : ./test-reseau.sh client"
  sudo timeout "$DUREE" tcpdump -ni "$IFACE" -w "$F" 'icmp or sctp or udp port 2152' 2>/dev/null &
  sleep 1
  if [ -n "$IP3" ]; then
    if ping -c 4 -W 2 "$IP3" >/dev/null 2>&1; then ok "ping PC1 -> PC3 ($IP3)"; else ko "ping PC1 -> PC3 ($IP3)"; fi
  fi
  wait
  sudo chown "$USER:$USER" "$F"
  echo "== Résumé de la capture =="
  info "ICMP       : $(tcpdump -nr "$F" icmp 2>/dev/null | wc -l) paquets"
  info "SCTP 38412 : $(tcpdump -nr "$F" sctp 2>/dev/null | wc -l) paquets"
  info "UDP 2152   : $(tcpdump -nr "$F" 'udp port 2152' 2>/dev/null | wc -l) paquets"
  ;;
*)
  sed -n '2,6p' "$0"; exit 1 ;;
esac
