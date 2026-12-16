# Preuves PC1 (Membre 1)

| Fichier | Date | Ce qu'il prouve |
|---|---|---|
| etat-initial.txt | 02/12 | État de PC1 avant installation |
| phase2-enregistrement.txt | 03/12 | Cœur validé en local (gNB et 2 UE de test sur PC1) |
| n6-sortie-sans-nat.pcap | 05/12 | Sortie des UE par ens33 avec leurs adresses 10.45.x.x, sans NAT (test local) |
| phase1-sctp-bloque-avant-regle.pcap | 15/12 | Avant la règle Tailscale : SCTP 0 paquet reçu, UDP 2152 OK |
| **phase1-preuve-sctp-n2-n3-pc3.pcap** | 15/12 | **Preuve SCTP** : INIT / INIT ACK / COOKIE ECHO / COOKIE ACK entre PC3 (100.69.21.26) et l'AMF (100.127.29.93:38412), plus GTP-U 2152 |
| phase4-logs-amf-smf.txt | 15/12 | gNB de PC3 accepté, 2 UE `Registration complete`, sessions embb (10.45.1.x) et urllc (10.45.2.x) |
| phase4-n3-gtpu-extrait.pcap | 15/12 | GTP-U entre PC3 et l'UPF sur tailscale0 (200 premiers paquets) |
| phase4-ogstun-embb.pcap | 15/12 | Ping de l'UE eMBB (10.45.1.7) décapsulé par l'UPF, visible sur ogstun |
| phase4-ogstun-urllc.pcap | 15/12 | Ping de l'UE URLLC (10.45.2.x) sur ogstun : 21 requêtes / 21 réponses |

## Points techniques retenus (15/12)
- **Tailscale bloque SCTP par défaut** : une règle sans protocole ne couvre que TCP, UDP et ICMP.
  Ajout dans la politique Tailscale (`grants`) : `{"src": ["*"], "dst": ["*"], "ip": ["sctp:*"]}`.
  Vérification sur PC1 : `sudo tailscale debug netmap` affiche `"IPProto": [132]`.
- L'UPF traite un paquet en moins de 0,3 ms (horodatages tailscale0 → ogstun) ; la latence mesurée
  sur PC3 (80 à 430 ms) vient du chemin Tailscale.
- MTU à travers Tailscale : 1280 octets passent, 1400 non.
- Incident : boucle GTP-U de PC1 vers PC3 (paquets réencapsulés, +112 octets par tour, 2,2 Go en 3 min)
  pendant que plusieurs gNB et UE tournaient en double sur PC3 ; arrêtée d'elle-même. Cause à confirmer côté PC3.
- Une fois, tailscaled sur PC1 a perdu le serveur de coordination (« offline ») : corrigé par
  `sudo systemctl restart tailscaled` puis `sudo systemctl restart open5gs-amfd open5gs-upfd`.

## Jonction N6 PC1 → PC2 (16/12/2026)
| Fichier | Ce qu'il prouve |
|---|---|
| phase3-n6-pc1-vers-pc2.pcap | Sources 10.45.1.1 (eMBB) et 10.45.2.1 (URLLC) sortent de PC1 par tailscale0 vers 192.168.50.4 (réseau N6 derrière PC2), réponses reçues, sans NAT |

- Tailscale PC1 : `tailscale set --advertise-routes=10.45.0.0/16 --accept-routes --snat-subnet-routes=false`
- Tailscale PC2 : `tailscale set --advertise-routes=192.168.50.0/24 --accept-routes --snat-subnet-routes=false`
- **Piège** : par défaut, un routeur de sous-réseau Tailscale fait du SNAT (ns-pc4 voyait 192.168.50.254 au lieu de 10.45.x.x). Corrigé avec `--snat-subnet-routes=false` des deux côtés.
- PC2 : hôte relié à br-elf en 192.168.50.254 ; ns-pc4 : `10.45.0.0/16 via 192.168.50.254`.
- Capture côté PC2 (ns-pc4, veth-pc4) : sources 10.45.1.1 et 10.45.2.1 intactes, 16/16 paquets.

