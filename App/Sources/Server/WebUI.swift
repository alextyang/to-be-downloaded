// TBD — To Be Downloaded. Copyright (C) 2026 Elior Pommier.
// Licensed under the GNU AGPL v3 or later. See LICENSE and NOTICE.
import Foundation

enum WebUI {
    /// PWA manifest: enables "Add to Home Screen" in full screen.
    static func manifestJSON(appName: String, shortName: String) -> String {
        """
        {
          "name": "\(appName)",
          "short_name": "\(shortName)",
          "start_url": "/",
          "display": "standalone",
          "background_color": "#FFFFFF",
          "theme_color": "#FFFFFF",
          "icons": [
            { "src": "/icon-512.png", "sizes": "512x512", "type": "image/png", "purpose": "any" }
          ]
        }
        """
    }

    /// Single page served over the network. Monochrome progressive-disclosure UI:
    /// idle stays uncluttered, while link-specific controls (SponsorBlock, HDR, fps,
    /// chapters, audio tracks, live options, playlists) appear only when relevant.
    static func indexHTML(appName: String, shortName: String,
                          audioBitrateSelectable: Bool) -> String {
        """
        <!doctype html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
        <meta name="color-scheme" content="light dark">
        <title>\(appName)</title>
        <link rel="manifest" href="/manifest.webmanifest">
        <link rel="icon" type="image/png" sizes="64x64" href="/favicon.png">
        <link rel="apple-touch-icon" href="/icon-512.png">
        <meta name="apple-mobile-web-app-capable" content="yes">
        <meta name="mobile-web-app-capable" content="yes">
        <meta name="apple-mobile-web-app-title" content="\(shortName)">
        <meta name="apple-mobile-web-app-status-bar-style" content="default">
        <meta name="theme-color" content="#FFFFFF" media="(prefers-color-scheme: light)">
        <meta name="theme-color" content="#1E1E1E" media="(prefers-color-scheme: dark)">
        <style>
          :root {
            --window:#FFFFFF; --card:#FFFFFF;
            --fill-1:rgba(120,120,128,.20); --fill-2:rgba(120,120,128,.12);
            --fill-3:rgba(118,118,128,.08); --fill-4:rgba(118,118,128,.05);
            --row-hover:rgba(120,120,128,.18);
            --label:rgba(0,0,0,.85); --label-2:rgba(0,0,0,.50); --label-3:rgba(0,0,0,.26);
            --ink:#0A0A0A; --on-ink:#FFFFFF;
            --separator:rgba(0,0,0,.10); --emphasis:rgba(0,0,0,.34);
            --r-ctrl:6px; --r-field:8px; --r-row:8px; --r-card:10px; --r-pill:999px;
          }
          @media (prefers-color-scheme: dark) {
            :root {
              --window:#1E1E1E; --card:#2A2A2C;
              --fill-1:rgba(120,120,128,.36); --fill-2:rgba(120,120,128,.32);
              --fill-3:rgba(118,118,128,.24); --fill-4:rgba(118,118,128,.18);
              --row-hover:rgba(120,120,128,.34);
              --label:#FFFFFF; --label-2:rgba(255,255,255,.55); --label-3:rgba(255,255,255,.25);
              --ink:#F5F5F5; --on-ink:#0A0A0A;
              --separator:rgba(255,255,255,.12); --emphasis:rgba(255,255,255,.38);
            }
          }
          * { box-sizing:border-box; -webkit-tap-highlight-color:transparent; }
          html { height:100%; }
          body {
            margin:0; min-height:100%; background:var(--window); color:var(--label);
            font-family:-apple-system,BlinkMacSystemFont,"SF Pro Text","Segoe UI",Roboto,sans-serif;
            font-size:15px; line-height:1.45; -webkit-font-smoothing:antialiased;
            letter-spacing:-0.01em;
          }
          .wrap {
            position:relative;
            min-height:100dvh; max-width:580px; margin:0 auto;
            padding:max(24px,env(safe-area-inset-top)) 20px max(28px,env(safe-area-inset-bottom));
            display:flex; flex-direction:column; align-items:center;
          }
          .topbar {
            width:100%; display:flex; justify-content:flex-end; align-items:center;
            margin-bottom:4px;
          }
          .icon-btn {
            width:32px; height:32px; border:0; border-radius:var(--r-pill);
            background:transparent; color:var(--label-2);
            display:grid; place-items:center; cursor:pointer;
            transition:background .12s, color .12s;
          }
          .icon-btn:hover { background:var(--fill-3); color:var(--label); }
          .icon-btn.active { background:var(--ink); color:var(--on-ink); }
          .icon-btn svg { width:16px; height:16px; }

          .view { width:100%; display:flex; flex-direction:column; align-items:center; }
          .view[hidden] { display:none !important; }
          .hero { width:100%; display:flex; flex-direction:column; align-items:center; margin-top:4vh; }

          .logo { width:72px; height:72px; color:var(--label); margin-bottom:28px; }
          .logo svg { width:100%; height:100%; display:block; }

          /* --- URL Capsule --- */
          .field {
            width:100%; max-width:520px; display:flex; align-items:flex-end; gap:8px;
            background:var(--fill-3); border-radius:24px; padding:4px 4px 4px 18px;
            border:1px solid transparent;
          }
          .field.invalid { border-color:var(--emphasis); }
          .field textarea {
            flex:1; min-width:0; border:0; outline:0; background:transparent; resize:none;
            color:var(--label); font:inherit; padding:9px 0; line-height:1.35;
            max-height:110px; overflow-y:auto;
          }
          .field textarea::placeholder { color:var(--label-2); }
          .go {
            flex:0 0 auto; width:40px; height:40px; border:0; border-radius:50%;
            background:var(--fill-1); color:var(--label-2);
            display:grid; place-items:center; cursor:default;
            transition:background .15s, color .15s, transform .1s;
          }
          .go.on { background:var(--ink); color:var(--on-ink); cursor:pointer; }
          .go.on:active { transform:scale(.94); }
          .go svg { width:16px; height:16px; }

          .note {
            display:none; align-items:center; gap:6px; margin-top:10px;
            font-size:12px; color:var(--label-2); text-align:center;
          }
          .note.show { display:flex; }

          /* --- Preview & Contextual Pills --- */
          .preview-card {
            width:100%; max-width:520px; margin-top:12px;
            padding:10px 12px; background:var(--fill-3);
            border-radius:var(--r-card);
            display:flex; flex-direction:column; gap:8px;
          }
          .preview-card[hidden] { display:none; }
          .preview-head { display:flex; align-items:center; gap:10px; }
          .preview-thumb {
            flex:0 0 auto; width:64px; height:36px; border-radius:6px;
            background:var(--fill-2); object-fit:cover; display:block;
          }
          .preview-meta { flex:1; min-width:0; display:flex; flex-direction:column; gap:2px; }
          .preview-title {
            font-size:13px; font-weight:500; color:var(--label);
            display:-webkit-box; -webkit-line-clamp:2; -webkit-box-orient:vertical; overflow:hidden;
          }
          .preview-sub {
            font-size:12px; color:var(--label-2);
            white-space:nowrap; overflow:hidden; text-overflow:ellipsis;
          }
          .ctx-bar {
            display:flex; flex-wrap:wrap; align-items:center; gap:6px;
          }
          .ctx {
            border:1px solid var(--separator); background:transparent;
            color:var(--label-2); font:inherit; font-size:12px; font-weight:500;
            padding:4px 10px; border-radius:var(--r-pill); cursor:pointer;
            transition:background .12s, color .12s, border-color .12s;
            display:inline-flex; align-items:center; gap:5px;
          }
          .ctx:hover { color:var(--label); background:var(--fill-4); }
          .ctx.on { background:var(--ink); color:var(--on-ink); border-color:var(--ink); }
          select.ctx {
            appearance:none; -webkit-appearance:none; padding-right:10px;
          }

          /* --- Format Controls Row --- */
          .controls {
            margin-top:14px; width:100%; max-width:520px;
            display:grid; grid-template-columns:1fr auto 1fr; align-items:center; gap:8px;
          }
          .seg {
            grid-column:2;
            display:inline-flex; padding:2px; border-radius:calc(var(--r-ctrl) + 2px);
            background:var(--fill-3);
          }
          .seg button {
            border:0; background:transparent; color:var(--label-2);
            font:inherit; font-size:13px; font-weight:450;
            height:28px; padding:0 14px; border-radius:var(--r-ctrl); cursor:pointer;
            transition:background .15s, color .15s, box-shadow .15s;
          }
          .seg button.active {
            background:var(--card); color:var(--label);
            box-shadow:0 1px 2px rgba(0,0,0,.12);
          }
          .quality {
            grid-column:3; justify-self:start;
            display:flex; align-items:center; gap:8px; min-width:0;
          }
          select.compact {
            appearance:none; -webkit-appearance:none;
            height:30px; padding:0 24px 0 10px; border-radius:var(--r-ctrl);
            border:1px solid var(--separator); color:var(--label);
            font:inherit; font-size:13px; cursor:pointer; outline:0;
            background:var(--card) url("data:image/svg+xml;utf8,<svg xmlns='http://www.w3.org/2000/svg' width='10' height='6' viewBox='0 0 10 6'><path d='M1 1l4 4 4-4' fill='none' stroke='rgba(128,128,128,.9)' stroke-width='1.5' stroke-linecap='round' stroke-linejoin='round'/></svg>") no-repeat right 8px center;
          }
          .qlabel { font-size:13px; color:var(--label-2); white-space:nowrap; }
          .qlabel[hidden], select.compact[hidden] { display:none; }
          .est {
            font-size:12px; color:var(--label-2); font-variant-numeric:tabular-nums;
            white-space:nowrap;
          }

          /* --- Trim & Chapters Drawer --- */
          .range {
            width:100%; max-width:520px; margin-top:10px; padding:10px 12px;
            background:var(--fill-3); border-radius:var(--r-card);
            display:flex; flex-direction:column; gap:8px;
          }
          .range[hidden] { display:none; }
          .range-row {
            display:flex; align-items:center; gap:6px; justify-content:center;
          }
          .range-row input {
            width:82px; padding:5px 8px; border:1px solid var(--separator);
            border-radius:var(--r-field); background:var(--card); color:var(--label);
            font:inherit; font-size:13px; text-align:center;
            font-variant-numeric:tabular-nums; outline:0;
          }
          .range-row input:focus { border-color:var(--emphasis); }
          .range-row .to { font-size:12px; color:var(--label-2); }
          .chapters-strip {
            display:flex; gap:6px; overflow-x:auto; padding-bottom:2px;
            scrollbar-width:none;
          }
          .chapters-strip::-webkit-scrollbar { display:none; }
          .chapters-strip .ctx { flex:0 0 auto; max-width:200px; white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }
          .range-foot {
            display:flex; justify-content:space-between; align-items:center; gap:8px;
          }

          /* --- Job Capsules --- */
          .list { width:100%; max-width:520px; margin-top:26px; }
          .head { display:flex; align-items:baseline; justify-content:space-between; margin:0 4px 10px; min-height:18px; }
          .head h2 { margin:0; font-size:12px; font-weight:500; color:var(--label-2); }
          .head button {
            border:0; background:transparent; color:var(--label-2);
            font:inherit; font-size:12px; cursor:pointer; padding:4px 8px; border-radius:var(--r-ctrl);
            display:none;
          }
          .head button:hover { background:var(--fill-4); color:var(--label); }

          .cap {
            position:relative; display:flex; align-items:center; gap:12px;
            padding:6px 12px 6px 8px; margin-bottom:8px;
            background:var(--fill-3); border-radius:var(--r-pill); overflow:hidden;
            text-decoration:none; color:inherit;
            transition:background .12s;
          }
          a.cap:hover { background:var(--row-hover); }
          .cap .fill {
            position:absolute; inset:0 auto 0 0; width:0;
            background:var(--fill-3); pointer-events:none;
            transition:width .25s ease;
          }
          .cap > * { position:relative; }
          .av {
            flex:0 0 auto; width:36px; height:36px; border-radius:50%;
            background:var(--fill-2); object-fit:cover; display:block;
          }
          .cap-text {
            flex:1; min-width:0; display:flex; flex-direction:column; gap:1px;
          }
          .t {
            font-size:14px; font-weight:500;
            white-space:nowrap; overflow:hidden; text-overflow:ellipsis;
          }
          .subline {
            font-size:11px; color:var(--label-2);
            white-space:nowrap; overflow:hidden; text-overflow:ellipsis;
          }
          .t .skeleton { display:inline-block; width:140px; height:10px; border-radius:4px; background:var(--fill-2); }
          .m { flex:0 0 auto; font-size:12px; color:var(--label-2); font-variant-numeric:tabular-nums; }
          .act {
            flex:0 0 auto; width:28px; height:28px; border:0; border-radius:50%;
            background:transparent; color:var(--label-2);
            display:grid; place-items:center; cursor:pointer;
          }
          .act:hover { background:var(--fill-3); color:var(--label); }
          .act:active { opacity:.5; }
          .act svg { width:15px; height:15px; }
          .err { font-size:12px; color:var(--label-2); margin:-2px 4px 10px 60px; word-break:break-word; }

          /* --- Settings View --- */
          .settings-wrap {
            width:100%; max-width:520px; display:flex; flex-direction:column; gap:16px;
            margin-top:8px;
          }
          .settings-head {
            display:flex; align-items:center; justify-content:space-between;
          }
          .settings-head h2 { margin:0; font-size:16px; font-weight:600; }
          .scard {
            background:var(--fill-3); border-radius:var(--r-card); overflow:hidden;
          }
          .stitle {
            font-size:12px; font-weight:500; color:var(--label-2);
            margin:0 4px 6px;
          }
          .srow {
            display:flex; align-items:center; justify-content:space-between; gap:12px;
            padding:10px 14px; border-top:1px solid var(--separator);
          }
          .srow:first-child { border-top:0; }
          .srow-col {
            display:flex; flex-direction:column; gap:8px;
            padding:10px 14px; border-top:1px solid var(--separator);
          }
          .srow-col:first-child { border-top:0; }
          .srow-info { display:flex; flex-direction:column; gap:2px; min-width:0; }
          .srow-name { font-size:13px; font-weight:500; }
          .srow-desc { font-size:11px; color:var(--label-2); }
          .srow select, .srow input[type=text], .srow-col input[type=text], .srow-col textarea {
            font:inherit; font-size:13px; color:var(--label); background:var(--card);
            border:1px solid var(--separator); border-radius:var(--r-ctrl); padding:4px 8px;
            outline:0;
          }
          .srow-col textarea {
            width:100%; min-height:84px; font-family:ui-monospace,SFMono-Regular,Menlo,monospace; font-size:11px; resize:vertical;
          }
          .sbtn {
            border:1px solid var(--separator); background:var(--card); color:var(--label);
            font:inherit; font-size:12px; font-weight:500; padding:5px 10px;
            border-radius:var(--r-ctrl); cursor:pointer;
          }
          .sbtn.primary { background:var(--ink); color:var(--on-ink); border-color:var(--ink); }
          .sbtn:disabled { opacity:.45; cursor:default; }
          .switch {
            position:relative; width:34px; height:20px; appearance:none; -webkit-appearance:none;
            background:var(--fill-1); border-radius:999px; cursor:pointer; outline:0; transition:background .15s;
            flex:0 0 auto;
          }
          .switch:checked { background:var(--ink); }
          .switch::after {
            content:""; position:absolute; top:2px; left:2px; width:16px; height:16px;
            border-radius:50%; background:var(--card); transition:transform .15s;
          }
          .switch:checked::after { transform:translateX(14px); }
          .switch:disabled { opacity:.4; cursor:default; }

          /* --- Playlist / Batch Modal --- */
          .modal-backdrop {
            position:fixed; inset:0; background:rgba(0,0,0,.35);
            display:flex; align-items:center; justify-content:center; padding:16px; z-index:40;
          }
          .modal-backdrop[hidden] { display:none; }
          .modal {
            width:100%; max-width:500px; max-height:82vh; background:var(--card);
            border-radius:var(--r-card); border:1px solid var(--separator);
            display:flex; flex-direction:column; overflow:hidden;
            box-shadow:0 16px 40px rgba(0,0,0,.22);
          }
          .modal-head {
            padding:14px 16px; border-bottom:1px solid var(--separator);
            display:flex; flex-direction:column; gap:8px;
          }
          .modal-head h3 { margin:0; font-size:15px; font-weight:600; }
          .modal-filter {
            width:100%; padding:6px 10px; border:1px solid var(--separator);
            border-radius:var(--r-field); background:var(--window); color:var(--label);
            font:inherit; font-size:13px; outline:0;
          }
          .modal-body { flex:1; overflow-y:auto; }
          .pl-row {
            display:flex; align-items:center; gap:10px; padding:8px 16px;
            border-bottom:1px solid var(--separator); cursor:pointer;
          }
          .pl-row:hover { background:var(--fill-4); }
          .pl-row input[type=checkbox] { accent-color:var(--ink); }
          .pl-row img { width:48px; height:27px; border-radius:4px; object-fit:cover; background:var(--fill-2); flex:0 0 auto; }
          .pl-title { flex:1; min-width:0; font-size:13px; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
          .pl-dur { font-size:11px; color:var(--label-2); font-variant-numeric:tabular-nums; }
          .pl-badge {
            font-size:10px; padding:2px 6px; border-radius:var(--r-pill);
            background:var(--fill-3); color:var(--label-2);
          }
          .modal-foot {
            padding:10px 14px; border-top:1px solid var(--separator);
            display:flex; flex-wrap:wrap; align-items:center; gap:6px; justify-content:space-between;
          }
          .modal-actions { display:flex; align-items:center; gap:6px; flex-wrap:wrap; }

          .legal {
            margin-top:auto; padding-top:24px; border-top:1px solid var(--separator);
            width:100%; max-width:520px;
            font-size:11px; line-height:1.5; color:var(--label-3); text-align:center;
          }
          .legal a { color:var(--label-2); text-decoration:none; }
          .legal a:hover { text-decoration:underline; }
        </style>
        </head>
        <body>
        <div class="wrap">
          <div class="topbar">
            <button class="icon-btn" id="settingsBtn" aria-label="Settings" title="Settings"></button>
          </div>

          <!-- MAIN DOWNLOAD VIEW -->
          <div class="view" id="mainView">
            <div class="hero">
              <div class="logo">
                <svg viewBox="\(MascotImage.iconSvgViewBox)" role="img" aria-label="\(appName)">
                  <path fill-rule="nonzero" d="\(MascotImage.iconSvgPathData())"/>
                </svg>
              </div>

              <div class="field" id="field">
                <textarea id="url" rows="1" placeholder="Paste a link…"
                          autocomplete="off" autocapitalize="off" spellcheck="false" inputmode="url"></textarea>
                <button class="go" id="go" aria-label="Download">
                  <svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="2"
                       stroke-linecap="round" stroke-linejoin="round">
                    <path d="M8 2.5v10M3.5 8.5 8 13l4.5-4.5"/>
                  </svg>
                </button>
              </div>
              <div class="note" id="note">Enter a valid URL, multi-line list, or ytsearch: query.</div>

              <!-- Contextual preview + per-link toggles (hidden until URL entered) -->
              <div class="preview-card" id="previewCard" hidden>
                <div class="preview-head">
                  <img class="preview-thumb" id="pvThumb" alt="" hidden>
                  <div class="preview-meta">
                    <div class="preview-title" id="pvTitle"></div>
                    <div class="preview-sub" id="pvSub">Checking link…</div>
                  </div>
                </div>
                <div class="ctx-bar" id="ctxBar"></div>
              </div>

              <div class="controls">
                <span></span>
                <div class="seg" id="kind">
                  <button data-kind="video">Video</button>
                  <button data-kind="audio">Audio</button>
                </div>
                <span class="quality">
                  <select class="compact" id="quality" aria-label="Quality"></select>
                  <span class="qlabel" id="qlabel" hidden></span>
                  <span class="est" id="estimate"></span>
                </span>
              </div>

              <div class="range" id="range" hidden>
                <div id="rangeRows"></div>
                <div class="chapters-strip" id="chaptersStrip" hidden></div>
                <div class="range-foot">
                  <button class="ctx" id="addPartBtn" type="button">+ Add part</button>
                  <span class="qlabel">Times like 1:30 or 90</span>
                </div>
                <div class="note" id="rangeNote"></div>
              </div>
            </div>

            <div class="list">
              <div class="head">
                <h2 id="headTitle"></h2>
                <button id="clear">Clear</button>
              </div>
              <div id="jobs"></div>
            </div>
          </div>

          <!-- SETTINGS VIEW -->
          <div class="view" id="settingsView" hidden>
            <div class="settings-wrap">
              <div class="settings-head">
                <h2>Settings</h2>
                <button class="sbtn" id="settingsDone">Done</button>
              </div>
              <div id="settingsBody"></div>
            </div>
          </div>

          <!-- PLAYLIST / BATCH MODAL -->
          <div class="modal-backdrop" id="playlistModal" hidden>
            <div class="modal" role="dialog" aria-modal="true" aria-label="Playlist selection">
              <div class="modal-head">
                <h3 id="plTitle">Playlist</h3>
                <input class="modal-filter" id="plFilter" type="text" placeholder="Filter by title or numbers (e.g. 1-10)…">
              </div>
              <div class="modal-body" id="plList"></div>
              <div class="modal-foot">
                <div class="modal-actions">
                  <button class="sbtn" id="plToggleAll" type="button">Deselect All</button>
                  <button class="sbtn" id="plSkipDup" type="button" hidden></button>
                  <button class="sbtn" id="plOnlyThis" type="button" hidden>This Video Only</button>
                </div>
                <div class="modal-actions">
                  <button class="sbtn" id="plCancel" type="button">Cancel</button>
                  <button class="sbtn primary" id="plDownload" type="button">Download</button>
                </div>
              </div>
            </div>
          </div>

          <footer class="legal">
            \(appName) is free software under the
            <a href="\(AppConfig.Credits.license.absoluteString)" target="_blank" rel="noopener">AGPL-3.0</a>.
            <a href="\(AppConfig.Credits.source.absoluteString)" target="_blank" rel="noopener">Get the source</a>.
          </footer>
        </div>

        <script>
          const VQ = [["1080","1080p"],["720","720p"],["480","480p"],["360","360p"],["1440","2K (1440p)"],["2160","4K (2160p)"],["max","Best"]];
          const AQ_MP3 = [["320","320 kbps"],["192","192 kbps"],["128","128 kbps"]];
          const YOUTUBE_HOSTS = ["youtube.com","www.youtube.com","m.youtube.com","music.youtube.com","youtu.be","www.youtu.be"];
          const SUB_LANGS = [["original","Original language"],["system","System language"],["en","English"],["fr","French"],["es","Spanish"],["de","German"],["it","Italian"],["pt","Portuguese"],["ja","Japanese"],["ko","Korean"],["zh","Chinese"],["custom","Custom code…"]];

          const ICON = {
            gear:   '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 1 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/></svg>',
            cancel: '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"><path d="M4.5 4.5l7 7M11.5 4.5l-7 7"/></svg>',
            pause:  '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"><path d="M5.5 3.5v9M10.5 3.5v9"/></svg>',
            play:   '<svg viewBox="0 0 16 16" fill="currentColor"><path d="M5 3.5v9l7.5-4.5z"/></svg>',
            get:    '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M8 2.5v8M4.5 7 8 10.5 11.5 7M3 13h10"/></svg>',
            retry:  '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M13 8a5 5 0 1 1-1.6-3.7M13 2.5V6h-3.5"/></svg>'
          };

          const settingsBtn = document.getElementById("settingsBtn");
          settingsBtn.innerHTML = ICON.gear;

          let kind = localStorage.getItem("kind") || "video";
          const savedQ = { video: localStorage.getItem("vq"), audio: localStorage.getItem("aq") };
          let serverSettings = {
            audioFormat: \(audioBitrateSelectable ? #""mp3""# : #""m4a""#),
            videoContainer: "mp4",
            videoCodecPolicy: "compatible",
            defaultAudioBitrate: 192
          };

          const q = document.getElementById("quality");
          const qlabel = document.getElementById("qlabel");
          const estimateEl = document.getElementById("estimate");
          const go = document.getElementById("go");
          const urlEl = document.getElementById("url");
          const field = document.getElementById("field");
          const note = document.getElementById("note");
          const previewCard = document.getElementById("previewCard");
          const pvThumb = document.getElementById("pvThumb");
          const pvTitle = document.getElementById("pvTitle");
          const pvSub = document.getElementById("pvSub");
          const ctxBar = document.getElementById("ctxBar");
          const rangeRow = document.getElementById("range");
          const rangeRowsEl = document.getElementById("rangeRows");
          const chaptersStrip = document.getElementById("chaptersStrip");
          const addPartBtn = document.getElementById("addPartBtn");
          const rangeNote = document.getElementById("rangeNote");

          let lastURL = "";
          let inspectTimer = null;
          let currentMeta = null;
          let trimOpen = false;
          let trimRanges = [{ start: "", end: "" }];
          let activeRangeIndex = 0;

          let ctx = {
            sponsorBlock: false,
            hdr: false,
            highFPS: true,
            splitChapters: false,
            audioLanguage: "",
            liveFromStart: false,
            waitForVideo: false
          };

          function resetContextState() {
            ctx = {
              sponsorBlock: false,
              hdr: false,
              highFPS: true,
              splitChapters: false,
              audioLanguage: "",
              liveFromStart: false,
              waitForVideo: false
            };
          }

          const esc = s => (s||"").replace(/[&<>"]/g, c => ({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;"}[c]));

          function extractInputs(v) {
            return String(v || "").split(/\\r?\\n/).map(s => s.trim()).filter(Boolean);
          }

          function isSingleInput(s) {
            const lower = s.toLowerCase();
            if (lower.startsWith("ytsearch")) {
              const colon = s.indexOf(":");
              if (colon === -1) return false;
              const prefix = lower.slice(0, colon);
              const okPrefix = prefix === "ytsearch" || prefix === "ytsearchdate" || /^ytsearch\\d+$/.test(prefix);
              return okPrefix && s.slice(colon + 1).trim().length > 0;
            }
            try {
              const u = new URL(s);
              return (u.protocol === "http:" || u.protocol === "https:") && !!u.host;
            } catch { return false; }
          }

          function isValidInput(v) {
            const items = extractInputs(v);
            return items.length > 0 && items.every(isSingleInput);
          }

          function ytVideoID(s) {
            try {
              const u = new URL(s.trim());
              const h = u.host.toLowerCase();
              if (!YOUTUBE_HOSTS.includes(h)) return null;
              let cand = null;
              if (h.endsWith("youtu.be")) cand = u.pathname.slice(1).split("/")[0];
              else if (u.searchParams.get("v")) cand = u.searchParams.get("v");
              else {
                const parts = u.pathname.split("/").filter(Boolean);
                if (parts.length >= 2 && ["shorts","embed","live","v"].includes(parts[0])) cand = parts[1];
              }
              return cand && /^[A-Za-z0-9_-]{11}$/.test(cand) ? cand : null;
            } catch { return null; }
          }

          function parseTime(input) {
            const s = String(input || "").trim().toLowerCase();
            if (!s) return null;
            if (s.indexOf(":") !== -1) {
              const parts = s.split(":");
              if (parts.length < 2 || parts.length > 3) return null;
              if (!parts.every(p => /^[0-9]+([.][0-9]+)?$/.test(p))) return null;
              const nums = parts.map(Number);
              if (nums.slice(1).some(n => n >= 60)) return null;
              return nums.reduce((acc, n) => acc * 60 + n, 0);
            }
            if (/^[0-9]+([.][0-9]+)?$/.test(s)) return Number(s);
            const unit = s.match(/^(?:([0-9]+)h)?(?:([0-9]+)m)?(?:([0-9]+(?:[.][0-9]+)?)s?)?$/);
            if (unit && (unit[1] || unit[2] || unit[3])) {
              return (+unit[1] || 0) * 3600 + (+unit[2] || 0) * 60 + (+unit[3] || 0);
            }
            return null;
          }

          function formatTime(sec) {
            if (sec == null || !isFinite(sec)) return "";
            const total = Math.floor(sec);
            const h = Math.floor(total / 3600);
            const m = Math.floor((total % 3600) / 60);
            const r = total % 60;
            const pad = n => String(n).padStart(2, "0");
            return h ? `${h}:${pad(m)}:${pad(r)}` : `${m}:${pad(r)}`;
          }

          function timeFromURL(v) {
            try {
              const u = new URL(v.trim());
              const raw = u.searchParams.get("t") || u.searchParams.get("start")
                || new URLSearchParams(u.hash.slice(1)).get("t");
              return parseTime(raw);
            } catch { return null; }
          }

          function human(n) {
            if (n == null || !isFinite(n)) return "";
            const u = ["B","KB","MB","GB"]; let i = 0;
            while (n >= 1024 && i < u.length - 1) { n /= 1024; i++; }
            return n.toFixed(i ? 1 : 0) + " " + u[i];
          }
          function eta(s) {
            if (s == null || s <= 0) return "";
            const m = Math.floor(s / 60), r = Math.floor(s % 60);
            return m ? `${m} min left` : `${r} s left`;
          }

          function fillQuality() {
            let opts = [];
            if (kind === "video") {
              opts = VQ;
            } else {
              const af = serverSettings.audioFormat || "m4a";
              if (af === "mp3") opts = AQ_MP3;
              else if (af === "m4a" || af === "opus") opts = [["", "Original quality"]];
              else opts = [["", af.toUpperCase()]];
            }
            const single = opts.length < 2;
            q.hidden = single;
            qlabel.hidden = !single;
            if (single) { qlabel.textContent = opts[0][1]; }
            else {
              q.innerHTML = opts.map(o => `<option value="${o[0]}">${o[1]}</option>`).join("");
              const want = kind === "video"
                ? (savedQ.video || String(serverSettings.defaultVideoQuality || "1080"))
                : (savedQ.audio || String(serverSettings.defaultAudioBitrate || "192"));
              if (want && opts.some(o => o[0] === want)) q.value = want;
            }
            updateEstimate();
          }

          function syncKind() {
            document.querySelectorAll("#kind button").forEach(b =>
              b.classList.toggle("active", b.dataset.kind === kind));
          }
          syncKind(); fillQuality();

          q.onchange = () => {
            localStorage.setItem(kind === "video" ? "vq" : "aq", q.value);
            updateEstimate();
          };
          document.querySelectorAll("#kind button").forEach(b => b.onclick = () => {
            kind = b.dataset.kind;
            localStorage.setItem("kind", kind);
            syncKind(); fillQuality(); renderContextBar(); renderPreviewMeta();
          });

          function updateEstimate() {
            if (!currentMeta) { estimateEl.textContent = ""; return; }
            let bytes = null;
            if (kind === "video") {
              const vb = currentMeta.videoBytes;
              if (vb) {
                const key = q.value === "max" ? "0" : q.value;
                bytes = vb[key] ?? vb["0"] ?? null;
              }
              if (trimOpen && currentMeta.duration) {
                const sumSec = parsedValidRanges().reduce((acc, r) => acc + (r.end - r.start), 0);
                if (sumSec > 0) {
                  const kbMap = { "360": 1500, "480": 2500, "720": 5000, "1080": 8000, "1440": 14000, "2160": 24000, "max": 24000 };
                  const kbps = kbMap[q.value] || 8000;
                  const aRate = currentMeta.audioBytes ? currentMeta.audioBytes / currentMeta.duration : 16000;
                  bytes = ((kbps * 1000 / 8) + aRate) * sumSec;
                }
              }
            } else {
              const af = serverSettings.audioFormat || "m4a";
              const dur = currentMeta.duration;
              if (af === "mp3" && dur) bytes = dur * (Number(q.value || 192) * 1000 / 8);
              else if (af === "wav" && dur) bytes = dur * 1536000 / 8;
              else if (af === "flac" && dur) bytes = dur * 1536000 / 8 * 0.6;
              else bytes = currentMeta.audioBytes;
              if (trimOpen && bytes && dur) {
                const sumSec = parsedValidRanges().reduce((acc, r) => acc + (r.end - r.start), 0);
                if (sumSec > 0) bytes = bytes * Math.min(1, sumSec / dur);
              }
            }
            estimateEl.textContent = bytes && bytes > 0 ? "≈ " + human(bytes) : "";
          }

          function renderRangeRows() {
            rangeRowsEl.innerHTML = trimRanges.map((r, i) => `
              <div class="range-row">
                <input class="r-start" data-i="${i}" value="${esc(r.start)}" placeholder="0:00" aria-label="Start">
                <span class="to">to</span>
                <input class="r-end" data-i="${i}" value="${esc(r.end)}" placeholder="${currentMeta && currentMeta.duration ? formatTime(currentMeta.duration) : "1:30"}" aria-label="End">
                ${trimRanges.length > 1 ? `<button class="act" type="button" onclick="removeRange(${i})" aria-label="Remove part">${ICON.cancel}</button>` : ""}
              </div>
            `).join("");
            rangeRowsEl.querySelectorAll("input").forEach(inp => {
              const idx = Number(inp.dataset.i);
              inp.onfocus = () => { activeRangeIndex = idx; };
              inp.oninput = () => {
                if (inp.classList.contains("r-start")) trimRanges[idx].start = inp.value;
                else trimRanges[idx].end = inp.value;
                updateEstimate();
              };
            });
          }
          window.removeRange = i => {
            trimRanges.splice(i, 1);
            if (activeRangeIndex >= trimRanges.length) activeRangeIndex = trimRanges.length - 1;
            renderRangeRows(); updateEstimate();
          };
          addPartBtn.onclick = () => {
            trimRanges.push({ start: "", end: "" });
            activeRangeIndex = trimRanges.length - 1;
            renderRangeRows();
          };

          function parsedValidRanges() {
            const out = [];
            for (const r of trimRanges) {
              if (!r.start.trim() && !r.end.trim()) continue;
              const st = r.start.trim() ? parseTime(r.start) : 0;
              const en = parseTime(r.end);
              if (st !== null && en !== null && en > st) out.push({ start: st, end: en });
            }
            return out;
          }

          function setTrim(open) {
            trimOpen = open;
            rangeRow.hidden = !open;
            if (!open) rangeNote.classList.remove("show");
            else renderRangeRows();
            renderChaptersStrip();
            renderContextBar();
            updateEstimate();
          }

          function renderChaptersStrip() {
            const chs = currentMeta && currentMeta.chapters ? currentMeta.chapters : [];
            if (!trimOpen || chs.length < 2) {
              chaptersStrip.hidden = true;
              chaptersStrip.innerHTML = "";
              return;
            }
            chaptersStrip.hidden = false;
            const splitPill = `<button class="ctx${ctx.splitChapters ? " on" : ""}" type="button" id="splitChBtn">Split all ${chs.length} chapters</button>`;
            const chPills = chs.map((c, idx) =>
              `<button class="ctx" type="button" onclick="pickChapter(${idx})" title="${esc(c.title)}">${esc(c.title)} · ${formatTime(c.start)}–${formatTime(c.end)}</button>`
            ).join("");
            chaptersStrip.innerHTML = splitPill + chPills;
            document.getElementById("splitChBtn").onclick = () => {
              ctx.splitChapters = !ctx.splitChapters;
              renderChaptersStrip();
            };
          }
          window.pickChapter = idx => {
            const ch = currentMeta && currentMeta.chapters && currentMeta.chapters[idx];
            if (!ch) return;
            trimRanges[activeRangeIndex] = { start: formatTime(ch.start), end: formatTime(ch.end) };
            renderRangeRows(); updateEstimate();
          };

          function renderPreviewMeta() {
            if (!currentMeta) return;
            pvTitle.textContent = currentMeta.title || "";
            if (currentMeta.thumbnail) {
              pvThumb.src = currentMeta.thumbnail;
              pvThumb.hidden = false;
            } else {
              pvThumb.hidden = true;
            }
            const parts = [];
            if (currentMeta.channel) parts.push(currentMeta.channel);
            if (currentMeta.duration) parts.push(formatTime(currentMeta.duration));
            else if (currentMeta.isLive) parts.push("Live");
            else if (currentMeta.isUpcoming) parts.push("Upcoming");
            const dup = kind === "video" ? currentMeta.alreadyDownloadedVideo : currentMeta.alreadyDownloadedAudio;
            if (dup) parts.push("Already in library");
            pvSub.textContent = parts.join(" · ") || "Ready";
          }

          function renderContextBar() {
            const inputs = extractInputs(urlEl.value);
            if (inputs.length === 0 || !isValidInput(urlEl.value)) {
              previewCard.hidden = true;
              ctxBar.innerHTML = "";
              return;
            }
            const isMulti = inputs.length > 1;
            const meta = currentMeta;
            const pills = [];

            if (!isMulti && (!meta || (!meta.isLive && !meta.isUpcoming))) {
              const chCount = meta && meta.chapters && meta.chapters.length > 1 ? ` · ${meta.chapters.length} ch` : "";
              pills.push(`<button class="ctx${trimOpen ? " on" : ""}" type="button" id="ctxTrim">Trim${chCount}</button>`);
            }
            if (meta && meta.hasSponsorBlock) {
              const cnt = meta.sponsorSegmentsCount > 0 ? ` · ${meta.sponsorSegmentsCount}` : "";
              pills.push(`<button class="ctx${ctx.sponsorBlock ? " on" : ""}" type="button" id="ctxSB">Skip sponsors${cnt}</button>`);
            }
            if (kind === "video" && meta && meta.hasHDR) {
              pills.push(`<button class="ctx${ctx.hdr ? " on" : ""}" type="button" id="ctxHDR">HDR</button>`);
            }
            if (kind === "video" && meta && meta.hasHighFPS) {
              const fpsText = ctx.highFPS ? `${meta.maxFPS || 60} fps` : "30 fps";
              pills.push(`<button class="ctx${ctx.highFPS ? " on" : ""}" type="button" id="ctxFPS">${fpsText}</button>`);
            }
            if (meta && meta.audioLanguages && meta.audioLanguages.length > 1) {
              const opts = [`<option value="">Audio: Original</option>`]
                .concat(meta.audioLanguages.map(l => `<option value="${esc(l)}">Audio: ${esc(l)}</option>`));
              if (kind === "video" && ["mp4","mkv"].includes(serverSettings.videoContainer || "mp4")) {
                opts.push(`<option value="all">Audio: All tracks</option>`);
              }
              pills.push(`<select class="ctx" id="ctxAudioLang" aria-label="Audio track">${opts.join("")}</select>`);
            }
            if (meta && meta.isLive) {
              pills.push(`<button class="ctx${ctx.liveFromStart ? " on" : ""}" type="button" id="ctxLiveStart">From start</button>`);
            }
            if (meta && meta.isUpcoming) {
              pills.push(`<button class="ctx${ctx.waitForVideo ? " on" : ""}" type="button" id="ctxWait">Wait for premiere</button>`);
            }
            if (meta && meta.isPlaylist && !isMulti) {
              pills.push(`<button class="ctx" type="button" id="ctxPlaylist">Playlist…</button>`);
            }

            ctxBar.innerHTML = pills.join("");
            const bind = (id, fn) => { const el = document.getElementById(id); if (el) el.onclick = fn; };
            bind("ctxTrim", () => setTrim(!trimOpen));
            bind("ctxSB", () => { ctx.sponsorBlock = !ctx.sponsorBlock; renderContextBar(); });
            bind("ctxHDR", () => { ctx.hdr = !ctx.hdr; renderContextBar(); });
            bind("ctxFPS", () => { ctx.highFPS = !ctx.highFPS; renderContextBar(); });
            bind("ctxLiveStart", () => { ctx.liveFromStart = !ctx.liveFromStart; renderContextBar(); });
            bind("ctxWait", () => { ctx.waitForVideo = !ctx.waitForVideo; renderContextBar(); });
            bind("ctxPlaylist", () => openPlaylistModal(urlEl.value.trim()));
            const langSel = document.getElementById("ctxAudioLang");
            if (langSel) {
              langSel.value = ctx.audioLanguage || "";
              langSel.onchange = () => { ctx.audioLanguage = langSel.value; };
            }
          }

          async function inspectInput(raw) {
            try {
              const res = await fetch("/api/metadata?url=" + encodeURIComponent(raw));
              if (!res.ok) return;
              const meta = await res.json();
              if (urlEl.value.trim() !== raw) return;
              currentMeta = meta;
              previewCard.hidden = false;
              renderPreviewMeta();
              renderContextBar();
              renderChaptersStrip();
              updateEstimate();
            } catch(_) {}
          }

          function autoResizeInput() {
            urlEl.style.height = "auto";
            urlEl.style.height = Math.min(urlEl.scrollHeight, 110) + "px";
          }

          function onInput() {
            autoResizeInput();
            const v = urlEl.value.trim();
            const valid = isValidInput(v);
            go.classList.toggle("on", valid);
            field.classList.toggle("invalid", v.length > 0 && !valid);
            note.classList.toggle("show", v.length > 0 && !valid);

            if (v !== lastURL) {
              lastURL = v;
              clearTimeout(inspectTimer);
              currentMeta = null;
              resetContextState();
              setTrim(false);
              trimRanges = [{ start: "", end: "" }];
              activeRangeIndex = 0;

              if (!valid) {
                previewCard.hidden = true;
                estimateEl.textContent = "";
                return;
              }

              const inputs = extractInputs(v);
              const first = inputs[0] || "";
              const vid = inputs.length === 1 ? ytVideoID(first) : null;
              previewCard.hidden = false;
              if (vid) {
                pvThumb.src = `https://i.ytimg.com/vi/${vid}/mqdefault.jpg`;
                pvThumb.hidden = false;
              } else {
                pvThumb.hidden = true;
              }
              pvTitle.textContent = inputs.length > 1 ? `${inputs.length} links` : first;
              pvSub.textContent = inputs.length > 1 ? "Click download to review batch" : "Checking link…";
              renderContextBar();

              const t = inputs.length === 1 ? timeFromURL(first) : null;
              if (t !== null && t > 0) {
                trimRanges = [{ start: formatTime(t), end: "" }];
                setTrim(true);
              }
              inspectTimer = setTimeout(() => inspectInput(v), 250);
            }
          }
          urlEl.addEventListener("input", onInput);
          urlEl.addEventListener("keydown", e => {
            if (e.key === "Enter" && !e.shiftKey) { e.preventDefault(); go.click(); }
          });

          // --- Playlist / Batch Modal ---
          const plModal = document.getElementById("playlistModal");
          const plTitle = document.getElementById("plTitle");
          const plFilter = document.getElementById("plFilter");
          const plList = document.getElementById("plList");
          const plToggleAll = document.getElementById("plToggleAll");
          const plSkipDup = document.getElementById("plSkipDup");
          const plOnlyThis = document.getElementById("plOnlyThis");
          const plDownload = document.getElementById("plDownload");
          const plCancel = document.getElementById("plCancel");

          let plData = null;
          let plSelected = new Set();

          function filteredPlaylistIndices() {
            if (!plData) return [];
            const f = plFilter.value.trim().toLowerCase();
            if (!f) return plData.entries.map((_, i) => i);
            const rangeMatch = f.match(/^[0-9,\\s-]+$/);
            if (rangeMatch && f.includes("-")) {
              const wanted = new Set();
              for (const part of f.split(",")) {
                const p = part.trim();
                const m = p.match(/^(\\d+)-(\\d+)$/);
                if (m) {
                  for (let k = Number(m[1]); k <= Number(m[2]); k++) wanted.add(k - 1);
                } else if (/^\\d+$/.test(p)) wanted.add(Number(p) - 1);
              }
              return plData.entries.map((_, i) => i).filter(i => wanted.has(i));
            }
            return plData.entries.map((e, i) => ({ e, i }))
              .filter(x => x.e.title.toLowerCase().includes(f) || x.e.url.toLowerCase().includes(f))
              .map(x => x.i);
          }

          function renderPlaylistEntries() {
            if (!plData) return;
            const visible = filteredPlaylistIndices();
            plList.innerHTML = visible.map(i => {
              const e = plData.entries[i];
              const checked = plSelected.has(e.url) ? "checked" : "";
              const thumb = e.thumbnail ? `<img src="${esc(e.thumbnail)}" alt="">` : `<img alt="">`;
              const badge = e.alreadyDownloaded ? `<span class="pl-badge">In library</span>` : "";
              const dur = e.duration ? `<span class="pl-dur">${formatTime(e.duration)}</span>` : "";
              return `
                <label class="pl-row">
                  <input type="checkbox" ${checked} onchange="togglePlItem(${i}, this.checked)">
                  ${thumb}
                  <span class="pl-title">${i + 1}. ${esc(e.title)}</span>
                  ${badge}${dur}
                </label>
              `;
            }).join("");
            const count = plSelected.size;
            plDownload.textContent = count === 1 ? "Download 1 Video" : `Download ${count} Videos`;
            plDownload.disabled = count === 0;
            plToggleAll.textContent = count === plData.entries.length ? "Deselect All" : "Select All";
          }
          window.togglePlItem = (idx, on) => {
            const url = plData.entries[idx].url;
            if (on) plSelected.add(url); else plSelected.delete(url);
            renderPlaylistEntries();
          };
          plFilter.oninput = renderPlaylistEntries;
          plToggleAll.onclick = () => {
            if (!plData) return;
            if (plSelected.size === plData.entries.length) plSelected.clear();
            else plSelected = new Set(plData.entries.map(e => e.url));
            renderPlaylistEntries();
          };
          plSkipDup.onclick = () => {
            if (!plData) return;
            for (const e of plData.entries) if (e.alreadyDownloaded) plSelected.delete(e.url);
            renderPlaylistEntries();
          };
          plCancel.onclick = () => { plModal.hidden = true; plData = null; };
          plOnlyThis.onclick = () => {
            const raw = urlEl.value.trim();
            plModal.hidden = true; plData = null;
            submitSingleDownload(raw);
          };
          plDownload.onclick = async () => {
            if (!plData || plSelected.size === 0) return;
            const urls = plData.entries.filter(e => plSelected.has(e.url)).map(e => e.url);
            plModal.hidden = true;
            await fetch("/api/playlist", {
              method: "POST",
              headers: { "Content-Type": "application/json" },
              body: JSON.stringify({
                urls,
                kind,
                quality: q.value,
                sponsorBlock: ctx.sponsorBlock,
                hdr: kind === "video" ? ctx.hdr : false,
                highFPS: (kind === "video" && currentMeta && currentMeta.hasHighFPS) ? ctx.highFPS : null,
                audioLanguage: ctx.audioLanguage || null
              })
            });
            clearComposer();
            refresh();
          };

          async function openPlaylistModal(raw) {
            plTitle.textContent = "Loading…";
            plList.innerHTML = "";
            plFilter.value = "";
            plModal.hidden = false;
            try {
              const res = await fetch("/api/playlist?url=" + encodeURIComponent(raw));
              if (!res.ok) { plModal.hidden = true; await submitSingleDownload(raw); return; }
              plData = await res.json();
              plTitle.textContent = `${plData.title} (${plData.entries.length})`;
              plSelected = new Set(plData.entries.map(e => e.url));
              const dupCount = plData.entries.filter(e => e.alreadyDownloaded).length;
              plSkipDup.hidden = dupCount === 0;
              plSkipDup.textContent = `Skip ${dupCount} in library`;
              plOnlyThis.hidden = !plData.focusedVideoID;
              renderPlaylistEntries();
            } catch {
              plModal.hidden = true;
              await submitSingleDownload(raw);
            }
          }

          function clearComposer() {
            urlEl.value = "";
            lastURL = "";
            currentMeta = null;
            resetContextState();
            trimRanges = [{ start: "", end: "" }];
            setTrim(false);
            previewCard.hidden = true;
            estimateEl.textContent = "";
            urlEl.blur();
            onInput();
          }

          async function submitSingleDownload(url) {
            const body = {
              url,
              kind,
              quality: q.value,
              sponsorBlock: ctx.sponsorBlock,
              hdr: kind === "video" ? ctx.hdr : false,
              highFPS: (kind === "video" && currentMeta && currentMeta.hasHighFPS) ? ctx.highFPS : null,
              splitChapters: trimOpen && ctx.splitChapters,
              audioLanguage: ctx.audioLanguage || null,
              liveFromStart: ctx.liveFromStart,
              waitForVideo: ctx.waitForVideo
            };
            if (trimOpen) {
              const built = [];
              for (const r of trimRanges) {
                if (!r.start.trim() && !r.end.trim()) continue;
                const start = r.start.trim() ? parseTime(r.start) : 0;
                const end = parseTime(r.end);
                let msg = "";
                if (start === null || (r.end.trim() && end === null)) msg = "Times look like 1:30 or 90.";
                else if (end === null) msg = "Enter an end time.";
                else if (start >= end) msg = "Start must be before end.";
                if (msg) {
                  rangeNote.textContent = msg;
                  rangeNote.classList.add("show");
                  return;
                }
                built.push({ start, end });
              }
              rangeNote.classList.remove("show");
              if (built.length === 1) { body.start = built[0].start; body.end = built[0].end; }
              else if (built.length > 1) { body.ranges = built; }
            }
            const res = await fetch("/api/download", {
              method: "POST",
              headers: { "Content-Type": "application/json" },
              body: JSON.stringify(body)
            });
            if (!res.ok && (body.start !== undefined || body.ranges)) {
              rangeNote.textContent = "This part is not in the video.";
              rangeNote.classList.add("show");
              return;
            }
            clearComposer();
            refresh();
          }

          go.onclick = async () => {
            const raw = urlEl.value.trim();
            if (!isValidInput(raw)) return;
            const inputs = extractInputs(raw);
            if (inputs.length > 1 || (currentMeta && currentMeta.isPlaylist) || /[?&]list=/.test(raw)) {
              await openPlaylistModal(raw);
              return;
            }
            await submitSingleDownload(raw);
          };

          // --- Job Capsules ---
          function capsule(j) {
            const active = ["queued","downloading","paused","merging"].includes(j.state);
            const pct = Math.round((j.progress || 0) * 100);
            let meta = "", actions = "", href = "";

            if (j.state === "downloading")   meta = eta(j.eta) || `${pct}%`;
            else if (j.state === "queued")   meta = "Preparing…";
            else if (j.state === "paused")   meta = `Paused · ${pct}%`;
            else if (j.state === "merging")  meta = "Finishing up…";
            else if (j.state === "completed") meta = j.fileSize ? "Save · " + human(j.fileSize) : "Save";
            else if (j.state === "failed")   meta = "Failed";
            else if (j.state === "cancelled") meta = "Cancelled";

            if (j.state === "downloading" || j.state === "paused") {
              const isPaused = j.state === "paused";
              actions += `<button class="act" type="button" aria-label="${isPaused ? "Resume" : "Pause"}" onclick="togglePause(event,'${j.id}',${isPaused})">${isPaused ? ICON.play : ICON.pause}</button>`;
            }
            if (active) {
              actions += `<button class="act" type="button" aria-label="Cancel" onclick="cancelJob(event,'${j.id}')">${ICON.cancel}</button>`;
            } else if (j.state === "completed" && j.canFetch) {
              actions = `<span class="act">${ICON.get}</span>`;
              href = `/api/file/${j.id}`;
            } else if (j.state === "failed" || j.state === "cancelled") {
              actions = `<button class="act" type="button" aria-label="Retry" onclick="retryJob(event,'${j.id}')">${ICON.retry}</button>`;
            }

            const title = j.title && j.title !== j.id
              ? `<span class="t">${esc(j.title)}</span>`
              : `<span class="t"><i class="skeleton"></i></span>`;
            const sub = j.format ? `<span class="subline">${esc(j.format)}</span>` : "";
            const avatar = j.thumbnail
              ? `<img class="av" src="${esc(j.thumbnail)}" alt="">`
              : `<span class="av"></span>`;

            const inner = `<span class="fill" style="width:${active || j.state === "completed" ? pct : 0}%"></span>`
                        + avatar + `<div class="cap-text">${title}${sub}</div>`
                        + `<span class="m">${esc(meta)}</span>` + actions;

            const cls = "cap" + (j.state === "failed" ? " failed" : "");
            const body = href
              ? `<a class="${cls}" href="${href}">${inner}</a>`
              : `<div class="${cls}">${inner}</div>`;
            return body + (j.state === "failed" && j.error ? `<div class="err">${esc(j.error)}</div>` : "");
          }

          function render(jobs) {
            document.getElementById("jobs").innerHTML = jobs.map(capsule).join("");
            const done = jobs.some(j => ["completed","failed","cancelled"].includes(j.state));
            document.getElementById("clear").style.display = done ? "block" : "none";
            document.getElementById("headTitle").textContent = jobs.length ? "Downloads" : "";
          }

          window.cancelJob = async (e, id) => {
            e.preventDefault(); e.stopPropagation();
            try { await fetch("/api/cancel/" + id, { method:"POST" }); refresh(); } catch(_) {}
          };
          window.togglePause = async (e, id, isPaused) => {
            e.preventDefault(); e.stopPropagation();
            try { await fetch(`/api/${isPaused ? "resume" : "pause"}/${id}`, { method:"POST" }); refresh(); } catch(_) {}
          };
          window.retryJob = async (e, id) => {
            e.preventDefault(); e.stopPropagation();
            try { await fetch("/api/retry/" + id, { method:"POST" }); refresh(); } catch(_) {}
          };
          document.getElementById("clear").onclick = async () => {
            try { await fetch("/api/clear", { method:"POST" }); refresh(); } catch(_) {}
          };

          // --- Settings View ---
          const mainView = document.getElementById("mainView");
          const settingsView = document.getElementById("settingsView");
          const settingsBody = document.getElementById("settingsBody");
          const settingsDone = document.getElementById("settingsDone");
          let settingsOpen = false;
          let cookieMode = "off";

          function toggleSettings(open) {
            settingsOpen = open;
            mainView.hidden = open;
            settingsView.hidden = !open;
            settingsBtn.classList.toggle("active", open);
            if (open) loadAndRenderSettings();
          }
          settingsBtn.onclick = () => toggleSettings(!settingsOpen);
          settingsDone.onclick = () => toggleSettings(false);

          async function saveSetting(patch) {
            const res = await fetch("/api/settings", {
              method: "POST",
              headers: { "Content-Type": "application/json" },
              body: JSON.stringify(patch)
            });
            if (res.ok) {
              serverSettings = await res.json();
              fillQuality();
              renderSettings();
            }
          }

          async function loadAndRenderSettings() {
            const res = await fetch("/api/settings");
            if (res.ok) {
              serverSettings = await res.json();
              if (serverSettings.useCookieFile) cookieMode = "file";
              else if (serverSettings.cookieBrowser) cookieMode = "browser:" + serverSettings.cookieBrowser;
              else cookieMode = "off";
              fillQuality();
              renderSettings();
            }
          }

          function renderSettings() {
            const s = serverSettings;
            const subEnabled = s.videoContainer !== "mov";
            const anySub = (s.embedSubtitles && subEnabled) || s.saveSubtitleFile;
            const showCodec = s.videoContainer === "mp4" || s.videoContainer === "mkv";
            const showBitrate = s.audioFormat === "mp3";
            const isCustomLang = (s.customSubtitleLanguage || "").trim().length > 0 || document.getElementById("sSubLang")?.value === "custom";
            const selectedSubLang = isCustomLang ? "custom" : s.subtitleLanguage;

            settingsBody.innerHTML = `
              <div>
                <div class="stitle">Format</div>
                <div class="scard">
                  <div class="srow">
                    <div class="srow-info"><span class="srow-name">Default</span></div>
                    <select id="sKind">
                      <option value="video" ${s.defaultKind==="video"?"selected":""}>Video</option>
                      <option value="audio" ${s.defaultKind==="audio"?"selected":""}>Audio</option>
                    </select>
                  </div>
                  <div class="srow">
                    <div class="srow-info"><span class="srow-name">Video quality</span></div>
                    <select id="sVQ">${VQ.map(([v,l]) => `<option value="${v==="max"?0:v}" ${(s.defaultVideoQuality===Number(v==="max"?0:v))?"selected":""}>${l}</option>`).join("")}</select>
                  </div>
                  <div class="srow">
                    <div class="srow-info"><span class="srow-name">Video container</span></div>
                    <select id="sVC">
                      ${["mp4","mov","mkv","webm"].map(c => `<option value="${c}" ${s.videoContainer===c?"selected":""}>${c.toUpperCase()}</option>`).join("")}
                    </select>
                  </div>
                  ${showCodec ? `
                  <div class="srow">
                    <div class="srow-info"><span class="srow-name">Video codec</span><span class="srow-desc">H.264 opens in QuickTime; Best prefers AV1/VP9</span></div>
                    <select id="sCodec">
                      <option value="compatible" ${s.videoCodecPolicy==="compatible"?"selected":""}>Compatible (H.264)</option>
                      <option value="best" ${s.videoCodecPolicy==="best"?"selected":""}>Highest quality (AV1 / VP9)</option>
                    </select>
                  </div>` : ""}
                  <div class="srow">
                    <div class="srow-info"><span class="srow-name">Audio format</span></div>
                    <select id="sAF">
                      ${[["m4a","M4A (original)"],["opus","Opus (original)"],["mp3","MP3"],["flac","FLAC"],["wav","WAV"]].map(([v,l]) => `<option value="${v}" ${s.audioFormat===v?"selected":""}>${l}</option>`).join("")}
                    </select>
                  </div>
                  ${showBitrate ? `
                  <div class="srow">
                    <div class="srow-info"><span class="srow-name">Audio bitrate</span></div>
                    <select id="sAB">
                      ${[320,192,128].map(b => `<option value="${b}" ${s.defaultAudioBitrate===b?"selected":""}>${b} kbps</option>`).join("")}
                    </select>
                  </div>` : ""}
                </div>
              </div>

              <div>
                <div class="stitle">Language & Subtitles</div>
                <div class="scard">
                  <div class="srow">
                    <div class="srow-info">
                      <span class="srow-name">Embed subtitles</span>
                      <span class="srow-desc">${subEnabled ? "Embedded track in video when available" : "MOV cannot embed subtitles"}</span>
                    </div>
                    <input class="switch" id="sEmbedSub" type="checkbox" ${s.embedSubtitles?"checked":""} ${subEnabled?"":"disabled"}>
                  </div>
                  <div class="srow">
                    <div class="srow-info"><span class="srow-name">Save subtitles as .srt</span></div>
                    <input class="switch" id="sSaveSub" type="checkbox" ${s.saveSubtitleFile?"checked":""}>
                  </div>
                  ${anySub ? `
                  <div class="srow">
                    <div class="srow-info"><span class="srow-name">Subtitle language</span></div>
                    <select id="sSubLang">
                      ${SUB_LANGS.map(([v,l]) => `<option value="${v}" ${selectedSubLang===v?"selected":""}>${l}</option>`).join("")}
                    </select>
                  </div>
                  ${selectedSubLang === "custom" ? `
                  <div class="srow">
                    <div class="srow-info"><span class="srow-name">Language codes</span><span class="srow-desc">Comma-separated (e.g. en,ja,all)</span></div>
                    <input id="sCustomLang" type="text" value="${esc(s.customSubtitleLanguage)}" placeholder="en,es">
                  </div>` : ""}
                  <div class="srow">
                    <div class="srow-info"><span class="srow-name">Automatic captions</span></div>
                    <input class="switch" id="sAutoSub" type="checkbox" ${s.autoSubtitles?"checked":""}>
                  </div>` : ""}
                </div>
              </div>

              <div>
                <div class="stitle">Authentication</div>
                <div class="scard">
                  <div class="srow">
                    <div class="srow-info">
                      <span class="srow-name">Cookies</span>
                      <span class="srow-desc">${s.hasCookieFile && s.useCookieFile ? "Using headless cookies.txt · falls back automatically" : "Preferred source tried first; falls back to other verified browsers automatically"}</span>
                    </div>
                    <select id="sCookieMode">
                      <option value="off" ${cookieMode==="off"?"selected":""}>Off</option>
                      <option value="file" ${cookieMode==="file"?"selected":""}>cookies.txt file</option>
                      ${(s.installedBrowsers || []).map(b => `<option value="browser:${b}" ${cookieMode==="browser:"+b?"selected":""}>${b}</option>`).join("")}
                    </select>
                  </div>
                  ${(s.browserPermissions || []).map(bp => `
                  <div class="srow">
                    <div class="srow-info">
                      <span class="srow-name">${esc(bp.label)}${cookieMode === "browser:" + bp.id ? " · Preferred" : ""}</span>
                      <span class="srow-desc">${esc(bp.detail)}</span>
                    </div>
                    <button class="sbtn s-verify-browser" data-browser="${esc(bp.id)}" type="button">${bp.verified ? "Verify Again" : "Verify"}</button>
                  </div>`).join("")}
                  <div class="srow">
                    <div class="srow-info">
                      <span class="srow-name">Permission signature</span>
                      <span class="srow-desc">${s.signedByDeveloperID ? "Signed by Developer ID (76JE9YNX29) · permissions persist across updates" : "Ad-hoc signature"}</span>
                    </div>
                  </div>
                  ${cookieMode === "file" ? `
                  <div class="srow-col">
                    <span class="srow-desc">Paste Netscape cookies.txt (${s.hasCookieFile ? "file saved on mini" : "not uploaded yet"})</span>
                    <textarea id="sCookieText" placeholder="# Netscape HTTP Cookie File..."></textarea>
                    <div style="display:flex;gap:8px;justify-content:flex-end;">
                      ${s.hasCookieFile ? `<button class="sbtn" id="sCookieClear" type="button">Clear</button>` : ""}
                      <button class="sbtn primary" id="sCookieSave" type="button">Save cookies.txt</button>
                    </div>
                  </div>` : ""}
                </div>
              </div>

              <div>
                <div class="stitle">Files & Engine</div>
                <div class="scard">
                  <div class="srow">
                    <div class="srow-info"><span class="srow-name">File names</span></div>
                    <select id="sFnTmpl">
                      ${[["title","Title"],["channelTitle","Channel — Title"],["dateTitle","Date — Title"],["custom","Custom…"]].map(([v,l]) => `<option value="${v}" ${s.filenameTemplate===v?"selected":""}>${l}</option>`).join("")}
                    </select>
                  </div>
                  ${s.filenameTemplate === "custom" ? `
                  <div class="srow">
                    <div class="srow-info"><span class="srow-name">Pattern</span></div>
                    <input id="sFnCustom" type="text" value="${esc(s.filenameCustom)}" placeholder="%(title)s">
                  </div>` : ""}
                  <div class="srow">
                    <div class="srow-info"><span class="srow-name">Concurrent downloads</span></div>
                    <select id="sMaxConc">
                      ${[1,2,3,4,5].map(n => `<option value="${n}" ${s.maxConcurrent===n?"selected":""}>${n}</option>`).join("")}
                    </select>
                  </div>
                  <div class="srow">
                    <div class="srow-info">
                      <span class="srow-name">yt-dlp (${esc(s.ytDlpVersion || "bundled")})</span>
                      <span class="srow-desc">Channel: ${esc(s.updateChannel)}</span>
                    </div>
                    <div style="display:flex;gap:6px;align-items:center;">
                      <select id="sUpdChan">
                        <option value="stable" ${s.updateChannel==="stable"?"selected":""}>Stable</option>
                        <option value="nightly" ${s.updateChannel==="nightly"?"selected":""}>Nightly</option>
                      </select>
                      <button class="sbtn" id="sEngUpdate" type="button">Check Now</button>
                    </div>
                  </div>
                </div>
              </div>
            `;

            const on = (id, ev, fn) => { const el = document.getElementById(id); if (el) el[ev] = fn; };
            on("sKind", "onchange", e => { kind = e.target.value; localStorage.setItem("kind", kind); syncKind(); saveSetting({ defaultKind: e.target.value }); });
            on("sVQ", "onchange", e => saveSetting({ defaultVideoQuality: Number(e.target.value) }));
            on("sVC", "onchange", e => saveSetting({ videoContainer: e.target.value }));
            on("sCodec", "onchange", e => saveSetting({ videoCodecPolicy: e.target.value }));
            on("sAF", "onchange", e => saveSetting({ audioFormat: e.target.value }));
            on("sAB", "onchange", e => saveSetting({ defaultAudioBitrate: Number(e.target.value) }));
            on("sEmbedSub", "onchange", e => saveSetting({ embedSubtitles: e.target.checked }));
            on("sSaveSub", "onchange", e => saveSetting({ saveSubtitleFile: e.target.checked }));
            on("sAutoSub", "onchange", e => saveSetting({ autoSubtitles: e.target.checked }));
            on("sSubLang", "onchange", e => {
              if (e.target.value === "custom") {
                saveSetting({ customSubtitleLanguage: s.customSubtitleLanguage || "en" });
              } else {
                saveSetting({ subtitleLanguage: e.target.value, customSubtitleLanguage: "" });
              }
            });
            on("sCustomLang", "onchange", e => saveSetting({ customSubtitleLanguage: e.target.value }));
            on("sFnTmpl", "onchange", e => saveSetting({ filenameTemplate: e.target.value }));
            on("sFnCustom", "onchange", e => saveSetting({ filenameCustom: e.target.value }));
            on("sMaxConc", "onchange", e => saveSetting({ maxConcurrent: Number(e.target.value) }));
            on("sUpdChan", "onchange", e => saveSetting({ updateChannel: e.target.value }));
            on("sEngUpdate", "onclick", async () => {
              const btn = document.getElementById("sEngUpdate");
              if (btn) { btn.disabled = true; btn.textContent = "Checking…"; }
              const res = await fetch("/api/engine/update", { method: "POST" });
              if (res.ok) { serverSettings = await res.json(); renderSettings(); }
            });
            on("sCookieMode", "onchange", e => {
              const val = e.target.value;
              cookieMode = val;
              if (val === "off") saveSetting({ useCookieFile: false, clearCookieBrowser: true });
              else if (val === "file") { saveSetting({ useCookieFile: true, clearCookieBrowser: true }); }
              else if (val.startsWith("browser:")) { saveSetting({ useCookieFile: false, cookieBrowser: val.slice(8) }); }
            });
            on("sCookieSave", "onclick", async () => {
              const txt = document.getElementById("sCookieText")?.value || "";
              const res = await fetch("/api/cookies", {
                method: "POST",
                headers: { "Content-Type": "application/json" },
                body: JSON.stringify({ content: txt })
              });
              if (res.ok) { serverSettings = await res.json(); renderSettings(); }
            });
            on("sCookieClear", "onclick", async () => {
              const res = await fetch("/api/cookies", {
                method: "POST",
                headers: { "Content-Type": "application/json" },
                body: JSON.stringify({ content: "" })
              });
              if (res.ok) { serverSettings = await res.json(); renderSettings(); }
            });
            document.querySelectorAll(".s-verify-browser").forEach(btn => {
              btn.onclick = async () => {
                const browser = btn.getAttribute("data-browser");
                btn.disabled = true;
                btn.textContent = "Verifying…";
                try {
                  const res = await fetch("/api/cookies/verify", {
                    method: "POST",
                    headers: { "Content-Type": "application/json" },
                    body: JSON.stringify({ browser })
                  });
                  if (res.ok) { serverSettings = await res.json(); renderSettings(); }
                } catch(_) {}
              };
            });
          }

          async function refresh() {
            try { const r = await fetch("/api/jobs"); render(await r.json()); } catch(_) {}
          }
          let pollTimer = null;
          function startPolling() {
            if (pollTimer) return;
            refresh();
            pollTimer = setInterval(refresh, 1200);
          }
          function stopPolling() {
            if (pollTimer) { clearInterval(pollTimer); pollTimer = null; }
          }
          document.addEventListener("visibilitychange", () =>
            document.hidden ? stopPolling() : startPolling());
          startPolling();
          fetch("/api/settings").then(r => r.ok ? r.json() : null).then(s => {
            if (s) { serverSettings = s; fillQuality(); }
          }).catch(() => {});

          const initialURL = new URLSearchParams(location.search).get("url");
          if (initialURL) { urlEl.value = initialURL; onInput(); }
        </script>
        </body>
        </html>
        """
    }
}
