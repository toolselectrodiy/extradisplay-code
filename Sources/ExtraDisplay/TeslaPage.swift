import Foundation

enum TeslaPage {
    static func viewerHTML(configuration: StreamingConfiguration?) -> String {
        let token = configuration?.sessionToken ?? "missing"
        let frameRate = configuration?.frameRate ?? 15
        let maxBitrate = configuration?.maxBitrateKbps ?? 6000
        let inputForwarding = configuration?.enableInputForwarding == true ? "true" : "false"
        return """
    <!DOCTYPE html>
    <html lang="en">
    <head>
      <meta charset="utf-8">
      <meta name="viewport" content="width=device-width, initial-scale=1">
      <title>ExtraDisplay</title>
      <style>
        :root {
          color-scheme: light;
          --bg: #f4f6f8;
          --panel: rgba(255,255,255,0.86);
          --edge: rgba(20, 28, 36, 0.10);
          --accent: #0a6bea;
          --accent-pressed: #0759c5;
          --text: #20242a;
          --muted: #6f7780;
        }
        * { box-sizing: border-box; }
        html {
          width: 100%;
          height: 100%;
          overflow: hidden;
          background: var(--bg);
        }
        body {
          margin: 0;
          width: 100vw;
          height: 100vh;
          overflow: hidden;
          background: var(--bg);
          color: var(--text);
          font-family: ui-rounded, -apple-system, BlinkMacSystemFont, sans-serif;
        }
        .shell {
          width: 100vw;
          height: 100vh;
          overflow: hidden;
          background:
            linear-gradient(135deg, rgba(255,255,255,0.76), rgba(229,238,247,0.86)),
            var(--bg);
        }
        .viewport {
          position: relative;
          width: 100vw;
          height: 100vh;
          overflow: hidden;
          background: transparent;
          touch-action: manipulation;
        }
        video {
          position: fixed;
          inset: 0;
          width: 100vw;
          height: 100vh;
          max-width: 100vw;
          max-height: 100vh;
          object-fit: contain;
          display: none;
          user-select: none;
          -webkit-user-drag: none;
          background: #000;
        }
        .connect {
          position: fixed;
          inset: 0;
          display: grid;
          place-items: center;
          background:
            linear-gradient(135deg, rgba(255,255,255,0.78), rgba(229,238,247,0.92)),
            var(--bg);
        }
        .connect-card {
          display: grid;
          gap: 18px;
          justify-items: center;
          max-width: 460px;
          padding: 28px;
          text-align: center;
        }
        .connect-card p {
          margin: 0;
          color: var(--muted);
          font-size: 16px;
          line-height: 1.45;
        }
        .connect button {
          border: 0;
          border-radius: 14px;
          min-width: 190px;
          min-height: 48px;
          padding: 12px 28px;
          color: #fff;
          background: var(--accent);
          display: inline-flex;
          align-items: center;
          justify-content: center;
          gap: 10px;
          font: inherit;
          font-size: 22px;
          font-weight: 800;
          cursor: pointer;
          box-shadow: 0 10px 24px rgba(10, 107, 234, 0.24);
        }
        .connect button svg {
          width: 21px;
          height: 21px;
          flex: 0 0 auto;
        }
        .connect button:active:not(:disabled) {
          background: var(--accent-pressed);
          transform: translateY(1px);
        }
        .connect button:disabled {
          opacity: 0.5;
          cursor: default;
        }
      </style>
    </head>
    <body>
      <main class="shell">
        <div class="viewport" id="viewport">
          <video id="stream" autoplay playsinline muted></video>
          <div class="connect" id="connectPanel">
            <div class="connect-card">
              <button id="connectButton" type="button">
                <svg viewBox="0 0 24 24" aria-hidden="true">
                  <path fill="currentColor" d="M8 5.14v13.72c0 .76.82 1.24 1.48.86l11.4-6.86a1 1 0 0 0 0-1.72L9.48 4.28A.98.98 0 0 0 8 5.14Z" />
                </svg>
                <span>Connect</span>
              </button>
              <p>It usually takes 5 ~ 10 seconds to establish connection.</p>
            </div>
          </div>
        </div>
      </main>
      <script>
        const session = '\(token)';
        const targetFrameRate = \(frameRate);
        const targetBitrate = \(maxBitrate);
        const inputForwardingEnabled = \(inputForwarding);
        const viewport = document.getElementById('viewport');
        const video = document.getElementById('stream');
        const connectPanel = document.getElementById('connectPanel');
        const connectButton = document.getElementById('connectButton');
        let peer = makePeerConnection();
        let lastMetrics = '';
        let started = false;
        let addedCandidates = new Set();
        let connectionRun = 0;

        function setStatus(message) {
          console.log(`[ExtraDisplay] ${message}`);
        }

        function buttonIcon(label) {
          const normalized = label.toLowerCase();
          if (normalized.includes('reconnect')) {
            return '<svg viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M17.65 6.35A7.95 7.95 0 0 0 12 4a8 8 0 1 0 7.75 10h-2.1A6 6 0 1 1 12 6c1.66 0 3.14.69 4.22 1.78L13 11h8V3l-3.35 3.35Z"/></svg>';
          }
          if (normalized.includes('connected') || normalized.includes('ready')) {
            return '<svg viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="m9.55 17.65-4.2-4.2 1.4-1.4 2.8 2.8 7.7-7.7 1.4 1.4-9.1 9.1Z"/></svg>';
          }
          if (normalized.includes('connecting')) {
            return '<svg viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M12 2a10 10 0 1 0 10 10h-2a8 8 0 1 1-8-8V2Z"/></svg>';
          }
          return '<svg viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M8 5.14v13.72c0 .76.82 1.24 1.48.86l11.4-6.86a1 1 0 0 0 0-1.72L9.48 4.28A.98.98 0 0 0 8 5.14Z"/></svg>';
        }

        function setConnectButton(label, disabled) {
          connectButton.innerHTML = `${buttonIcon(label)}<span>${label}</span>`;
          connectButton.disabled = disabled;
        }

        function fitVideoToViewport() {
          video.style.width = '100vw';
          video.style.height = '100vh';
        }

        function renderedVideoRect() {
          const rect = video.getBoundingClientRect();
          if (!video.videoWidth || !video.videoHeight || !rect.width || !rect.height) {
            return rect;
          }

          const videoRatio = video.videoWidth / video.videoHeight;
          const rectRatio = rect.width / rect.height;
          if (rectRatio > videoRatio) {
            const width = rect.height * videoRatio;
            return {
              left: rect.left + (rect.width - width) / 2,
              top: rect.top,
              width,
              height: rect.height
            };
          }

          const height = rect.width / videoRatio;
          return {
            left: rect.left,
            top: rect.top + (rect.height - height) / 2,
            width: rect.width,
            height
          };
        }

        function enterFullscreen() {
          const target = document.documentElement;
          if (document.fullscreenElement || !target.requestFullscreen) return;
          target.requestFullscreen().catch(() => {});
        }

        function makePeerConnection() {
          const connection = new RTCPeerConnection();
          connection.onconnectionstatechange = () => {
            if (!video.srcObject) {
              setStatus(`WebRTC ${connection.connectionState}`);
            }
            if (connection.connectionState === 'failed' || connection.connectionState === 'disconnected') {
              connectPanel.style.display = 'grid';
              setConnectButton('Reconnect', false);
            }
          };

          connection.oniceconnectionstatechange = () => {
            if (!video.srcObject) {
              setStatus(`WebRTC ICE ${connection.iceConnectionState}`);
            }
          };

          connection.ontrack = event => {
            video.srcObject = event.streams[0] || new MediaStream([event.track]);
            video.style.display = 'block';
            setStatus(`Video track received: ${event.track.readyState}`);
            playVideo();
          };

          connection.onicecandidate = event => {
            if (event.candidate) {
              postJSON('/api/session/candidate', {
                session,
                role: 'viewer',
                payload: event.candidate.toJSON()
              });
            }
          };

          return connection;
        }

        function resetPeerConnection() {
          try {
            peer.close();
          } catch {}
          peer = makePeerConnection();
          addedCandidates = new Set();
          started = false;
          video.srcObject = null;
          video.style.display = 'none';
          fitVideoToViewport();
          connectionRun += 1;
        }

        function playVideo() {
          const playPromise = video.play();
          if (playPromise) {
            playPromise.catch(error => {
              setStatus(`Tap screen to play stream: ${error && error.message ? error.message : 'play blocked'}`);
            });
          }
        }

        video.addEventListener('loadedmetadata', () => {
          fitVideoToViewport();
          playVideo();
        });
        video.addEventListener('playing', () => {
          fitVideoToViewport();
          setConnectButton('Connected', true);
          connectPanel.style.display = 'none';
          setStatus(`Live WebRTC stream ${video.videoWidth}x${video.videoHeight}`);
        });
        video.addEventListener('error', () => {
          setStatus(video.error ? `Video error ${video.error.code}` : 'Video playback error');
        });

        async function pollMediaStats() {
          const run = connectionRun;
          while (true) {
            if (run !== connectionRun) return;
            try {
              const stats = await peer.getStats();
              stats.forEach(report => {
                if (report.type === 'inbound-rtp' && report.kind === 'video') {
                  const bytes = report.bytesReceived || 0;
                  const framesDecoded = report.framesDecoded || 0;
                  const framesReceived = report.framesReceived || 0;
                  const width = video.videoWidth || 0;
                  const height = video.videoHeight || 0;
                  if (video.srcObject && (framesDecoded > 0 || framesReceived > 0 || bytes > 0)) {
                    setStatus(`Video ${width}x${height} decoded ${framesDecoded} received ${framesReceived} bytes ${bytes}`);
                  }
                }
              });
            } catch {}
            await new Promise(resolve => setTimeout(resolve, 1500));
          }
        }

        async function postJSON(url, body) {
          return fetch(url, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify(body)
          });
        }

        async function postJSONWithRetry(url, body, attempts = 4) {
          let lastError;
          for (let attempt = 1; attempt <= attempts; attempt += 1) {
            try {
              return await postJSON(url, body);
            } catch (error) {
              lastError = error;
              setStatus(`Retrying Mac app connection (${attempt}/${attempts})`);
              await new Promise(resolve => setTimeout(resolve, 350 * attempt));
            }
          }
          throw lastError;
        }

        async function sendClick(event) {
          if (!inputForwardingEnabled || event.target === connectButton) return;
          if (!video.srcObject || video.style.display === 'none') return;
          const rect = renderedVideoRect();
          const x = (event.clientX - rect.left) / rect.width;
          const y = (event.clientY - rect.top) / rect.height;
          if (x < 0 || x > 1 || y < 0 || y > 1) return;

          try {
            const response = await postJSON('/input/click', { x, y });
            setStatus(response.ok ? 'Tap sent to Mac' : 'Input unavailable');
          } catch {
            setStatus('Touch forwarding unavailable');
          }
        }

        function currentViewportMetrics() {
          const scale = window.devicePixelRatio || 1;
          const visualWidth = window.visualViewport ? window.visualViewport.width : 0;
          const visualHeight = window.visualViewport ? window.visualViewport.height : 0;
          const cssWidth = Math.max(
            window.innerWidth || 0,
            document.documentElement.clientWidth || 0,
            viewport.clientWidth || 0,
            visualWidth
          );
          const cssHeight = Math.max(
            window.innerHeight || 0,
            document.documentElement.clientHeight || 0,
            viewport.clientHeight || 0,
            visualHeight
          );
          const width = Math.max(1920, Math.round(cssWidth * scale));
          const height = Math.max(1200, Math.round(cssHeight * scale));
          return { width, height, scale, cssWidth, cssHeight };
        }

        async function waitForStableViewport() {
          let previous = '';
          for (let index = 0; index < 8; index += 1) {
            await new Promise(resolve => requestAnimationFrame(resolve));
            const metrics = currentViewportMetrics();
            const serialized = `${metrics.width}x${metrics.height}@${metrics.scale}`;
            if (serialized === previous) {
              return metrics;
            }
            previous = serialized;
            await new Promise(resolve => setTimeout(resolve, 80));
          }
          return currentViewportMetrics();
        }

        async function reportViewportMetrics() {
          if (!video.srcObject) return;
          const metrics = currentViewportMetrics();
          const { width, height, scale } = metrics;
          const serialized = `${width}x${height}@${scale}`;
          if (serialized === lastMetrics) return;
          lastMetrics = serialized;
          try {
            await postJSON('/api/viewer/metrics', metrics);
          } catch {}
        }

        async function waitForAnswer(timeoutMs = 60000) {
          const run = connectionRun;
          const deadline = Date.now() + timeoutMs;
          while (!peer.currentRemoteDescription && Date.now() < deadline) {
            if (run !== connectionRun) {
              throw new Error('Connection restarted');
            }
            const response = await fetch('/api/session/answer', { cache: 'no-store' });
            if (response.status === 200) {
              const message = await response.json();
              if (message.session === session) {
                await peer.setRemoteDescription(message.payload);
                setStatus('Answer received');
                break;
              }
            }
            await new Promise(resolve => setTimeout(resolve, 1000));
          }
          if (!peer.currentRemoteDescription) {
            throw new Error('Timed out waiting for Mac stream');
          }
        }

        async function waitForVideoStart(timeoutMs = 60000) {
          const run = connectionRun;
          if (video.readyState >= HTMLMediaElement.HAVE_CURRENT_DATA && video.videoWidth && video.videoHeight) {
            return;
          }

          await new Promise((resolve, reject) => {
            const timeout = setTimeout(() => {
              video.removeEventListener('playing', onPlaying);
              reject(new Error('Timed out waiting for video'));
            }, timeoutMs);

            function onPlaying() {
              if (run !== connectionRun) {
                reject(new Error('Connection restarted'));
                return;
              }
              clearTimeout(timeout);
              resolve();
            }

            video.addEventListener('playing', onPlaying, { once: true });
          });
        }

        async function pollCandidates() {
          const run = connectionRun;
          while (true) {
            if (run !== connectionRun) return;
            const response = await fetch('/api/session/candidates?role=viewer', { cache: 'no-store' });
            if (response.status === 200) {
              const payload = await response.json();
              for (const candidate of payload.candidates) {
                const key = `${candidate.sdpMid || ''}|${candidate.sdpMLineIndex || -1}|${candidate.candidate}`;
                if (addedCandidates.has(key)) continue;
                try {
                  await peer.addIceCandidate(candidate);
                  addedCandidates.add(key);
                } catch (error) {
                  if (peer.remoteDescription) {
                    setStatus(`Browser rejected ICE candidate: ${error && error.message ? error.message : 'unknown error'}`);
                  }
                }
              }
            }
            await new Promise(resolve => setTimeout(resolve, 1000));
          }
        }

        async function pollCaptureStatus() {
          const run = connectionRun;
          while (!video.srcObject) {
            if (run !== connectionRun) return;
            try {
              const response = await fetch('/api/capture/status', { cache: 'no-store' });
              if (response.status === 200) {
                const payload = await response.json();
                if (payload.message) {
                  setStatus(payload.message);
                }
              }
            } catch {}
            await new Promise(resolve => setTimeout(resolve, 1000));
          }
        }

        async function start() {
          if (started) return;
          started = true;
          const transceiver = peer.addTransceiver('video', { direction: 'recvonly' });
          const rawOffer = await peer.createOffer();
          const offer = { type: rawOffer.type, sdp: preferVideoCodec(rawOffer.sdp, 'VP8') };
          await peer.setLocalDescription(offer);
          await postJSON('/api/session/offer', { session, payload: offer });
          setStatus('Waiting for Mac stream');
          await waitForAnswer();
          pollCandidates();
          if (transceiver.sender && targetBitrate) {
            const params = transceiver.sender.getParameters();
            params.encodings = params.encodings || [{}];
            params.encodings[0].maxBitrate = targetBitrate * 1000;
            params.encodings[0].maxFramerate = targetFrameRate;
            transceiver.sender.setParameters(params).catch(() => {});
          }
        }

        function preferVideoCodec(sdp, codecName) {
          const lines = sdp.split('\\r\\n');
          const mLineIndex = lines.findIndex(line => line.startsWith('m=video'));
          if (mLineIndex < 0) return sdp;

          const payloads = [];
          for (const line of lines) {
            const match = line.match(/^a=rtpmap:(\\d+)\\s+([^/]+)/i);
            if (match && match[2].toUpperCase() === codecName.toUpperCase()) {
              payloads.push(match[1]);
            }
          }
          if (!payloads.length) return sdp;

          const parts = lines[mLineIndex].split(' ');
          const header = parts.slice(0, 3);
          const existing = parts.slice(3);
          const reordered = [
            ...payloads,
            ...existing.filter(payload => !payloads.includes(payload))
          ];
          lines[mLineIndex] = [...header, ...reordered].join(' ');
          return lines.join('\\r\\n');
        }

        async function connect() {
          setConnectButton('Connecting', true);
          enterFullscreen();
          setStatus('Measuring browser window');
          const metrics = await waitForStableViewport();
          lastMetrics = `${metrics.width}x${metrics.height}@${metrics.scale}`;
          setStatus(`Connecting at ${metrics.width}x${metrics.height}`);
          try {
            resetPeerConnection();
            const response = await postJSONWithRetry('/api/connect', { session, metrics });
            const payload = await response.json();
            setStatus(payload.message || 'Check the Mac');
            if (payload.status === 'streaming') {
              pollCaptureStatus();
              pollMediaStats();
              await start();
              await waitForVideoStart();
            } else {
              setConnectButton(payload.status === 'display-ready' ? 'Display Ready' : 'Reconnect', false);
            }
          } catch (error) {
            started = false;
            resetPeerConnection();
            setConnectButton('Reconnect', false);
            setStatus(`Could not reach Mac app: ${error && error.message ? error.message : 'request failed'}`);
          }
        }

        viewport.addEventListener('click', sendClick);
        connectButton.addEventListener('click', event => {
          event.stopPropagation();
          connect();
        });
        window.addEventListener('resize', reportViewportMetrics);
      </script>
    </body>
    </html>
    """
    }

}
