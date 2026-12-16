# Fiche de configuration du cœur (PC1)

Dernière mise à jour : 15/12/2026 (Membre 1). Open5GS (PPA open5gs/latest), Ubuntu 24.04, VM VMware.

## Identité du réseau

| Paramètre | Valeur |
|---|---|
| PLMN | MCC 999 / MNC 70 |
| TAC | 1 |
| Slices déclarées (AMF `plmn_support`, NSSF `nsi`) | SST 1, SST 2 |

## Abonnés (WebUI http://localhost:9999)

| UE | IMSI | S-NSSAI | DNN | 5QI | Pool |
|---|---|---|---|---|---|
| UE 1 eMBB | 999700000000001 | SST 1 | embb | 9 (Best Effort) | 10.45.1.0/24 |
| UE 2 URLLC | 999700000000002 | SST 2 | urllc | 9 (flux par défaut) + **règle PCC 5QI 82** (GBR 1/1 Mbps, MBR 2/2 Mbps, ARP 1) | 10.45.2.0/24 |

Clés K et OPc (type OPc) : alignées avec le Membre 3, transmises en privé, **jamais dans Git**.

## Adresses et ports

| Interface | Adresse | Port |
|---|---|---|
| N2 – AMF NGAP | 100.127.29.93 (Tailscale) | SCTP 38412 |
| N3 – UPF GTP-U | 100.127.29.93 (Tailscale) | UDP 2152 |
| N4 – PFCP SMF ↔ UPF | 127.0.0.4 ↔ 127.0.0.7 (local) | UDP 8805 |
| SBI (NRF, AMF, SMF…) | 127.0.0.x (local) | TCP 7777 |
| N6 – sortie UPF | ogstun : 10.45.1.1/24, 10.45.2.1/24, MTU 1400 | — |

## Fonctions actives

5G : `nrfd scpd udrd udmd ausfd pcfd nssfd bsfd amfd smfd upfd` + `mongod`.
4G désactivées : `hssd mmed pcrfd sgwcd sgwud`.

## Réglages système

| Réglage | Fichier | Rôle |
|---|---|---|
| ip_forward=1, rp_filter=0 | /etc/sysctl.d/99-elf.conf | Router les paquets des UE, accepter le trafic asymétrique |
| Adresses de ogstun | /etc/systemd/network/99-open5gs.network | Passerelles des deux pools |
| Pas de NAT | (aucune règle MASQUERADE pour 10.45.0.0/16) | Adresses UE visibles jusqu'à PC2 |
| AMF et UPF attendent l'IP Tailscale | drop-ins systemd `tailscale.conf` | Démarrage fiable après reboot |
| systemd-networkd-wait-online désactivé | — | Cœur prêt en environ 35 s après le boot |
| Tailscale : règle `sctp:*` | politique de la tailnet (`grants`) | Laisser passer N2 (SCTP) |

Copies de ces fichiers : `pc1/config/open5gs-v4/` et `pc1/config/systemd/`.

## Validation

| Test | Date | Résultat | Preuve |
|---|---|---|---|
| gNB + 2 UE locaux (PC1) | 03/12 | ✅ | pc1/captures/phase2-enregistrement.txt |
| Sortie sans NAT (local) | 05/12 | ✅ | pc1/captures/n6-sortie-sans-nat.pcap |
| Reboot : cœur revient seul | 14/12 | ✅ | pc1/config/systemd/README.md |
| SCTP PC3 → AMF via Tailscale | 15/12 | ✅ | pc1/captures/phase1-preuve-sctp-n2-n3-pc3.pcap |
| gNB réel de PC3 enregistré, 2 UE `Registration complete` | 15/12 | ✅ | pc1/captures/phase4-logs-amf-smf.txt |
| 2 sessions PDU (embb 10.45.1.x, urllc 10.45.2.x) | 15/12 | ✅ | pc1/captures/phase4-logs-amf-smf.txt |
| Trafic UE décapsulé visible sur ogstun | 15/12 | ✅ | pc1/captures/phase4-ogstun-embb.pcap, phase4-ogstun-urllc.pcap |
| Trafic UE reçu par PC2 (N6) avec de vrais UE : 10/10 + 10/10, sources 10.45.1.9 / 10.45.2.8 intactes dans ns-pc4 | 16/12 | ✅ | pc1/captures/phase6-n6-ue-reels-ogstun-2.pcap |
| URLLC en 5QI 82 : règle PCC configurée | 16/12 | 🟡 prise en compte par le cœur ; UERANSIM ne gère pas le message (« Unhandled NGAP (17) »), flux GBR non établi côté RAN simulé | pc1/captures/phase5-integration-pc3-16dec.txt |
| Intégration PC3 rejouée : gNB, 2 UE, 2 sessions (10.45.1.8 / 10.45.2.7), N3 10/10 + 10/10, descendant 4/4 + 4/4 | 16/12 | ✅ | pc1/captures/phase4-n3-pc3-reel-16dec.pcap |
| MTU UE : paquets de 1400 octets OK ; fragmentation GTP-U au-delà de 1280 (MTU Tailscale), MTU UE 1200 recommandée | 16/12 | ✅ | pc1/captures/phase5-integration-pc3-16dec.txt |

## Démarrage

`~/elf-5g/pc1/scripts/start-pc1.sh start | stop | status`. Après un reboot, attendre environ 1 minute puis `status` avant de lancer le gNB.
