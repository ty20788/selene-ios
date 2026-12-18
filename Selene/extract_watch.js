(function () {
  try {
    var t = (document.title || '');
    if (/just a moment|請稍候|请稍候|安全验证|安全驗證|checking your browser|attention required/i.test(t)) {
      return JSON.stringify({ challenge: true, title: t });
    }
    function T(el) { return el ? (el.textContent || '').replace(/\s+/g, ' ').trim() : ''; }

    var v = document.querySelector('video#player') || document.querySelector('video');
    var srcs = document.querySelectorAll('video#player source, video source');
    var sources = [];
    for (var i = 0; i < srcs.length; i++) {
      var s = srcs[i];
      var src = s.getAttribute('src') || '';
      if (!src) continue;
      sources.push({ src: src, type: s.getAttribute('type') || '', size: s.getAttribute('size') || '' });
    }

    var artistEl = document.querySelector('#video-artist-name');
    var descEl = document.querySelector('.video-caption-text');
    var infoEl = document.querySelector('.video-description-panel');
    var info = T(infoEl);
    var m = info.match(/觀看次數：\s*([^\s]+)\s*(\d{4}-\d{2}-\d{2})/);

    var GENRE_SET = {
      '裏番': 1, '泡麵番': 1, 'Motion Anime': 1, '3DCG': 1, '2.5D': 1, '2D動畫': 1,
      'AI生成': 1, 'MMD': 1, 'Cosplay': 1, '新番預告': 1
    };
    var anEl = document.querySelector('#video-artist-name');
    var genreBox = anEl && anEl.parentNode && anEl.parentNode.parentNode
      ? anEl.parentNode.parentNode : document;
    var genreEls = genreBox.querySelectorAll('a[href*="search?genre="]');
    var genres = [], gseen = {};
    for (var gi = 0; gi < genreEls.length; gi++) {
      var g = T(genreEls[gi]);
      if (g && GENRE_SET[g] && !gseen[g]) { gseen[g] = 1; genres.push(g); }
    }

    var ICON_WORDS = { add: 1, remove: 1, close: 1, edit: 1, delete: 1, cast: 1 };
    var tagEls = document.querySelectorAll('.video-tags-wrapper .single-video-tag a');
    var tags = [], tseen = {};
    for (var ti = 0; ti < tagEls.length; ti++) {
      var tl = T(tagEls[ti]).replace(/^[#\s]+/, '').replace(/\s*\(\d+\)\s*$/, '');
      if (!tl || ICON_WORDS[tl] || tseen[tl]) continue;
      tseen[tl] = 1; tags.push(tl);
    }

    var rel = [], rseen = {};
    var rn = document.querySelectorAll('#related-tabcontent .video-item-container');
    for (var ri = 0; ri < rn.length; ri++) {
      var c = rn[ri];
      var a = c.querySelector('a[href*="/watch?v="]');
      if (!a) continue;
      var mm = (a.getAttribute('href') || '').match(/[?&]v=(\d+)/);
      if (!mm) continue;
      var id = mm[1];
      if (rseen[id]) continue;
      rseen[id] = 1;
      var img = c.querySelector('img.main-thumb') || c.querySelector('img');
      var tt = c.querySelector('.title') || a;
      var dd = c.querySelector('.duration');
      var sub = c.querySelector('.subtitle');
      var al = sub ? sub.querySelector('a') : null;
      var st = c.querySelectorAll('.stats-container .stat-item');
      var stats = [];
      for (var sj = 0; sj < st.length; sj++) {
        var ss = (st[sj].textContent || '').replace(/\s+/g, ' ').trim();
        if (ss) stats.push(ss);
      }
      rel.push({
        id: id,
        title: T(tt),
        cover: img ? (img.getAttribute('src') || '') : '',
        dur: T(dd),
        artist: T(al),
        stats: stats
      });
    }

    var idm = (location.search || '').match(/[?&]v=(\d+)/);
    var dl = document.querySelector('#downloadBtn');

    return JSON.stringify({
      id: idm ? idm[1] : '',
      title: T(document.querySelector('#shareBtn-title')) || (document.title || '').replace(/\s*-\s*Hanime1\.me.*$/, ''),
      poster: v ? (v.getAttribute('poster') || v.getAttribute('data-poster') || '') : '',
      sources: sources,
      artist: T(artistEl),
      artistUrl: artistEl ? (artistEl.getAttribute('href') || '') : '',
      views: m ? m[1] : '',
      date: m ? m[2] : '',
      like: T(document.querySelector('#video-like-btn')).replace(/thumb_up|thumb_down/g, '').trim(),
      genres: genres,
      tags: tags,
      desc: descEl ? (descEl.textContent || '').replace(/\r/g, '').trim() : '',
      download: dl ? (dl.getAttribute('href') || '') : '',
      related: rel,
      ready: document.readyState
    });
  } catch (e) {
    return JSON.stringify({ error: String(e) });
  }
})()
