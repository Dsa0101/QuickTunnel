# Quick Tunnel for Droppy

Instant, PIN-protected local file sharing, media streaming, and live web preview right from your MacBook's notch. Built natively in Swift & SwiftUI for **Droppy**.

## ✨ Features

* **Dual Mode (`File` & `Web`):**
  * **File Mode:** Drop any file or folder (automatically zipped on the fly) for direct downloads on any device on your local network.
  * **Web Mode:** Drop a standalone `.html` file, a full multi-file project folder, or a `.zip` archive—Quick Tunnel extracts and serves your project live with full `CSS`, `JS`, and asset support.
* **Smart Media Preview & Streaming:** Videos (`.mp4`, `.mov`), audio (`.mp3`, `.m4a`), PDFs, and images render in a native Liquid Glass web viewer with HTTP `Range` (`206 Partial Content`) support for instant seeking.
* **Bidirectional Drop-Back:** Connected devices can upload photos, videos, or documents straight back to `~/Downloads/Quick Tunnel` on your Mac.
* **PIN Security & Session Management:**
  * 4-digit PIN approval directly from the notch (compact Live Activity or expanded view) or native macOS notification actions (`Approve` / `Deny`).
  * Live connection counter with per-device session inspection and instant revocation.
* **Adaptive Liquid Glass UI:** Matches Droppy's native typography and notch geometry, including a compact Split-View mode when sharing the notch with Music, Weather, or Lyrics.

## 🚀 Installation

1. Download the latest signed `QuickTunnel.droplet` from the [Releases](../../releases) page.
2. Double-click the `.droplet` file (or drag it into **Droppy**) to install.

## 🛠 Building from Source

```bash
./build-droplet.sh
./validate-droplet.sh
