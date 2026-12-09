"""
Sunucu güvenlik testleri (GitHub derlemesinde çalışır).
Gerçek Lean programıyla, geçici bir veri klasöründe sunucuyu başlatır ve dışarıdan dener.
"""
import json, os, subprocess, sys, tempfile, time, urllib.error, urllib.request

KOK = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PORT = 8099
ADRES = f"http://127.0.0.1:{PORT}"
SONUC = []


class Tarayici:
    """Çerezi hatırlayan, yönlendirmeyi izlemeyen küçük istemci."""
    def __init__(self):
        self.cerez = None

    def istek(self, yol, govde=None):
        veri = None if govde is None else json.dumps(govde).encode()
        r = urllib.request.Request(ADRES + yol, data=veri, method="GET" if govde is None else "POST")
        r.add_header("Content-Type", "application/json")
        if self.cerez:
            r.add_header("Cookie", self.cerez)
        acici = urllib.request.build_opener(Yonlendirme)
        try:
            y = acici.open(r, timeout=30)
            kod, basliklar, icerik = y.status, y.headers, y.read()
        except urllib.error.HTTPError as h:
            kod, basliklar, icerik = h.code, h.headers, h.read()
        c = basliklar.get("Set-Cookie")
        if c:
            self.cerez = c.split(";")[0]
        try:
            return kod, json.loads(icerik or b"null"), basliklar
        except json.JSONDecodeError:
            return kod, None, basliklar


class Yonlendirme(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *a, **k):
        return None


def kontrol(kod, aciklama, kosul):
    SONUC.append(kosul)
    print(("GEÇTİ " if kosul else "KALDI ") + kod + " " + aciklama)


def main():
    veri = tempfile.mkdtemp()
    ortam = dict(os.environ, FISTIK_VERI=veri, PORT=str(PORT))
    sunucu = subprocess.Popen([sys.executable, os.path.join(KOK, "web", "sunucu.py")], env=ortam)
    try:
        for _ in range(50):
            try:
                urllib.request.urlopen(ADRES + "/index.html", timeout=1); break
            except Exception:
                time.sleep(0.2)

        a = Tarayici()
        kod, _, b = a.istek("/panel.html")
        kontrol("G01", "oturumsuz panel giriş sayfasına yönlenir", kod == 302 and b.get("Location") == "/giris.html")
        kod, _, _ = a.istek("/api/durum")
        kontrol("G02", "oturumsuz /api/durum 401 döner", kod == 401)
        kod, c, _ = a.istek("/api/olay", {"satir": "fiyat 1 1 30000"})
        kontrol("G03", "oturumsuz işlem reddedilir", kod == 401)
        kod, c, _ = a.istek("/api/vitrin")
        kontrol("G04", "ana sayfa verisi açık ama kişisel bilgi içermez",
                kod == 200 and "ureticiler" not in c and "ureticiSayisi" in c)

        dosya = open(os.path.join(veri, "kullanicilar.json"), encoding="utf-8").read()
        kontrol("G05", "parolalar düz metin saklanmaz", "Fistik.Kantar26" not in dosya and '"ozet"' in dosya)

        kod, c, _ = a.istek("/api/giris", {"kullanici": "kantar", "parola": "yanlis"})
        kontrol("G06", "yanlış parola reddedilir", kod == 401 and not c["tamam"])

        y = Tarayici()
        kod, c, _ = y.istek("/api/giris", {"kullanici": "yonetici", "parola": "Fistik.Yonetici26"})
        kontrol("G07", "yönetici doğru parolayla girer", kod == 200 and c["tamam"])
        kod, c, _ = y.istek("/api/ornek", {})
        kontrol("G08", "yönetici örnek verileri yükleyebilir", kod == 200)

        k = Tarayici()
        k.istek("/api/giris", {"kullanici": "kantar", "parola": "Fistik.Kantar26"})
        kod, c, _ = k.istek("/api/ben")
        kontrol("G09", "kantar rolü Lean'in yetki listesini alır",
                kod == 200 and c["rol"] == "kantar" and "tartim" in c["izinler"] and "odeme" not in c["izinler"])
        kod, c, _ = k.istek("/api/olay", {"satir": "odeme 1 3 100"})
        kontrol("G10", "kantar ödeme yapamaz (Lean yetki kararı, 403)", kod == 403 and not c["tamam"])
        kod, c, _ = k.istek("/api/olay", {"satir": "tartim 1 3 50000 1000"})
        kontrol("G11", "kantar tartım yapabilir", kod == 200 and c["tamam"])
        kontrol("G12", "işlem yapan kişinin adıyla kaydedilir",
                c["gunluk"][-1].startswith("@kantar tartim") and c["sonuclar"][-1]["kim"] == "kantar")
        kod, c, _ = k.istek("/api/sifirla", {})
        kontrol("G13", "kantar günlüğü sıfırlayamaz", kod == 403)
        kod, c, _ = k.istek("/api/olay", {"satir": "@yonetici fiyat 3 1 1"})
        kontrol("G14", "başkası adına satır yazılamaz", kod == 400)

        s = Tarayici()
        for _ in range(5):
            s.istek("/api/giris", {"kullanici": "satis", "parola": "yanlis"})
        kod, c, _ = s.istek("/api/giris", {"kullanici": "satis", "parola": "Fistik.Satis26"})
        kontrol("G15", "5 hatalı denemeden sonra doğru parola da 5 dk kabul edilmez", kod == 429)

        k.istek("/api/cikis", {})
        kod, _, _ = k.istek("/api/durum")
        kontrol("G16", "çıkıştan sonra oturum geçersiz", kod == 401)
    finally:
        sunucu.terminate()

    gecen = sum(SONUC)
    print(f"{gecen}/{len(SONUC)} sunucu testi geçti.")
    sys.exit(0 if gecen == len(SONUC) else 1)


if __name__ == "__main__":
    main()
