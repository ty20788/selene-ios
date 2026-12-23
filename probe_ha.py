import json, re, urllib.request, urllib.error, http.cookiejar
UA = "Mozilla/5.0 (Linux; Android 14; SM-S9110) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36"
DESK = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
out = []
def log(*a):
    s = " ".join(str(x) for x in a)
    print(s, flush=True); out.append(s)
def get(url, headers=None, timeout=30, maxb=3000):
    h = {"User-Agent": UA, "Accept": "*/*"}
    if headers: h.update(headers)
    req = urllib.request.Request(url, headers=h)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            b = r.read(maxb)
            return r.status, dict(r.headers), b
    except urllib.error.HTTPError as e:
        return e.code, dict(e.headers), e.read(maxb)
    except Exception as e:
        return -1, {}, str(e).encode()
# 1) latest audio post
st, hd, b = get("https://hentaiasmr.moe/wp-json/wp/v2/posts?per_page=20&_embed=1", {"Accept":"application/json"}, maxb=400000)
log("list", st, len(b))
posts = []
try: posts = json.loads(b.decode("utf-8","replace"))
except Exception as e: log("list parse err", e, b[:200])
link = ""
for p in posts:
    t = (p.get("title") or {}).get("rendered","")
    if t.lower().startswith("[video]"): continue
    if not str(p.get("slug","")).lower().startswith("rj"): continue
    link = p.get("link",""); break
if not link and posts:
    for p in posts:
        if not (p.get("title") or {}).get("rendered","").lower().startswith("[video]"):
            link = p.get("link",""); break
log("post", link)
if not link:
    open("probe_ha_result.txt","w",encoding="utf-8").write("\n".join(out)); raise SystemExit(1)
# 2) fetch detail, collect cookies
cj = http.cookiejar.CookieJar()
op = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(cj))
def get2(url, headers=None, timeout=30, maxb=200000):
    h = {"User-Agent": UA, "Accept": "*/*"}
    if headers: h.update(headers)
    try:
        with op.open(urllib.request.Request(url, headers=h), timeout=timeout) as r:
            return r.status, dict(r.headers), r.read(maxb)
    except urllib.error.HTTPError as e:
        return e.code, dict(e.headers), e.read(5000)
    except Exception as e:
        return -1, {}, str(e).encode()
st, hd, html = get2(link, {"Referer":"https://hentaiasmr.moe/","Accept":"text/html"}, maxb=500000)
log("detail", st, len(html), "cookies", [(c.name, c.value[:60], c.domain) for c in cj])
text = html.decode("utf-8","replace")
urls = []
for m in re.finditer(r'https?://[^"\'\s<>]+?\.(?:mp3|m4a|wav|flac|ogg|opus)(?:\?[^"\'\s<>]*)?', text):
    u = m.group(0).replace("\\/","/")
    if u not in urls: urls.append(u)
log("media urls", urls[:8])
media = urls[0] if urls else ""
if not media:
    m = re.search(r'file\s*:\s*["\']([^"\']+)', text)
    if m: media = m.group(1).replace("\\/","/")
log("media", media)
if not media:
    open("probe_ha_result.txt","w",encoding="utf-8").write("\n".join(out)); raise SystemExit(1)
cookie_cdn = "; ".join(c.name+"="+c.value for c in cj if c.domain.endswith("hentaiasmr.moe"))
log("cookie_cdn", cookie_cdn[:300])
def test(name, hdrs, ua=UA, maxb=2048):
    h = {"User-Agent": ua, "Accept": "*/*", "Range": "bytes=0-2047"}
    h.update(hdrs)
    st, hd, b = get(media, h, maxb=maxb)
    log(name, "->", st, "ct", hd.get("Content-Type"), "cr", hd.get("Content-Range"), "len", len(b), "head", (b[:80].decode("utf-8","replace") if st < 300 else b[:120].decode("utf-8","replace")).replace("\n"," "))
root = "https://hentaiasmr.moe/"
cook = {"Cookie": cookie_cdn} if cookie_cdn else {}
tests = [
 ("none", {}),
 ("ref_root", {"Referer": root}),
 ("ref_post", {"Referer": link}),
 ("ref_root_origin", {"Referer": root, "Origin": root.rstrip("/")}),
 ("ref_post_origin", {"Referer": link, "Origin": root.rstrip("/")}),
 ("ref_root_origin_cdn", {"Referer": root, "Origin": "https://cdn.hentaiasmr.moe"}),
 ("ref_root_secfetch", {"Referer": root, "Sec-Fetch-Site":"cross-site", "Sec-Fetch-Mode":"no-cors", "Sec-Fetch-Dest":"audio"}),
 ("ref_post_secfetch", {"Referer": link, "Sec-Fetch-Site":"cross-site", "Sec-Fetch-Mode":"no-cors", "Sec-Fetch-Dest":"audio"}),
 ("ref_root_audioaccept", {"Referer": root, "Accept":"audio/webm,audio/ogg,audio/wav,audio/*;q=0.9,*/*;q=0.8"}),
 ("ref_root_cookie", dict({"Referer": root}, **cook)),
 ("ref_root_secfetch_cookie", dict({"Referer": root, "Sec-Fetch-Site":"cross-site", "Sec-Fetch-Mode":"no-cors", "Sec-Fetch-Dest":"audio"}, **cook)),
 ("desk_ref_root", {"Referer": root}, DESK),
 ("desk_ref_post", {"Referer": link}, DESK),
]
for item in tests:
    name, hdrs = item[0], item[1]
    try:
        if len(item) > 2: test(name, hdrs, ua=item[2])
        else: test(name, hdrs)
    except Exception as e: log(name, "ERR", e)
st, hd, b = get(media, {"User-Agent": UA, "Accept":"*/*", "Referer": root}, maxb=512)
log("ref_root_no_range", st, hd.get("Content-Type"), hd.get("Content-Range"), hd.get("Content-Length"), len(b))
open("probe_ha_result.txt","w",encoding="utf-8").write("\n".join(out))
