import Foundation

public enum ApprovalPortalHTML {
    private static var sharedCSS: String {
        """
        :root { color-scheme: dark; }
        * { box-sizing: border-box; margin: 0; padding: 0; }
        body {
          min-height: 100vh;
          display: flex;
          align-items: center;
          justify-content: center;
          padding: 24px;
          background:
            radial-gradient(circle at 50% 0%, rgba(255, 255, 255, 0.05), transparent 60%),
            #09090B;
          color: #F5F5F7;
          font-family: -apple-system, BlinkMacSystemFont, "SF Pro Display", "SF Pro Text", sans-serif;
          letter-spacing: -0.02em;
          font-variant-numeric: tabular-nums;
          -webkit-font-smoothing: antialiased;
          -moz-osx-font-smoothing: grayscale;
        }
        .card {
          width: 100%;
          max-width: 400px;
          padding: 24px;
          border-radius: 22px;
          background: rgba(28, 28, 30, 0.72);
          backdrop-filter: blur(28px) saturate(180%);
          -webkit-backdrop-filter: blur(28px) saturate(180%);
          border: 1px solid rgba(255, 255, 255, 0.11);
          box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.14), 0 24px 48px rgba(0, 0, 0, 0.55);
        }
        .card.wide {
          max-width: 760px;
        }
        .header {
          display: flex;
          align-items: center;
          justify-content: space-between;
          gap: 10px;
          margin-bottom: 22px;
        }
        .brand {
          display: inline-flex;
          align-items: center;
          gap: 8px;
          font-size: 14px;
          font-weight: 600;
          color: #FFFFFF;
        }
        .led {
          width: 8px;
          height: 8px;
          border-radius: 50%;
          flex-shrink: 0;
        }
        .led.active {
          background: #30D158;
          box-shadow: 0 0 8px rgba(48, 209, 88, 0.55);
        }
        .led.waiting {
          background: #FF9F0A;
          box-shadow: 0 0 8px rgba(255, 159, 10, 0.55);
          animation: breathe 1.6s ease-in-out infinite;
        }
        .led.denied {
          background: #FF453A;
          box-shadow: 0 0 8px rgba(255, 69, 58, 0.55);
        }
        .header-status {
          font-size: 12px;
          font-weight: 500;
          color: #8E8E93;
        }
        .header-status.waiting { color: #FF9F0A; }
        .header-status.active { color: #30D158; }
        .header-status.denied { color: #FF453A; }
        .file-block {
          display: flex;
          align-items: center;
          gap: 12px;
          padding: 14px;
          border-radius: 14px;
          background: rgba(255, 255, 255, 0.04);
          border: 1px solid rgba(255, 255, 255, 0.08);
          margin-bottom: 18px;
        }
        .file-icon {
          width: 38px;
          height: 38px;
          border-radius: 10px;
          display: flex;
          align-items: center;
          justify-content: center;
          background: rgba(255, 255, 255, 0.07);
          border: 1px solid rgba(255, 255, 255, 0.09);
          color: #F5F5F7;
          flex-shrink: 0;
        }
        .file-meta {
          min-width: 0;
          flex: 1;
        }
        .file-name {
          font-size: 15px;
          font-weight: 600;
          color: #FFFFFF;
          line-height: 1.25;
          overflow: hidden;
          text-overflow: ellipsis;
          white-space: nowrap;
        }
        .file-sub {
          margin-top: 3px;
          font-size: 12.5px;
          font-weight: 500;
          color: #8E8E93;
          letter-spacing: -0.01em;
        }
        .pin-grid {
          display: flex;
          align-items: center;
          justify-content: center;
          gap: 10px;
          margin: 10px 0 22px;
        }
        .pin-cell {
          width: 52px;
          height: 60px;
          border-radius: 14px;
          background: rgba(255, 255, 255, 0.04);
          border: 1px solid rgba(255, 255, 255, 0.12);
          box-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.08);
          display: flex;
          align-items: center;
          justify-content: center;
          font-size: 26px;
          font-weight: 600;
          color: #FFFFFF;
          font-variant-numeric: tabular-nums;
        }
        .progress-track {
          height: 2px;
          width: 100%;
          border-radius: 999px;
          background: rgba(255, 255, 255, 0.08);
          overflow: hidden;
          margin-bottom: 12px;
        }
        .progress-bar {
          height: 100%;
          width: 36%;
          border-radius: 999px;
          background: rgba(255, 255, 255, 0.65);
          animation: slide 1.5s ease-in-out infinite;
        }
        .progress-bar.approved {
          width: 100%;
          background: #30D158;
          animation: none;
        }
        .progress-bar.denied {
          width: 100%;
          background: #FF453A;
          animation: none;
        }
        .caption {
          text-align: center;
          font-size: 12.5px;
          font-weight: 500;
          color: #8E8E93;
        }
        .caption.approved { color: #30D158; }
        .caption.denied { color: #FF453A; }
        .item-list {
          margin-bottom: 16px;
          border-radius: 14px;
          background: rgba(255, 255, 255, 0.03);
          border: 1px solid rgba(255, 255, 255, 0.08);
          overflow: hidden;
          max-height: 200px;
          overflow-y: auto;
        }
        .item-row {
          display: flex;
          align-items: center;
          justify-content: space-between;
          gap: 10px;
          padding: 9px 14px;
          font-size: 12.5px;
        }
        .item-row:not(:last-child) {
          border-bottom: 0.5px solid rgba(255, 255, 255, 0.08);
        }
        .item-title {
          color: #F5F5F7;
          font-weight: 500;
          overflow: hidden;
          text-overflow: ellipsis;
          white-space: nowrap;
        }
        .item-size {
          color: #8E8E93;
          font-size: 12px;
          flex-shrink: 0;
        }
        .primary-btn {
          display: flex;
          align-items: center;
          justify-content: center;
          gap: 8px;
          width: 100%;
          height: 46px;
          border-radius: 13px;
          background: #FFFFFF;
          color: #000000;
          font-size: 15px;
          font-weight: 600;
          text-decoration: none;
          transition: transform 0.14s cubic-bezier(0.22, 1, 0.36, 1), opacity 0.14s ease;
          -webkit-tap-highlight-color: transparent;
        }
        .primary-btn:hover {
          opacity: 0.92;
        }
        .primary-btn:active {
          transform: scale(0.98);
        }
        .media-stage {
          margin-bottom: 16px;
          border-radius: 14px;
          overflow: hidden;
          background: #000000;
          border: 1px solid rgba(255, 255, 255, 0.09);
          display: flex;
          align-items: center;
          justify-content: center;
        }
        .media-stage video {
          width: 100%;
          max-height: 62vh;
          display: block;
          background: #000000;
        }
        .media-stage audio {
          width: 100%;
          margin: 18px;
        }
        .media-stage img {
          max-width: 100%;
          max-height: 64vh;
          object-fit: contain;
          display: block;
        }
        .media-stage iframe {
          width: 100%;
          height: 64vh;
          border: none;
          background: #111113;
          display: block;
        }
        .upload-block {
          margin-top: 14px;
        }
        .upload-zone {
          border: 1px dashed rgba(255, 255, 255, 0.16);
          border-radius: 14px;
          padding: 14px;
          text-align: center;
          cursor: pointer;
          background: rgba(255, 255, 255, 0.02);
          transition: border-color 0.16s ease, background 0.16s ease, transform 0.14s ease;
          -webkit-tap-highlight-color: transparent;
        }
        .upload-zone:hover {
          border-color: rgba(255, 255, 255, 0.28);
          background: rgba(255, 255, 255, 0.04);
        }
        .upload-zone:active {
          transform: scale(0.99);
        }
        .upload-zone.dragover {
          border-color: rgba(255, 255, 255, 0.55);
          background: rgba(255, 255, 255, 0.07);
        }
        .upload-head {
          display: inline-flex;
          align-items: center;
          gap: 6px;
          font-size: 13.5px;
          font-weight: 600;
          color: #F5F5F7;
        }
        .upload-sub {
          margin-top: 3px;
          font-size: 12px;
          color: #8E8E93;
        }
        .upload-progress-wrap {
          display: none;
          margin-top: 12px;
        }
        .upload-progress-wrap.visible {
          display: block;
        }
        .upload-bar-track {
          height: 3px;
          width: 100%;
          border-radius: 999px;
          background: rgba(255, 255, 255, 0.10);
          overflow: hidden;
          margin-bottom: 6px;
        }
        .upload-bar-fill {
          height: 100%;
          width: 0%;
          border-radius: 999px;
          background: #FFFFFF;
          transition: width 0.12s linear, background 0.2s ease;
        }
        .upload-bar-fill.done { background: #30D158; }
        .upload-bar-fill.error { background: #FF453A; }
        .upload-status {
          font-size: 12px;
          color: #8E8E93;
        }
        @keyframes breathe {
          0%, 100% { opacity: 0.7; }
          50% { opacity: 1.0; }
        }
        @keyframes slide {
          0% { transform: translateX(-110%); }
          100% { transform: translateX(300%); }
        }
        """
    }

