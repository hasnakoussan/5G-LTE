# PC1 : configuration système

| Fichier | Emplacement réel sur PC1 | Rôle |
|---|---|---|
| open5gs-amfd-tailscale.conf | /etc/systemd/system/open5gs-amfd.service.d/tailscale.conf | L'AMF attend l'IP Tailscale 100.127.29.93 (60 s max) |
| open5gs-upfd-tailscale.conf | /etc/systemd/system/open5gs-upfd.service.d/tailscale.conf | L'UPF attend l'IP Tailscale 100.127.29.93 (60 s max) |
| 99-elf.conf | /etc/sysctl.d/99-elf.conf | ip_forward=1, rp_filter=0 (all, default, ogstun) |
| 99-open5gs.network | /etc/systemd/network/99-open5gs.network | Adresses de ogstun : 10.45.1.1/24, 10.45.2.1/24 |

## Réglage supplémentaire
`systemd-networkd-wait-online.service` est désactivé : il retardait le démarrage de 2 min
(le réseau est géré par NetworkManager). Résultat : cœur prêt en environ 35 s après le boot,
état systemd `running`. Retour arrière : `sudo systemctl enable systemd-networkd-wait-online.service`.

## Tests validés (14/12/2026)
- Redémarrage de la VM : les 12 services reviennent seuls, AMF SCTP 100.127.29.93:38412, UPF GTP-U 100.127.29.93:2152.
