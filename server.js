/**
 * Arpeggi Connect Server
 * Zero-dependency Node.js server providing:
 * 1. Static file hosting for iOS Arpeggi client and PC Receiver
 * 2. Real-time Spotify Connect relay (WebSocket + HTTP fallback)
 * 3. Subsonic CORS proxy for Navidrome integration
 * 4. Local network IP auto-detection for easy iPhone connection
 */

const http = require('http');
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const os = require('os');
const { spawn } = require('child_process');

const PORT = process.env.PORT || 8080;
const PUBLIC_DIR = path.join(__dirname, 'public');

// MIME types dictionary
const MIME_TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon',
  '.webp': 'image/webp',
  '.mp3': 'audio/mpeg',
  '.wav': 'audio/wav',
  '.aac': 'audio/aac',
  '.flac': 'audio/flac',
  '.ogg': 'audio/ogg'
};

// Device registry for Spotify Connect
const connectedClients = new Map(); // socket -> { id, name, type, ip }
let activePlaybackState = {
  activeDeviceId: 'pc-speaker-1', // Default target device
  isPlaying: false,
  currentSong: null,
  position: 0,
  duration: 0,
  volume: 0.8,
  queue: [],
  updatedAt: Date.now()
};

// Find local IPv4 address on LAN (for iPhone pairing)
function getLocalIpAddress() {
  const interfaces = os.networkInterfaces();
  for (const name of Object.keys(interfaces)) {
    for (const net of interfaces[name]) {
      if (net.family === 'IPv4' && !net.internal) {
        return net.address;
      }
    }
  }
  return 'localhost';
}

// Broadcast message to all connected WebSocket clients
function broadcast(message, excludeSocket = null) {
  const data = typeof message === 'string' ? message : JSON.stringify(message);
  for (const [socket, meta] of connectedClients.entries()) {
    if (socket !== excludeSocket && socket.readyState === 'open') {
      sendWsFrame(socket, data);
    }
  }
}

// Get registered device list
function getDeviceList() {
  const devices = [
    {
      id: 'pc-speaker-1',
      name: 'Windows PC (Speakers)',
      type: 'pc-receiver',
      isOnline: true,
      isCurrent: activePlaybackState.activeDeviceId === 'pc-speaker-1'
    }
  ];

  for (const [socket, meta] of connectedClients.entries()) {
    if (meta.type === 'pc-receiver' && meta.id !== 'pc-speaker-1') {
      devices.push({
        id: meta.id,
        name: meta.name || 'External Speaker',
        type: meta.type,
        isOnline: true,
        isCurrent: activePlaybackState.activeDeviceId === meta.id
      });
    }
  }

  return devices;
}

