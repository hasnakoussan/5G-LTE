#!/usr/bin/env bash
set -Eeuo pipefail

PROJECT_DIR="$HOME/5G-LTE"
PC4_DIR="$PROJECT_DIR/pc4"

# PC4 VXLAN configuration
LOCAL_TS="100.67.73.77"
REMOTE_TS="100.83.116.32"
VXLAN_IF="vx-pc2"
VNI="100"
VXLAN_IP="192.168.50.40/24"
GATEWAY="192.168.50.254"
VXLAN_MTU="1230"
UE_NETWORK="10.45.0.0/16"

echo "===== ELF PC4 STARTUP ====="

# 1. Wait for Tailscale
echo "[1/6] Checking Tailscale..."

for i in $(seq 1 30); do
    if ip -4 addr show dev tailscale0 2>/dev/null \
        | grep -q "$LOCAL_TS/32"; then
        break
    fi
    sleep 2
done

if ! ip -4 addr show dev tailscale0 \
    | grep -q "$LOCAL_TS/32"; then
    echo "ERROR: PC4 Tailscale IP not available."
    exit 1
fi

echo "Tailscale ready: $LOCAL_TS"

# 2. Load VXLAN kernel module
echo "[2/6] Loading VXLAN module..."
sudo modprobe vxlan

# 3. Create VXLAN interface if absent
echo "[3/6] Configuring VXLAN..."

if ! ip link show "$VXLAN_IF" >/dev/null 2>&1; then
    sudo ip link add "$VXLAN_IF" type vxlan \
        id "$VNI" \
        remote "$REMOTE_TS" \
        local "$LOCAL_TS" \
        dstport 4789 \
        dev tailscale0
fi

sudo ip link set "$VXLAN_IF" mtu "$VXLAN_MTU"
sudo ip addr replace "$VXLAN_IP" dev "$VXLAN_IF"
sudo ip link set "$VXLAN_IF" up

# Restore the UE return route
sudo ip route replace "$UE_NETWORK" \
    via "$GATEWAY" dev "$VXLAN_IF"

# 4. Configure firewall
echo "[4/6] Configuring firewall..."

sudo firewall-cmd --permanent \
    --zone=trusted --add-interface=tailscale0

sudo firewall-cmd --permanent \
    --zone=trusted --add-interface="$VXLAN_IF"

sudo firewall-cmd --reload

# 5. Start Ryu and MEC
echo "[5/6] Starting Ryu and MEC..."

cd "$PC4_DIR"
docker compose up -d

systemctl --user start elf-mec.service

# Wait for APIs
for i in $(seq 1 15); do
    if curl -fsS http://127.0.0.1:8080/status >/dev/null \
        && curl -fsS http://127.0.0.1:8000/health >/dev/null; then
        break
    fi
    sleep 2
done

curl -fsS http://127.0.0.1:8080/status
curl -fsS http://127.0.0.1:8000/health

# 6. Start iperf3 if not already running
echo "[6/6] Checking iperf3..."

if ! ss -H -lnt 'sport = :5201' | grep -q .; then
    iperf3 -s -p 5201 -D
fi

echo
echo "===== PC4 STATUS ====="
ip -br addr show "$VXLAN_IF"
ip route get 10.45.1.9
sudo ss -lntup | grep -E ':(8000|8080|6653|9998|5201)\b' || true

echo
echo "PC4 startup completed."
