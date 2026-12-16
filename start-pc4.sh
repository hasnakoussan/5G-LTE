#!/usr/bin/env bash
set -Eeuo pipefail

# ELF PC4 startup: Tailscale -> VXLAN/N6 route -> firewall -> Ryu/MEC -> iperf3.
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PC4_DIR="$PROJECT_DIR/pc4"
MEC_ENV="$PC4_DIR/mec/.env"
LOCAL_TS_IP="100.67.73.77"
REMOTE_TS_IP="100.83.116.32"
VXLAN_IF="vx-pc2"
VXLAN_VNI="100"
VXLAN_IP="192.168.50.40/24"
VXLAN_MTU="1230"
N6_GATEWAY="192.168.50.254"
UE_NETWORK="10.45.0.0/16"
IPERF_PORT="5201"

log() { printf '\n[%s] %s\n' "$(date '+%H:%M:%S')" "$*"; }
die() { echo "ERROR: $*" >&2; exit 1; }

[[ -d "$PC4_DIR" ]] || die "Expected project directory not found: $PC4_DIR"
[[ -f "$PC4_DIR/docker-compose.yml" ]] || die "Missing $PC4_DIR/docker-compose.yml"
[[ -f "$MEC_ENV" ]] || die "Missing $MEC_ENV (copy mec/.env.example and review it first)"

log "Checking required commands"
for cmd in sudo tailscale ip docker curl ss iperf3; do
  command -v "$cmd" >/dev/null 2>&1 || die "Required command not found: $cmd"
done
sudo -v

log "Waiting for PC4 Tailscale address $LOCAL_TS_IP"
ready=0
for _ in $(seq 1 30); do
  if tailscale ip -4 2>/dev/null | grep -Fxq "$LOCAL_TS_IP"; then
    ready=1
    break
  fi
  sleep 2
done
[[ "$ready" -eq 1 ]] || die "Tailscale is not ready or PC4 does not have $LOCAL_TS_IP"
ip link show tailscale0 >/dev/null 2>&1 || die "tailscale0 interface is missing"

log "Loading VXLAN kernel module"
sudo modprobe vxlan

log "Creating or reusing VXLAN interface $VXLAN_IF"
if ! ip link show "$VXLAN_IF" >/dev/null 2>&1; then
  sudo ip link add "$VXLAN_IF" type vxlan \
    id "$VXLAN_VNI" \
    remote "$REMOTE_TS_IP" \
    local "$LOCAL_TS_IP" \
    dstport 4789 \
    dev tailscale0
else
  echo "$VXLAN_IF already exists; keeping its current VTEP configuration"
fi
sudo ip link set dev "$VXLAN_IF" mtu "$VXLAN_MTU"
sudo ip address replace "$VXLAN_IP" dev "$VXLAN_IF"
sudo ip link set dev "$VXLAN_IF" up
sudo ip route replace "$UE_NETWORK" via "$N6_GATEWAY" dev "$VXLAN_IF"

log "Placing Tailscale and VXLAN interfaces in firewalld trusted zone"
if sudo firewall-cmd --state >/dev/null 2>&1; then
  for iface in tailscale0 "$VXLAN_IF"; do
    if ! sudo firewall-cmd --permanent --zone=trusted --query-interface="$iface" >/dev/null 2>&1; then
      sudo firewall-cmd --permanent --zone=trusted --add-interface="$iface"
    fi
  done
  sudo firewall-cmd --reload
else
  echo "firewalld is not running; skipping firewall zone configuration"
fi

UDP_PORT="$(sed -n 's/^UDP_PORT=//p' "$MEC_ENV" | head -n 1 | tr -d ' "\r')"
UDP_PORT="${UDP_PORT:-9000}"
if [[ "$UDP_PORT" != "9000" ]]; then
  echo "WARNING: MEC UDP_PORT is $UDP_PORT, while PC3 scripts default to 9000. Align the PC3 sender or set UDP_PORT=9000 in $MEC_ENV."
fi

log "Starting Ryu container"
cd "$PC4_DIR"
docker compose up -d

log "Enabling and starting MEC user service"
systemctl --user enable --now elf-mec.service

log "Waiting for MEC and Ryu HTTP APIs"
api_ready=0
for _ in $(seq 1 20); do
  if curl -fsS http://127.0.0.1:8000/health >/dev/null 2>&1 \
    && curl -fsS http://127.0.0.1:8080/status >/dev/null 2>&1; then
    api_ready=1
    break
  fi
  sleep 2
done
[[ "$api_ready" -eq 1 ]] || die "MEC or Ryu API did not become ready; inspect systemctl --user status elf-mec and docker logs elf-ryu"

log "Starting iperf3 server if port $IPERF_PORT is not already listening"
if ! ss -H -lnt "sport = :$IPERF_PORT" | grep -q .; then
  iperf3 -s -p "$IPERF_PORT" -D
else
  echo "iperf3 is already listening on TCP $IPERF_PORT"
fi

log "PC4 startup summary"
echo "--- VXLAN interface ---"
ip -d -br address show "$VXLAN_IF"
echo "--- UE route ---"
ip route get 10.45.1.9 || true
echo "--- MEC health ---"
curl -fsS http://127.0.0.1:8000/health
echo
echo "--- Ryu status ---"
curl -fsS http://127.0.0.1:8080/status
echo
echo "--- listening ports ---"
sudo ss -lntup | grep -E ':(8000|8080|6653|9000|9998|5201)\b' || true

echo
echo "PC4 startup completed. Note: this script restores the interface/route but does not prove UE end-to-end connectivity."
