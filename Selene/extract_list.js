(function () {
  try {
    var t = (document.title || '');
    if (/just a moment|請稍候|请稍候|安全验证|安全驗證|checking your browser|attention required/i.test(t)) {
      return JSON.stringify({ challenge: true, title: t });
    }
    function T(el){ return el ? (el.textContent || '').replace(/\s+/g, ' ').trim() : ''; }
    function abs(u){
      u = (u || '').trim();
      if (u.indexOf('//') === 0) return 'https:' + u;
      return u;
    }
    function imgSrc(img){
      if (!img) return '';
      return abs(img.getAttribute('data-src') || img.getAttribute('data-original') || img.getAttribute('src') || '');
    }
    function statsOf(box){
      var out = [];
      var st = box.querySelectorAll('.stats-container .stat-item');
      for (var i = 0; i < st.length; i++){ var s = T(st[i]); if (s) out.push(s); }
      return out;
    }
    var items = [], seen = {};

    // 形状 A：首页/推荐区卡片 —— .video-item-container > .horizontal-card > a.video-link
    var cards = document.querySelectorAll('.video-item-container');
    for (var i = 0; i < cards.length; i++){
      var c = cards[i];
      var a = c.querySelector('a.video-link') || c.querySelector('a[href*="watch?v="]');
      if (!a) continue;
      var m = (a.getAttribute('href') || '').match(/[?&]v=(\d+)/);
      if (!m) continue;
      var id = m[1];
      if (seen[id]) continue;
      seen[id] = 1;
      var img = c.querySelector('img.main-thumb') || c.querySelector('img');
      var tt = c.querySelector('.title');
      var dd = c.querySelector('.duration');
      var al = c.querySelector('.subtitle a');
      items.push({
        id: id,
        title: T(tt) || (img ? (img.getAttribute('alt') || img.getAttribute('title') || '') : ''),
        cover: imgSrc(img),
        dur: T(dd),
        stats: statsOf(c),
        artist: T(al)
      });
    }

    // 形状 B：/search 页（分类 / 排行 / 搜索）—— 整张卡就是一个 <a href="...watch?v=...">，
    // 里面是 .home-rows-videos-div.search-videos > .video-card-inner > img + .home-rows-videos-title
    var anchors = document.querySelectorAll('a[href*="watch?v="]');
    for (var j = 0; j < anchors.length; j++){
      var a2 = anchors[j];
      var href2 = a2.getAttribute('href') || '';
      var m2 = href2.match(/[?&]v=(\d+)/);
      if (!m2) continue;
      var id2 = m2[1];
      if (seen[id2]) continue;
      var box2 = a2.querySelector('.video-card-inner') || a2.querySelector('.home-rows-videos-div') || a2;
      var tEl = a2.querySelector('.home-rows-videos-title') || box2.querySelector('.video-title') || box2.querySelector('.title');
      var img2 = box2.querySelector('img') || a2.querySelector('img');
      var title2 = T(tEl);
      if (!title2 && img2) title2 = (img2.getAttribute('alt') || img2.getAttribute('title') || '').trim();
      if (!title2) title2 = (a2.getAttribute('title') || '').trim();
      var dur2 = T(a2.querySelector('.card-mobile-duration, .home-rows-videos-duration, .duration'));
      seen[id2] = 1;
      items.push({
        id: id2,
        title: title2 || ('#' + id2),
        cover: imgSrc(img2),
        dur: dur2,
        stats: statsOf(a2),
        artist: ''
      });
    }

    var total = '';
    var pt = document.querySelector('.search-pagination-total');
    if (pt) { var mm = (pt.textContent || '').match(/([\d,]+)/); if (mm) total = mm[1].replace(',', ''); }
    if (!total) {
      var mm2 = (document.documentElement.innerHTML || '').match(/共\s*(\d+)\s*(?:個|个|部)/);
      if (mm2) total = mm2[1];
    }
    return JSON.stringify({ items: items, total: total, ready: document.readyState });
  } catch (e) {
    return JSON.stringify({ error: String(e) });
  }
})()

