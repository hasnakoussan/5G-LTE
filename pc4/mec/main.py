import asyncio
import json
import logging
import math
import os
import time
from collections import defaultdict, deque
from contextlib import asynccontextmanager

import httpx
from fastapi import FastAPI
from prometheus_client import (
    CONTENT_TYPE_LATEST,
    Counter,
    Gauge,
    Histogram,
    generate_latest,
)
from starlette.responses import Response

logging.basicConfig(level=os.getenv("LOG_LEVEL", "INFO"))
logger = logging.getLogger("elf-mec")

# Configuration. UDP_PORT is aligned with the PC3 scripts (default 9000).
UDP_HOST = os.getenv("UDP_HOST", "0.0.0.0")
UDP_PORT = int(os.getenv("UDP_PORT", "9000"))
WINDOW = float(os.getenv("WINDOW_SEC", "1.0"))
THRESHOLD = float(os.getenv("CONGESTION_SPEED_KMH", "10"))
CONFIRM = float(os.getenv("CONGESTION_CONFIRM_SEC", "0.5"))
RECOVERY = float(os.getenv("RECOVERY_SEC", "5.0"))
LOSS_REORDER_GRACE = float(os.getenv("LOSS_REORDER_GRACE_SEC", "0.5"))
SEQUENCE_STATE_TTL = float(os.getenv("SEQUENCE_STATE_TTL_SEC", "3600"))
MAX_SEQUENCE_GAP = int(os.getenv("MAX_SEQUENCE_GAP", "10000"))
RYU_URL = os.getenv("RYU_BASE_URL", "http://127.0.0.1:8080").rstrip("/")

# Prometheus metrics. Keep run_id out of metric labels to avoid high cardinality.
received = Counter("elf_telemetry_received_total", "Valid telemetry messages")
invalid = Counter("elf_telemetry_invalid_total", "Invalid, duplicate or stale telemetry messages")
lost = Counter("elf_telemetry_lost_total", "Telemetry sequence numbers confirmed missing after reorder grace")
missing_run_id = Counter("elf_telemetry_missing_run_id_total", "Messages received without run_id (legacy compatibility)")
alerts = Counter("elf_mec_alerts_total", "Congestion alerts")
alert_active = Gauge("elf_mec_alert_active", "Priority policy state")
avg_speed = Gauge("elf_mec_speed_avg_kmh", "Average vehicle speed", ["zone"])
detection_time = Histogram("elf_mec_detection_seconds", "Time from first low-speed observation to successful Ryu activation", ["zone"])
ryu_time = Histogram("elf_mec_ryu_request_seconds", "Ryu API request duration", ["action"])

# Runtime state.
samples = defaultdict(deque)  # zone -> deque[(monotonic_timestamp, speed_kmh)]
low_since = {}
normal_since = {}
active_zones = set()
priority_active = False
last_event = {"event": "none"}

# Sequence state is isolated per (run_id, vehicle_id).
# pending maps a missing seq number to the time its gap was first observed.
sequence_state = {}
state_lock = asyncio.Lock()
http_client = None


def _expire_pending_sequences(now):
    """Confirm gaps only after the reorder grace period has elapsed."""
    newly_lost = 0
    for state in sequence_state.values():
        pending = state["pending"]
        expired = [seq for seq, first_seen in pending.items() if now - first_seen >= LOSS_REORDER_GRACE]
        for seq in expired:
            del pending[seq]
        newly_lost += len(expired)
    if newly_lost:
        lost.inc(newly_lost)
        logger.info("Confirmed %d missing telemetry sequence number(s)", newly_lost)


def _track_sequence(run_id, vehicle_id, seq, now):
    """Return True for a new/reordered message, False for duplicate/stale input."""
    key = (run_id, vehicle_id)
    state = sequence_state.get(key)
    if state is None:
        state = {"max_seq": 0, "pending": {}, "last_seen": now}
        sequence_state[key] = state

    maximum = state["max_seq"]
    pending = state["pending"]

    if seq <= maximum:
        # A gap-filling out-of-order packet is accepted exactly once.
        if seq in pending:
            del pending[seq]
            state["last_seen"] = now
            return True
        # It is a duplicate, stale packet, or arrived after its gap was finalized.
        return False

    gap = seq - maximum - 1
    if gap > MAX_SEQUENCE_GAP:
        logger.warning(
            "Rejecting unreasonable sequence jump: run_id=%s vehicle=%s gap=%s",
            run_id, vehicle_id, gap,
        )
        return False

    if gap:
        for missing_seq in range(maximum + 1, seq):
            pending.setdefault(missing_seq, now)

    state["max_seq"] = seq
    state["last_seen"] = now
    return True


async def _sequence_sweeper():
    """Finalize missing sequence numbers even when no more packets arrive."""
    interval = max(0.1, min(LOSS_REORDER_GRACE / 4.0, 1.0))
    while True:
        await asyncio.sleep(interval)
        now = time.monotonic()
        async with state_lock:
            _expire_pending_sequences(now)
            stale_keys = [
                key for key, state in sequence_state.items()
                if now - state["last_seen"] > SEQUENCE_STATE_TTL and not state["pending"]
            ]
            for key in stale_keys:
                del sequence_state[key]