// Minimal native RFC 6455 WebSocket implementation (0 dependencies)
function handleWebSocketUpgrade(req, socket, head) {
  const secKey = req.headers['sec-websocket-key'];
  if (!secKey) {
    socket.destroy();
    return;
  }

  const GUID = '258EAFA5-E914-47DA-95CA-C5AB0DC85B11';
  const acceptKey = crypto.createHash('sha1').update(secKey + GUID).digest('base64');

  const headers = [
    'HTTP/1.1 101 Switching Protocols',
    'Upgrade: websocket',
    'Connection: Upgrade',
    `Sec-WebSocket-Accept: ${acceptKey}`
  ];

  socket.write(headers.join('\r\n') + '\r\n\r\n');
  socket.readyState = 'open';

  // Client metadata
  const clientId = 'client-' + Math.random().toString(36).substring(2, 9);
  connectedClients.set(socket, {
    id: clientId,
    name: 'Unknown Client',
    type: 'unknown',
    ip: req.socket.remoteAddress
  });

  // Welcome message with state & devices
  sendWsFrame(socket, JSON.stringify({
    type: 'INIT',
    clientId,
    devices: getDeviceList(),
    state: activePlaybackState
  }));

  // Handle incoming data frames
  let buffer = Buffer.alloc(0);
  socket.on('data', (chunk) => {
    buffer = Buffer.concat([buffer, chunk]);
    while (buffer.length >= 2) {
      const byte1 = buffer[0];
      const byte2 = buffer[1];
      const opcode = byte1 & 0x0f;
      const isMasked = (byte2 & 0x80) !== 0;
      let payloadLen = byte2 & 0x7f;
      let offset = 2;

      if (payloadLen === 126) {
        if (buffer.length < 4) return;
        payloadLen = buffer.readUInt16BE(2);
        offset = 4;
      } else if (payloadLen === 127) {
        if (buffer.length < 10) return;
        payloadLen = Number(buffer.readBigUInt64BE(2));
        offset = 10;
      }

      let mask = null;
      if (isMasked) {
        if (buffer.length < offset + 4) return;
        mask = buffer.subarray(offset, offset + 4);
        offset += 4;
      }

      if (buffer.length < offset + payloadLen) return;

      const payload = buffer.subarray(offset, offset + payloadLen);
      buffer = buffer.subarray(offset + payloadLen);

      if (isMasked && mask) {
        for (let i = 0; i < payload.length; i++) {
          payload[i] ^= mask[i % 4];
        }
      }

      // Close opcode
      if (opcode === 0x08) {
        socket.destroy();
        return;
      }
      // Ping opcode
      if (opcode === 0x09) {
        sendWsPong(socket, payload);
        continue;
      }
      // Text frame
      if (opcode === 0x01) {
        try {
          const messageStr = payload.toString('utf8');
          const message = JSON.parse(messageStr);
          processClientMessage(socket, message);
        } catch (err) {
          console.error('Error processing WS frame:', err.message);
        }
      }
    }
  });

  socket.on('close', () => {
    connectedClients.delete(socket);
    broadcast({ type: 'DEVICES_UPDATE', devices: getDeviceList() });
  });

  socket.on('error', () => {
    connectedClients.delete(socket);
  });
}

// Send unmasked WebSocket text frame
function sendWsFrame(socket, text) {
  if (socket.destroyed || socket.readyState !== 'open') return;
  const payload = Buffer.from(text, 'utf8');
  const length = payload.length;
  let header;

  if (length <= 125) {
    header = Buffer.from([0x81, length]);
  } else if (length <= 65535) {
    header = Buffer.alloc(4);
    header[0] = 0x81;
    header[1] = 126;
    header.writeUInt16BE(length, 2);
  } else {
    header = Buffer.alloc(10);
    header[0] = 0x81;
    header[1] = 127;
    header.writeBigUInt64BE(BigInt(length), 2);
  }

  try {
    socket.write(Buffer.concat([header, payload]));
  } catch (err) {
    console.error('Failed to send WS frame:', err.message);
  }
}

function sendWsPong(socket, payload) {
  const header = Buffer.from([0x8a, payload.length]);
  try {
    socket.write(Buffer.concat([header, payload]));
  } catch (err) {}
}

// Dispatch actions & state updates
function processClientMessage(socket, message) {
  const clientMeta = connectedClients.get(socket);
  if (!clientMeta) return;

  switch (message.type) {
    case 'REGISTER':
      clientMeta.id = message.id || clientMeta.id;
      clientMeta.name = message.name || clientMeta.name;
      clientMeta.type = message.clientType || 'mobile-controller';
      broadcast({ type: 'DEVICES_UPDATE', devices: getDeviceList() });
      break;

    case 'SELECT_DEVICE':
      activePlaybackState.activeDeviceId = message.deviceId;
      broadcast({
        type: 'DEVICE_CHANGED',
        activeDeviceId: message.deviceId,
        state: activePlaybackState
      });
      break;

    case 'STATE_SYNC':
      // Update receiver state
      if (message.state) {
        activePlaybackState = {
          ...activePlaybackState,
          ...message.state,
          updatedAt: Date.now()
        };
        // Broadcast mirrored state to other controllers
        broadcast({
          type: 'STATE_UPDATE',
          state: activePlaybackState
        }, socket);
      }
      break;

    case 'COMMAND':
      // Relay command (PLAY, PAUSE, SEEK, VOLUME, NEXT, PREV) to target device
      broadcast({
        type: 'COMMAND',
        command: message.command,
        payload: message.payload,
        senderId: clientMeta.id,
        targetDeviceId: message.targetDeviceId || activePlaybackState.activeDeviceId
      });
      break;

    case 'TRANSFER_PLAYBACK':
      activePlaybackState.activeDeviceId = message.targetDeviceId;
      if (message.song) activePlaybackState.currentSong = message.song;
      if (message.position !== undefined) activePlaybackState.position = message.position;
      if (message.isPlaying !== undefined) activePlaybackState.isPlaying = message.isPlaying;
      if (message.queue) activePlaybackState.queue = message.queue;
      activePlaybackState.updatedAt = Date.now();

      broadcast({
        type: 'TRANSFER_PLAYBACK',
        targetDeviceId: message.targetDeviceId,
        state: activePlaybackState
      });
      break;

    default:
      console.log('Unhandled WS message type:', message.type);
  }
}