## Intégration PC1 <-> PC3 rejouée (16/12/2026, après relance propre)
| Fichier | Ce qu'il prouve |
|---|---|
| phase4-n3-pc3-reel-16dec.pcap | 40 paquets GTP-U (UDP 2152) sur tailscale0 pendant 10 pings eMBB + 10 pings URLLC depuis les UE de PC3 |
| phase5-integration-pc3-16dec.txt | gNB, 2 « Registration complete », 2 sessions SMF/UPF (10.45.1.8 / 10.45.2.7), coupure SCTP de 17:11, résultats des pings et du MTU, limite 5QI 82 |

- Ping descendant PC1 -> UE : 4/4 vers 10.45.1.8 et 10.45.2.7.
- Coupures du gNB : relais Tailscale (DERP) décroché côté PC1 -> expiration SCTP -> plantage UERANSIM (sctp::SctpError) -> sessions périmées côté UE ; remède : relance propre de PC3 (1 gNB + 2 UE, sans nohup).
- 5QI 82 : « Unhandled NGAP initiating-message (17) » côté gNB uniquement après la session URLLC : limite UERANSIM.
- Protection Tailscale : iptables DROP sur UDP 41641 vers/depuis 10.45.0.0/16 (PC1 et PC3).

## Jonction N6 avec de vrais UE (16/12/2026, 20 h)
| Fichier | Ce qu'il prouve |
|---|---|
| phase6-n6-ue-reels-ogstun-2.pcap | 40 paquets ICMP sur ogstun : UE eMBB 10.45.1.9 et UE URLLC 10.45.2.8 (PC3) vers 192.168.50.4 (réseau N6 de PC2), 10 allers-retours chacun |

- PC3 : ping -I uesimtun0 / uesimtun1 vers 192.168.50.4 → 10/10 et 10/10, ttl=62 (2 routeurs : PC1 puis PC2).
- PC2 (capture ns-pc4, veth-pc4, Membre 2) : 40 paquets, sources 10.45.1.9 et 10.45.2.8 intactes → sans NAT jusqu'au point de classification.
- Routes de retour vers 10.45.0.0/16 testées (réponses reçues par les UE).
- Un 1er essai : URLLC 5/10, les 5 requêtes perdues ne sont jamais arrivées sur PC1 (coupure passagère côté PC3/Tailscale).

## Preuve de chemin PC3 -> PC1 -> PC2 -> PC4 (16/12/2026, 20 h 40)
| Fichier | Ce qu'il prouve |
|---|---|
| phase7-chemin-pc3-pc4-ogstun.pcap | 39 paquets ICMP sur ogstun : UE 10.45.1.9 (eMBB) et 10.45.2.8 (URLLC) vers PC4 (192.168.50.40) |

- Extension du réseau N6 jusqu'à PC4 : tunnel VXLAN (VNI 100, UDP 4789) entre le port vxlan-pc4 du pont OVS br-elf (PC2) et vx-pc2 sur PC4 (192.168.50.40/24, MTU 1230) ; retour de PC4 vers 10.45.0.0/16 via 192.168.50.254 (PC2) ; PC4 sans --accept-routes.
- Depuis PC1 : ping -I 10.45.1.1 / 10.45.2.1 vers 192.168.50.40 = 4/4 + 4/4 ; traceroute : 100.83.116.32 (PC2) puis 192.168.50.40 (PC4).
- Depuis les UE de PC3 : eMBB 10/10, URLLC 9/10 (1 perte isolée sur Tailscale) ; traceroute : 10.45.x.1 (PC1), PC2, 192.168.50.40 (PC4) ; ttl=62.
- Captures : PC1 ogstun 39 paquets ; PC2 br-elf 38 paquets (traversée OVS) ; PC4 vx-pc2 : sources 10.45.1.9 et 10.45.2.8 intactes (sans NAT de bout en bout).
