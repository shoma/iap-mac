# IAP Desktop for macOS (`iap-mac`)

A lightweight, native macOS desktop and menu bar application for managing [Google Cloud Identity-Aware Proxy (IAP) TCP forwarding](https://cloud.google.com/iap/docs/tcp-forwarding-overview) tunnels, inspired by [GoogleCloudPlatform/iap-desktop](https://github.com/GoogleCloudPlatform/iap-desktop).

## Features

1. **IAP Tunnel Connections**: Starts and stops `gcloud compute start-iap-tunnel` TCP forwarding sessions to Compute Engine VM instances, capturing the bound local port (including automatic port assignment via port `0`) and live tunnel console logs.
2. **Saved Connection Profiles**: Persists connection profiles (Display Name, Project ID, Zone, Instance Name, Remote Port, Local Host/Port) locally in `~/Library/Application Support/IAPMac/connections.json`.
3. **Menu Bar Status & Controls**: Displays live tunnel status and active tunnel count in the macOS menu bar (`MenuBarExtra`), allowing you to connect, disconnect, copy local `localhost:<port>` endpoints, or reopen the main window even after closing it.

## Prerequisites

- **macOS 14 (Sonoma)** or later
- **Swift 5.10+** (Xcode or Command Line Tools)
- **Google Cloud SDK (`gcloud`)** installed and authenticated (`gcloud auth login`)

## Build & Run

### Run directly via Swift Package Manager

```bash
make run
# or: swift run IAPMac
```

### Build a standalone macOS `.app` bundle

```bash
make app
open dist/IAPMac.app
```

### Run Unit Tests

```bash
make test
# or: swift run IAPMacTestsRunner
```
