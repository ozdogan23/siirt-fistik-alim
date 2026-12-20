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
import hashlib, hmac, json, os, re, secrets, subprocess, sys, time, threading
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler

KOK = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SITE = os.path.join(KOK, "site")
VERI = os.environ.get("FISTIK_VERI", os.path.join(KOK, "veri"))
GUNLUK = os.path.join(VERI, "olaylar.txt")
KULLANICILAR = os.path.join(VERI, "kullanicilar.json")
OTURUM_DOSYASI = os.path.join(VERI, "oturumlar.json")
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

KILIT = threading.Lock()
OTURUMLAR = {}   # jeton ÖZETİ -> (kullanıcı adı, bitiş zamanı); jetonun kendisi saklanmaz
HATALAR = {}     # kullanıcı adı -> (hata sayısı, kilit bitişi)


# ---------- Parola ----------
def parola_ozeti(parola, tuz):
    return hashlib.pbkdf2_hmac("sha256", parola.encode("utf-8"), tuz, TUR).hex()


def kullanici_olustur(ad, rol, parola):
    tuz = secrets.token_bytes(16)
    return {"ad": ad, "rol": rol, "tuz": tuz.hex(), "ozet": parola_ozeti(parola, tuz)}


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


def kullanicilari_oku():
    os.makedirs(VERI, exist_ok=True)
    if not os.path.exists(KULLANICILAR):
        k = {u: kullanici_olustur(ad, rol, ilk_parola(u, p)) for u, ad, rol, p in DEMO}
        with open(KULLANICILAR, "w", encoding="utf-8") as f:
            json.dump(k, f, ensure_ascii=False, indent=2)
    with open(KULLANICILAR, encoding="utf-8") as f:
        return json.load(f)


def kullanicilari_yaz(k):
    """Önce geçici dosyaya yazar, sonra yer değiştirir: yarıda kalan yazma dosyayı bozmaz."""
    gecici = KULLANICILAR + ".gecici"
    with open(gecici, "w", encoding="utf-8") as f:
        json.dump(k, f, ensure_ascii=False, indent=2)
    os.replace(gecici, KULLANICILAR)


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


def oturumlari_kaydet():
    """KILIT tutulurken çağrılır. Sunucu yeniden başlasa da "beni hatırla" oturumları sürer.
    Dosyada jetonlar değil, özetleri durur: dosyayı okuyan biri oturum çalamaz."""
    simdi = time.time()
    gecici = OTURUM_DOSYASI + ".gecici"
    with open(gecici, "w", encoding="utf-8") as f:
        json.dump({h: list(o) for h, o in OTURUMLAR.items() if o[1] > simdi}, f)
    os.replace(gecici, OTURUM_DOSYASI)


def oturumlari_yukle():
    if os.path.exists(OTURUM_DOSYASI):
        with open(OTURUM_DOSYASI, encoding="utf-8") as f:
            OTURUMLAR.update({h: (o[0], o[1]) for h, o in json.load(f).items() if o[1] > time.time()})


