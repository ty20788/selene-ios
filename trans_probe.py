import requests, json, time
UA="Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
def show(name,r):
    print(name,"->",r.status_code,r.headers.get("content-type",""),"len",len(r.content),"::",r.text[:220].replace("\n"," "),flush=True)
try:
    r=requests.get("https://edge.microsoft.com/translate/auth",headers={"User-Agent":UA,"Accept":"*/*"},timeout=20); show("bing-auth",r)
    if r.status_code==200:
        tok=r.text.strip()
        r2=requests.post("https://api-edge.cognitive.microsofttranslator.com/translate",params={"api-version":"3.0","from":"auto","to":"zh-Hans"},headers={"User-Agent":UA,"Authorization":"Bearer "+tok,"Content-Type":"application/json"},json=[{"Text":"Hello world, this is a test."}],timeout=25); show("bing-trans",r2)
except Exception as e: print("bing ERR",e,flush=True)
try:
    body={"header":{"fn":"auto_translation","client_key":"browser-chrome-131"},"type":"plain","model_category":"normal","source":{"lang":"auto","text_list":["Hello world, this is a test."]},"target":{"lang":"zh"}}
    r=requests.post("https://transmart.qq.com/api/imt",json=body,headers={"User-Agent":UA,"Content-Type":"application/json","Origin":"https://transmart.qq.com","Referer":"https://transmart.qq.com/"},timeout=20); show("tencent",r)
except Exception as e: print("tencent ERR",e,flush=True)
for base in ["https://translate.argosopentech.com","https://translate.terraprint.co","https://libretranslate.de","https://lt.vern.cc"]:
    try:
        r=requests.post(base+"/translate",json={"q":"Hello world, this is a test.","source":"auto","target":"zh","format":"text"},headers={"User-Agent":UA,"Accept":"application/json"},timeout=12); show("libre "+base,r)
    except Exception as e: print("libre",base,"ERR",str(e)[:80],flush=True)
for lp in ["auto|zh-CN","en|zh-CN","ja|zh-CN","autodetect|zh-CN"]:
    try:
        q="Hello world, this is a test." if lp.startswith(("auto","en")) else "こんにちは、これはテストです。"
        r=requests.get("https://api.mymemory.translated.net/get",params={"q":q,"langpair":lp},headers={"User-Agent":UA},timeout=20); show("mymemory "+lp,r)
    except Exception as e: print("mymemory",lp,"ERR",e,flush=True)