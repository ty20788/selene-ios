/* selene-ios: 把 window.NA（Android 上由 WebView 直接提供）用 WKWebView 的消息通道补出来。
   window.__KV 与 window.__MEDIA_PORT / window.__COOKIE_INFO 由原生在 documentStart 注入。 */
(function () {
  function post(msg) {
    try { window.webkit.messageHandlers.na.postMessage(msg); } catch (e) {}
  }
  function u8ToB64(u8) {
    var s = "", CH = 0x8000;
    for (var i = 0; i < u8.length; i += CH) s += String.fromCharCode.apply(null, u8.subarray(i, Math.min(u8.length, i + CH)));
    return btoa(s);
  }
  function port() { return Number(window.__MEDIA_PORT || 0); }
  function hostEnds(h, list) {
    h = String(h || "").toLowerCase();
    for (var i = 0; i < list.length; i++) if (h === list[i] || h.endsWith("." + list[i])) return true;
    return false;
  }
  var PROXY_HOSTS = ["hentaiasmr.moe", "asmrhentai.net", "weeab0o.xyz", "weeabo0.xyz"];
  function proxyUrl(raw) {
    if (!raw) return "";
    try {
      var u = new URL(String(raw), location.href);
      if (u.protocol !== "https:" && u.protocol !== "http:") return String(raw);
      if (!hostEnds(u.hostname, PROXY_HOSTS)) return String(raw);
      var p = port(); if (!p) return String(raw);
      var tail = /\.m3u8$/i.test(u.pathname) ? "/stream.m3u8" : "/m";
      return "http://127.0.0.1:" + p + tail + "?u=" + encodeURIComponent(u.href);
    } catch (e) { return String(raw); }
  }
  function localUrl(uri) {
    var p = port(); if (!p || !uri) return "";
    return "http://127.0.0.1:" + p + "/local?u=" + encodeURIComponent(String(uri));
  }
  function readLocalBase64(uri) {
    try {
      var u = localUrl(uri); if (!u) return "";
      var x = new XMLHttpRequest();
      x.open("GET", u, false);
      x.overrideMimeType("text/plain; charset=x-user-defined");
      x.send();
      if (x.status < 200 || x.status >= 300) return "";
      var s = x.responseText || "", out = "", CH = 0x8000;
      for (var i = 0; i < s.length; i += CH) {
        var part = "";
        var end = Math.min(s.length, i + CH);
        for (var j = i; j < end; j++) part += String.fromCharCode(s.charCodeAt(j) & 0xff);
        out += part;
      }
      return btoa(out);
    } catch (e) { return ""; }
  }
  var cookieInfo = function (src) {
    try { return (window.__COOKIE_INFO && window.__COOKIE_INFO[src]) || ""; } catch (e) { return ""; }
  };
  window.NA = {
    kvGet: function (k) { return (window.__KV && window.__KV[k]) || ""; },
    kvSet: function (k, v) {
      window.__KV = window.__KV || {};
      window.__KV[k] = v;
      post({ m: "kvSet", args: [String(k), String(v == null ? "" : v)] });
    },
    hmLoad: function (p, mode, id) { post({ m: "hmLoad", args: [p || "/", mode || "list", id || ""] }); },
    jmLoad: function (p, mode, id) { post({ m: "jmLoad", args: [p || "/", mode || "list", id || ""] }); },
    iwLoad: function (p, id) { post({ m: "iwLoad", args: [p || "/", id || ""] }); },
    amLoad: function (p, id) { post({ m: "amLoad", args: [p || "/", id || ""] }); },
    iwDone: function (id, code, body) { post({ m: "iwDone", args: [id || "", code, body || ""] }); },
    auxHttp: function (method, url, headersJson, bodyB64, reqId) {
      post({ m: "auxHttp", args: [method || "GET", url || "", headersJson || "{}", bodyB64 || "", reqId || ""] });
    },
    mediaUrl: function (raw) { return proxyUrl(raw); },
    localMediaUrl: function (uri) { return localUrl(uri); },
    readLocalBase64: function (uri) { return readLocalBase64(uri); },
    pickLocalFolder: function (reqId) { post({ m: "pickLocalFolder", args: [reqId || ""] }); },
    siteLogin: function (src) { post({ m: "siteLogin", args: [src || "hm"] }); },
    siteCookieInfo: function (src) { return cookieInfo(src); },
    syncHttp: function (method, url, token, body, reqId) {
      post({ m: "syncHttp", args: [method || "GET", url || "", token || "", body || "", reqId || ""] });
    },
    download: function (u, n, r) { post({ m: "download", args: [u || "", n || "", r || ""] }); },
    downloadApk: function (u, n) { post({ m: "downloadApk", args: [u || "", n || ""] }); },
    checkUpdate: function () { post({ m: "checkUpdate", args: [] }); },
    keepAlive: function (on, t) { post({ m: "keepAlive", args: [!!on, t || ""] }); },
    openExternal: function (u) { post({ m: "openExternal", args: [u || ""] }); },
    verify: function (src) { post({ m: "verify", args: [src || "hm"] }); },
    toast: function (s) { post({ m: "toast", args: [String(s == null ? "" : s)] }); },
    share: function (s) { post({ m: "share", args: [String(s == null ? "" : s)] }); },
    exitApp: function () { post({ m: "exitApp", args: [] }); }
  };
})();
