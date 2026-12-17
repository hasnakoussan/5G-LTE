#!/bin/bash
# Usage: sudo ./tc-qos.sh <interface> <debit_goulot_mbit>
IFACE=${1:-ovs-port4}
RATE=${2:-10} # 10 Mbit/s par défaut pour saturer facilement

echo "[+] Application de tc/HTB sur $IFACE (Goulot : ${RATE}mbit)..."

# Nettoyage des règles existantes
tc qdisc del dev $IFACE root 2>/dev/null || true

# 1. Racine HTB (classe par défaut = 30)
tc qdisc add dev $IFACE root handle 1: htb default 30
tc class add dev $IFACE parent 1: classid 1:1 htb rate ${RATE}mbit ceil ${RATE}mbit

# 2. Classe 1:10 -> URLLC (DSCP 46 = TOS 0xb8) : Haute priorité, bande garantie 60%
URLLC_RATE=$((RATE * 60 / 100))
tc class add dev $IFACE parent 1:1 classid 1:10 htb rate ${URLLC_RATE}mbit ceil ${RATE}mbit prio 1
tc qdisc add dev $IFACE parent 1:10 handle 10: sfq perturb 10

# 3. Classe 1:20 -> eMBB (DSCP 8 = TOS 0x20) : Plafonnée à 30% sous congestion
EMBB_RATE=$((RATE * 30 / 100))
tc class add dev $IFACE parent 1:1 classid 1:20 htb rate ${EMBB_RATE}mbit ceil ${EMBB_RATE}mbit prio 3
tc qdisc add dev $IFACE parent 1:20 handle 20: sfq perturb 10

# 4. Classe 1:30 -> Trafic par défaut (tout le reste)
DEF_RATE=$((RATE * 10 / 100))
tc class add dev $IFACE parent 1:1 classid 1:30 htb rate ${DEF_RATE}mbit ceil ${RATE}mbit prio 2

# 5. Filtres IP basés sur le champ DSCP (TOS = DSCP << 2)
# DSCP 46 (0x2e) -> TOS 0xb8 (masque 0xfc)
tc filter add dev $IFACE protocol ip parent 1:0 prio 1 u32 match ip tos 0xb8 0xfc flowid 1:10
# DSCP 8 (0x08) -> TOS 0x20 (masque 0xfc)
tc filter add dev $IFACE protocol ip parent 1:0 prio 2 u32 match ip tos 0x20 0xfc flowid 1:20

echo "[OK] Règles tc/HTB actives sur $IFACE."