    private static var fileIconSVG: String {
        """
        <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"/><polyline points="14 2 14 8 20 8"/></svg>
        """
    }

    private static var folderIconSVG: String {
        """
        <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M22 19a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h5l2 3h9a2 2 0 0 1 2 2z"/></svg>
        """
    }

    private static var downloadIconSVG: String {
        """
        <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><polyline points="7 10 12 15 17 10"/><line x1="12" y1="15" x2="12" y2="3"/></svg>
        """
    }

    private static var uploadIconSVG: String {
        """
        <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><polyline points="17 8 12 3 7 8"/><line x1="12" y1="3" x2="12" y2="15"/></svg>
        """
    }

    public static func renderWaitingPage(
        token: String,
        code: String,
        fileName: String,
        formattedSize: String,
        mode: TunnelMode
    ) -> String {
        let safeName = escapeHTML(displayName(for: fileName))
        let safeMeta = escapeHTML(fileMetadataLine(fileName: fileName, formattedSize: formattedSize))
        let iconSVG = fileName.hasSuffix("/") ? folderIconSVG : fileIconSVG
        let safeToken = escapeJS(token)

        let digits = Array(code.prefix(4))
        let cellsHTML = (0..<4).map { idx -> String in
            let char = idx < digits.count ? String(digits[idx]) : "•"
            return "<div class=\"pin-cell\">\(escapeHTML(char))</div>"
        }.joined()

        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
        <title>Quick Tunnel — Approval Required</title>
        <style>\(sharedCSS)</style>
        </head>
        <body>
          <main class="card">
            <div class="header">
              <div class="brand">
                <span id="led" class="led waiting"></span>
                <span>Quick Tunnel</span>
              </div>
              <span id="statusBadge" class="header-status waiting">Pending</span>
            </div>

            <div class="file-block">
              <div class="file-icon">\(iconSVG)</div>
              <div class="file-meta">
                <div class="file-name">\(safeName)</div>
                <div class="file-sub">\(safeMeta)</div>
              </div>
            </div>

            <div class="pin-grid" aria-label="Verification PIN">
              \(cellsHTML)
            </div>

            <div class="progress-track">
              <div id="bar" class="progress-bar"></div>
            </div>
            <div id="statusText" class="caption">Approve on your Mac to continue</div>
          </main>
          <script>
            (function() {
              const token = "\(safeToken)";
              const ledEl = document.getElementById("led");
              const badgeEl = document.getElementById("statusBadge");
              const barEl = document.getElementById("bar");
              const textEl = document.getElementById("statusText");
              let finished = false;

              async function poll() {
                if (finished) return;
                try {
                  const res = await fetch("/api/status?token=" + encodeURIComponent(token), { cache: "no-store" });
                  if (!res.ok) return;
                  const data = await res.json();
                  if (data.status === "approved") {
                    finished = true;
                    ledEl.className = "led active";
                    badgeEl.className = "header-status active";
                    badgeEl.textContent = "Approved";
                    barEl.className = "progress-bar approved";
                    textEl.className = "caption approved";
                    textEl.textContent = "Approved — opening...";
                    window.location.replace("/?token=" + encodeURIComponent(token));
                  } else if (data.status === "denied") {
                    finished = true;
                    ledEl.className = "led denied";
                    badgeEl.className = "header-status denied";
                    badgeEl.textContent = "Denied";
                    barEl.className = "progress-bar denied";
                    textEl.className = "caption denied";
                    textEl.textContent = "Access denied on Mac";
                  }
                } catch (_) {}
              }

              setInterval(poll, 1200);
              poll();
            })();
          </script>
        </body>
        </html>
        """
    }

    public static func renderDownloadPage(
        payload: PreparedPayload,
        token: String?
    ) -> String {
        let safeName = escapeHTML(displayName(for: payload.downloadFileName))
        let safeMeta = escapeHTML(fileMetadataLine(fileName: payload.downloadFileName, formattedSize: payload.formattedSize))
        let iconSVG = (payload.isFolderSource || payload.isDirectoryRoot) ? folderIconSVG : fileIconSVG
        let downloadHref: String
        if let token, !token.isEmpty {
            downloadHref = "/download?token=\(escapeHTML(token))"
        } else {
            downloadHref = "/download"
        }

        let itemListHTML: String
        if !payload.manifestItems.isEmpty {
            let rows = payload.manifestItems.map { entry -> String in
                let label = entry.isDirectory ? "\(entry.name)/" : entry.name
                return """
                <div class="item-row">
                  <span class="item-title">\(escapeHTML(label))</span>
                  <span class="item-size">\(escapeHTML(entry.formattedSize))</span>
                </div>
                """
            }.joined(separator: "\n")
            itemListHTML = "<div class=\"item-list\">\(rows)</div>"
        } else {
            itemListHTML = ""
        }

        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
        <title>Quick Tunnel — \(safeName)</title>
        <style>\(sharedCSS)</style>
        </head>
        <body>
          <main class="card">
            <div class="header">
              <div class="brand">
                <span class="led active"></span>
                <span>Quick Tunnel</span>
              </div>
              <span class="header-status active">Connected</span>
            </div>

            <div class="file-block">
              <div class="file-icon">\(iconSVG)</div>
              <div class="file-meta">
                <div class="file-name">\(safeName)</div>
                <div class="file-sub">\(safeMeta)</div>
              </div>
            </div>

            \(itemListHTML)

            <a class="primary-btn" href="\(downloadHref)">
              \(downloadIconSVG)
              <span>Download</span>
            </a>

            \(renderSendToMacWidget(token: token))
          </main>
        </body>
        </html>
        """
    }

