"""
İnce HTTP kuryesi. İŞ KURALI İÇERMEZ: her isteği Lean programına iletir.

- Kimlik doğrulama (kim olduğunu kanıtlama) burada: kullanıcı adı + parola, oturum çerezi.
  Parolalar düz metin saklanmaz: PBKDF2-SHA256, kullanıcı başına rastgele tuz, 200.000 tur.
- Yetki (ne yapabileceği) Lean'dedir: her işlemden önce `fistik yetki <rol>` sorulur.
- Kalıcı veri SQLite veritabanındadır (veri/fistik.db): kullanicilar, oturumlar, olaylar tabloları.
- Durum saklanmaz; olaylar tablosu her istekte sırayla Lean'e baştan oynatılır.
  Lean'e giden satırın başında işlemi yapan kullanıcı yazar: "@kantar tartim 1 1 105000 5000".

Çalıştırma:  python3 web/sunucu.py      ->  http://localhost:8080
Gereken:     lean klasöründe `lake build` ve `lake exe fistik site ../web/uygulama ../site`
İlk çalıştırmada veri/fistik.db demo kullanıcılarla oluşturulur (README'ye bakın).
"""
import hashlib, hmac, json, os, re, secrets, sqlite3, subprocess, sys, time, threading
from contextlib import contextmanager
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler

KOK = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SITE = os.path.join(KOK, "site")
VERI = os.environ.get("FISTIK_VERI", os.path.join(KOK, "veri"))
VERITABANI = os.path.join(VERI, "fistik.db")
ORNEK = os.path.join(KOK, "ornek", "olaylar.txt")
LEAN_EXE = os.path.join(KOK, "lean", ".lake", "build", "bin", "fistik.exe" if os.name == "nt" else "fistik")

HTTPS = os.environ.get("FISTIK_HTTPS") == "1"   # yayında: çerez yalnızca HTTPS ile gider
# Sunum modu: giriş ekranında demo kullanıcılar ve şifreleri gösterilir, ilk şifreler de bunlardır.
# Sunumdan sonra kapatın (Dockerfile'daki FISTIK_DEMO_GIRIS=1 satırını silin).
DEMO_GIRIS = os.environ.get("FISTIK_DEMO_GIRIS") == "1"
DEMO_ORTAK_SIFRE = "Fistik2026"   # sunum modunda bütün demo hesapların şifresi (şifre kuralına uyar)
TUR = 200_000                 # PBKDF2 tur sayısı
OTURUM_SURESI = 8 * 3600      # 8 saat (bir vardiya)
HATIRLA_SURESI = 30 * 24 * 3600   # "Beni hatırla": 30 gün
AZAMI_HATA = 5                # art arda yanlış parola
KILIT_SURESI = 5 * 60         # 5 dakika kilit

DEMO = [  # kullanıcı adı, ad, rol, parola  (yalnızca ilk kurulum için; değiştirilmeli)
    ("yonetici", "Merkez Yöneticisi", "yonetici", "Fistik.Yonetici26"),
    ("kantar", "Kantar Operatörü", "kantar", "Fistik.Kantar26"),
    ("kalite", "Kalite Kontrol", "kalite", "Fistik.Kalite26"),
    ("muhasebe", "Muhasebe", "muhasebe", "Fistik.Muhasebe26"),
    ("satis", "Satış Sorumlusu", "satis", "Fistik.Satis26"),
]

KILIT = threading.Lock()   # HATALAR sözlüğünü korur
HATALAR = {}     # kullanıcı adı -> (hata sayısı, kilit bitişi)


# ---------- Veritabanı (SQLite) ----------
SEMA = """
CREATE TABLE IF NOT EXISTS kullanicilar (
    kullanici    TEXT PRIMARY KEY,
    ad           TEXT NOT NULL,
    rol          TEXT NOT NULL,
    tuz          TEXT NOT NULL,              -- kullanıcı başına rastgele
    ozet         TEXT NOT NULL,              -- PBKDF2 özeti; parolanın kendisi saklanmaz
    degistirmeli INTEGER NOT NULL DEFAULT 0  -- 1: geçici şifre, ilk girişte değişmeli
);
CREATE TABLE IF NOT EXISTS oturumlar (
    jeton_ozeti TEXT PRIMARY KEY,            -- SHA-256; jetonun kendisi saklanmaz
    kullanici   TEXT NOT NULL REFERENCES kullanicilar(kullanici),
    bitis       REAL NOT NULL
);
CREATE TABLE IF NOT EXISTS olaylar (
    id        INTEGER PRIMARY KEY,           -- oynatma sırası
    kullanici TEXT REFERENCES kullanicilar(kullanici),  -- örnek sezonda boş
    tur       TEXT NOT NULL,                 -- tartim, kabul, odeme ...
    satir     TEXT NOT NULL,                 -- Lean'in okuduğu olay satırı
    zaman     TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP   -- yalnız denetim için; hesaba girmez
);
CREATE TRIGGER IF NOT EXISTS olay_degismez BEFORE UPDATE ON olaylar
BEGIN SELECT RAISE(ABORT, 'Kaydedilmiş olay değiştirilemez.'); END;
"""


