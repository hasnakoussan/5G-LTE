#!/usr/bin/env python3
"""Local MEC UDP smoke test for sequence gaps, reordering and run_id isolation.

Run on PC4 after MEC listens on UDP 9000:
    python3 pc4/scripts/test-mec-udp.py --host 127.0.0.1 --port 9000

The test sends seq 1, 3, 2 (reordered within grace), then seq 5 and waits
for seq 4 to be finalized as missing. It uses a unique run_id and a normal
speed so it should not trigger a congestion policy.
"""
import argparse
import json
import socket
import time
import uuid

parser = argparse.ArgumentParser()
parser.add_argument("--host", default="127.0.0.1")
parser.add_argument("--port", type=int, default=9000)
parser.add_argument("--vehicle", default="pc4-loss-test-vehicle")
parser.add_argument("--zone", default="TEST")
parser.add_argument("--run-id", default=None)
parser.add_argument("--grace", type=float, default=0.7)
args = parser.parse_args()

run_id = args.run_id or "pc4-test-" + uuid.uuid4().hex[:12]
sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)


def send(seq):
    message = {
        "run_id": run_id,
        "vehicle_id": args.vehicle,
        "zone": args.zone,
        "seq": seq,
        "speed_kmh": 40.0,
        "ts": time.time(),
    }
    sock.sendto(json.dumps(message).encode("utf-8"), (args.host, args.port))
    print("sent", message)


print("Using run_id:", run_id)
send(1)
time.sleep(0.05)
send(3)  # seq 2 becomes pending
time.sleep(0.1)
send(2)  # fills the gap within the reorder grace period
time.sleep(0.05)
send(5)  # seq 4 becomes pending and should be finalized as lost
print("Waiting for reorder grace to expire...")
time.sleep(max(args.grace, 0.8))
print("Done. Check /metrics for elf_telemetry_received_total and elf_telemetry_lost_total.")
sock.close()