    public static func renderMediaPreviewPage(
        payload: PreparedPayload,
        mediaKind: MediaPreviewKind,
        token: String?
    ) -> String {
        let safeName = escapeHTML(displayName(for: payload.downloadFileName))
        let safeMeta = escapeHTML(fileMetadataLine(fileName: payload.downloadFileName, formattedSize: payload.formattedSize))

        let querySuffix: String
        if let token, !token.isEmpty {
            querySuffix = "?token=\(escapeHTML(token))"
        } else {
            querySuffix = ""
        }
        let rawSrc = "/raw\(querySuffix)"
        let downloadHref = "/download\(querySuffix)"

        let mediaElementHTML: String
        let statusLabel: String
        switch mediaKind {
        case .video:
            statusLabel = "Video"
            mediaElementHTML = "<video controls playsinline preload=\"metadata\" src=\"\(rawSrc)\"></video>"
        case .audio:
            statusLabel = "Audio"
            mediaElementHTML = "<audio controls preload=\"metadata\" src=\"\(rawSrc)\"></audio>"
        case .image:
            statusLabel = "Image"
            mediaElementHTML = "<img src=\"\(rawSrc)\" alt=\"\(safeName)\" />"
        case .pdf:
            statusLabel = "PDF"
            mediaElementHTML = "<iframe src=\"\(rawSrc)\" title=\"\(safeName)\"></iframe>"
        }

        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
        <title>Quick Tunnel — \(safeName)</title>
        <style>\(sharedCSS)</style>
        </head>
        <body>
          <main class="card wide">
            <div class="header">
              <div class="brand">
                <span class="led active"></span>
                <span>Quick Tunnel</span>
              </div>
              <span class="header-status">\(statusLabel)</span>
            </div>

            <div class="media-stage">
              \(mediaElementHTML)
            </div>

            <div class="file-block">
              <div class="file-icon">\(fileIconSVG)</div>
              <div class="file-meta">
                <div class="file-name">\(safeName)</div>
                <div class="file-sub">\(safeMeta)</div>
              </div>
            </div>

            <a class="primary-btn" href="\(downloadHref)">
              \(downloadIconSVG)
              <span>Download</span>
            </a>

            \(renderSendToMacWidget(token: token))
          </main>
        </body>
        </html>
        """
    }

    public static func renderDeniedPage(fileName: String) -> String {
        let safeFile = escapeHTML(displayName(for: fileName))
        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
        <title>Quick Tunnel — Access Denied</title>
        <style>\(sharedCSS)</style>
        </head>
        <body>
          <main class="card">
            <div class="header">
              <div class="brand">
                <span class="led denied"></span>
                <span>Quick Tunnel</span>
              </div>
              <span class="header-status denied">Denied</span>
            </div>
            <div class="progress-track">
              <div class="progress-bar denied"></div>
            </div>
            <div class="caption denied">Access denied on Mac</div>
            <div class="caption" style="margin-top:8px;">\(safeFile)</div>
          </main>
        </body>
        </html>
        """
    }

