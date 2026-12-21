"""
Sunucu güvenlik testleri (GitHub derlemesinde çalışır).
Gerçek Lean programıyla, geçici bir veri klasöründe sunucuyu başlatır ve dışarıdan dener.
"""
import json, os, sqlite3, subprocess, sys, tempfile, time, urllib.error, urllib.request
from concurrent.futures import ThreadPoolExecutor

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


def sorgu(veri, sql):
    """Veritabanına sunucunun dışından, doğrudan SQL ile bakar."""
    b = sqlite3.connect(os.path.join(veri, "fistik.db"), timeout=30)
    try:
        return b.execute(sql).fetchall()
    finally:
        b.close()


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

        dosya = open(os.path.join(veri, "fistik.db"), "rb").read()
        ozetler = sorgu(veri, "SELECT ozet FROM kullanicilar")
        kontrol("G05", "parolalar düz metin saklanmaz",
                b"Fistik.Kantar26" not in dosya and len(ozetler) == 5 and all(len(o) == 64 for o, in ozetler))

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

        # --- Şifre değiştirme ---
        m = Tarayici()
        m.istek("/api/giris", {"kullanici": "muhasebe", "parola": "Fistik.Muhasebe26"})
        m2 = Tarayici()
        m2.istek("/api/giris", {"kullanici": "muhasebe", "parola": "Fistik.Muhasebe26"})   # ikinci cihaz
        kod, c, _ = m.istek("/api/parola", {"eski": "yanlis", "yeni": "YeniSifre2026"})
        kontrol("G17", "mevcut şifre yanlışsa değişmez", kod == 400)
        kod, c, _ = m.istek("/api/parola", {"eski": "Fistik.Muhasebe26", "yeni": "kisa1"})
        kontrol("G18", "zayıf şifre kabul edilmez", kod == 400 and "10" in c["mesaj"])
        kod, c, _ = m.istek("/api/parola", {"eski": "Fistik.Muhasebe26", "yeni": "muhasebe2026x"})
        kontrol("G19", "kullanıcı adını içeren şifre kabul edilmez", kod == 400)
        kod, c, _ = m.istek("/api/parola", {"eski": "Fistik.Muhasebe26", "yeni": "KuruYemis.2026"})
        kontrol("G20", "kurala uyan şifre değişir", kod == 200 and c["tamam"])
        kod, _, _ = m2.istek("/api/durum")
        kontrol("G21", "şifre değişince diğer cihazdaki oturum kapanır", kod == 401)
        kod, _, _ = m.istek("/api/durum")
        kontrol("G22", "şifreyi değiştiren cihazın oturumu sürer", kod == 200)
        kod, _, _ = Tarayici().istek("/api/giris", {"kullanici": "muhasebe", "parola": "Fistik.Muhasebe26"})
        kod2, _, _ = Tarayici().istek("/api/giris", {"kullanici": "muhasebe", "parola": "KuruYemis.2026"})
        kontrol("G23", "eski şifre artık geçmez, yenisi geçer", kod == 401 and kod2 == 200)

        # --- Kullanıcı yönetimi (yalnız yönetici) ---
        kod, _, _ = m.istek("/api/kullanicilar")
        kontrol("G24", "yönetici olmayan kullanıcı listesini göremez", kod == 403)
        kod, _, _ = m.istek("/api/kullanici-ekle", {"kullanici": "zeynep", "ad": "Zeynep", "rol": "yonetici", "parola": "Gecici.12345"})
        kontrol("G25", "yönetici olmayan kullanıcı ekleyemez", kod == 403)
        kod, c, _ = y.istek("/api/kullanici-ekle", {"kullanici": "zeynep", "ad": "Zeynep Kaya", "rol": "kalite", "parola": "Gecici.12345"})
        kontrol("G26", "yönetici yeni personel ekler", kod == 200 and c["tamam"])
        kod, _, _ = y.istek("/api/kullanici-ekle", {"kullanici": "zeynep", "ad": "Başka", "rol": "kalite", "parola": "Gecici.12345"})
        kontrol("G27", "aynı kullanıcı adı ikinci kez eklenemez", kod == 409)
        kod, _, _ = y.istek("/api/kullanici-ekle", {"kullanici": "ali", "ad": "Ali", "rol": "patron", "parola": "Gecici.12345"})
        kontrol("G28", "tanımsız rol verilemez", kod == 400)
        z = Tarayici()
        kod, c, _ = z.istek("/api/giris", {"kullanici": "zeynep", "parola": "Gecici.12345"})
        kontrol("G29", "yeni personel girer, şifresini değiştirmesi istenir", kod == 200 and c["parolaDegismeli"])
        kod, _, _ = z.istek("/api/olay", {"satir": "kabul 9 1 10"})
        kontrol("G30", "şifresini değiştirmeden işlem yapamaz", kod == 403)
        z.istek("/api/parola", {"eski": "Gecici.12345", "yeni": "Kalite.Yeni2026"})
        kod, c, _ = z.istek("/api/ben")
        kontrol("G31", "şifresini değiştirince rolüyle çalışır", c["rol"] == "kalite" and not c["parolaDegismeli"])

        # --- Şifre sıfırlama ---
        kod, c, _ = y.istek("/api/parola-sifirla", {"kullanici": "zeynep", "yeni": "Gecici.67890"})
        kod2, _, _ = z.istek("/api/durum")
        kontrol("G32", "yönetici şifre sıfırlayınca açık oturum kapanır", kod == 200 and kod2 == 401)
        kod, c, _ = Tarayici().istek("/api/giris", {"kullanici": "zeynep", "parola": "Gecici.67890"})
        kontrol("G33", "geçici şifreyle girilir ve değiştirmesi istenir", kod == 200 and c["parolaDegismeli"])

        # --- Beni hatırla ---
        h1 = Tarayici()
        _, _, b1 = h1.istek("/api/giris", {"kullanici": "kalite", "parola": "Fistik.Kalite26", "hatirla": True})
        _, _, b2 = Tarayici().istek("/api/giris", {"kullanici": "kalite", "parola": "Fistik.Kalite26", "hatirla": False})
        kontrol("G34", "beni hatırla 30 günlük çerez verir, seçilmezse tarayıcı kapanınca biter",
                "Max-Age=2592000" in b1.get("Set-Cookie", "") and "Max-Age" not in b2.get("Set-Cookie", ""))
        dosya = open(os.path.join(veri, "fistik.db"), "rb").read()
        kontrol("G35", "veritabanında jeton değil özeti saklanır",
                h1.cerez.split("=", 1)[1].encode() not in dosya and sorgu(veri, "SELECT COUNT(*) FROM oturumlar")[0][0] > 0)

        # --- Veritabanı ---
        son = sorgu(veri, "SELECT kullanici, tur, satir FROM olaylar ORDER BY id DESC LIMIT 1")[0]
        kontrol("G37", "kabul edilen işlem olaylar tablosuna yapan kişiyle yazılır",
                son == ("kantar", "tartim", "tartim 1 3 50000 1000"))
        once = sorgu(veri, "SELECT COUNT(*) FROM olaylar")
        kod, c, _ = y.istek("/api/olay", {"satir": "odeme 1 3 999999999"})
        kontrol("G38", "Lean'in reddettiği işlem tabloya yazılmaz",
                not c["tamam"] and sorgu(veri, "SELECT COUNT(*) FROM olaylar") == once)
        try:
            sorgu(veri, "UPDATE olaylar SET satir = 'odeme 1 1 1' WHERE id = 1")
            degisti = True
        except sqlite3.IntegrityError:
            degisti = False
        kontrol("G39", "kaydedilmiş olay SQL ile bile değiştirilemez", not degisti)
        y.istek("/api/olay", {"satir": "tartim 2 3 11000 1000"})
        _, c, _ = y.istek("/api/olay", {"satir": "tartim 2 3 11000 1000"})
        kimlik = c["durum"]["teslimatlar"][-1]["id"]
        with ThreadPoolExecutor(8) as havuz:
            hepsi = list(havuz.map(lambda _: y.istek("/api/olay", {"satir": f"kabul {kimlik} 1 0"})[1]["tamam"], range(8)))
        kontrol("G40", "aynı anda gelen 8 aynı istekten yalnızca biri kabul edilir", hepsi.count(True) == 1
                and sorgu(veri, f"SELECT COUNT(*) FROM olaylar WHERE satir = 'kabul {kimlik} 1 0'")[0][0] == 1)
    finally:
        sunucu.terminate()
        sunucu.wait()

    # Sunucu yeniden başlasa da "beni hatırla" oturumu sürer
    sunucu = subprocess.Popen([sys.executable, os.path.join(KOK, "web", "sunucu.py")], env=ortam)
    try:
        for _ in range(50):
            try:
                urllib.request.urlopen(ADRES + "/index.html", timeout=1); break
            except Exception:
                time.sleep(0.2)
        kod, c, _ = h1.istek("/api/ben")
        kontrol("G36", "sunucu yeniden başlasa da hatırlanan oturum sürer", kod == 200 and c["kullanici"] == "kalite")
    finally:
        sunucu.terminate()

    gecen = sum(SONUC)
    print(f"{gecen}/{len(SONUC)} sunucu testi geçti.")
    sys.exit(0 if gecen == len(SONUC) else 1)


if __name__ == "__main__":
    main()
