(function () {
  try {
    var t = (document.title || '');
    if (/just a moment|請稍候|请稍候|安全验证|安全驗證|checking your browser|attention required/i.test(t)) {
      return JSON.stringify({ challenge: true, title: t });
    }
    var html = document.documentElement.innerHTML;

    var pm = (window.location.pathname || '').match(/\/photo\/(\d+)/);
    var id = pm ? pm[1] : '';
    if (!id) {
      var m0 = html.match(/\/photo\/(\d+)/);
      if (m0) id = m0[1];
    }

    var sm = html.match(/var\s+scramble_id\s*=\s*(\d+)/);
    var scramble = sm ? sm[1] : '';

    var tm = (document.title || '').match(/^([\s\S]*?)\s*\|/);
    var title = tm ? tm[1].trim() : (document.title || '');

    var imgs = [], seen = {};
    var list = document.querySelectorAll('img[id^="album_photo"], img[data-original]');
    for (var i = 0; i < list.length; i++) {
      var el = list[i];
      var src = el.getAttribute('data-original') || el.getAttribute('data-src') || el.getAttribute('src') || '';
      if (!src || src.indexOf('/media/') < 0) continue;
      if (src.indexOf('//') === 0) src = 'https:' + src;
      else if (src.charAt(0) === '/') src = location.origin + src;
      if (src.indexOf('http') !== 0) continue;
      if (seen[src]) continue;
      seen[src] = 1;
      imgs.push(src);
    }
    if (!imgs.length) {
      var re = /data-original="([^"]+)"/g, mm;
      while ((mm = re.exec(html)) !== null) {
        var u = mm[1].replace(/&amp;/g, '&');
        if (u.indexOf('//') === 0) u = 'https:' + u;
        if (u.indexOf('/media/') < 0 || seen[u]) continue;
        seen[u] = 1;
        imgs.push(u);
      }
    }

    var sm2 = html.match(/var\s+series_id\s*=\s*(\d+)/);
    var series = sm2 ? sm2[1] : '';

    var nameMatch = html.match(/<title>([\s\S]*?)<\/title>/);
    var pageTitle = nameMatch ? nameMatch[1].replace(/\s*\|.*$/, '').trim() : title;

    return JSON.stringify({
      id: id,
      title: pageTitle || title,
      images: imgs,
      scramble: scramble,
      series: series,
      ready: document.readyState
    });
  } catch (e) {
    return JSON.stringify({ error: String(e) });
  }
})()
