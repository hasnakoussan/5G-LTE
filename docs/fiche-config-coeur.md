# Fiche de configuration du cœur (PC1)

- PLMN : MCC 999 / MNC 70
- TAC : 1
- AMF NGAP : 100.127.29.93, SCTP 38412
- GTP-U (UPF) : 100.127.29.93, UDP 2152
- Abonné 1 : IMSI 999700000000001, SST 1, DNN embb
- Abonné 2 : IMSI 999700000000002, SST 2, DNN urllc
- Clés K et OPc : transmises en privé
- Pools UE : 10.45.1.0/24 (eMBB, DNN embb, SST 1), 10.45.2.0/24 (URLLC, DNN urllc, SST 2), sans NAT
- Passerelles sur ogstun : 10.45.1.1 et 10.45.2.1 ; MTU ogstun 1400
