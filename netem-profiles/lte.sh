#!/usr/bin/env bash
# Apply an LTE Cat‑M1 traffic control profile to a given network interface.
# Usage: ./lte.sh <interface>

IFACE=${1:-eth0}
sudo tc qdisc del dev "$IFACE" root 2>/dev/null || true
sudo tc qdisc add dev "$IFACE" root handle 1:0 netem delay 100ms 20ms distribution normal loss 0.5% rate 1mbit