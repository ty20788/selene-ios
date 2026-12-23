#!/usr/bin/env python3
import json
import re
import sys
import time
from datetime import datetime, timezone

import requests
from bs4 import BeautifulSoup

SITE = "https://japaneseasmr.com"
UA = {
    "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36",
    "Accept": "text/html,application/xhtml+xml",
    "Accept-Language": "ja,en;q=0.8",
    "Referer": "https://japaneseasmr.com/",
}
RJ_RE = re.compile(r"RJ\d{5,12}", re.I)


def clean(s):
    return re.sub(r"\s+", " ", s or "").strip()


def parse_page(html):
    soup = BeautifulSoup(html, "html.parser")
    out = []
    seen = set()
    for li in soup.select("li.site-archive-post"):
        a = li.select_one("h2.entry-title a")
        if not a:
            continue
        href = a.get("href") or ""
        title = clean(a.get_text(" ", strip=True))
        img = li.select_one("img")
        cover = ""
        if img:
            cover = img.get("data-src") or img.get("src") or ""
        if cover.startswith("data:"):
            cover = ""
        blob = " ".join([title, href, cover, li.get_text(" ", strip=True)])
        m = RJ_RE.search(blob)
        if not m:
            continue
        rj = m.group(0).upper()
        if rj in seen:
            continue
        seen.add(rj)
        time_el = li.select_one("time[datetime]")
        date = time_el.get("datetime") if time_el else ""
        cats = []
        for ca in li.select("p.entry-tagline a, .entry-tagline a"):
            cn = clean(ca.get_text(" ", strip=True))
            if cn and cn not in cats:
                cats.append(cn)
        ex = li.select_one(".entry-excerpt")
        desc = clean(ex.get_text(" ", strip=True) if ex else "")
        if len(desc) > 500:
            desc = desc[:500]
        out.append({
            "rj": rj,
            "title": title,
            "href": href,
            "cover": cover,
            "date": date or "",
            "cats": cats,
            "desc": desc,
        })
    return out


def main():
    s = requests.Session()
    pages = {}
    total = 0
    for page in range(1, 11):
        url = SITE + "/" if page == 1 else f"{SITE}/page/{page}/"
        try:
            r = s.get(url, headers=UA, timeout=45)
            if r.status_code != 200:
                print(f"page {page}: HTTP {r.status_code}", file=sys.stderr)
                continue
            rows = parse_page(r.text)
            if rows:
                pages[str(page)] = rows
                total += len(rows)
                print(f"page {page}: {len(rows)} works")
            else:
                print(f"page {page}: no works", file=sys.stderr)
            time.sleep(0.4)
        except Exception as e:
            print(f"page {page}: {e}", file=sys.stderr)
    if not pages:
        print("no pages fetched; keeping existing cache", file=sys.stderr)
        sys.exit(1)
    data = {
        "updated": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "site": "japaneseasmr.com",
        "count": total,
        "pages": pages,
    }
    with open("jpa-cache.json", "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, separators=(",", ":"))
    print("wrote jpa-cache.json", total)


if __name__ == "__main__":
    main()