@contextmanager
def veritabani(yaz=False):
    """Tek işlem (transaction): blok hatasız biterse COMMIT, hata çıkarsa ROLLBACK.
    yaz=True baştan yazma kilidi alır: okuma, karar ve ekleme arasına başka kayıt giremez."""
    b = sqlite3.connect(VERITABANI, timeout=30, isolation_level=None)
    b.row_factory = sqlite3.Row
    try:
        b.execute("PRAGMA foreign_keys = ON")
        b.execute("BEGIN IMMEDIATE" if yaz else "BEGIN")
        try:
            yield b
        except BaseException:
            b.execute("ROLLBACK")
            raise
        b.execute("COMMIT")
    finally:
        b.close()


def veritabani_kur():
    """Tabloları açar; hiç kullanıcı yoksa demo kullanıcıları ekler."""
    os.makedirs(VERI, exist_ok=True)
    b = sqlite3.connect(VERITABANI)
    b.executescript(SEMA)
    b.close()
    with veritabani(yaz=True) as b:
        b.execute("DELETE FROM oturumlar WHERE bitis <= ?", (time.time(),))
        if not kullanicilari_oku(b):
            for u, ad, rol, p in DEMO:
                kullanici_yaz(b, u, kullanici_olustur(ad, rol, ilk_parola(u, p)))


# ---------- Parola ----------
def parola_ozeti(parola, tuz):
    return hashlib.pbkdf2_hmac("sha256", parola.encode("utf-8"), tuz, TUR).hex()


def kullanici_olustur(ad, rol, parola, degistirmeli=False):
    tuz = secrets.token_bytes(16)
    return {"ad": ad, "rol": rol, "tuz": tuz.hex(), "ozet": parola_ozeti(parola, tuz), "degistirmeli": degistirmeli}


def ilk_parola(kullanici, demo):
    """Yayında ilk şifreler ortam değişkeninden gelir (FISTIK_PAROLA_YONETICI gibi);
    yoksa yerel deneme şifresi kullanılır. Şifreler depoda durmaz.
    Sunum modunda ekranda gösterilen şifre ile gerçek şifre aynı olsun diye demo şifresi kullanılır."""
    if DEMO_GIRIS:
        return DEMO_ORTAK_SIFRE
    deger = os.environ.get("FISTIK_PAROLA_" + kullanici.upper(), "").strip()
    if deger:
        return deger
    # Yayında deneme şifresi asla kullanılmaz: şifresi verilmeyen hesap kimsenin bilmediği rastgele şifre alır.
    return secrets.token_urlsafe(24) if HTTPS else demo


def kullanicilari_oku(b):
    return {k["kullanici"]: dict(k) for k in b.execute("SELECT * FROM kullanicilar")}


def kullanici_yaz(b, kullanici, k):
    b.execute("""INSERT INTO kullanicilar (kullanici, ad, rol, tuz, ozet, degistirmeli) VALUES (?, ?, ?, ?, ?, ?)
                 ON CONFLICT (kullanici) DO UPDATE SET ad = excluded.ad, rol = excluded.rol, tuz = excluded.tuz,
                 ozet = excluded.ozet, degistirmeli = excluded.degistirmeli""",
              (kullanici, k["ad"], k["rol"], k["tuz"], k["ozet"], int(k["degistirmeli"])))


def parola_kurali(parola, kullanici, eski=None):
    """Şifre kuralı. Uygunsa None, değilse sebebi döndürür."""
    if len(parola) < 10:
        return "Şifre en az 10 karakter olmalı."
    if not re.search(r"[A-Za-zÇĞİÖŞÜçğıöşü]", parola) or not re.search(r"[0-9]", parola):
        return "Şifrede en az bir harf ve bir rakam olmalı."
    if kullanici.lower() in parola.lower():
        return "Şifre kullanıcı adını içeremez."
    if eski is not None and parola == eski:
        return "Yeni şifre eskisiyle aynı olamaz."
    return None


