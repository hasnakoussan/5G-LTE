#!/bin/bash
echo "=== Démarrage de l'infrastructure PC2 (SDN + QoS + Monitoring) ==="

# 1. Recréer le pont Open vSwitch
sudo ovs-vsctl --if-exists del-br br-elf
sudo ovs-vsctl add-br br-elf
sudo ovs-vsctl set bridge br-elf protocols=OpenFlow13

# 2. Recréer les namespaces et les câbles virtuels (veth)
sudo ip netns del ns-pc1 2>/dev/null || true
sudo ip netns del ns-pc4 2>/dev/null || true
sudo ip netns add ns-pc1
sudo ip netns add ns-pc4

sudo ip link add veth-pc1 type veth peer name ovs-port1
sudo ip link add veth-pc4 type veth peer name ovs-port4

sudo ovs-vsctl add-port br-elf ovs-port1
sudo ovs-vsctl add-port br-elf ovs-port4
sudo ip link set ovs-port1 up
sudo ip link set ovs-port4 up
sudo ip link set br-elf up

# 3. Configurer les adresses IP dans les namespaces
sudo ip link set veth-pc1 netns ns-pc1
sudo ip link set veth-pc4 netns ns-pc4

sudo ip netns exec ns-pc1 ip link set lo up
sudo ip netns exec ns-pc1 ip link set veth-pc1 up
sudo ip netns exec ns-pc1 ip addr add 192.168.50.1/24 dev veth-pc1
sudo ip netns exec ns-pc1 ip addr add 10.45.1.10/24 dev veth-pc1
sudo ip netns exec ns-pc1 ip addr add 10.45.2.10/24 dev veth-pc1
sudo ip netns exec ns-pc1 ip route add default via 192.168.50.4

sudo ip netns exec ns-pc4 ip link set lo up
sudo ip netns exec ns-pc4 ip link set veth-pc4 up
sudo ip netns exec ns-pc4 ip addr add 192.168.50.4/24 dev veth-pc4
sudo ip netns exec ns-pc4 ip route add 10.45.0.0/16 via 192.168.50.1
echo "[OK] Pont OVS br-elf et ports ovs-port1/ovs-port4 créés"

# 4. Appliquer les règles de QoS
if [ -f ~/elf-pc2/tc-qos.sh ]; then
    sudo bash ~/elf-pc2/tc-qos.sh
    echo "[OK] Règles QoS appliquées"
fi

# 5. Relancer fake_mec.py s'il ne tourne pas déjà
if ! pgrep -f fake_mec.py >/dev/null; then
    nohup python3 ~/elf-pc2/monitoring/fake_mec.py > ~/elf-pc2/monitoring/fake_mec.log 2>&1 &
    echo "[OK] Serveur fake_mec.py démarré"
fi

# 6. Démarrer Prometheus et Grafana
cd ~/elf-pc2/monitoring && sudo docker compose up -d
echo "[OK] Stack Prometheus & Grafana démarrée"