def oturumlari_kapat(kullanici, haric=None):
    haric_ozet = jeton_ozeti(haric) if haric else None
    with KILIT:
        for h in [h for h, o in OTURUMLAR.items() if o[0] == kullanici and h != haric_ozet]:
            OTURUMLAR.pop(h, None)
        oturumlari_kaydet()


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
        with KILIT:
            h = jeton_ozeti(j) if j else None
            o = OTURUMLAR.get(h) if h else None
            if not o or o[1] < time.time():
                if h in OTURUMLAR:
                    OTURUMLAR.pop(h, None)
                    oturumlari_kaydet()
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
                liste = [{"kullanici": u, "ad": v["ad"], "rol": v["rol"],
                          "rolAd": roller().get(v["rol"], {}).get("ad", v["rol"]),
                          "degistirmeli": bool(v.get("degistirmeli")), "kilitli": u in kilitli}
                         for u, v in sorted(kullanicilari_oku().items())]
                return self.json_gonder({"kullanicilar": liste,
                                         "roller": [{"kod": r, "ad": v["ad"]} for r, v in roller().items()]})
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
                j = self.jeton()
                if j:
                    OTURUMLAR.pop(jeton_ozeti(j), None)
                    oturumlari_kaydet()
            return self.json_gonder({"tamam": True}, cerez="oturum=; Path=/; HttpOnly; SameSite=Strict; Max-Age=0")

        k = self.oturum()
        if not k:
            return self.json_gonder({"tamam": False, "mesaj": "Oturum açın."}, 401)
        os.makedirs(VERI, exist_ok=True)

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

    def parola_degistir(self, k, govde):
        eski, yeni = str(govde.get("eski", "")), str(govde.get("yeni", ""))
        tum = kullanicilari_oku()
        if not parola_dogru(tum[k["kullanici"]], eski):
            return self.json_gonder({"tamam": False, "mesaj": "Mevcut şifre hatalı."}, 400)
        sorun = parola_kurali(yeni, k["kullanici"], eski)
        if sorun:
            return self.json_gonder({"tamam": False, "mesaj": sorun}, 400)
        with KILIT:
            tum = kullanicilari_oku()
            tum[k["kullanici"]] = dict(kullanici_olustur(k["ad"], k["rol"], yeni), degistirmeli=False)
            kullanicilari_yaz(tum)
        oturumlari_kapat(k["kullanici"], haric=self.jeton())   # başka cihazdaki oturumlar kapanır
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
        with KILIT:
            tum = kullanicilari_oku()
            if kullanici in tum:
                return self.json_gonder({"tamam": False, "mesaj": "Bu kullanıcı adı zaten var."}, 409)
            tum[kullanici] = dict(kullanici_olustur(ad, rol, parola), degistirmeli=True)
            kullanicilari_yaz(tum)
        return self.json_gonder({"tamam": True, "mesaj": f"{ad} eklendi. İlk girişte kendi şifresini belirleyecek."})

    def parola_sifirla(self, govde):
        kullanici = str(govde.get("kullanici", "")).strip().lower()
        yeni = str(govde.get("yeni", ""))
        with KILIT:
            tum = kullanicilari_oku()
        if kullanici not in tum:
            return self.json_gonder({"tamam": False, "mesaj": "Kullanıcı bulunamadı."}, 404)
        sorun = parola_kurali(yeni, kullanici)
        if sorun:
            return self.json_gonder({"tamam": False, "mesaj": sorun}, 400)
        with KILIT:
            tum = kullanicilari_oku()
            v = tum[kullanici]
            tum[kullanici] = dict(kullanici_olustur(v["ad"], v["rol"], yeni), degistirmeli=True)
            kullanicilari_yaz(tum)
            HATALAR.pop(kullanici, None)          # kilit de açılır
        oturumlari_kapat(kullanici)               # açık oturumları kapanır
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
            sure = HATIRLA_SURESI if govde.get("hatirla") else OTURUM_SURESI
            OTURUMLAR[jeton_ozeti(j)] = (kullanici, simdi + sure)
            oturumlari_kaydet()
        cerez = f"oturum={j}; Path=/; HttpOnly; SameSite=Strict" + ("; Secure" if HTTPS else "")
        if govde.get("hatirla"):
            cerez += f"; Max-Age={HATIRLA_SURESI}"   # yoksa tarayıcı kapanınca çerez silinir
        return self.json_gonder({"tamam": True, "ad": kayit["ad"], "rol": kayit["rol"],
                                 "parolaDegismeli": bool(kayit.get("degistirmeli"))}, cerez=cerez)


if __name__ == "__main__":
    if not os.path.exists(LEAN_EXE):
        sys.exit("Önce derleyin: cd lean && lake build")
    kullanicilari_oku()
    oturumlari_yukle()
    # Ücretsiz sunucularda disk her yeniden başlamada silinir: günlük boşsa örnek sezon yüklenir.
    if os.environ.get("FISTIK_ORNEK") == "1" and not gunluk_oku():
        with open(ORNEK, encoding="utf-8") as f:
            satirlar = [s.rstrip("\n") for s in f if s.strip() and not s.startswith("#")]
        kabul = [s for s, r in zip(satirlar, lean(satirlar)["sonuclar"]) if r["tamam"]]
        with open(GUNLUK, "w", encoding="utf-8") as f:
            f.write("".join(s + "\n" for s in kabul))
    port = int(os.environ.get("PORT", "8080"))
    adres = os.environ.get("HOST", "127.0.0.1")
    print(f"Uygulama: http://localhost:{port}", flush=True)
    ThreadingHTTPServer((adres, port), Kurye).serve_forever()
