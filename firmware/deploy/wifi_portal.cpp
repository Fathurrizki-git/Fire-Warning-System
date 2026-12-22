#include "wifi_portal.h"
#include "wifi_portal_assets.h"
#include "secrets.h"

#include <WiFi.h>
#include <Preferences.h>
#include <ArduinoJson.h>

// ============================================================================
// Antarmuka HTML + CSS + JS Polos (Selaras dengan Desain Halaman Login PT KTI)
// Memakai aset /logo.png (PT KTI) & /bg.jpg (Mesh Gradient) dari Flash PROGMEM
// ============================================================================
static const char PORTAL_HTML[] PROGMEM = R"rawliteral(<!doctype html>
<html lang="id">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">
<meta name="color-scheme" content="light only">
<meta name="supported-color-schemes" content="light">
<title>Konfigurasi Wi-Fi — PT Krakatau Tirta Industri</title>
<style>
:root{color-scheme:only light}
*{box-sizing:border-box;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif}
html,body{margin:0;padding:0;min-height:100vh;color:#0f172a;background-color:#eaf2fb}
body{
  background:#eaf2fb url('/bg.jpg') center/cover fixed no-repeat;
  display:flex;flex-direction:column;align-items:center;justify-content:space-between;
  padding:46px 26px 24px;
}
.main{width:100%;max-width:380px;margin:auto 0}
.logo{display:flex;justify-content:center;margin:0 0 42px}
.logo img{height:54px;width:auto;max-width:240px;display:block}
h1{margin:0 0 4px;font-size:25px;font-weight:800;letter-spacing:-.3px;color:#0f172a}
.sub{margin:0 0 28px;font-size:13.5px;font-weight:500;color:#334155}
.field-group{margin-bottom:18px;position:relative}
.lbl-row{display:flex;align-items:center;justify-content:space-between;margin-bottom:8px}
.lbl{font-size:13.5px;font-weight:700;color:#0f172a}
.scan-link{
  border:0;background:transparent;padding:0;color:#0369a1;
  font-size:12.5px;font-weight:700;cursor:pointer;
}
.scan-link:disabled{opacity:.55;cursor:wait}
.pill-box{
  display:flex;align-items:center;gap:10px;height:52px;padding:0 18px;
  border-radius:999px;border:1.5px solid #1e293b;
  background:rgba(255,255,255,.32);transition:border-color .15s,background .15s;
}
.pill-box:focus-within{border-color:#0284c7;background:rgba(255,255,255,.55)}
.pill-box input{
  flex:1;min-width:0;border:0;outline:0;background:transparent;
  font-size:14.5px;color:#0f172a;font-weight:500;
}
.pill-box input::placeholder{color:#64748b;font-weight:400}
.ico-btn{
  border:0;background:transparent;padding:4px;display:inline-flex;
  align-items:center;justify-content:center;cursor:pointer;color:#1e293b;
}
.ico-static{display:inline-flex;align-items:center;color:#1e293b;flex-shrink:0}
.nets{
  display:none;margin-top:8px;max-height:190px;overflow-y:auto;
  border-radius:16px;border:1.2px solid rgba(30,41,59,.22);
  background:rgba(255,255,255,.86);backdrop-filter:blur(8px);
  -webkit-backdrop-filter:blur(8px);padding:6px;
  box-shadow:0 10px 26px rgba(15,23,42,.10);
}
.nets.show{display:block}
.net{
  display:flex;align-items:center;justify-content:space-between;gap:8px;
  padding:10px 12px;border-radius:11px;cursor:pointer;font-size:13.5px;
  font-weight:600;color:#0f172a;
}
.net:hover,.net:active{background:rgba(2,132,199,.12)}
.net small{font-size:11.5px;color:#475569;font-weight:600;white-space:nowrap}
.net-empty{padding:10px 12px;font-size:12.5px;color:#475569;text-align:center}
.aux-row{display:flex;justify-content:flex-end;margin:-6px 2px 24px}
.aux-link{
  border:0;background:transparent;padding:4px 0;color:#0f172a;
  font-size:12.5px;font-weight:700;cursor:pointer;
}
.btn-main{
  width:100%;height:52px;border:0;border-radius:14px;
  background:#1d243b;color:#ffffff;font-size:15.5px;font-weight:700;
  cursor:pointer;box-shadow:0 8px 20px rgba(29,36,59,.22);transition:opacity .15s;
}
.btn-main:active{opacity:.88}
.btn-main:disabled{opacity:.55;cursor:wait}
.msg{
  margin-top:14px;padding:11px 14px;border-radius:12px;font-size:12.5px;
  font-weight:600;display:none;line-height:1.45;
}
.msg.show{display:block}
.msg.info{background:rgba(255,255,255,.78);color:#0369a1;border:1px solid rgba(2,132,199,.35)}
.msg.ok{background:rgba(255,255,255,.85);color:#15803d;border:1px solid rgba(22,163,74,.4)}
.msg.err{background:rgba(255,255,255,.85);color:#b91c1c;border:1px solid rgba(220,38,38,.4)}
.foot{
  width:100%;text-align:center;font-size:12px;font-weight:500;
  color:#334155;padding-top:28px;
}
</style>
</head>
<body>
<div class="main">
  <div class="logo">
    <img src="/logo.png" alt="PT Krakatau Tirta Industri">
  </div>

  <h1>Konfigurasi Wi-Fi</h1>
  <p class="sub">Early Fire Warning System</p>

  <form id="wifiForm" onsubmit="saveWifi(event)">
    <div class="field-group">
      <div class="lbl-row">
        <label class="lbl" for="ssid">Nama Wi-Fi</label>
        <button class="scan-link" id="scanBtn" type="button" onclick="scanWifi()">Pindai Wi-Fi</button>
      </div>
      <div class="pill-box">
        <input id="ssid" name="ssid" maxlength="32" required autocomplete="off" placeholder="Pilih atau ketik nama Wi-Fi">
        <button class="ico-btn" type="button" title="Pindai Wi-Fi" onclick="scanWifi()">
          <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round">
            <path d="M5 12.55a11 11 0 0 1 14.08 0"/>
            <path d="M1.42 9a16 16 0 0 1 21.16 0"/>
            <path d="M8.53 16.11a6 6 0 0 1 6.95 0"/>
            <circle cx="12" cy="20" r="1.2" fill="currentColor"/>
          </svg>
        </button>
      </div>
      <div class="nets" id="netList"></div>
    </div>

    <div class="field-group">
      <div class="lbl-row">
        <label class="lbl" for="pass">Password</label>
      </div>
      <div class="pill-box">
        <span class="ico-static">
          <svg width="18" height="18" viewBox="0 0 24 24" fill="currentColor">
            <path d="M17 9h-1V7a4 4 0 0 0-8 0v2H7a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-8a2 2 0 0 0-2-2zm-7-2a2 2 0 1 1 4 0v2h-4V7z"/>
          </svg>
        </span>
        <input id="pass" name="pass" type="password" maxlength="64" placeholder="Masukkan password">
        <button class="ico-btn" type="button" id="pwBtn" title="Lihat password" onclick="togglePw()">
          <svg id="eyeIco" width="20" height="20" viewBox="0 0 24 24" fill="currentColor">
            <path d="M12 5C6.5 5 2 9.5 1 12c1 2.5 5.5 7 11 7s10-4.5 11-7c-1-2.5-5.5-7-11-7zm0 11a4 4 0 1 1 0-8 4 4 0 0 1 0 8zm0-6.2a2.2 2.2 0 1 0 0 4.4 2.2 2.2 0 0 0 0-4.4z"/>
          </svg>
        </button>
      </div>
    </div>

    <div class="aux-row" id="resetRow" style="display:none">
      <button class="aux-link" type="button" onclick="resetWifi()">Hapus Wi-Fi Tersimpan</button>
    </div>

    <button class="btn-main" id="saveBtn" type="submit" style="margin-top:10px">Hubungkan</button>
  </form>

  <div class="msg" id="msgBox"></div>
</div>

<div class="foot">&copy; 2026 PT Krakatau Tirta Industri</div>

<script>
const $=id=>document.getElementById(id);
function togglePw(){
  const p=$('pass'),show=p.type==='password';
  p.type=show?'text':'password';
  $('eyeIco').style.opacity=show?'0.45':'1';
}
function showMsg(txt,cls){
  const m=$('msgBox');m.textContent=txt;m.className='msg show '+cls;
}
function pickSsid(name){
  $('ssid').value=name;
  $('netList').classList.remove('show');
  $('pass').focus();
}
async function loadSaved(){
  try{
    const r=await fetch('/api/status');const d=await r.json();
    if(d.save_enabled)$('resetRow').style.display='flex';
    if(!$('ssid').value && d.saved_ssid)$('ssid').value=d.saved_ssid;
    if(d.connected){
      showMsg('Terhubung ke "'+d.ssid+'" (IP: '+d.ip+').','ok');
    }
  }catch(e){}
}
async function scanWifi(){
  const b=$('scanBtn'),list=$('netList');
  b.disabled=true;b.textContent='Memindai...';
  list.classList.add('show');
  list.innerHTML='<div class="net-empty">Memindai jaringan Wi-Fi...</div>';
  try{
    for(let i=0;i<10;i++){
      const r=await fetch('/api/scan');const d=await r.json();
      if(d.scanning){await new Promise(ok=>setTimeout(ok,700));continue;}
      if(!d.networks||!d.networks.length){
        list.innerHTML='<div class="net-empty">Tidak ada jaringan Wi-Fi ditemukan.</div>';
      }else{
        list.innerHTML='';
        d.networks.forEach(n=>{
          const el=document.createElement('div');el.className='net';
          el.onclick=()=>pickSsid(n.ssid);
          const s1=document.createElement('span');s1.textContent=n.ssid;
          const s2=document.createElement('small');s2.textContent=(n.enc?'🔒 ':'')+n.rssi+' dBm';
          el.append(s1,s2);list.appendChild(el);
        });
      }
      break;
    }
  }catch(e){
    list.innerHTML='<div class="net-empty" style="color:#b91c1c">Gagal memindai Wi-Fi.</div>';
  }
  b.disabled=false;b.textContent='Pindai Wi-Fi';
}
async function saveWifi(ev){
  ev.preventDefault();
  const ssid=$('ssid').value.trim(),pass=$('pass').value;
  if(!ssid){showMsg('Nama Wi-Fi wajib diisi.','err');return;}
  $('netList').classList.remove('show');
  $('saveBtn').disabled=true;
  showMsg('Menghubungkan ke "'+ssid+'"...','info');
  try{
    const r=await fetch('/api/save',{
      method:'POST',headers:{'Content-Type':'application/x-www-form-urlencoded'},
      body:'ssid='+encodeURIComponent(ssid)+'&pass='+encodeURIComponent(pass)
    });
    const d=await r.json();
    if(!d.ok){showMsg(d.msg||'Gagal menyimpan.','err');$('saveBtn').disabled=false;return;}
    for(let i=0;i<15;i++){
      await new Promise(ok=>setTimeout(ok,1000));
      const sr=await fetch('/api/status');const st=await sr.json();
      if(st.connected){
        showMsg('Berhasil tersambung ke "'+st.ssid+'" (IP: '+st.ip+').','ok');
        $('saveBtn').disabled=false;return;
      }
    }
    showMsg('Gagal terhubung. Periksa nama Wi-Fi 2.4 GHz dan password.','err');
  }catch(e){showMsg('Koneksi ke portal terputus.','err');}
  $('saveBtn').disabled=false;
}
async function resetWifi(){
  if(!confirm('Hapus Wi-Fi yang tersimpan di perangkat?'))return;
  await fetch('/api/reset-wifi',{method:'POST'});
  $('ssid').value='';$('pass').value='';
  showMsg('Wi-Fi tersimpan telah dihapus.','info');
}
loadSaved();
</script>
</body>
</html>)rawliteral";

void WiFiPortal::begin() {
  WiFi.persistent(WIFI_SAVE_CREDENTIALS);
  WiFi.mode(WIFI_STA);
  WiFi.setSleep(false); // Jaga stabilitas antena eksternal ESP32-WROOM-32U
  WiFi.setAutoReconnect(true);

  registerRoutes();

  const uint32_t nowMs = millis();
  _disconnectedMs = nowMs;

  if (!WIFI_SAVE_CREDENTIALS) {
    // Mode non-persisten: bersihkan sisa kredensial lama & langsung buka AP setiap restart
    clearCredentials();
    Serial.println("[WIFI] Mode non-persisten aktif -> langsung membuka Access Point.");
    startPortal(nowMs);
    return;
  }

  loadCredentials();
  if (_hasCreds) {
    beginStaConnect(nowMs);
  } else {
    Serial.println("[WIFI] Belum ada kredensial Wi-Fi tersimpan -> membuka Portal Setup.");
    startPortal(nowMs);
  }
}

void WiFiPortal::loadCredentials() {
  Preferences prefs;
  if (prefs.begin("efw_wifi", true)) {
    _ssid = prefs.getString("ssid", "");
    _pass = prefs.getString("pass", "");
    prefs.end();
  }

#if defined(WIFI_SSID) && defined(WIFI_PASSWORD)
  // Fallback opsional ke secrets.h apabila NVS masih kosong
  if (_ssid.length() == 0 && strcmp(WIFI_SSID, "NAMA_WIFI_PANEL") != 0 && strlen(WIFI_SSID) > 0) {
    _ssid = WIFI_SSID;
    _pass = WIFI_PASSWORD;
  }
#endif
  _hasCreds = (_ssid.length() > 0);
}

void WiFiPortal::saveCredentials(const String &ssid, const String &pass) {
  _ssid     = ssid;
  _pass     = pass;
  _hasCreds = (_ssid.length() > 0);

  if (WIFI_SAVE_CREDENTIALS) {
    Preferences prefs;
    if (prefs.begin("efw_wifi", false)) {
      prefs.putString("ssid", _ssid);
      prefs.putString("pass", _pass);
      prefs.end();
    }
    Serial.printf("[WIFI-NVS] Kredensial disimpan ke Flash -> SSID: '%s'\n", _ssid.c_str());
  } else {
    Serial.printf("[WIFI-RAM] Menghubungkan (tidak disimpan ke Flash) -> SSID: '%s'\n", _ssid.c_str());
  }
}

void WiFiPortal::clearCredentials() {
  _ssid     = "";
  _pass     = "";
  _hasCreds = false;

  Preferences prefs;
  if (prefs.begin("efw_wifi", false)) {
    prefs.clear();
    prefs.end();
  }
  WiFi.disconnect(false, true);
  Serial.println("[WIFI-NVS] Kredensial Wi-Fi tersimpan dihapus.");
}

void WiFiPortal::beginStaConnect(uint32_t nowMs) {
  if (!_hasCreds) return;
  _lastRetryMs = nowMs;
  WiFi.begin(_ssid.c_str(), _pass.c_str());
  Serial.printf("[WIFI] Menghubungkan ke '%s'...\n", _ssid.c_str());
}

bool WiFiPortal::isWifiConnected() const {
  return WiFi.status() == WL_CONNECTED;
}

void WiFiPortal::startPortal(uint32_t nowMs) {
  if (_portalActive) {
    _portalStartMs = nowMs;
    return;
  }

  WiFi.mode(WIFI_AP_STA);
  if (strlen(WIFI_AP_PASS) >= 8) {
    WiFi.softAP(WIFI_AP_SSID, WIFI_AP_PASS);
  } else {
    WiFi.softAP(WIFI_AP_SSID);
  }

  _dns.setErrorReplyCode(DNSReplyCode::NoError);
  _dns.start(53, "*", WiFi.softAPIP());
  _server.begin();

  _portalActive     = true;
  _autoPortalOpened = true;
  _portalStartMs    = nowMs;
  _connectedInApMs  = 0;

  Serial.printf("[PORTAL] Wi-Fi Manager aktif! SSID AP: '%s' | IP: http://%s\n",
                WIFI_AP_SSID, WiFi.softAPIP().toString().c_str());
}

void WiFiPortal::stopPortal() {
  if (!_portalActive) return;

  _dns.stop();
  _server.stop();
  WiFi.softAPdisconnect(true);
  WiFi.mode(WIFI_STA);
  if (_hasCreds && !isWifiConnected()) {
    WiFi.begin(_ssid.c_str(), _pass.c_str());
  }

  _portalActive     = false;
  _autoPortalOpened = false;
  _connectedInApMs  = 0;
  Serial.println("[PORTAL] Wi-Fi Manager ditutup, kembali ke mode STA.");
}

void WiFiPortal::registerRoutes() {
  _server.on("/", HTTP_GET, [this]() {
    _server.sendHeader("Cache-Control", "no-cache");
    _server.send_P(200, "text/html; charset=utf-8", PORTAL_HTML);
  });

  _server.on("/logo.png", HTTP_GET, [this]() {
    _server.sendHeader("Cache-Control", "public, max-age=86400");
    _server.send_P(200, "image/png", reinterpret_cast<const char *>(ASSET_LOGO_PNG), ASSET_LOGO_PNG_LEN);
  });

  _server.on("/bg.jpg", HTTP_GET, [this]() {
    _server.sendHeader("Cache-Control", "public, max-age=86400");
    _server.send_P(200, "image/jpeg", reinterpret_cast<const char *>(ASSET_BG_JPG), ASSET_BG_JPG_LEN);
  });

  _server.on("/api/status", HTTP_GET, [this]() {
#if ARDUINOJSON_VERSION_MAJOR >= 7
    JsonDocument doc;
#else
    StaticJsonDocument<384> doc;
#endif
    doc["device_code"]  = EFW_DEVICE_CODE;
    doc["save_enabled"] = WIFI_SAVE_CREDENTIALS;
    doc["connected"]    = isWifiConnected();
    doc["ssid"]         = isWifiConnected() ? WiFi.SSID() : "";
    doc["ip"]           = isWifiConnected() ? WiFi.localIP().toString() : "";
    doc["saved_ssid"]   = _ssid;
    doc["ap_ip"]        = WiFi.softAPIP().toString();
    doc["panel_status"] = statusToStr(_lastEval.confirmed);
    doc["temp_c"]       = _lastSample.temperatureC;
    doc["relay_on"]     = _lastRelayOn;

    String out;
    serializeJson(doc, out);
    _server.send(200, "application/json", out);
  });

  _server.on("/api/scan", HTTP_GET, [this]() {
    int n = WiFi.scanComplete();
    if (n == WIFI_SCAN_FAILED) {
      WiFi.scanNetworks(true, false); // Scan asinkron non-blocking
      _scanRunning = true;
      _server.send(200, "application/json", "{\"scanning\":true,\"networks\":[]}");
      return;
    }
    if (n == WIFI_SCAN_RUNNING) {
      _server.send(200, "application/json", "{\"scanning\":true,\"networks\":[]}");
      return;
    }

#if ARDUINOJSON_VERSION_MAJOR >= 7
    JsonDocument doc;
    doc["scanning"] = false;
    JsonArray arr = doc["networks"].to<JsonArray>();
#else
    StaticJsonDocument<1536> doc;
    doc["scanning"] = false;
    JsonArray arr = doc.createNestedArray("networks");
#endif

    // Deduplikasi SSID dan batasi 12 jaringan terkuat agar respon cepat & ringan
    int added = 0;
    for (int i = 0; i < n && added < 12; i++) {
      String name = WiFi.SSID(i);
      if (name.length() == 0) continue;
      bool dup = false;
      for (int j = 0; j < i; j++) {
        if (WiFi.SSID(j) == name) { dup = true; break; }
      }
      if (dup) continue;

#if ARDUINOJSON_VERSION_MAJOR >= 7
      JsonObject obj = arr.add<JsonObject>();
#else
      JsonObject obj = arr.createNestedObject();
#endif
      obj["ssid"] = name;
      obj["rssi"] = WiFi.RSSI(i);
      obj["enc"]  = (WiFi.encryptionType(i) != WIFI_AUTH_OPEN);
      added++;
    }
    WiFi.scanDelete();
    _scanRunning = false;

    String out;
    serializeJson(doc, out);
    _server.send(200, "application/json", out);
  });

  _server.on("/api/save", HTTP_POST, [this]() {
    String newSsid = _server.arg("ssid");
    String newPass = _server.arg("pass");
    newSsid.trim();

    if (newSsid.length() == 0 || newSsid.length() > 32) {
      _server.send(400, "application/json", "{\"ok\":false,\"msg\":\"SSID tidak valid.\"}");
      return;
    }

    saveCredentials(newSsid, newPass);
    _portalStartMs    = millis(); // Perpanjang waktu portal agar HP sempat menerima konfirmasi IP
    _connectRequested = true;
    _connectedInApMs  = 0;
    _server.send(200, "application/json", "{\"ok\":true}");
  });

  _server.on("/api/reset-wifi", HTTP_POST, [this]() {
    clearCredentials();
    _server.send(200, "application/json", "{\"ok\":true}");
  });

  // Redirect semua probe Captive Portal Android/iOS/Windows ke halaman utama portal
  _server.onNotFound([this]() {
    _server.sendHeader("Location", String("http://") + WiFi.softAPIP().toString() + "/", true);
    _server.send(302, "text/plain", "");
  });
}

void WiFiPortal::tick(uint32_t nowMs, const SensorSample &sample, const EvalResult &eval, bool relayOn) {
  _lastSample  = sample;
  _lastEval    = eval;
  _lastRelayOn = relayOn;

  if (_portalActive) {
    _dns.processNextRequest();
    _server.handleClient();
  }

  if (_connectRequested) {
    _connectRequested = false;
    WiFi.disconnect(false);
    beginStaConnect(nowMs);
  }

  const bool connected = isWifiConnected();
  if (connected && !_wasConnected) {
    _wasConnected     = true;
    _autoPortalOpened = false;
    Serial.printf("[WIFI] Terhubung ke '%s'! IP: %s | RSSI: %d dBm\n",
                  WiFi.SSID().c_str(), WiFi.localIP().toString().c_str(), WiFi.RSSI());
    if (_portalActive) {
      _connectedInApMs = nowMs; // Beri jeda 6 dtk agar browser HP menampilkan pesan sukses
    }
  } else if (!connected && _wasConnected) {
    _wasConnected   = false;
    _disconnectedMs = nowMs;
    Serial.println("[WIFI] Koneksi terputus! Proteksi lokal tetap berjalan.");
  }

  // Tutup portal otomatis 6 detik setelah berhasil terhubung ke Wi-Fi baru
  if (_portalActive && connected && _connectedInApMs != 0 && (nowMs - _connectedInApMs >= 6000)) {
    stopPortal();
    return;
  }

  // Tutup portal otomatis setelah timeout 3 menit agar router yang baru menyala bisa tersambung kembali
  if (_portalActive && _hasCreds && !connected && (nowMs - _portalStartMs >= WIFI_PORTAL_TIMEOUT_MS)) {
    Serial.println("[PORTAL] Timeout 3 menit tercapai, mencoba kembali konek Wi-Fi tersimpan.");
    stopPortal();
    _disconnectedMs = nowMs;
    _lastRetryMs    = nowMs;
    return;
  }

  // Rekoneksi non-blocking berkala & buka portal otomatis bila gagal konek > 25 detik
  if (!connected && !_portalActive && _hasCreds) {
    if (nowMs - _lastRetryMs >= WIFI_RETRY_MS) {
      WiFi.disconnect(false);
      beginStaConnect(nowMs);
    }
    if (!_autoPortalOpened && (nowMs - _disconnectedMs >= WIFI_PORTAL_AUTO_MS)) {
      Serial.println("[WIFI] Gagal konek > 25 dtk -> membuka Portal Setup otomatis.");
      startPortal(nowMs);
    }
  }
}
