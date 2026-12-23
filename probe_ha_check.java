import java.net.*;
import java.io.*;
public class probe_ha_check {
  static void test(String name, String referer, String range, String origin, String ae) throws Exception {
    String url = "https://cdn.hentaiasmr.moe/mf/167778/merge/RJ01774121.mp3";
    HttpURLConnection c = (HttpURLConnection) new URL(url).openConnection();
    c.setInstanceFollowRedirects(true);
    c.setConnectTimeout(15000); c.setReadTimeout(20000);
    c.setRequestProperty("User-Agent", "Mozilla/5.0 (Linux; Android 14; SM-S9110) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36");
    c.setRequestProperty("Accept", "*/*");
    c.setRequestProperty("Accept-Language", "ja,en;q=0.8");
    if (referer != null) c.setRequestProperty("Referer", referer);
    if (range != null) c.setRequestProperty("Range", range);
    if (origin != null) c.setRequestProperty("Origin", origin);
    if (ae != null) c.setRequestProperty("Accept-Encoding", ae);
    try {
      int code = c.getResponseCode();
      System.out.println(name + " -> " + code + " ct=" + c.getContentType() + " cr=" + c.getHeaderField("Content-Range") + " len=" + c.getHeaderField("Content-Length") + " url=" + c.getURL());
    } catch (Throwable t) {
      System.out.println(name + " -> ERR " + t);
    } finally { c.disconnect(); }
  }
  public static void main(String[] a) throws Exception {
    String ref = "https://hentaiasmr.moe/";
    test("none", null, "bytes=0-2047", null, null);
    test("ref_root", ref, "bytes=0-2047", null, null);
    test("ref_root_identity", ref, "bytes=0-2047", null, "identity");
    test("ref_root_range_open", ref, "bytes=0-", null, null);
    test("ref_root_range_1", ref, "bytes=0-1", null, null);
    test("ref_root_norange", ref, null, null, null);
    test("ref_root_origin", ref, "bytes=0-2047", "https://hentaiasmr.moe", null);
    test("ref_root_origin_cdn", ref, "bytes=0-2047", "https://cdn.hentaiasmr.moe", null);
    test("ref_root_secfetch", ref, "bytes=0-2047", null, null);
  }
}