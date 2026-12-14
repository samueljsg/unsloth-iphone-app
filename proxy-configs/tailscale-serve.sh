#!/usr/bin/env bash
# Expose local Unsloth Studio (port 8000) privately over HTTPS to your iPhone via Tailscale Serve.
# Zero public ports, automatic Let's Encrypt TLS, zero timeout limits.
#
# Prerequisites:
#   1. Tailscale installed on your Unsloth server AND your iPhone.
#   2. MagicDNS + HTTPS Certificates enabled in your Tailscale Admin Console.
#   3. Unsloth Studio running on http://127.0.0.1:8000 (default port).

set -euo pipefail

PORT="${1:-8000}"
echo "Configuring Tailscale Serve HTTPS proxy -> http://127.0.0.1:${PORT} ..."
tailscale serve --bg "http://127.0.0.1:${PORT}"

echo ""
echo "Done! Current Tailscale Serve status:"
tailscale serve status
echo ""
echo "Paste the https://<machine>.<tailnet>.ts.net URL above into Unsloth Mobile on your iPhone."
