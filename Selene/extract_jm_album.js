(function () {
  try {
    var t = (document.title || '');
    if (/just a moment|請稍候|请稍候|安全验证|安全驗證|checking your browser|attention required/i.test(t)) {
      return JSON.stringify({ challenge: true, title: t });
    }

    function decodeHtml(s) {
      var d = document.createElement('textarea'); d.innerHTML = s; return d.value;
    }
    function uniq(a) { var s = {}, o = []; for (var i = 0; i < a.length; i++) { if (a[i] && !s[a[i]]) { s[a[i]] = 1; o.push(a[i]); } } return o; }
    function absUrl(u) {
      u = (u || '').trim();
      if (u.indexOf('//') === 0) return 'https:' + u;
      if (u.charAt(0) === '/') return location.origin + u;
      return u;
    }

    function tryParse(doc, html) {
      var nameEl = doc.getElementById('book-name');
      var title = nameEl ? (nameEl.textContent || '').trim() : '';
      if (!title) {
        var m = html.match(/id="book-name"[^>]*?>([\s\S]*?)</);
        if (m) title = m[1].replace(/<[^>]+>/g, '').trim();
      }

      var am = (window.location.pathname || '').match(/\/album\/(\d+)/);
      var id = am ? am[1] : '';
      if (!id) { var m2 = html.match(/<span class="number">.*?JM(\d+)<\/span>/); if (m2) id = m2[1]; }

      var desc = '';
      var dm = html.match(/[叙敘]述：([\s\S]*?)<\/h2>/);
      if (dm) desc = decodeHtml(dm[1].replace(/<br\s*\/?>/gi, '\n').replace(/<[^>]+>/g, '')).trim();
      if (!desc) {
        var di = doc.getElementById('intro-block');
        if (di) desc = (di.textContent || '').trim();
      }

      var authors = [];
      var auNodes = doc.querySelectorAll('span[itemprop="author"][data-type="author"] a, [itemprop="author"] a');
      for (var i = 0; i < auNodes.length; i++) { var s = (auNodes[i].textContent || '').trim(); if (s) authors.push(s); }
      authors = uniq(authors);

      var tags = [];
      var tgNodes = doc.querySelectorAll('span[itemprop="genre"] a, .tag-block a');
      for (var j = 0; j < tgNodes.length; j++) { var s2 = (tgNodes[j].textContent || '').trim(); if (s2) tags.push(s2); }
      tags = uniq(tags);

      var chapters = [];
      var cseen = {};
      var chNodes = doc.querySelectorAll('a[data-album]');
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
      // 没有章节列表的单话本子：它自己就是一章，photo id = album id（jmcomic 同样这么兜底）
      if (!chapters.length && id) chapters.push({ id: id, title: '第 1 话' });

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
      var ogi = doc.querySelector('meta[property="og:image"]');
      if (ogi) cover = ogi.getAttribute('content') || '';
      if (!cover) {
        var ci = doc.querySelector('#album_photo') || doc.querySelector('.album-photo img') || doc.querySelector('img[src*="/media/albums/"]');
        if (ci) cover = ci.getAttribute('src') || ci.getAttribute('data-original') || '';
      }
      cover = absUrl(cover);

      return {
        id: id, title: title, cover: cover, authors: authors, tags: tags, desc: desc,
        chapters: chapters, scramble: scramble, pages: pages, date: date, views: views, likes: likes
      };
    }

    var html = document.documentElement.innerHTML;
    var res = tryParse(document, html);
    res.title = res.title || (document.title || '').replace(/\s*[-|].*$/, '').trim();

    // 18comic 的 album 页有时把整页 HTML 塞在 const html = base64DecodeUtf8("…") 里再由脚本写回 DOM。
    // 如果 DOM 里根本没有 book-name / 章节节点（说明脚本没把内容写进 DOM），就把 base64 解出来再解析一次。
    var domHasBook = !!document.getElementById('book-name') || document.querySelectorAll('[data-album]').length > 0;
    if (!domHasBook) {
      var bm = html.match(/const\s+html\s*=\s*base64DecodeUtf8\("([^"]+)"\)/);
      if (bm) {
        try {
          var bin = atob(bm[1]);
          var bytes = new Uint8Array(bin.length);
          for (var bi = 0; bi < bin.length; bi++) bytes[bi] = bin.charCodeAt(bi);
          var decoded = new TextDecoder('utf-8').decode(bytes);
          var pdoc = new DOMParser().parseFromString(decoded, 'text/html');
          var res2 = tryParse(pdoc, decoded);
          if (res2.title || res2.id || (res2.chapters && res2.chapters.length)) res = res2;
        } catch (e2) {}
      }
    }

    res.ready = document.readyState;
    return JSON.stringify(res);
  } catch (e) {
    return JSON.stringify({ error: String(e) });
  }
})()
