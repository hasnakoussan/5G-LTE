# ELF — PC4 (MEC, Ryu, VXLAN and iperf3)

## PC4 network configuration

- Tailscale PC4: `100.67.73.77`
- Tailscale VTEP peer (PC2): `100.83.116.32`
- VXLAN interface: `vx-pc2`
- VXLAN VNI: `100`
- VXLAN UDP destination port: `4789`
- VXLAN MTU: `1230`
- PC4 N6 address: `192.168.50.40/24`
- PC2 N6 gateway: `192.168.50.254`
- Return route: `10.45.0.0/16 via 192.168.50.254 dev vx-pc2`

The VXLAN peer address and VNI must match PC2. The root `start-pc4.sh` recreates the PC4 side after reboot.

## Services and ports

| Service | Protocol / port | Purpose |
|---|---:|---|
| MEC telemetry | UDP `9000` | PC3 JSON telemetry sender to PC4 |
| FastAPI health/status/metrics | TCP `8000` | `/health`, `/status`, `/metrics` |
| Ryu REST API | TCP `8080` | `/status`, `/priority` |
| Ryu OpenFlow | TCP `6653` | OVS controller connection |
| iperf3 server | TCP/UDP `5201` | Throughput tests |
| VXLAN | UDP `4789` | PC2–PC4 overlay |

The MEC UDP default is `9000` to match the current PC3 `sim.py`, `recv.py` and `run-scenarios.sh` defaults. Keep `UDP_PORT=9000` in `pc4/mec/.env`, or coordinate a different port with PC3.

## MEC environment

Copy `pc4/mec/.env.example` to `pc4/mec/.env` only if you do not already have a working `.env`. Preserve any other project-specific variables. At minimum, align these values:

```dotenv
UDP_HOST=0.0.0.0
UDP_PORT=9000
WINDOW_SEC=1.0
CONGESTION_SPEED_KMH=10
CONGESTION_CONFIRM_SEC=0.5
RECOVERY_SEC=5.0
LOSS_REORDER_GRACE_SEC=0.5
RYU_BASE_URL=http://127.0.0.1:8080
```

## Start PC4

From the repository root:

```bash
chmod +x start-pc4.sh verify-pc4.sh
./start-pc4.sh
```

The script:

1. Checks PC4's Tailscale address.
2. Loads the VXLAN kernel module.
3. Creates or reuses `vx-pc2` with VNI 100 and the configured remote VTEP.
4. Applies `192.168.50.40/24`, MTU 1230 and the route to `10.45.0.0/16`.
5. Adds `tailscale0` and `vx-pc2` to firewalld's `trusted` zone.
6. Starts the Ryu Docker Compose service and MEC user service.
7. Starts iperf3 on port 5201 if it is not already listening.

Then inspect:

```bash
./verify-pc4.sh
```

## Sequence-loss behavior

The MEC tracks sequence numbers per `(run_id, vehicle_id)`. A forward gap is held pending for `LOSS_REORDER_GRACE_SEC` (default 0.5 s). If the missing sequence arrives during that grace period, it is treated as reordered, not lost. If it does not arrive before expiry, `elf_telemetry_lost_total` is incremented. A duplicate or a packet arriving after its gap was finalized is counted in `elf_telemetry_invalid_total`.

PC3 should include a unique `run_id` in every JSON message. For compatibility with older senders, missing `run_id` is temporarily grouped under `legacy` and counted by `elf_telemetry_missing_run_id_total`; accurate per-run sequence tracking requires PC3 to send `run_id`.

Expected telemetry JSON:

```json
{
  "run_id": "run_20261216_001",
  "vehicle_id": "B01",
  "zone": "B",
  "seq": 1,
  "speed_kmh": 5.2,
  "ts": 1797450000.123,
  "lat": 33.58,
  "lon": -7.61
}
```

## Local UDP sequence test

After MEC is running on UDP 9000:

```bash
python3 pc4/scripts/test-mec-udp.py --host 127.0.0.1 --port 9000
curl -s http://127.0.0.1:8000/metrics | grep '^elf_telemetry_'
```

The test sends sequence 1, 3, 2 (reordered within the grace period), then 5. It should confirm one missing sequence (4) after the grace period. The received and lost Prometheus counters are process-lifetime counters and reset when MEC restarts.

## Integration checks

From PC3, after PC3 has sourced its environment and the UE routing is confirmed:

```bash
ping -c 4 -I "$URLLC_IP" 192.168.50.40
ping -c 4 -I "$EMBB_IP" 192.168.50.40
iperf3 -c 192.168.50.40 -p 5201 -B "$EMBB_IP" -u -b 5M -t 10
```

PC3 simulator target/port should be `192.168.50.40:9000`. A successful route lookup on PC4 or a ping to the PC2 gateway alone does not prove the UE-to-MEC path; preserve the team's PCAP evidence and test from the actual UE source addresses.

## Ryu / OVS validation

Ryu listens on TCP 6653 (OpenFlow) and TCP 8080 (REST). The OVS bridge on PC2 must connect to the PC4 address that PC2 can route to. Validate on PC4:

```bash
curl -s http://127.0.0.1:8080/status
```

`connected_switches` must be non-empty before expecting `POST /priority` to install flows. Validate actual flows on PC2 with `ovs-ofctl -O OpenFlow13 dump-flows br-elf`.

## Capture evidence

The team's PC4 capture was `/tmp/pc4-ue-reels.pcap`. Copy it into `pc4/captures/` before temporary files are cleaned:

```bash
mkdir -p pc4/captures
sudo cp /tmp/pc4-ue-reels.pcap pc4/captures/
sudo chown "$USER":"$(id -gn)" pc4/captures/pc4-ue-reels.pcap
```

## Important limitation

The startup script restores PC4-side configuration only. PC2 must independently restore `br-elf`, its VXLAN port and its `ns-pc4` route in `start-pc2.sh`. The full N6 path is operational only when both ends and the relevant routes are up.
