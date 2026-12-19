# Plan d'adressage ELF

Dernière mise à jour : 15/12/2026 (Membre 1). Transport inter-PC : **Tailscale** (LAN = plan B le jour J).

## Machines

| Machine | Membre | Rôle | IP Tailscale | Hôte Tailscale | État |
|---|---|---|---|---|---|
| PC1 | Membre 1 | Cœur 5G (AMF, SMF, UPF, NRF…), MongoDB/WebUI | 100.127.29.93 | lte-5g-vmware-virtual-platform | ✅ |
| PC2 | Membre 2 | Passerelle N6 / OVS (br-elf 192.168.50.254, port vxlan-pc4 vers PC4), tc/HTB, Prometheus/Grafana | 100.83.116.32 | ubuntuserver | ✅ |
| PC3 | Membre 3 | UERANSIM (gNB + 2 UE), simulateur | 100.69.21.26 | safae | ✅ |
| PC4 | Membre 4 | MEC, Ryu, iperf3 (Fedora, Tailscale natif) ; N6 : 192.168.50.40 (vx-pc2, VXLAN VNI 100 vers br-elf de PC2) | 100.67.73.77 | localhost-0 | ✅ |

## Interfaces (annexe A du cahier des charges)

| Fonction | Source → destination | Protocole / port | État | Preuve |
|---|---|---|---|---|
| N2 (gNB → AMF) | PC3 100.69.21.26 → PC1 100.127.29.93 | SCTP 38412 | ✅ 15/12 | pc1/captures/phase1-preuve-sctp-n2-n3-pc3.pcap |
| N3 (gNB → UPF) | PC3 100.69.21.26 → PC1 100.127.29.93 | UDP 2152 (GTP-U) | ✅ 15/12 | pc1/captures/phase4-n3-gtpu-extrait.pcap |
| PFCP (SMF → UPF) | PC1 local 127.0.0.4 → 127.0.0.7 | UDP 8805 | ✅ | interne à PC1 |
| N6 (UPF → passerelle) | PC1 ogstun → tailscale0 → PC2 100.83.116.32 → br-elf → réseau N6 192.168.50.0/24 | IP routé, sans NAT | ✅ 16/12 (sans NAT, `--snat-subnet-routes=false`) | `ip route get 192.168.50.4 from 10.45.1.9 iif ogstun` → tailscale0 |
| OpenFlow (Ryu → OVS) | PC4 → PC2 | TCP 6653 | ⏳ | — |
| API MEC / Ryu | PC4 local | HTTP, port à fixer | ⏳ | — |
| Métriques Prometheus | PC2 → PC4 | HTTP, port à fixer | ⏳ | — |

## Réseaux des UE (sans NAT)

| Slice | S-NSSAI | DNN | Pool | Passerelle (ogstun, PC1) | Interface UE (PC3) |
|---|---|---|---|---|---|
| eMBB | SST 1 | embb | 10.45.1.0/24 | 10.45.1.1 | uesimtun0 |
| URLLC | SST 2 | urllc | 10.45.2.0/24 | 10.45.2.1 | uesimtun1 |

Route sur PC1 : `10.45.0.0/16 dev ogstun`. Les adresses UE restent visibles jusqu'à PC2 (pas de NAT).

## Routes N6 (à compléter avec le Membre 2)

| Sur | Route | État |
|---|---|---|
| PC1 | `192.168.50.0/24 dev tailscale0` (table 52, appris de PC2) | ✅ 15/12 |
| PC2 | `10.45.0.0/16 dev tailscale0` (table 52, appris de PC1) | ✅ 15/12 |
| PC2 | hôte → br-elf (192.168.50.254) → ns-pc4 (192.168.50.4) | ✅ 16/12 |
| ns-pc4 (PC2) | `10.45.0.0/16 via 192.168.50.254` | ✅ 16/12 |
| Tailscale | PC1 : `tailscale set --advertise-routes=10.45.0.0/16 --accept-routes` ; PC2 : `--advertise-routes=192.168.50.0/24 --accept-routes` ; 2 routes approuvées dans la console | ✅ 15/12 |
| PC3 | **ne pas** activer `--accept-routes` (conflit avec uesimtun en 10.45.x.x) | consigne |

## Réglages Tailscale

- Règle ajoutée dans la politique (`grants`) : `{"src": ["*"], "dst": ["*"], "ip": ["sctp:*"]}`.
  Sans elle, seuls TCP, UDP et ICMP passent : SCTP (N2) est bloqué.
- MTU mesurée PC3 → PC1 : 1280 octets passent, 1400 non → MTU des UE à ajuster.
- Latence PC3 → PC1 : 70 à 430 ms (chemin Tailscale) ; traitement UPF < 0,3 ms.

## Adresses fixes des UE (19/12)
| UE | IMSI | DNN | Adresse |
|---|---|---|---|
| eMBB | 999700000000001 | embb | 10.45.1.6 |
| URLLC | 999700000000002 | urllc | 10.45.2.6 |
Attribuées par le cœur (champ `ue.ipv4` de l'abonné dans MongoDB).