// Persistent Windows CoreAudio worker for fast PC / DAC master volume control
let winAudioWorker = null;
let winAudioBuffer = '';
let winAudioQueue = [];

const WIN_AUDIO_PS_SCRIPT = `
$ErrorActionPreference = 'Stop'
$cs = @'
using System;
using System.Runtime.InteropServices;

[Guid("5CDF2C82-841E-4546-9722-0CF74078229A"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioEndpointVolume {
    int RegisterControlChangeNotify(IntPtr pNotify);
    int UnregisterControlChangeNotify(IntPtr pNotify);
    int GetChannelCount(out uint pnChannelCount);
    int SetMasterVolumeLevel(float fLevelDB, ref Guid pguidEventContext);
    int SetMasterVolumeLevelScalar(float fLevel, ref Guid pguidEventContext);
    int GetMasterVolumeLevel(out float pfLevelDB);
    int GetMasterVolumeLevelScalar(out float pfLevel);
    int SetChannelVolumeLevel(uint nChannel, float fLevelDB, ref Guid pguidEventContext);
    int SetChannelVolumeLevelScalar(uint nChannel, float fLevel, ref Guid pguidEventContext);
    int GetChannelVolumeLevel(uint nChannel, out float pfLevelDB);
    int GetChannelVolumeLevelScalar(uint nChannel, out float pfLevel);
    int SetMute([MarshalAs(UnmanagedType.Bool)] bool bMute, ref Guid pguidEventContext);
    int GetMute(out bool pbMute);
    int GetVolumeStepInfo(out uint pnStep, out uint pnStepCount);
    int VolumeStepUp(ref Guid pguidEventContext);
    int VolumeStepDown(ref Guid pguidEventContext);
    int QueryHardwareSupport(out uint pdwHardwareSupportMask);
    int GetVolumeRange(out float pflMindB, out float pflMaxdB, out float pflIncrementdB);
}

[StructLayout(LayoutKind.Sequential)]
struct PROPERTYKEY {
    public Guid fmtid;
    public uint pid;
}

[StructLayout(LayoutKind.Explicit)]
struct PROPVARIANT {
    [FieldOffset(0)] public ushort vt;
    [FieldOffset(8)] public IntPtr pwszVal;
}

[Guid("886d8eeb-8cf2-4446-8d02-cdba1dbdcf99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IPropertyStore {
    int GetCount(out uint cProps);
    int GetAt(uint iProp, out PROPERTYKEY pkey);
    int GetValue(ref PROPERTYKEY key, out PROPVARIANT pv);
    int SetValue(ref PROPERTYKEY key, ref PROPVARIANT propvar);
    int Commit();
}

[Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDevice {
    int Activate(ref Guid iid, int dwClsCtx, IntPtr pActivationParams, [MarshalAs(UnmanagedType.IUnknown)] out object ppInterface);
    int OpenPropertyStore(int stgmAccess, out IPropertyStore ppProperties);
    int GetId([MarshalAs(UnmanagedType.LPWStr)] out string ppstrId);
    int GetState(out int pdwState);
}

[Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDeviceEnumerator {
    int EnumAudioEndpoints(int dataFlow, int dwStateMask, out IntPtr ppDevices);
    int GetDefaultAudioEndpoint(int dataFlow, int role, out IMMDevice ppEndpoint);
}

[ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")]
class MMDeviceEnumeratorComObject { }

public class WinAudioHelper {
    static IMMDevice GetDefaultDevice() {
        var enumerator = (IMMDeviceEnumerator)new MMDeviceEnumeratorComObject();
        IMMDevice dev;
        enumerator.GetDefaultAudioEndpoint(0, 1, out dev);
        return dev;
    }
    static IAudioEndpointVolume GetEndpoint(IMMDevice dev) {
        var iid = typeof(IAudioEndpointVolume).GUID;
        object o;
        dev.Activate(ref iid, 23, IntPtr.Zero, out o);
        return (IAudioEndpointVolume)o;
    }
    public static string GetStateJson() {
        var dev = GetDefaultDevice();
        var epv = GetEndpoint(dev);
        float vol;
        bool muted;
        epv.GetMasterVolumeLevelScalar(out vol);
        epv.GetMute(out muted);
        string name = "Windows Audio / DAC";
        try {
            IPropertyStore store;
            dev.OpenPropertyStore(0, out store);
            var key = new PROPERTYKEY { fmtid = new Guid("a45c254e-df1c-4efd-8020-67d146a850e0"), pid = 14 };
            PROPVARIANT pv;
            store.GetValue(ref key, out pv);
            if (pv.vt == 31 && pv.pwszVal != IntPtr.Zero) {
                name = Marshal.PtrToStringUni(pv.pwszVal) ?? name;
            }
        } catch {}
        string safeName = name.Replace("\\\\", "\\\\\\\\").Replace("\\"", "\\\\\\"");
        return String.Format(System.Globalization.CultureInfo.InvariantCulture,
            "{{\\"ok\\":true,\\"volume\\":{0:0.0000},\\"muted\\":{1},\\"deviceName\\":\\"{2}\\"}}",
            vol, muted ? "true" : "false", safeName);
    }
    public static string SetVolume(float level) {
        var dev = GetDefaultDevice();
        var epv = GetEndpoint(dev);
        Guid g = Guid.Empty;
        float clamped = Math.Max(0f, Math.Min(1f, level));
        epv.SetMasterVolumeLevelScalar(clamped, ref g);
        return GetStateJson();
    }
}
'@
Add-Type -TypeDefinition $cs
while (($line = [Console]::In.ReadLine()) -ne $null) {
    $trimmed = $line.Trim()
    if (-not $trimmed) { continue }
    try {
        if ($trimmed -eq 'GET') {
            [Console]::Out.WriteLine([WinAudioHelper]::GetStateJson())
        } elseif ($trimmed.StartsWith('SET ')) {
            $val = [float]::Parse($trimmed.Substring(4), [System.Globalization.CultureInfo]::InvariantCulture)
            [Console]::Out.WriteLine([WinAudioHelper]::SetVolume($val))
        } else {
            [Console]::Out.WriteLine('{"ok":false,"error":"Unknown command"}')
        }
    } catch {
        $msg = $_.Exception.Message -replace '\\\\','\\\\' -replace '"','\\"' -replace "[\\r\\n]+",' '
        [Console]::Out.WriteLine("{""ok"":false,""error"":""$msg""}")
    }
    [Console]::Out.Flush()
}
`;

