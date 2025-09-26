#!/usr/bin/env bash
# Apply an NB‑IoT traffic control profile to a given network interface.
# Usage: ./nb-iot.sh <interface>

IFACE=${1:-eth0}
sudo tc qdisc del dev "$IFACE" root 2>/dev/null || true
sudo tc qdisc add dev "$IFACE" root handle 1:0 netem delay 250ms 50ms distribution normal loss 1% rate 50kbit