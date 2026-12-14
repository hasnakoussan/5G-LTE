# Modèles UERANSIM pour PC3 (fournis par PC1)

Testés en local sur PC1 le 14/12/2026 : NG Setup OK, 2 UE enregistrés, 2 sessions PDU.

| Paramètre | Valeur |
|---|---|
| PLMN | 999 / 70 |
| TAC | 1 |
| AMF (N2, SCTP) | 100.127.29.93:38412 |
| UPF (N3, GTP-U) | 100.127.29.93:2152 |
| UE 1 eMBB | imsi-999700000000001, SST 1, DNN embb, pool 10.45.1.0/24 |
| UE 2 URLLC | imsi-999700000000002, SST 2, DNN urllc, pool 10.45.2.0/24 |

## Utilisation sur PC3
1. Tester d'abord le réseau : `./pc1/scripts/test-reseau.sh client` (0 échec attendu).
2. Copier les modèles **hors du dépôt** :
   `cp pc1/ueransim-modeles/*.yaml ~/UERANSIM/config/`
3. Dans `~/UERANSIM/config/` :
   - remplacer `<IP_TAILSCALE_PC3>` par l'IP de `tailscale ip -4` :
     `sed -i "s/<IP_TAILSCALE_PC3>/$(tailscale ip -4)/" gnb-pc3.yaml ue-embb.yaml ue-urllc.yaml`
   - remplacer `<K>` et `<OPc>` par vos clés (jamais dans Git).
4. Lancer : `./build/nr-gnb -c config/gnb-pc3.yaml`, puis
   `sudo ./build/nr-ue -c config/ue-embb.yaml` et `sudo ./build/nr-ue -c config/ue-urllc.yaml`.

## À savoir
- `Authentication failure (Synch failure)` au premier attachement : resynchronisation SQN normale.
- Les interfaces `uesimtun0` et `uesimtun1` sont en /16 : un routage par source est nécessaire.
- MTU : Tailscale 1280 + en-tête GTP-U : la MTU des UE sera à ajuster (test `ping -M do`).
