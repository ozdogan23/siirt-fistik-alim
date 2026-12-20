// Giriş ekranı: kullanıcı adı ve parolayı sunucuya gönderir. Parola tarayıcıda saklanmaz.
"use strict";

const form = document.getElementById("giris-form");
const hata = document.getElementById("giris-hata");

document.getElementById("parola-goster").addEventListener("click", e => {
  const p = form.elements.parola;
  p.type = p.type === "password" ? "text" : "password";
  e.target.textContent = p.type === "password" ? "Göster" : "Gizle";
});

form.addEventListener("submit", async e => {
  e.preventDefault();
  hata.textContent = "";
  const dugme = form.querySelector(".giris-dugme");
  dugme.disabled = true;
  try {
    const r = await fetch("/api/giris", {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ kullanici: form.elements.kullanici.value, parola: form.elements.parola.value,
                             hatirla: form.elements.hatirla.checked })
    });
    const c = await r.json();
    if (c.tamam) { location.href = c.parolaDegismeli ? "panel.html#hesap" : "panel.html"; return; }
    hata.textContent = c.mesaj || "Giriş yapılamadı.";
    form.elements.parola.value = "";
    form.elements.parola.focus();
  } catch (err) {
    hata.textContent = "Sunucuya ulaşılamadı.";
  } finally {
    dugme.disabled = false;
  }
});

// Sunum modu: sunucu açıksa demo hesapları listelenir (hepsinin şifresi aynı).
// Bir kullanıcı adına tıklayınca form dolar.
(async () => {
  try {
    const c = await (await fetch("/api/demo-giris")).json();
    if (!c.acik) return;
    const kutu = document.createElement("details");
    kutu.className = "demo-giris";
    kutu.open = true;
    const baslik = document.createElement("summary");
    baslik.textContent = "Demo hesaplar (şifre: " + c.parola + ")";
    kutu.appendChild(baslik);
    const liste = document.createElement("ul");
    for (const k of c.kullanicilar) {
      const li = document.createElement("li");
      const ad = document.createElement("b"); ad.textContent = k.ad + ": ";
      const d = document.createElement("button");
      d.type = "button";
      d.className = "demo-kullanici";
      d.textContent = k.kullanici;
      d.title = "Formu doldur";
      d.addEventListener("click", () => {
        form.elements.kullanici.value = k.kullanici;
        form.elements.parola.value = c.parola;
        form.querySelector(".giris-dugme").focus();
      });
      li.append(ad, d);
      liste.appendChild(li);
    }
    kutu.appendChild(liste);
    form.insertBefore(kutu, form.querySelector(".giris-not"));
  } catch (err) { /* liste gelmezse giriş ekranı olduğu gibi kalır */ }
})();
