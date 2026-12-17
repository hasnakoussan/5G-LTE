#!/bin/bash
PC1_IP="100.127.29.93"  # À remplacer par l'IP Tailscale/VPN de M1
PC2_IP="100.83.116.32"  # À remplacer par ton IP
PC3_IP="100.69.21.26"  # À remplacer par l'IP de M3
PC4_IP="100.67.73.77"  # À remplacer par l'IP de M4

echo "=== Vérification Réseau Inter-PC ==="
for host in $PC1_IP $PC2_IP $PC3_IP $PC4_IP; do
    ping -c 1 -W 1 $host >/dev/null 2>&1 && echo "[OK] Ping $host" || echo "[KO] Ping $host"
done

echo "=== Vérification Services Locaux (PC2) ==="
sudo ovs-vsctl show | grep -q "br-elf" && echo "[OK] Bridge OVS br-elf actif" || echo "[KO] Bridge OVS br-elf manquant"
curl -s http://localhost:9090/-/healthy >/dev/null && echo "[OK] Prometheus actif" || echo "[KO] Prometheus injoignable"
curl -s http://localhost:3000/api/health >/dev/null && echo "[OK] Grafana actif" || echo "[KO] Grafana injoignable"
