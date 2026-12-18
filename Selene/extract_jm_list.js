(function () {
  try {
    var t = (document.title || '');
    if (/just a moment|請稍候|请稍候|安全验证|安全驗證|checking your browser|attention required/i.test(t)) {
      return JSON.stringify({ challenge: true, title: t });
    }
    var items = [], seen = {};
    var cards = document.querySelectorAll('.list-col');
    for (var i = 0; i < cards.length; i++) {
      var c = cards[i];
      var a = c.querySelector('a[href*="/album/"]');
      if (!a) continue;
      var m = (a.getAttribute('href') || '').match(/\/album\/(\d+)/);
      if (!m) continue;
      var id = m[1];
      if (seen[id]) continue;
      seen[id] = 1;
      var img = c.querySelector('img');
      var cover = '';
      if (img) cover = img.getAttribute('data-original') || img.getAttribute('data-src') || img.getAttribute('src') || '';
      if (cover.indexOf('//') === 0) cover = 'https:' + cover;
      else if (cover.charAt(0) === '/') cover = location.origin + cover;
      var titleEl = c.querySelector('.video-title');
      var title = titleEl ? (titleEl.textContent || '').trim() : (img ? (img.getAttribute('title') || '') : '');
      var tags = [], ta = c.querySelectorAll('.tags a');
      for (var j = 0; j < ta.length; j++) {
        var s = (ta[j].textContent || '').trim();
        if (s) tags.push(s);
      }
      items.push({ src: 'jm', id: id, title: title, cover: cover, dur: '', artist: '', stats: tags.slice(0, 2), tags: tags });
    }
    var total = '';
    var pt = document.querySelector('.search-pagination-total');
    if (pt) { var mm = (pt.textContent || '').match(/([\d,]+)/); if (mm) total = mm[1].replace(',', ''); }
    if (!total) {
      var mm2 = document.documentElement.innerHTML.match(/共\s*(\d+)\s*(?:個|个|部)/);
      if (mm2) total = mm2[1];
    }
    return JSON.stringify({ items: items, total: total, ready: document.readyState });
  } catch (e) {
    return JSON.stringify({ error: String(e) });
  }
})()
