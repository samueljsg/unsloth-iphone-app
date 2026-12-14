# Unsloth Mobile (Native iOS App for Unsloth Studio)

A **100% native SwiftUI iOS app** (iOS 17+, zero third-party dependencies) that brings the full **Unsloth Studio** experience to your iPhone—connected seamlessly to your remote Unsloth Studio server over your reverse proxy, Tailscale, or local Wi-Fi.

---

## Features

- **Seamless Remote & Reverse-Proxy Connectivity**
  - **Dual-Route Auto-Switching:** Configure both your remote reverse proxy / Tailscale HTTPS URL and an optional fast Local LAN URL. Uses `NWPathMonitor` to silently prefer local Wi-Fi at home and switch invisibly to your reverse proxy on cellular.
  - **Zero-Friction Auth:** Supports Unsloth Studio account login (auto-refreshing JWTs in iOS Keychain), permanent `sk-unsloth-...` API keys, or keyless private Tailscale/LAN mode.
  - **Reverse Proxy & TLS Ready:** Custom proxy headers (Cloudflare Access `CF-Access-Client-Id`/`Secret`, `X-Proxy-Token`, Authentik/Authelia), **mTLS PKCS#12 (`.p12`) client certificates**, and optional homelab self-signed CA trust.
  - **Built-In Proxy Diagnostics:** Verify LAN vs. Remote latency, auth health, and SSE streaming readiness right from the **Server** tab.
  - **Optional Face ID / Passcode Lock** on return to foreground.
- **Chat & Agentic Inference (`Chat` tab)**
  - Real-time SSE token streaming (`/api/inference/chat/completions`) with tokens/sec counter, Markdown rendering, and collapsible `<think>` / reasoning blocks.
  - Full toggle bar for **Thinking / Reasoning Effort**, **Private Web Search**, **Sandboxed Code Execution**, **Browser Automation**, **MCP Servers**, **Deep Research**, and **RAG Knowledge Base** scope.
  - Interactive **Tool Call Approval** (`Allow` / `Always` / `Deny` via `/api/inference/tool-confirm`).
  - **Vision / Photos**, **Document/PDF uploads** (with server-side `/api/rag/extract-text`), **Whisper Voice-to-Text** mic input, and **Read-Aloud TTS**.
  - Synced **Chat History**, **Thread Forking**, and **Projects** (with working folder file browser).
- **Models & Engines (`Models` tab)**
  - View loaded models & VRAM usage, one-tap unload, load any Hugging Face repo or local/cached model, pick **GGUF quantization variants**, load **LoRA adapters**, monitor download progress, and manage `llama.cpp` / engine updates.
- **Media & Characters Studio (`Studio` tab)**
  - **Images:** FLUX / Diffusion prompt generator, aspect presets, authenticated gallery, and one-tap **Save to iPhone Photos**.
  - **Video:** Wan / LTX video generation, live progress/cancel, and native `AVPlayer` playback.
  - **Audio:** TTS synthesis with voice selection, audio clip gallery, and live iPhone microphone → Whisper STT transcription.
  - **Characters:** Browse, create, and launch character chats.
- **Fine-Tuning, Datasets, RAG & Export (`Train` tab)**
  - Live **Swift Charts** loss curve, step/epoch progress, ETA, Stop/Reset, local completion notifications, and **Training History**.
  - Full native configurator for **LoRA / QLoRA**, **Full Finetuning**, and **Continued Pretraining** (rank, alpha, rsLoRA, DoRA, LR, batch size, grad accum, packing, optimizer, W&B).
  - **Datasets & RAG:** Upload CSV/JSONL/PDF datasets from iPhone Files, monitor **Data Recipe** jobs, manage **RAG Knowledge Bases**, and test semantic search.
  - **Model Export:** Export checkpoints to **GGUF** (`Q4_K_M`, `Q5_K_M`, `Q6_K`, `Q8_0`, `F16`), **Merged 16-bit**, or **LoRA**, with optional Hugging Face Hub push.
- **Server Telemetry & Integrations (`Server` tab)**
  - Live GPU/VRAM/Temp/Power, CPU, RAM, Network I/O (`/api/system` & `/api/system/live`).
  - Native managers for **API Keys**, **Hugging Face Token**, **Server Cache Purge**, **MCP Servers**, **Skills**, **Saved Prompts**, **Scheduled Tasks**, and **External Providers**.

---

## Reverse Proxy & Tailscale Setup

Ready-to-use configurations are included in [`proxy-configs/`](./proxy-configs/):

1. **Caddy:** [`proxy-configs/Caddyfile.example`](./proxy-configs/Caddyfile.example) — `flush_interval -1`, 15-minute timeouts, 1 GB upload limit, optional secret header & mTLS.
2. **Nginx:** [`proxy-configs/nginx-unsloth.conf`](./proxy-configs/nginx-unsloth.conf) — `proxy_buffering off`, WebSocket upgrade, 900s timeouts, 1 GB `client_max_body_size`.
3. **Tailscale Serve (Private HTTPS, zero public ports):**
   ```bash
   chmod +x proxy-configs/tailscale-serve.sh
   ./proxy-configs/tailscale-serve.sh 8000
   ```

> **Important if you already have a reverse proxy:**
> - **Disable response buffering** (`proxy_buffering off` in Nginx / `flush_interval -1` in Caddy) so streaming chat tokens arrive instantaneously.
> - **Raise read timeouts to >= 600s** so large GGUF model loads (`/api/inference/load`) and exports never hit `504` / `524`.
> - **Do not overwrite the `Authorization` header** — Unsloth Studio uses `Authorization: Bearer <jwt|api_key>`. For an extra proxy auth layer, use a custom header (e.g., `X-Proxy-Token` or Cloudflare Access headers) or mTLS client certs, all natively supported in Unsloth Mobile.

---

## Building & Installing on iPhone (Free Apple ID / Xcode / AltStore)

This project intentionally uses **zero paid-only Apple entitlements** (no APNs, no App Groups, no third-party SPM dependencies), so it compiles and signs cleanly with a **Free Apple ID**!

### Option A: Direct Install from Mac via Xcode
1. Clone this repository on your Mac and open **`UnslothMobile/UnslothMobile.xcodeproj`** in Xcode (Xcode 15.4+ / iOS 17+ SDK).
2. Select the **`UnslothMobile`** target → **Signing & Capabilities**.
3. Check **Automatically manage signing**, choose your **Personal Team (Free Apple ID)**, and change **Bundle Identifier** to something unique (e.g. `com.yourname.unslothmobile`).
4. Connect your iPhone via USB (or Wi-Fi), select it as the run destination, and press **Run (`⌘R`)**.
5. On your iPhone, go to **Settings → General → VPN & Device Management** and tap **Trust** on your Apple ID developer profile.

### Option B: Auto-Refreshing Sideload via SideStore / AltStore (No 7-Day Cable Hassle)
1. In Xcode: **Product → Archive** (or build for Any iOS Device and grab `UnslothMobile.app` inside `Payload/UnslothMobile.app`, then zip and rename to `UnslothMobile.ipa`).
2. Import `UnslothMobile.ipa` into **SideStore** or **AltStore** on your iPhone to automatically refresh the 7-day free signing certificate in the background over Wi-Fi.

*(Optional: If you prefer regenerating the Xcode project with [XcodeGen](https://github.com/yonaskolb/XcodeGen), run `cd UnslothMobile && xcodegen generate` using `project.yml`.)*