function ensureWinAudioWorker() {
  if (process.platform !== 'win32') {
    throw new Error('System DAC volume control is only supported on Windows host');
  }
  if (winAudioWorker && !winAudioWorker.killed) {
    return winAudioWorker;
  }
  const encoded = Buffer.from(WIN_AUDIO_PS_SCRIPT, 'utf16le').toString('base64');
  winAudioWorker = spawn('powershell.exe', ['-NoProfile', '-NonInteractive', '-EncodedCommand', encoded], {
    stdio: ['pipe', 'pipe', 'pipe']
  });
  winAudioBuffer = '';

  winAudioWorker.stdout.on('data', (chunk) => {
    winAudioBuffer += chunk.toString('utf8');
    let nlIdx;
    while ((nlIdx = winAudioBuffer.indexOf('\n')) !== -1) {
      const line = winAudioBuffer.slice(0, nlIdx).trim();
      winAudioBuffer = winAudioBuffer.slice(nlIdx + 1);
      if (!line) continue;
      const pending = winAudioQueue.shift();
      if (pending) {
        try {
          pending.resolve(JSON.parse(line));
        } catch (err) {
          pending.reject(new Error('Invalid audio worker response: ' + line));
        }
      }
    }
  });

  winAudioWorker.on('exit', () => {
    winAudioWorker = null;
    while (winAudioQueue.length > 0) {
      const pending = winAudioQueue.shift();
      pending.reject(new Error('Windows audio worker exited'));
    }
  });

  return winAudioWorker;
}

