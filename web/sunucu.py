"""
İnce HTTP kuryesi. KARAR VERMEZ: her isteği Lean programına (`fistik json`) iletir.
Bütün iş kuralları Lean çekirdeğindedir. Durum saklanmaz; olay günlüğü (veri/olaylar.txt)
her istekte Lean'e baştan oynatılır: aynı günlük her zaman aynı durumu verir.

Çalıştırma:  python3 web/sunucu.py      ->  http://localhost:8080
Gereken:     lean klasöründe `lake build` ve `lake exe fistik site ../web/uygulama ../site`
"""
import json, os, subprocess, sys
from http.server import HTTPServer, SimpleHTTPRequestHandler

KOK = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SITE = os.path.join(KOK, "site")
VERI = os.path.join(KOK, "veri")
GUNLUK = os.path.join(VERI, "olaylar.txt")
ORNEK = os.path.join(KOK, "ornek", "olaylar.txt")
LEAN_EXE = os.path.join(KOK, "lean", ".lake", "build", "bin", "fistik.exe" if os.name == "nt" else "fistik")


def gunluk_oku():
    if not os.path.exists(GUNLUK):
        return []
    with open(GUNLUK, encoding="utf-8") as f:
        return [s.rstrip("\n") for s in f]


def lean(satirlar):
    girdi = "\n".join(satirlar) + "\n"
    r = subprocess.run([LEAN_EXE, "json"], input=girdi.encode("utf-8"), capture_output=True, timeout=30)
    if r.returncode != 0:
        raise RuntimeError(r.stderr.decode("utf-8", "replace"))
    return json.loads(r.stdout.decode("utf-8"))


class Kurye(SimpleHTTPRequestHandler):
    def __init__(self, *a, **k):
        super().__init__(*a, directory=SITE, **k)

    def json_gonder(self, veri, kod=200):
        b = json.dumps(veri, ensure_ascii=False).encode("utf-8")
        self.send_response(kod)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(b)))
        self.end_headers()
        self.wfile.write(b)

    def do_GET(self):
        if self.path == "/api/durum":
            g = gunluk_oku()
            return self.json_gonder({"gunluk": g, **lean(g)})
        return super().do_GET()

    def do_POST(self):
        uzunluk = int(self.headers.get("Content-Length", 0))
        govde = json.loads(self.rfile.read(uzunluk) or b"{}")
        os.makedirs(VERI, exist_ok=True)
        if self.path == "/api/olay":
            satir = str(govde.get("satir", "")).replace("\n", " ").replace("\r", " ").strip()
            g = gunluk_oku()
            sonuc = lean(g + [satir])
            son = sonuc["sonuclar"][-1] if sonuc["sonuclar"] else {"tamam": False, "mesaj": "Boş satır."}
            if son["tamam"]:
                with open(GUNLUK, "a", encoding="utf-8") as f:
                    f.write(satir + "\n")
                g = g + [satir]
            else:
                sonuc = lean(g)  # reddedilen satır günlüğe yazılmaz
            return self.json_gonder({"tamam": son["tamam"], "mesaj": son["mesaj"], "gunluk": g, **sonuc})
        if self.path == "/api/ornek":
            with open(ORNEK, encoding="utf-8") as f:
                satirlar = [s.rstrip("\n") for s in f if s.strip() and not s.startswith("#")]
            sonuc = lean(satirlar)
            kabul = [s for s, r in zip(satirlar, sonuc["sonuclar"]) if r["tamam"]]
            with open(GUNLUK, "w", encoding="utf-8") as f:
                f.write("".join(s + "\n" for s in kabul))
            return self.json_gonder({"tamam": True, "mesaj": "Örnek veriler yüklendi.", "gunluk": kabul, **lean(kabul)})
        if self.path == "/api/sifirla":
            open(GUNLUK, "w").close()
            return self.json_gonder({"tamam": True, "mesaj": "Günlük sıfırlandı.", "gunluk": [], **lean([])})
        self.send_error(404)


if __name__ == "__main__":
    if not os.path.exists(LEAN_EXE):
        sys.exit("Önce derleyin: cd lean && lake build")
    port = int(os.environ.get("PORT", "8080"))
    print(f"Uygulama: http://localhost:{port}")
    HTTPServer(("127.0.0.1", port), Kurye).serve_forever()
