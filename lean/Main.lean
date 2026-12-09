/-
  Komut satırı:
    fistik test              -> kabul testlerini çalıştırır (biri kalırsa çıkış kodu 1)
    fistik site <icerik> <cikti>  -> web sitesini üretir
    fistik calistir < olaylar.txt -> olayları satır satır işler
    fistik json < olaylar.txt     -> olay günlüğünü oynatır, durumu JSON yazar (web uygulaması)
-/
import Fistik
open Fistik

partial def satirlariOku (stdin : IO.FS.Stream) (acc : Array String) : IO (Array String) := do
  let line ← stdin.getLine
  if line.isEmpty then return acc
  satirlariOku stdin (acc.push line)

partial def dongu (stdin : IO.FS.Stream) (d : Durum) (no : Nat) : IO Durum := do
  let line ← stdin.getLine
  if line.isEmpty then return d
  let s := line.trim
  if s.isEmpty || s.startsWith "#" then
    dongu stdin d (no + 1)
  else
    match satirOku s with
    | none =>
      IO.println s!"{no}: ANLAŞILMADI: {s}"
      dongu stdin d (no + 1)
    | some o =>
      match adim d o with
      | .ok d' =>
        IO.println s!"{no}: TAMAM: {o.aciklama}"
        dongu stdin d' (no + 1)
      | .error e =>
        IO.println s!"{no}: RED: {e.mesaj}"
        dongu stdin d (no + 1)

def hesapOzeti (d : Durum) : IO Unit := do
  IO.println "--- Hesaplar ---"
  for u in d.ureticiler do
    let h := d.hesapBul u.id
    IO.println s!"{u.id} {u.ad}: hakediş {tl h.hakedis}, avans {tl h.avans}, ödenen {tl h.odenen}, ödenebilir {tl h.odenebilir}"
  IO.println "--- Stok ---"
  for s in Sinif.hepsi do
    IO.println s!"{s.ad}: {kg (d.stok.miktar s)}"

/-- İçerik dosyasının ilk satırı: <!-- baslik: ... --> -/
def baslikAyir (metin : String) : String × String :=
  match metin.splitOn "\n" with
  | ilk :: kalan =>
    if ilk.startsWith "<!-- baslik:" then
      (((ilk.drop 12).dropRight 3).trim, "\n".intercalate kalan)
    else ("", metin)
  | [] => ("", metin)

def siteUret (icerik cikti : System.FilePath) : IO Unit := do
  IO.FS.createDirAll cikti
  let dosyalar := ["index.html", "proje.html", "konular.html", "kapsam.html", "durum-makinesi.html",
                   "belirsizlik.html", "kanitlar.html"]
  for f in dosyalar do
    let (baslik, govde) := baslikAyir (← IO.FS.readFile (icerik / f))
    IO.FS.writeFile (cikti / f) (sayfa f baslik govde)
  IO.FS.writeFile (cikti / "stil.css") (← IO.FS.readFile (icerik / "stil.css"))
  IO.FS.writeFile (cikti / "uygulama.js") (← IO.FS.readFile (icerik / "uygulama.js"))
  IO.FS.writeFile (cikti / "sonuclar.html") sonuclarSayfasi
  IO.FS.writeFile (cikti / "senaryo.html") senaryoSayfasi
  IO.println s!"Site üretildi: {cikti}"

def main (args : List String) : IO UInt32 := do
  match args with
  | ["test"] =>
    let rs := tumSonuclar
    for r in rs do
      let etiket := if r.gecti then "GEÇTİ" else "KALDI"
      IO.println s!"{etiket} {r.test.kod} [{r.test.konu}] {r.aciklama}"
    let kalan := (rs.filter (fun r => !r.gecti)).length
    IO.println s!"{rs.length - kalan}/{rs.length} test geçti."
    return (if kalan == 0 then 0 else 1)
  | ["site", icerik, cikti] =>
    siteUret icerik cikti
    return 0
  | ["json"] =>
    let satirlar ← satirlariOku (← IO.getStdin) #[]
    IO.println (jsonCalistir satirlar.toList)
    return 0
  | ["calistir"] =>
    let d ← dongu (← IO.getStdin) {} 1
    hesapOzeti d
    return 0
  | _ =>
    IO.println "Kullanım: fistik test | fistik site <icerik> <cikti> | fistik calistir < olaylar.txt | fistik json < olaylar.txt"
    return 2