def jeton_ozeti(j):
    return hashlib.sha256(j.encode("utf-8")).hexdigest()


def oturumlari_kapat(b, kullanici, haric=None):
    b.execute("DELETE FROM oturumlar WHERE kullanici = ? AND jeton_ozeti <> ?",
              (kullanici, jeton_ozeti(haric) if haric else ""))


def parola_dogru(kayit, parola):
    beklenen = kayit["ozet"]
    gelen = parola_ozeti(parola, bytes.fromhex(kayit["tuz"]))
    return hmac.compare_digest(beklenen, gelen)   # sabit süreli karşılaştırma


# ---------- Lean ----------
def gunluk_oku(b):
    """Olayları kayıt sırasıyla, Lean'in okuduğu biçimde döndürür."""
    return [("@" + o["kullanici"] + " " if o["kullanici"] else "") + o["satir"]
            for o in b.execute("SELECT kullanici, satir FROM olaylar ORDER BY id")]


def olay_ekle(b, kullanici, satir):
    b.execute("INSERT INTO olaylar (kullanici, tur, satir) VALUES (?, ?, ?)", (kullanici, satir.split()[0], satir))


def ornek_yukle(b):
    """Günlüğü örnek sezonla değiştirir; Lean'in reddettiği satırlar yazılmaz."""
    with open(ORNEK, encoding="utf-8") as f:
        satirlar = [s.rstrip("\n") for s in f if s.strip() and not s.startswith("#")]
    kabul = [s for s, r in zip(satirlar, lean(satirlar)["sonuclar"]) if r["tamam"]]
    b.execute("DELETE FROM olaylar")
    for s in kabul:
        olay_ekle(b, None, s)
    return kabul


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

    # Tarayıcı dosyaları önbellekten körü körüne kullanmasın: her açılışta sunucuya sorar,
    # dosya değişmediyse 304 döner. Böylece yeni yayın Ctrl+F5 gerekmeden görünür.
    def send_header(self, ad, deger):
        if ad.lower() == "cache-control":
            self._onbellek_ayarli = True
        super().send_header(ad, deger)

    def end_headers(self):
        if not getattr(self, "_onbellek_ayarli", False):
            self.send_header("Cache-Control", "no-cache")
        self._onbellek_ayarli = False
        super().end_headers()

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
        if not j:
            return None
        with veritabani() as b:
            k = b.execute("""SELECT k.* FROM oturumlar o JOIN kullanicilar k ON k.kullanici = o.kullanici
                             WHERE o.jeton_ozeti = ? AND o.bitis > ?""", (jeton_ozeti(j), time.time())).fetchone()
        return dict(k) if k else None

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
            with veritabani() as b:
                g = gunluk_oku(b)
            return self.json_gonder(lean_cagir(["vitrin"], "\n".join(g) + "\n"))
        if yol == "/api/demo-giris":   # yalnız sunum modunda: giriş ekranındaki demo kullanıcı listesi
            if not DEMO_GIRIS:
                return self.json_gonder({"acik": False})
            return self.json_gonder({"acik": True, "parola": DEMO_ORTAK_SIFRE, "kullanicilar": [
                {"kullanici": u, "ad": ad} for u, ad, _, _ in DEMO]})
        if yol.startswith("/api/"):
            k = self.oturum()
            if not k:
                return self.json_gonder({"mesaj": "Oturum açın."}, 401)
            if yol == "/api/ben":
                r = roller().get(k["rol"], {"ad": k["rol"], "izinler": []})
                return self.json_gonder({"kullanici": k["kullanici"], "ad": k["ad"], "rol": k["rol"],
                                         "rolAd": r["ad"], "izinler": r["izinler"],
                                         "parolaDegismeli": bool(k.get("degistirmeli"))})
            if yol == "/api/kullanicilar":
                if k["rol"] != "yonetici":
                    return self.json_gonder({"mesaj": "Bu ekran yalnızca yöneticiye açık."}, 403)
                simdi = time.time()
                with KILIT:
                    kilitli = {u for u, (_, b) in HATALAR.items() if b > simdi}
                with veritabani() as b:
                    tum = kullanicilari_oku(b)
                liste = [{"kullanici": u, "ad": v["ad"], "rol": v["rol"],
                          "rolAd": roller().get(v["rol"], {}).get("ad", v["rol"]),
                          "degistirmeli": bool(v.get("degistirmeli")), "kilitli": u in kilitli}
                         for u, v in sorted(tum.items())]
                return self.json_gonder({"kullanicilar": liste,
                                         "roller": [{"kod": r, "ad": v["ad"]} for r, v in roller().items()]})
            if yol == "/api/durum":
                with veritabani() as b:
                    g = gunluk_oku(b)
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
            j = self.jeton()
            if j:
                with veritabani(yaz=True) as b:
                    b.execute("DELETE FROM oturumlar WHERE jeton_ozeti = ?", (jeton_ozeti(j),))
            return self.json_gonder({"tamam": True}, cerez="oturum=; Path=/; HttpOnly; SameSite=Strict; Max-Age=0")

        k = self.oturum()
        if not k:
            return self.json_gonder({"tamam": False, "mesaj": "Oturum açın."}, 401)

        if yol == "/api/parola":
            return self.parola_degistir(k, govde)
        if yol in ("/api/kullanici-ekle", "/api/parola-sifirla"):
            if k["rol"] != "yonetici":
                return self.json_gonder({"tamam": False, "mesaj": "Bu işlem yalnızca yöneticiye açık."}, 403)
            return self.kullanici_ekle(govde) if yol == "/api/kullanici-ekle" else self.parola_sifirla(govde)
        # Yöneticinin verdiği geçici şifreyle giren kişi önce kendi şifresini belirler.
        if k.get("degistirmeli"):
            return self.json_gonder({"tamam": False, "mesaj": "Önce şifrenizi değiştirin."}, 403)

        if yol == "/api/olay":
            satir = str(govde.get("satir", "")).replace("\n", " ").replace("\r", " ").strip()
            if satir.startswith("@"):
                return self.json_gonder({"tamam": False, "mesaj": "Geçersiz satır."}, 400)
            yetki = lean_cagir(["yetki", k["rol"]], satir + "\n")   # karar Lean'de
            if not yetki["izin"]:
                with veritabani() as b:
                    g = gunluk_oku(b)
                return self.json_gonder({"tamam": False, "mesaj": yetki["mesaj"], "gunluk": g, **lean(g)}, 403)
            kayit = "@" + k["kullanici"] + " " + satir
            with veritabani(yaz=True) as b:   # aynı anda gelen iki işlem sırayla değerlendirilir
                g = gunluk_oku(b)
                sonuc = lean(g + [kayit])
                son = sonuc["sonuclar"][-1] if sonuc["sonuclar"] else {"tamam": False, "mesaj": "Boş satır."}
                if son["tamam"]:
                    olay_ekle(b, k["kullanici"], satir)
                    g = g + [kayit]
            if not son["tamam"]:
                sonuc = lean(g)  # reddedilen satır günlüğe yazılmaz
            return self.json_gonder({"tamam": son["tamam"], "mesaj": son["mesaj"], "gunluk": g, **sonuc})

        # Bakım işlemleri: iş olayı değil, bütün günlüğü değiştirir; yalnızca yönetici.
        if yol in ("/api/ornek", "/api/sifirla"):
            if k["rol"] != "yonetici":
                return self.json_gonder({"tamam": False, "mesaj": "Bu işlem yalnızca yöneticiye açık."}, 403)
            if yol == "/api/ornek":
                with veritabani(yaz=True) as b:
                    kabul = ornek_yukle(b)
                return self.json_gonder({"tamam": True, "mesaj": "Örnek veriler yüklendi.", "gunluk": kabul, **lean(kabul)})
            with veritabani(yaz=True) as b:
                b.execute("DELETE FROM olaylar")
            return self.json_gonder({"tamam": True, "mesaj": "Günlük sıfırlandı.", "gunluk": [], **lean([])})
        self.send_error(404)

    def parola_degistir(self, k, govde):
        eski, yeni = str(govde.get("eski", "")), str(govde.get("yeni", ""))
        if not parola_dogru(k, eski):
            return self.json_gonder({"tamam": False, "mesaj": "Mevcut şifre hatalı."}, 400)
        sorun = parola_kurali(yeni, k["kullanici"], eski)
        if sorun:
            return self.json_gonder({"tamam": False, "mesaj": sorun}, 400)
        with veritabani(yaz=True) as b:
            kullanici_yaz(b, k["kullanici"], kullanici_olustur(k["ad"], k["rol"], yeni))
            oturumlari_kapat(b, k["kullanici"], haric=self.jeton())   # başka cihazdaki oturumlar kapanır
        return self.json_gonder({"tamam": True, "mesaj": "Şifreniz değiştirildi."})

    def kullanici_ekle(self, govde):
        kullanici = str(govde.get("kullanici", "")).strip().lower()
        ad = str(govde.get("ad", "")).strip()
        rol = str(govde.get("rol", ""))
        parola = str(govde.get("parola", ""))
        if not re.fullmatch(r"[a-z0-9._-]{3,20}", kullanici):
            return self.json_gonder({"tamam": False, "mesaj": "Kullanıcı adı 3-20 karakter olmalı: küçük harf, rakam, nokta, tire."}, 400)
        if not ad:
            return self.json_gonder({"tamam": False, "mesaj": "Ad soyad yazın."}, 400)
        if rol not in roller():
            return self.json_gonder({"tamam": False, "mesaj": "Tanımsız rol."}, 400)
        sorun = parola_kurali(parola, kullanici)
        if sorun:
            return self.json_gonder({"tamam": False, "mesaj": sorun}, 400)
        with veritabani(yaz=True) as b:
            var = kullanici in kullanicilari_oku(b)
            if not var:
                kullanici_yaz(b, kullanici, kullanici_olustur(ad, rol, parola, degistirmeli=True))
        if var:
            return self.json_gonder({"tamam": False, "mesaj": "Bu kullanıcı adı zaten var."}, 409)
        return self.json_gonder({"tamam": True, "mesaj": f"{ad} eklendi. İlk girişte kendi şifresini belirleyecek."})

    def parola_sifirla(self, govde):
        kullanici = str(govde.get("kullanici", "")).strip().lower()
        yeni = str(govde.get("yeni", ""))
        with veritabani() as b:
            v = kullanicilari_oku(b).get(kullanici)
        if not v:
            return self.json_gonder({"tamam": False, "mesaj": "Kullanıcı bulunamadı."}, 404)
        sorun = parola_kurali(yeni, kullanici)
        if sorun:
            return self.json_gonder({"tamam": False, "mesaj": sorun}, 400)
        with veritabani(yaz=True) as b:
            kullanici_yaz(b, kullanici, kullanici_olustur(v["ad"], v["rol"], yeni, degistirmeli=True))
            oturumlari_kapat(b, kullanici)        # açık oturumları kapanır
        with KILIT:
            HATALAR.pop(kullanici, None)          # kilit de açılır
        return self.json_gonder({"tamam": True, "mesaj": f"{v['ad']} için geçici şifre verildi. İlk girişte değiştirecek."})

    def giris(self, govde):
        kullanici = str(govde.get("kullanici", "")).strip().lower()
        parola = str(govde.get("parola", ""))
        simdi = time.time()
        with KILIT:
            sayi, bitis = HATALAR.get(kullanici, (0, 0))
        if bitis > simdi:
            dk = int((bitis - simdi) // 60) + 1
            return self.json_gonder({"tamam": False, "mesaj": f"Çok fazla hatalı deneme. {dk} dakika sonra tekrar deneyin."}, 429)
        with veritabani() as b:
            kayit = kullanicilari_oku(b).get(kullanici)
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
        sure = HATIRLA_SURESI if govde.get("hatirla") else OTURUM_SURESI
        with veritabani(yaz=True) as b:   # sunucu yeniden başlasa da "beni hatırla" oturumu sürer
            b.execute("INSERT INTO oturumlar (jeton_ozeti, kullanici, bitis) VALUES (?, ?, ?)",
                      (jeton_ozeti(j), kullanici, simdi + sure))
        cerez = f"oturum={j}; Path=/; HttpOnly; SameSite=Strict" + ("; Secure" if HTTPS else "")
        if govde.get("hatirla"):
            cerez += f"; Max-Age={HATIRLA_SURESI}"   # yoksa tarayıcı kapanınca çerez silinir
        return self.json_gonder({"tamam": True, "ad": kayit["ad"], "rol": kayit["rol"],
                                 "parolaDegismeli": bool(kayit.get("degistirmeli"))}, cerez=cerez)


if __name__ == "__main__":
    if not os.path.exists(LEAN_EXE):
        sys.exit("Önce derleyin: cd lean && lake build")
    veritabani_kur()
    # Ücretsiz sunucularda disk her yeniden başlamada silinir: günlük boşsa örnek sezon yüklenir.
    if os.environ.get("FISTIK_ORNEK") == "1":
        with veritabani(yaz=True) as b:
            if not gunluk_oku(b):
                ornek_yukle(b)
    port = int(os.environ.get("PORT", "8080"))
    adres = os.environ.get("HOST", "127.0.0.1")
    print(f"Uygulama: http://localhost:{port}", flush=True)
    ThreadingHTTPServer((adres, port), Kurye).serve_forever()
