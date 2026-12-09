"""
İnce HTTP kuryesi. İŞ KURALI İÇERMEZ: her isteği Lean programına iletir.

- Kimlik doğrulama (kim olduğunu kanıtlama) burada: kullanıcı adı + parola, oturum çerezi.
  Parolalar düz metin saklanmaz: PBKDF2-SHA256, kullanıcı başına rastgele tuz, 200.000 tur.
- Yetki (ne yapabileceği) Lean'dedir: her işlemden önce `fistik yetki <rol>` sorulur.
- Durum saklanmaz; olay günlüğü (veri/olaylar.txt) her istekte Lean'e baştan oynatılır.
  Günlükte her satırın başında işlemi yapan kullanıcı yazar: "@kantar tartim 1 1 105000 5000".

Çalıştırma:  python3 web/sunucu.py      ->  http://localhost:8080
Gereken:     lean klasöründe `lake build` ve `lake exe fistik site ../web/uygulama ../site`
İlk çalıştırmada veri/kullanicilar.json demo kullanıcılarla oluşturulur (README'ye bakın).
"""
import hashlib, hmac, json, os, secrets, subprocess, sys, time, threading
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler

KOK = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SITE = os.path.join(KOK, "site")
VERI = os.environ.get("FISTIK_VERI", os.path.join(KOK, "veri"))
GUNLUK = os.path.join(VERI, "olaylar.txt")
KULLANICILAR = os.path.join(VERI, "kullanicilar.json")
ORNEK = os.path.join(KOK, "ornek", "olaylar.txt")
LEAN_EXE = os.path.join(KOK, "lean", ".lake", "build", "bin", "fistik.exe" if os.name == "nt" else "fistik")

TUR = 200_000                 # PBKDF2 tur sayısı
OTURUM_SURESI = 8 * 3600      # 8 saat (bir vardiya)
AZAMI_HATA = 5                # art arda yanlış parola
KILIT_SURESI = 5 * 60         # 5 dakika kilit

DEMO = [  # kullanıcı adı, ad, rol, parola  (yalnızca ilk kurulum için; değiştirilmeli)
    ("yonetici", "Merkez Yöneticisi", "yonetici", "Fistik.Yonetici26"),
    ("kantar", "Kantar Operatörü", "kantar", "Fistik.Kantar26"),
    ("kalite", "Kalite Kontrol", "kalite", "Fistik.Kalite26"),
    ("muhasebe", "Muhasebe", "muhasebe", "Fistik.Muhasebe26"),
    ("satis", "Satış Sorumlusu", "satis", "Fistik.Satis26"),
]

KILIT = threading.Lock()
OTURUMLAR = {}   # jeton -> (kullanıcı adı, bitiş zamanı)
HATALAR = {}     # kullanıcı adı -> (hata sayısı, kilit bitişi)


# ---------- Parola ----------
def parola_ozeti(parola, tuz):
    return hashlib.pbkdf2_hmac("sha256", parola.encode("utf-8"), tuz, TUR).hex()


def kullanici_olustur(ad, rol, parola):
    tuz = secrets.token_bytes(16)
    return {"ad": ad, "rol": rol, "tuz": tuz.hex(), "ozet": parola_ozeti(parola, tuz)}


def kullanicilari_oku():
    os.makedirs(VERI, exist_ok=True)
    if not os.path.exists(KULLANICILAR):
        k = {u: kullanici_olustur(ad, rol, p) for u, ad, rol, p in DEMO}
        with open(KULLANICILAR, "w", encoding="utf-8") as f:
            json.dump(k, f, ensure_ascii=False, indent=2)
    with open(KULLANICILAR, encoding="utf-8") as f:
        return json.load(f)


def parola_dogru(kayit, parola):
    beklenen = kayit["ozet"]
    gelen = parola_ozeti(parola, bytes.fromhex(kayit["tuz"]))
    return hmac.compare_digest(beklenen, gelen)   # sabit süreli karşılaştırma


# ---------- Lean ----------
def gunluk_oku():
    if not os.path.exists(GUNLUK):
        return []
    with open(GUNLUK, encoding="utf-8") as f:
        return [s.rstrip("\n") for s in f]


