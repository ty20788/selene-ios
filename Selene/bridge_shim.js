/* selene-ios: 把 window.NA（Android 上由 WebView 直接提供）用 WKWebView 的消息通道补出来
   window.__KV 由原生在 documentStart 注入用户脚本时写好 */
(function () {
  function post(msg) {
    try { window.webkit.messageHandlers.na.postMessage(msg); } catch (e) {}
  }
  if (!window.NA) {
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
  }
})();
