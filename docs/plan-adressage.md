# Plan d'adressage ELF

| Machine | Rôle | IP Tailscale | Réseaux |
|---|---|---|---|
| PC1 | Cœur 5G | 100.127.29.93 | N2, N3, N6 |
| PC2 | Passerelle N6 / OVS | ? | N6 |
| PC3 | gNB et UE | 100.69.21.26 | N2, N3 |
| PC4 | MEC, Ryu, iperf3 | ? | N6, OpenFlow |

Pools UE : 10.45.1.0/24 (eMBB), 10.45.2.0/24 (URLLC)
Ports : SCTP 38412, UDP 2152, TCP 6653
