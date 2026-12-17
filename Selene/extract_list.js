(function () {
  try {
    var t = (document.title || '');
    if (/just a moment|請稍候|请稍候|安全验证|安全驗證|checking your browser|attention required/i.test(t)) {
      return JSON.stringify({ challenge: true, title: t });
    }
    var out = [], seen = {};
    var nodes = document.querySelectorAll('.video-item-container');
    for (var i = 0; i < nodes.length; i++) {
      var c = nodes[i];
      var a = c.querySelector('a.video-link') || c.querySelector('a[href*="/watch?v="]');
      if (!a) continue;
      var href = a.getAttribute('href') || '';
      var m = href.match(/[?&]v=(\d+)/);
      if (!m) continue;
      var id = m[1];
      if (seen[id]) continue;
      seen[id] = 1;
      var img = c.querySelector('img.main-thumb') || c.querySelector('img');
      var tt = c.querySelector('.title');
      var dd = c.querySelector('.duration');
      var sub = c.querySelector('.subtitle');
      var al = sub ? sub.querySelector('a') : null;
      var st = c.querySelectorAll('.stats-container .stat-item');
      var stats = [];
      for (var j = 0; j < st.length; j++) {
        var s = (st[j].textContent || '').replace(/\s+/g, ' ').trim();
        if (s) stats.push(s);
      }
      out.push({
        id: id,
        title: tt ? (tt.textContent || '').replace(/\s+/g, ' ').trim() : '',
        cover: img ? (img.getAttribute('src') || '') : '',
        dur: dd ? (dd.textContent || '').trim() : '',
        stats: stats,
        artist: al ? (al.textContent || '').replace(/\s+/g, ' ').trim() : ''
      });
    }
    return JSON.stringify({ items: out, title: (document.title || ''), ready: document.readyState });
  } catch (e) {
    return JSON.stringify({ error: String(e) });
  }
})()