function sendWinAudioCommand(cmd) {
  return new Promise((resolve, reject) => {
    try {
      const worker = ensureWinAudioWorker();
      winAudioQueue.push({ resolve, reject });
      worker.stdin.write(cmd + '\n');
    } catch (e) {
      reject(e);
    }
  });
}

// HTTP Server
const server = http.createServer(async (req, res) => {
  // Add CORS headers for all requests
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization');

  if (req.method === 'OPTIONS') {
    res.writeHead(204);
    res.end();
    return;
  }

  const parsedUrl = new URL(req.url, `http://${req.headers.host}`);
  const pathname = parsedUrl.pathname;

  // REST API Endpoints for Connect
  if (pathname === '/api/devices') {
    res.writeHead(200, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({ devices: getDeviceList(), activeDeviceId: activePlaybackState.activeDeviceId }));
    return;
  }

  if (pathname === '/api/state') {
    if (req.method === 'POST') {
      let body = '';
      req.on('data', chunk => (body += chunk));
      req.on('end', () => {
        try {
          const data = JSON.parse(body);
          activePlaybackState = { ...activePlaybackState, ...data, updatedAt: Date.now() };
          broadcast({ type: 'STATE_UPDATE', state: activePlaybackState });
          res.writeHead(200, { 'Content-Type': 'application/json' });
          res.end(JSON.stringify({ success: true, state: activePlaybackState }));
        } catch (e) {
          res.writeHead(400, { 'Content-Type': 'application/json' });
          res.end(JSON.stringify({ error: e.message }));
        }
      });
      return;
    }
    res.writeHead(200, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify(activePlaybackState));
    return;
  }

  // Network Info API (for QR code & pairing url)
  if (pathname === '/api/info') {
    const localIp = getLocalIpAddress();
    res.writeHead(200, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({
      port: PORT,
      localIp,
      mobileUrl: `http://${localIp}:${PORT}/`,
      receiverUrl: `http://${localIp}:${PORT}/receiver.html`
    }));
    return;
  }

  // Windows System / DAC Master Volume API (for Jukebox hardware/DAC volume control)
  if (pathname === '/api/system-volume') {
    if (req.method === 'POST') {
      let body = '';
      req.on('data', chunk => (body += chunk));
      req.on('end', async () => {
        try {
          const data = JSON.parse(body || '{}');
          if (typeof data.volume !== 'number' || Number.isNaN(data.volume)) {
            res.writeHead(400, { 'Content-Type': 'application/json' });
            res.end(JSON.stringify({ ok: false, error: 'Missing numeric "volume" (0.0 - 1.0)' }));
            return;
          }
          const clamped = Math.max(0, Math.min(1, data.volume));
          const result = await sendWinAudioCommand(`SET ${clamped.toFixed(4)}`);
          res.writeHead(200, { 'Content-Type': 'application/json' });
          res.end(JSON.stringify(result));
        } catch (e) {
          res.writeHead(500, { 'Content-Type': 'application/json' });
          res.end(JSON.stringify({ ok: false, error: e.message }));
        }
      });
      return;
    }

    try {
      const result = await sendWinAudioCommand('GET');
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify(result));
    } catch (e) {
      res.writeHead(500, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ ok: false, error: e.message }));
    }
    return;
  }

  // Subsonic Proxy Endpoint (bypasses browser CORS & mixed-content restrictions)
  if (pathname.startsWith('/api/proxy')) {
    const targetUrl = parsedUrl.searchParams.get('url');
    if (!targetUrl) {
      res.writeHead(400, { 'Content-Type': 'text/plain' });
      res.end('Missing "url" parameter');
      return;
    }

    try {
      const proxyReq = http.request(targetUrl, { method: req.method, headers: req.headers }, (proxyRes) => {
        res.writeHead(proxyRes.statusCode, proxyRes.headers);
        proxyRes.pipe(res);
      });
      proxyReq.on('error', (err) => {
        res.writeHead(502, { 'Content-Type': 'text/plain' });
        res.end(`Proxy error: ${err.message}`);
      });
      req.pipe(proxyReq);
    } catch (err) {
      res.writeHead(500, { 'Content-Type': 'text/plain' });
      res.end(`Proxy exception: ${err.message}`);
    }
    return;
  }

  // Static File Serving
  let filePath = path.join(PUBLIC_DIR, pathname === '/' ? 'index.html' : pathname);

  // Security: prevent directory traversal
  if (!filePath.startsWith(PUBLIC_DIR)) {
    res.writeHead(403, { 'Content-Type': 'text/plain' });
    res.end('Access Denied');
    return;
  }

  fs.stat(filePath, (err, stats) => {
    if (err || !stats.isFile()) {
      // Fallback for SPA routing
      filePath = path.join(PUBLIC_DIR, 'index.html');
    }

    const ext = path.extname(filePath).toLowerCase();
    const contentType = MIME_TYPES[ext] || 'application/octet-stream';

    // Support HTTP Range requests for smooth audio streaming/scrubbing
    const range = req.headers.range;
    if (range && (ext === '.mp3' || ext === '.wav' || ext === '.flac')) {
      const fileSize = fs.statSync(filePath).size;
      const parts = range.replace(/bytes=/, '').split('-');
      const start = parseInt(parts[0], 10);
      const end = parts[1] ? parseInt(parts[1], 10) : fileSize - 1;
      const chunksize = end - start + 1;
      const file = fs.createReadStream(filePath, { start, end });

      res.writeHead(206, {
        'Content-Range': `bytes ${start}-${end}/${fileSize}`,
        'Accept-Ranges': 'bytes',
        'Content-Length': chunksize,
        'Content-Type': contentType
      });
      file.pipe(res);
      return;
    }

    fs.readFile(filePath, (readErr, content) => {
      if (readErr) {
        res.writeHead(404, { 'Content-Type': 'text/plain' });
        res.end('Not Found');
        return;
      }
      res.writeHead(200, { 'Content-Type': contentType });
      res.end(content);
    });
  });
});

// Attach WebSocket upgrade listener
server.on('upgrade', (req, socket, head) => {
  handleWebSocketUpgrade(req, socket, head);
});

server.listen(PORT, '0.0.0.0', () => {
  const localIp = getLocalIpAddress();
  console.log('====================================================');
  console.log('  🎵 Arpeggi Subsonic Music Player & Spotify Connect');
  console.log('====================================================');
  console.log(`  🖥️  PC Speaker Receiver: http://localhost:${PORT}/receiver.html`);
  console.log(`  📱  iOS / Mobile Player: http://${localIp}:${PORT}/`);
  console.log('====================================================');
  console.log('  Connect your iPhone and PC to the same Wi-Fi network.');
  console.log('  Open the Mobile URL on iPhone Safari -> "Add to Home Screen"');
  console.log('====================================================\n');
});