async def change_priority(action):
    """Call Ryu with up to three attempts. Returns True only on HTTP success."""
    if http_client is None:
        logger.error("Ryu client is not initialized")
        return False

    start = time.perf_counter()
    for attempt in range(1, 4):
        try:
            if action == "activate":
                response = await http_client.post(
                    f"{RYU_URL}/priority",
                    json={"reason": "congestion"},
                    timeout=0.5,
                )
            else:
                response = await http_client.delete(
                    f"{RYU_URL}/priority",
                    timeout=0.5,
                )

            if response.is_success:
                logger.info("Ryu %s succeeded (HTTP %s, attempt %d)", action, response.status_code, attempt)
                return True
            logger.warning("Ryu %s returned HTTP %s (attempt %d)", action, response.status_code, attempt)
        except httpx.HTTPError as exc:
            logger.warning("Ryu %s request failed (attempt %d): %s", action, attempt, exc)
        if attempt < 3:
            await asyncio.sleep(0.1)

    return False


async def process_message(msg):
    global priority_active, last_event

    try:
        if not isinstance(msg, dict):
            raise ValueError("JSON message must be an object")

        vehicle_id = str(msg["vehicle_id"]).strip()
        zone = str(msg["zone"]).strip()
        speed = float(msg["speed_kmh"])
        seq = int(msg["seq"])
        raw_run_id = msg.get("run_id")
        if raw_run_id is None or str(raw_run_id).strip() == "":
            run_id = "legacy"
            missing_run_id.inc()
        else:
            run_id = str(raw_run_id).strip()

        if not vehicle_id or not zone or not run_id:
            raise ValueError("vehicle_id, zone and run_id must be non-empty")
        if len(run_id) > 128 or len(vehicle_id) > 128 or len(zone) > 64:
            raise ValueError("identifier too long")
        if seq < 1 or not math.isfinite(speed) or speed < 0:
            raise ValueError("seq must be >= 1 and speed_kmh must be finite and >= 0")
    except (KeyError, TypeError, ValueError, OverflowError) as exc:
        invalid.inc()
        logger.debug("Invalid telemetry message: %s", exc)
        return

    async with state_lock:
        now = time.monotonic()
        _expire_pending_sequences(now)

        if not _track_sequence(run_id, vehicle_id, seq, now):
            invalid.inc()
            return

        received.inc()
        samples[zone].append((now, speed))

        while samples[zone] and now - samples[zone][0][0] > WINDOW:
            samples[zone].popleft()

        values = [sample[1] for sample in samples[zone]]
        average = sum(values) / len(values)
        avg_speed.labels(zone).set(average)

        # Congestion detection and confirmation.
        if average < THRESHOLD:
            normal_since.pop(zone, None)
            low_since.setdefault(zone, now)

            if now - low_since[zone] >= CONFIRM and zone not in active_zones:
                if priority_active:
                    active_zones.add(zone)
                else:
                    success = await change_priority("activate")
                    if success:
                        active_zones.add(zone)
                        priority_active = True
                        alert_active.set(1)
                        alerts.inc()
                        detection_time.labels(zone).observe(time.monotonic() - low_since[zone])
                        last_event = {
                            "event": "congestion",
                            "run_id": run_id,
                            "zone": zone,
                            "average_speed": average,
                        }
                    else:
                        last_event = {
                            "event": "priority_activation_failed",
                            "run_id": run_id,
                            "zone": zone,
                            "average_speed": average,
                        }

        # Recovery: a zone must remain normal for RECOVERY seconds.
        else:
            low_since.pop(zone, None)
            if zone in active_zones:
                normal_since.setdefault(zone, now)
                if now - normal_since[zone] >= RECOVERY:
                    active_zones.discard(zone)
                    normal_since.pop(zone, None)

            if not active_zones and priority_active:
                success = await change_priority("deactivate")
                if success:
                    priority_active = False
                    alert_active.set(0)
                    last_event = {"event": "normal", "zone": zone}
                else:
                    last_event = {"event": "priority_deactivation_failed", "zone": zone}


class UDPReceiver(asyncio.DatagramProtocol):
    def datagram_received(self, data, addr):
        try:
            msg = json.loads(data.decode("utf-8"))
            asyncio.create_task(process_message(msg))
        except (UnicodeDecodeError, json.JSONDecodeError):
            invalid.inc()

    def error_received(self, exc):
        logger.warning("UDP socket error: %s", exc)


@asynccontextmanager
async def lifespan(app):
    global http_client
    http_client = httpx.AsyncClient()
    loop = asyncio.get_running_loop()
    transport, _ = await loop.create_datagram_endpoint(
        UDPReceiver,
        local_addr=(UDP_HOST, UDP_PORT),
    )
    sweeper_task = asyncio.create_task(_sequence_sweeper())
    logger.info(
        "MEC started: UDP %s:%s, window=%ss, threshold=%s km/h, confirm=%ss, recovery=%ss",
        UDP_HOST, UDP_PORT, WINDOW, THRESHOLD, CONFIRM, RECOVERY,
    )
    try:
        yield
    finally:
        sweeper_task.cancel()
        try:
            await sweeper_task
        except asyncio.CancelledError:
            pass
        transport.close()
        await http_client.aclose()
        http_client = None


app = FastAPI(title="ELF MEC API", version="0.2.0", lifespan=lifespan)


@app.get("/health")
async def health():
    return {"status": "running", "udp_host": UDP_HOST, "udp_port": UDP_PORT}


@app.get("/status")
async def status():
    return {
        "priority_active": priority_active,
        "active_zones": sorted(active_zones),
        "last_event": last_event,
        "udp_port": UDP_PORT,
        "run_vehicle_streams_tracked": len(sequence_state),
    }


@app.get("/metrics")
async def metrics():
    return Response(generate_latest(), media_type=CONTENT_TYPE_LATEST)