    private static func renderSendToMacWidget(token: String?) -> String {
        let safeToken = escapeJS(token ?? "")
        return """
        <div class="upload-block">
          <div class="upload-zone" id="qtUploadZone">
            <input type="file" id="qtFileInput" multiple style="display:none" />
            <div class="upload-head">
              \(uploadIconSVG)
              <span>Send to Mac</span>
            </div>
            <div class="upload-sub">Drop files here or tap to browse</div>
            <div class="upload-progress-wrap" id="qtProgressWrap">
              <div class="upload-bar-track"><div class="upload-bar-fill" id="qtBarFill"></div></div>
              <div class="upload-status" id="qtUploadStatus">Uploading...</div>
            </div>
          </div>
        </div>
        <script>
          (function() {
            const token = "\(safeToken)";
            const zone = document.getElementById("qtUploadZone");
            const input = document.getElementById("qtFileInput");
            const wrap = document.getElementById("qtProgressWrap");
            const fill = document.getElementById("qtBarFill");
            const statusEl = document.getElementById("qtUploadStatus");
            if (!zone || !input) return;

            zone.addEventListener("click", () => input.click());
            zone.addEventListener("dragover", (e) => { e.preventDefault(); zone.classList.add("dragover"); });
            zone.addEventListener("dragleave", () => zone.classList.remove("dragover"));
            zone.addEventListener("drop", (e) => {
              e.preventDefault();
              zone.classList.remove("dragover");
              if (e.dataTransfer && e.dataTransfer.files.length) uploadFiles(Array.from(e.dataTransfer.files));
            });
            input.addEventListener("change", () => {
              if (input.files && input.files.length) uploadFiles(Array.from(input.files));
              input.value = "";
            });

            async function uploadFiles(files) {
              wrap.classList.add("visible");
              let sentCount = 0;
              let lastName = "";
              for (const file of files) {
                fill.className = "upload-bar-fill";
                fill.style.width = "0%";
                statusEl.textContent = "Uploading " + file.name + "...";
                const result = await uploadSingle(file);
                if (!result.ok) {
                  fill.className = "upload-bar-fill error";
                  statusEl.textContent = result.error || ("Upload failed for " + file.name);
                  return;
                }
                lastName = result.filename || file.name;
                sentCount++;
              }
              fill.className = "upload-bar-fill done";
              fill.style.width = "100%";
              statusEl.textContent = sentCount === 1
                ? ("Sent to Downloads: " + lastName)
                : ("Sent " + sentCount + " files to Downloads!");
            }

            function uploadSingle(file) {
              return new Promise((resolve) => {
                const xhr = new XMLHttpRequest();
                let url = "/upload?filename=" + encodeURIComponent(file.name);
                if (token) url += "&token=" + encodeURIComponent(token);
                xhr.open("POST", url, true);
                xhr.withCredentials = true;
                xhr.setRequestHeader("Content-Type", "application/octet-stream");
                xhr.setRequestHeader("X-File-Name", encodeURIComponent(file.name));
                xhr.upload.onprogress = (e) => {
                  if (e.lengthComputable && e.total > 0) {
                    const pct = Math.round((e.loaded / e.total) * 100);
                    fill.style.width = pct + "%";
                    statusEl.textContent = "Uploading " + file.name + " (" + pct + "%)";
                  }
                };
                xhr.onload = () => {
                  let parsed = null;
                  try { parsed = JSON.parse(xhr.responseText || "{}"); } catch (_) {}
                  if (xhr.status >= 200 && xhr.status < 300 && (!parsed || parsed.ok !== false)) {
                    resolve({ ok: true, filename: parsed && parsed.filename ? parsed.filename : file.name });
                  } else {
                    const errMsg = (parsed && parsed.error) ? parsed.error : ("HTTP " + xhr.status);
                    resolve({ ok: false, error: errMsg });
                  }
                };
                xhr.onerror = () => resolve({ ok: false, error: "Network error" });
                xhr.send(file);
              });
            }
          })();
        </script>
        """
    }

    private static func displayName(for fileName: String) -> String {
        if fileName.hasSuffix("/") {
            let trimmed = String(fileName.dropLast())
            return trimmed.isEmpty ? fileName : trimmed
        }
        return fileName
    }

    private static func fileMetadataLine(fileName: String, formattedSize: String) -> String {
        if fileName.hasSuffix("/") {
            return "Folder · \(formattedSize)"
        }
        let ext = (fileName as NSString).pathExtension.uppercased()
        if !ext.isEmpty {
            return "\(ext) · \(formattedSize)"
        }
        return formattedSize
    }

    private static func escapeHTML(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    private static func escapeJS(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\r", with: "")
    }
}