def lean_cagir(args, girdi):
    r = subprocess.run([LEAN_EXE] + args, input=girdi.encode("utf-8"), capture_output=True, timeout=30)
    if r.returncode != 0:
        raise RuntimeError(r.stderr.decode("utf-8", "replace"))
    return json.loads(r.stdout.decode("utf-8"))


def lean(satirlar):
    return lean_cagir(["json"], "\n".join(satirlar) + "\n")


ROLLER = None


def roller():
    global ROLLER
    if ROLLER is None:
        ROLLER = lean_cagir(["roller"], "")
    return ROLLER


class Kurye(SimpleHTTPRequestHandler):
    def __init__(self, *a, **k):
        super().__init__(*a, directory=SITE, **k)

    def log_message(self, *a):
        pass

    # --- yardımcılar ---
    def json_gonder(self, veri, kod=200, cerez=None):
        b = json.dumps(veri, ensure_ascii=False).encode("utf-8")
        self.send_response(kod)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(b)))
        self.send_header("Cache-Control", "no-store")
        if cerez is not None:
            self.send_header("Set-Cookie", cerez)
        self.end_headers()
        self.wfile.write(b)

    def yonlendir(self, yer):
        self.send_response(302)
        self.send_header("Location", yer)
        self.end_headers()

    def jeton(self):
        for parca in self.headers.get("Cookie", "").split(";"):
            ad, _, deger = parca.strip().partition("=")
            if ad == "oturum":
                return deger
        return None

    def oturum(self):
        """Geçerli oturum varsa kullanıcı kaydını döndürür, yoksa None."""
        j = self.jeton()
        with KILIT:
            o = OTURUMLAR.get(j) if j else None
            if not o or o[1] < time.time():
                OTURUMLAR.pop(j, None)
                return None
        k = kullanicilari_oku().get(o[0])
        return dict(k, kullanici=o[0]) if k else None

    def govde(self):
        uzunluk = int(self.headers.get("Content-Length", 0))
        return json.loads(self.rfile.read(uzunluk) or b"{}")

    # --- GET ---
    def do_GET(self):
        yol = self.path.split("?")[0]
        if yol in ("/panel.html", "/panel"):
            if not self.oturum():
                return self.yonlendir("/giris.html")
            return super().do_GET()
        if yol == "/api/vitrin":   # ana sayfa: kimlik gerekmez, kişisel bilgi yok
            return self.json_gonder(lean_cagir(["vitrin"], "\n".join(gunluk_oku()) + "\n"))
        if yol.startswith("/api/"):
            k = self.oturum()
            if not k:
                return self.json_gonder({"mesaj": "Oturum açın."}, 401)
            if yol == "/api/ben":
                r = roller().get(k["rol"], {"ad": k["rol"], "izinler": []})
                return self.json_gonder({"kullanici": k["kullanici"], "ad": k["ad"], "rol": k["rol"],
                                         "rolAd": r["ad"], "izinler": r["izinler"]})
            if yol == "/api/durum":
                g = gunluk_oku()
                return self.json_gonder({"gunluk": g, **lean(g)})
            return self.send_error(404)
        return super().do_GET()

    # --- POST ---
    def do_POST(self):
        yol = self.path.split("?")[0]
        try:
            govde = self.govde()
        except (ValueError, json.JSONDecodeError):
            return self.json_gonder({"mesaj": "Geçersiz istek."}, 400)

        if yol == "/api/giris":
            return self.giris(govde)
        if yol == "/api/cikis":
            with KILIT:
                OTURUMLAR.pop(self.jeton(), None)
            return self.json_gonder({"tamam": True}, cerez="oturum=; Path=/; HttpOnly; SameSite=Strict; Max-Age=0")

        k = self.oturum()
        if not k:
            return self.json_gonder({"tamam": False, "mesaj": "Oturum açın."}, 401)
        os.makedirs(VERI, exist_ok=True)

        if yol == "/api/olay":
            satir = str(govde.get("satir", "")).replace("\n", " ").replace("\r", " ").strip()
            if satir.startswith("@"):
                return self.json_gonder({"tamam": False, "mesaj": "Geçersiz satır."}, 400)
            yetki = lean_cagir(["yetki", k["rol"]], satir + "\n")   # karar Lean'de
            g = gunluk_oku()
            if not yetki["izin"]:
                return self.json_gonder({"tamam": False, "mesaj": yetki["mesaj"], "gunluk": g, **lean(g)}, 403)
            kayit = "@" + k["kullanici"] + " " + satir
            sonuc = lean(g + [kayit])
            son = sonuc["sonuclar"][-1] if sonuc["sonuclar"] else {"tamam": False, "mesaj": "Boş satır."}
            if son["tamam"]:
                with open(GUNLUK, "a", encoding="utf-8") as f:
                    f.write(kayit + "\n")
                g = g + [kayit]
            else:
                sonuc = lean(g)  # reddedilen satır günlüğe yazılmaz
            return self.json_gonder({"tamam": son["tamam"], "mesaj": son["mesaj"], "gunluk": g, **sonuc})

        # Bakım işlemleri: iş olayı değil, bütün günlüğü değiştirir; yalnızca yönetici.
        if yol in ("/api/ornek", "/api/sifirla"):
            if k["rol"] != "yonetici":
                return self.json_gonder({"tamam": False, "mesaj": "Bu işlem yalnızca yöneticiye açık."}, 403)
            if yol == "/api/ornek":
                with open(ORNEK, encoding="utf-8") as f:
                    satirlar = [s.rstrip("\n") for s in f if s.strip() and not s.startswith("#")]
                sonuc = lean(satirlar)
                kabul = [s for s, r in zip(satirlar, sonuc["sonuclar"]) if r["tamam"]]
                with open(GUNLUK, "w", encoding="utf-8") as f:
                    f.write("".join(s + "\n" for s in kabul))
                return self.json_gonder({"tamam": True, "mesaj": "Örnek veriler yüklendi.", "gunluk": kabul, **lean(kabul)})
            open(GUNLUK, "w").close()
            return self.json_gonder({"tamam": True, "mesaj": "Günlük sıfırlandı.", "gunluk": [], **lean([])})
        self.send_error(404)

    def giris(self, govde):
        kullanici = str(govde.get("kullanici", "")).strip().lower()
        parola = str(govde.get("parola", ""))
        simdi = time.time()
        with KILIT:
            sayi, bitis = HATALAR.get(kullanici, (0, 0))
        if bitis > simdi:
            dk = int((bitis - simdi) // 60) + 1
            return self.json_gonder({"tamam": False, "mesaj": f"Çok fazla hatalı deneme. {dk} dakika sonra tekrar deneyin."}, 429)
        kayit = kullanicilari_oku().get(kullanici)
        # Kullanıcı yoksa da aynı süre harcanır ve aynı mesaj verilir (kullanıcı adı tahmin edilemesin).
        dogru = parola_dogru(kayit, parola) if kayit else (parola_ozeti(parola, b"0" * 16) and False)
        if not dogru:
            with KILIT:
                sayi += 1
                HATALAR[kullanici] = (0, simdi + KILIT_SURESI) if sayi >= AZAMI_HATA else (sayi, 0)
            return self.json_gonder({"tamam": False, "mesaj": "Kullanıcı adı veya parola hatalı."}, 401)
        j = secrets.token_urlsafe(32)
        with KILIT:
            HATALAR.pop(kullanici, None)
            OTURUMLAR[j] = (kullanici, simdi + OTURUM_SURESI)
        cerez = f"oturum={j}; Path=/; HttpOnly; SameSite=Strict; Max-Age={OTURUM_SURESI}"
        return self.json_gonder({"tamam": True, "ad": kayit["ad"], "rol": kayit["rol"]}, cerez=cerez)


if __name__ == "__main__":
    if not os.path.exists(LEAN_EXE):
        sys.exit("Önce derleyin: cd lean && lake build")
    kullanicilari_oku()
    port = int(os.environ.get("PORT", "8080"))
    print(f"Uygulama: http://localhost:{port}")
    ThreadingHTTPServer(("127.0.0.1", port), Kurye).serve_forever()
