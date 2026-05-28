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
          overscroll-behavior: none;
        }
        body {
          margin: 0;
          width: 100vw;
          height: 100vh;
          overflow: hidden;
          overscroll-behavior: none;
          background: var(--bg);
          color: var(--text);
          font-family: ui-rounded, -apple-system, BlinkMacSystemFont, sans-serif;
          user-select: none;
          -webkit-user-select: none;
          -webkit-touch-callout: none;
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
          position: fixed;
          inset: 0;
          width: 100vw;
          height: 100vh;
          overflow: hidden;
          background: transparent;
          touch-action: none;
          overscroll-behavior: none;
          user-select: none;
          -webkit-user-select: none;
          -webkit-touch-callout: none;
        }
        video {
          position: absolute;
          left: 0;
          top: 0;
          width: 100%;
          height: 100%;
          min-width: 100%;
          min-height: 100%;
          object-fit: contain;
          display: none;
          user-select: none;
          -webkit-user-select: none;
          -webkit-user-drag: none;
          touch-action: none;
          background: #000;
          transform: translateZ(0);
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
        let video = document.getElementById('stream');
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
          const viewportWidth = Math.max(window.innerWidth || 0, document.documentElement.clientWidth || 0, viewport.clientWidth || 0);
          const viewportHeight = Math.max(window.innerHeight || 0, document.documentElement.clientHeight || 0, viewport.clientHeight || 0);
          let width = viewportWidth;
          let height = viewportHeight;
          let left = 0;
          let top = 0;

          if (video.videoWidth && video.videoHeight && viewportWidth && viewportHeight) {
            const videoRatio = video.videoWidth / video.videoHeight;
            const viewportRatio = viewportWidth / viewportHeight;
            if (viewportRatio > videoRatio) {
              height = viewportHeight;
              width = Math.round(height * videoRatio);
              left = Math.round((viewportWidth - width) / 2);
            } else {
              width = viewportWidth;
              height = Math.round(width / videoRatio);
              top = Math.round((viewportHeight - height) / 2);
            }
          }

          video.style.setProperty('position', 'absolute', 'important');
          video.style.left = '0';
          video.style.top = '0';
          video.style.setProperty('left', `${left}px`, 'important');
          video.style.setProperty('top', `${top}px`, 'important');
          video.style.setProperty('width', `${width}px`, 'important');
          video.style.setProperty('height', `${height}px`, 'important');
          video.style.setProperty('min-width', '0', 'important');
          video.style.setProperty('min-height', '0', 'important');
          video.style.setProperty('object-fit', 'contain', 'important');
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
          replaceVideoElement();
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

        function attachVideoHandlers(element) {
          element.addEventListener('loadedmetadata', () => {
            fitVideoToViewport();
            playVideo();
          });
          element.addEventListener('resize', () => {
            fitVideoToViewport();
          });
          element.addEventListener('playing', () => {
            fitVideoToViewport();
            setConnectButton('Connected', true);
            connectPanel.style.display = 'none';
            setStatus(`Live WebRTC stream ${video.videoWidth}x${video.videoHeight}`);
          });
          element.addEventListener('error', () => {
            setStatus(video.error ? `Video error ${video.error.code}` : 'Video playback error');
          });
        }

        function replaceVideoElement() {
          const nextVideo = video.cloneNode(false);
          nextVideo.removeAttribute('src');
          nextVideo.srcObject = null;
          nextVideo.style.display = 'none';
          video.replaceWith(nextVideo);
          video = nextVideo;
          attachVideoHandlers(video);
        }

        attachVideoHandlers(video);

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

        let activePointerId = null;
        let activeTouchId = null;
        let lastPoint = null;
        let lastMoveAt = 0;
        let multiTouchIds = [];
        let multiTouchStartCenter = null;
        let lastMultiTouchCenter = null;
        let multiTouchStartDistance = 0;
        let lastMultiTouchDistance = 0;
        let multiTouchMode = '';
        let multiTouchStartAt = 0;
        let multiTouchDidAct = false;
        let lastScrollAt = 0;
        let inputQueue = Promise.resolve();

        function isConnectControl(target) {
          return target === connectButton || connectButton.contains(target);
        }

        function streamIsInteractive() {
          return inputForwardingEnabled && video.srcObject && video.style.display !== 'none';
        }

        function shouldForwardInput(event) {
          return streamIsInteractive() && !isConnectControl(event.target);
        }

        function pointFromClient(clientX, clientY) {
          const rect = renderedVideoRect();
          if (!rect.width || !rect.height) return null;
          const x = (clientX - rect.left) / rect.width;
          const y = (clientY - rect.top) / rect.height;
          if (!Number.isFinite(x) || !Number.isFinite(y)) return null;
          if (x < 0 || x > 1 || y < 0 || y > 1) return;
          return { x, y };
        }

        function sendPointer(phase, point) {
          inputQueue = inputQueue
            .catch(() => {})
            .then(async () => {
              try {
                const response = await postJSON('/input/pointer', { phase, x: point.x, y: point.y });
                if (!response.ok) setStatus('Input unavailable');
              } catch {
                setStatus('Touch forwarding unavailable');
              }
            });
          return inputQueue;
        }

        function sendScroll(deltaX, deltaY, point) {
          inputQueue = inputQueue
            .catch(() => {})
            .then(async () => {
              try {
                const response = await postJSON('/input/scroll', {
                  deltaX,
                  deltaY,
                  x: point.x,
                  y: point.y
                });
                if (!response.ok) setStatus('Input unavailable');
              } catch {
                setStatus('Touch scrolling unavailable');
              }
            });
          return inputQueue;
        }

        function sendGesture(action, point) {
          inputQueue = inputQueue
            .catch(() => {})
            .then(async () => {
              try {
                const response = await postJSON('/input/gesture', {
                  action,
                  x: point.x,
                  y: point.y
                });
                if (!response.ok) setStatus('Input unavailable');
              } catch {
                setStatus('Touch gesture unavailable');
              }
            });
          return inputQueue;
        }

        function sendMove(point) {
          const now = performance.now();
          if (now - lastMoveAt < 16) return;
          lastMoveAt = now;
          sendPointer('move', point);
        }

        function consumeEvent(event) {
          if (!inputForwardingEnabled || isConnectControl(event.target)) return;
          event.preventDefault();
        }

        function blockSyntheticClick(event) {
          if (!inputForwardingEnabled || isConnectControl(event.target)) return;
          event.preventDefault();
          event.stopPropagation();
        }

        function beginPointer(event, point, id) {
          lastPoint = point;
          activePointerId = id;
          sendPointer('down', point);
        }

        function endPointer(point) {
          sendPointer('up', point || lastPoint || { x: 0.5, y: 0.5 });
          activePointerId = null;
          activeTouchId = null;
          lastPoint = null;
        }

        function cancelPointer(point) {
          sendPointer('cancel', point || lastPoint || { x: 0.5, y: 0.5 });
          activePointerId = null;
          activeTouchId = null;
          lastPoint = null;
        }

        function clearMultiTouchGesture() {
          multiTouchIds.length = 0;
          multiTouchStartCenter = null;
          lastMultiTouchCenter = null;
          multiTouchStartDistance = 0;
          lastMultiTouchDistance = 0;
          multiTouchMode = '';
          multiTouchStartAt = 0;
          multiTouchDidAct = false;
        }

        function handlePointerDown(event) {
          if (!shouldForwardInput(event)) return;
          consumeEvent(event);
          if (activePointerId !== null || activeTouchId !== null) return;
          const point = pointFromClient(event.clientX, event.clientY);
          if (!point) return;
          try { viewport.setPointerCapture(event.pointerId); } catch {}
          beginPointer(event, point, event.pointerId);
        }

        function handlePointerMove(event) {
          if (event.pointerId !== activePointerId) {
            if (streamIsInteractive()) consumeEvent(event);
            return;
          }
          consumeEvent(event);
          const point = pointFromClient(event.clientX, event.clientY);
          if (!point) return;
          lastPoint = point;
          sendMove(point);
        }

        function handlePointerUp(event) {
          if (event.pointerId !== activePointerId) {
            if (streamIsInteractive()) consumeEvent(event);
            return;
          }
          consumeEvent(event);
          try { viewport.releasePointerCapture(event.pointerId); } catch {}
          endPointer(pointFromClient(event.clientX, event.clientY));
        }

        function handlePointerCancel(event) {
          if (event.pointerId !== activePointerId) return;
          consumeEvent(event);
          cancelPointer(pointFromClient(event.clientX, event.clientY));
        }

        function touchById(touches, id) {
          for (const touch of touches) {
            if (touch.identifier === id) return touch;
          }
          return null;
        }

        function activeTouchPoints(event) {
          return Array.from(event.touches).map(touch => ({
            identifier: touch.identifier,
            clientX: touch.clientX,
            clientY: touch.clientY,
            point: pointFromClient(touch.clientX, touch.clientY)
          })).filter(item => item.point);
        }

        function gestureCenterFromTouches(touches) {
          if (touches.length < 2) return null;
          const first = touches[0];
          const second = touches[1];
          const dx = second.clientX - first.clientX;
          const dy = second.clientY - first.clientY;
          return {
            clientX: (first.clientX + second.clientX) / 2,
            clientY: (first.clientY + second.clientY) / 2,
            distance: Math.hypot(dx, dy),
            point: {
              x: (first.point.x + second.point.x) / 2,
              y: (first.point.y + second.point.y) / 2
            }
          };
        }

        function beginMultiTouchGesture(event) {
          const fingerCount = event.touches.length;
          if (fingerCount !== 2) return false;
          const touches = activeTouchPoints(event);
          const center = gestureCenterFromTouches(touches);
          if (!center) return false;

          if (activePointerId !== null || activeTouchId !== null) {
            cancelPointer(lastPoint || center.point);
          }

          multiTouchIds.length = 0;
          multiTouchIds.push(...touches.slice(0, Math.min(3, touches.length)).map(touch => touch.identifier));
          multiTouchStartCenter = center;
          lastMultiTouchCenter = center;
          multiTouchStartDistance = center.distance;
          lastMultiTouchDistance = center.distance;
          multiTouchMode = '';
          multiTouchStartAt = performance.now();
          multiTouchDidAct = false;
          return true;
        }

        function trackedMultiTouches(event) {
          return multiTouchIds
            .map(id => touchById(event.touches, id))
            .filter(Boolean)
            .map(touch => ({
              identifier: touch.identifier,
              clientX: touch.clientX,
              clientY: touch.clientY,
              point: pointFromClient(touch.clientX, touch.clientY)
            }))
            .filter(item => item.point);
        }

        function updateTwoFingerGesture(event) {
          if (event.touches.length !== 2 || multiTouchIds.length !== 2) return false;
          const tracked = trackedMultiTouches(event);
          const center = gestureCenterFromTouches(tracked);
          if (!center || !lastMultiTouchCenter || !multiTouchStartCenter) {
            clearMultiTouchGesture();
            return false;
          }

          const now = performance.now();
          const totalX = center.clientX - multiTouchStartCenter.clientX;
          const totalY = center.clientY - multiTouchStartCenter.clientY;
          const totalDistance = center.distance - multiTouchStartDistance;
          const deltaX = center.clientX - lastMultiTouchCenter.clientX;
          const deltaY = center.clientY - lastMultiTouchCenter.clientY;
          const distanceDelta = center.distance - lastMultiTouchDistance;
          lastMultiTouchCenter = center;
          lastMultiTouchDistance = center.distance;

          if (!multiTouchMode) {
            if (Math.abs(totalDistance) > 18 && Math.abs(totalDistance) > Math.hypot(totalX, totalY) * 0.7) {
              multiTouchMode = 'pinch';
            } else if (Math.abs(totalX) > 70 && Math.abs(totalX) > Math.abs(totalY) * 1.4) {
              sendGesture(totalX > 0 ? 'browserBack' : 'browserForward', center.point);
              multiTouchMode = 'history';
              multiTouchDidAct = true;
              return true;
            } else if (Math.abs(totalY) > 8 || Math.abs(deltaY) > Math.abs(deltaX)) {
              multiTouchMode = 'scroll';
            }
          }

          if (multiTouchMode === 'pinch') {
            if (Math.abs(distanceDelta) > 10) {
              sendGesture(distanceDelta > 0 ? 'zoomIn' : 'zoomOut', center.point);
            }
            return true;
          }

          if (multiTouchMode === 'scroll') {
            if (now - lastScrollAt < 16) return true;
            lastScrollAt = now;
            sendScroll(deltaX * 2.5, deltaY * 2.5, center.point);
          }
          return true;
        }

        function maybeSecondaryClick(event) {
          if (multiTouchIds.length !== 2 || multiTouchMode || multiTouchDidAct) return false;
          const elapsed = performance.now() - multiTouchStartAt;
          if (elapsed > 450 || !multiTouchStartCenter || !lastMultiTouchCenter) return false;
          const move = Math.hypot(
            lastMultiTouchCenter.clientX - multiTouchStartCenter.clientX,
            lastMultiTouchCenter.clientY - multiTouchStartCenter.clientY
          );
          const distanceChange = Math.abs(lastMultiTouchDistance - multiTouchStartDistance);
          if (move > 14 || distanceChange > 14) return false;
          sendGesture('secondaryClick', lastMultiTouchCenter.point);
          return true;
        }

        function handleTouchStart(event) {
          if (!shouldForwardInput(event)) return;
          consumeEvent(event);
          if (event.touches.length > 2) {
            if (activePointerId !== null || activeTouchId !== null) cancelPointer(lastPoint);
            clearMultiTouchGesture();
            return;
          }
          if (event.touches.length >= 2) {
            beginMultiTouchGesture(event);
            return;
          }
          if (activePointerId !== null || activeTouchId !== null || !event.changedTouches.length) return;
          const touch = event.changedTouches[0];
          const point = pointFromClient(touch.clientX, touch.clientY);
          if (!point) return;
          activeTouchId = touch.identifier;
          lastPoint = point;
          sendPointer('down', point);
        }

        function handleTouchMove(event) {
          if (event.touches.length > 2) {
            consumeEvent(event);
            clearMultiTouchGesture();
            return;
          }
          if (multiTouchIds.length >= 2 || event.touches.length >= 2) {
            consumeEvent(event);
            if (multiTouchIds.length < 2) beginMultiTouchGesture(event);
            updateTwoFingerGesture(event);
            return;
          }
          if (activeTouchId === null) {
            if (streamIsInteractive()) consumeEvent(event);
            return;
          }
          consumeEvent(event);
          const touch = touchById(event.changedTouches, activeTouchId);
          if (!touch) return;
          const point = pointFromClient(touch.clientX, touch.clientY);
          if (!point) return;
          lastPoint = point;
          sendMove(point);
        }

        function handleTouchEnd(event) {
          if (multiTouchIds.length >= 2) {
            consumeEvent(event);
            maybeSecondaryClick(event);
            if (event.touches.length < 2) clearMultiTouchGesture();
            return;
          }
          if (activeTouchId === null) {
            if (streamIsInteractive()) consumeEvent(event);
            return;
          }
          consumeEvent(event);
          const touch = touchById(event.changedTouches, activeTouchId);
          const point = touch ? pointFromClient(touch.clientX, touch.clientY) : lastPoint;
          endPointer(point);
        }

        function handleTouchCancel(event) {
          if (multiTouchIds.length >= 2) {
            consumeEvent(event);
            clearMultiTouchGesture();
            return;
          }
          if (activeTouchId === null) return;
          consumeEvent(event);
          const touch = touchById(event.changedTouches, activeTouchId);
          const point = touch ? pointFromClient(touch.clientX, touch.clientY) : lastPoint;
          cancelPointer(point);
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
          const width = Math.max(3840, Math.round(cssWidth * scale));
          const height = Math.max(2160, Math.round(cssHeight * scale));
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

        viewport.addEventListener('pointerdown', handlePointerDown, { passive: false });
        viewport.addEventListener('pointermove', handlePointerMove, { passive: false });
        viewport.addEventListener('pointerup', handlePointerUp, { passive: false });
        viewport.addEventListener('pointercancel', handlePointerCancel, { passive: false });
        viewport.addEventListener('lostpointercapture', handlePointerCancel, { passive: false });
        viewport.addEventListener('touchstart', handleTouchStart, { passive: false });
        viewport.addEventListener('touchmove', handleTouchMove, { passive: false });
        viewport.addEventListener('touchend', handleTouchEnd, { passive: false });
        viewport.addEventListener('touchcancel', handleTouchCancel, { passive: false });
        document.addEventListener('touchstart', consumeEvent, { passive: false, capture: true });
        document.addEventListener('touchmove', consumeEvent, { passive: false, capture: true });
        document.addEventListener('touchend', consumeEvent, { passive: false, capture: true });
        document.addEventListener('touchcancel', consumeEvent, { passive: false, capture: true });
        document.addEventListener('gesturestart', consumeEvent, { passive: false, capture: true });
        document.addEventListener('gesturechange', consumeEvent, { passive: false, capture: true });
        document.addEventListener('gestureend', consumeEvent, { passive: false, capture: true });
        viewport.addEventListener('click', blockSyntheticClick, { passive: false, capture: true });
        window.addEventListener('contextmenu', blockSyntheticClick, { passive: false, capture: true });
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
