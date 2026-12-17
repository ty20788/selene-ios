(function () {
  try {
    var t = (document.title || '');
    if (/just a moment|請稍候|请稍候|安全验证|安全驗證|checking your browser|attention required/i.test(t)) {
      return JSON.stringify({ challenge: true, title: t });
    }
    var html = document.documentElement.innerHTML;

    function decodeHtml(s) {
      var d = document.createElement('textarea'); d.innerHTML = s; return d.value;
    }
    function textAll(root, sel) {
      var out = [];
      var list = root.querySelectorAll(sel);
      for (var i = 0; i < list.length; i++) { var s = (list[i].textContent || '').trim(); if (s) out.push(s); }
      return out;
    }
    function uniq(a) { var s = {}, o = []; for (var i = 0; i < a.length; i++) { if (a[i] && !s[a[i]]) { s[a[i]] = 1; o.push(a[i]); } } return o; }

    var nameEl = document.getElementById('book-name');
    var title = nameEl ? (nameEl.textContent || '').trim() : '';
    if (!title) {
      var m = html.match(/id="book-name"[^>]*?>([\s\S]*?)</);
      if (m) title = m[1].replace(/<[^>]+>/g, '').trim();
    }
    if (!title) title = (document.title || '').replace(/\s*[-|].*$/, '').trim();

    var am = (window.location.pathname || '').match(/\/album\/(\d+)/);
    var id = am ? am[1] : '';
    if (!id) { var m2 = html.match(/<span class="number">.*?JM(\d+)<\/span>/); if (m2) id = m2[1]; }

    var desc = '';
    var dm = html.match(/[叙敘]述：([\s\S]*?)<\/h2>/);
    if (dm) desc = decodeHtml(dm[1].replace(/<br\s*\/?>/gi, '\n').replace(/<[^>]+>/g, '')).trim();
    if (!desc) {
      var di = document.getElementById('intro-block');
      if (di) desc = (di.textContent || '').trim();
    }

    var authors = [];
    var auNodes = document.querySelectorAll('span[itemprop="author"][data-type="author"] a, [itemprop="author"] a');
    for (var i = 0; i < auNodes.length; i++) { var s = (auNodes[i].textContent || '').trim(); if (s) authors.push(s); }
    authors = uniq(authors);

    var tags = [];
    var tgNodes = document.querySelectorAll('span[itemprop="genre"] a, .tag-block a');
    for (var j = 0; j < tgNodes.length; j++) { var s2 = (tgNodes[j].textContent || '').trim(); if (s2) tags.push(s2); }
    tags = uniq(tags);

    var chapters = [];
    var cseen = {};
    var chNodes = document.querySelectorAll('a[data-album]');
    for (var k = 0; k < chNodes.length; k++) {
      var a = chNodes[k];
      var pid = a.getAttribute('data-album');
      if (!pid || cseen[pid]) continue;
      cseen[pid] = 1;
      var ct = (a.textContent || '').replace(/\s+/g, ' ').trim();
      chapters.push({ id: pid, title: ct || ('第 ' + (chapters.length + 1) + ' 话') });
    }
    if (!chapters.length) {
      var re = /data-album="(\d+)"[^>]*>[\s\S]*?第(\d+)[话話]([\s\S]*?)<[\s\S]*?>/g;
      var mm;
      while ((mm = re.exec(html)) !== null) {
        if (cseen[mm[1]]) continue;
        cseen[mm[1]] = 1;
        chapters.push({ id: mm[1], title: ('第' + mm[2] + '话' + mm[3]).replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim() });
      }
    }

    var scramble = '';
    var sm = html.match(/var\s+scramble_id\s*=\s*(\d+)/);
    if (sm) scramble = sm[1];

    var pages = '';
    var pm = html.match(/<span class="pagecount">[^<]*?[:：](\d+)<\/span>/);
    if (pm) pages = pm[1];

    var date = '';
    var dtm = html.match(/>(?:上架日期|上架日期|上架時間|上架时间)\s*[:：]\s*([^<]+)</);
    if (dtm) date = dtm[1].trim();

    var views = '';
    var vm = html.match(/<span>([^<]*)<\/span>\s*<span>(?:次觀看|观看次数|次观看次数)<\/span>/);
    if (vm) views = vm[1].trim();

    var likes = '';
    var lm = html.match(/<span id="albim_likes_\d+">([^<]*)<\/span>/);
    if (lm) likes = lm[1].trim();

    var cover = '';
    var ogi = document.querySelector('meta[property="og:image"]');
    if (ogi) cover = ogi.getAttribute('content') || '';
    if (!cover) {
      var ci = document.querySelector('#album_photo') || document.querySelector('.album-photo img') || document.querySelector('img[src*="/media/albums/"]');
      if (ci) cover = ci.getAttribute('src') || ci.getAttribute('data-original') || '';
    }
    if (cover.indexOf('//') === 0) cover = 'https:' + cover;

    return JSON.stringify({
      id: id,
      title: title,
      cover: cover,
      authors: authors,
      tags: tags,
      desc: desc,
      chapters: chapters,
      scramble: scramble,
      pages: pages,
      date: date,
      views: views,
      likes: likes,
      ready: document.readyState
    });
  } catch (e) {
    return JSON.stringify({ error: String(e) });
  }
})()
