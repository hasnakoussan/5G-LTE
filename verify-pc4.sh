#!/usr/bin/env bash
set -u

printf '%s\n' '===== HOST / TAILSCALE ====='
hostname
tailscale ip -4 2>&1 || true

printf '\n%s\n' '===== INTERFACES ====='
ip -br addr

printf '\n%s\n' '===== ROUTES ====='
ip route get 10.45.1.9 2>&1 || true
ip route get 10.45.2.7 2>&1 || true

printf '\n%s\n' '===== VXLAN GATEWAY PING ====='
ping -c 3 -W 2 192.168.50.254 2>&1 || true

printf '\n%s\n' '===== LISTENING PORTS ====='
sudo ss -lntup | grep -E ':(8000|8080|6653|9000|9998|5201)\b' || true

printf '\n%s\n' '===== MEC HEALTH ====='
curl -sS --max-time 3 http://127.0.0.1:8000/health || true
printf '\n'

printf '\n%s\n' '===== MEC STATUS ====='
curl -sS --max-time 3 http://127.0.0.1:8000/status || true
printf '\n'

printf '\n%s\n' '===== RYU STATUS ====='
curl -sS --max-time 3 http://127.0.0.1:8080/status || true
printf '\n'

printf '\n%s\n' '===== ELF METRICS ====='
curl -sS --max-time 3 http://127.0.0.1:8000/metrics | grep '^elf_' || true

printf '\n%s\n' '===== FIREWALL ZONES ====='
sudo firewall-cmd --get-active-zones 2>&1 || true
