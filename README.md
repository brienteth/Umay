# Umay: Sovereign AI & Akıllı Hane Asistanı

Umay; bireysel veri gizliliğini, yerel denetimi ve hane yönetimini odağına alan açık kaynaklı bir egemen yapay zeka asistanıdır.

[![Android APK İndir](https://img.shields.io/badge/İndir-Android_Mobil_%26_Tablet_APK-brightgreen?style=for-the-badge&logo=android)](https://github.com/brienteth/Umay/releases/download/v1.0.0/Umay-Sovereign-Mobile.apk)
[![Lisans](https://img.shields.io/badge/Lisans-MIT-blue.svg?style=for-the-badge)](LICENSE)
[![Python](https://img.shields.io/badge/Python-3.9+-yellow.svg?style=for-the-badge&logo=python)](https://python.org)

---

## ⚡ Neden Umay? (En Kolay Kurulum)

Geleneksel açık kaynaklı JARVIS türevi asistanlar; onlarca karmaşık Docker konteyneri, sayısız API anahtarı ve terminal ayarı gerektirdiği için kurulumu zordur. 

**Umay'da karmaşık kuruluma son verildi:**
Tek bir tıkla veya tek bir komutla sanal ortamını kendi kurar, paketleri otomatik yükler ve hazır hale gelir!

---

## 🚀 1 Dakikada Tek Tıkla Kurulum

### macOS veya Linux:
Depoyu indirdikten sonra terminalde tek komut çalıştırmanız (veya `baslat.sh` dosyasına çift tıklamanız) yeterlidir:
```bash
git clone https://github.com/brienteth/Umay.git
cd Umay
./baslat.sh
```
*(Bu betik Python sanal ortamını oluşturur, paketleri sessizce kurar ve sunucuyu başlatır).*

### Windows:
Depoyu indirin ve klasörün içindeki **`baslat.bat`** dosyasına çift tıklayın! Her şeyi otomatik olarak başlatacaktır.

---

## 📲 Mobil ve Tablet APK İndirme

Hazır Android uygulamasını iki şekilde edinebilirsiniz:
* **Doğrudan İndirme:** [Umay-Sovereign-Mobile.apk (v1.0.0)](https://github.com/brienteth/Umay/releases/download/v1.0.0/Umay-Sovereign-Mobile.apk)
* **GitHub Deposu İçinden:** [apk/Umay-Sovereign-Mobile.apk](apk/Umay-Sovereign-Mobile.apk)

---

## 📱 Mobil ve Tablet Detaylı Kullanım Kılavuzu

Umay mobil ve tablet uygulaması, evinizdeki bilgisayarla kablosuz olarak konuşan ve ev aletlerinizi elinizin altına getiren canlı bir kontrol panelidir.

### 1. Kurulum ve Eşleştirme (İlk Açılış)
1. İndirdiğiniz `.apk` dosyasını Android telefon veya tabletinize yükleyin *(İstenirse "Bilinmeyen kaynaklara izin ver" seçeneğini onaylayın)*.
2. Bilgisayarınız ve tabletiniz aynı ev Wi-Fi ağında olsun.
3. Uygulamayı açın:
   * **Sunucu IP Adresi:** Bilgisayarınızda `baslat.sh` çalışırken ekranda beliren yerel IP adresini (örnek: `192.168.1.45`) yazın.
   * **Eşleşme Kodu:** `UMAY-2026` yazın.
   * **Bağlan** düğmesine dokunun.
4. Umay sesli olarak *"Hoş geldin, eşleşme başarılı"* diyecek ve tablet arayüzünüz aktifleşecektir.

> **💡 Ev Dışından Bağlantı İpucu**: Ev dışındayken de tabletinizden Umay'a erişmek için ücretsiz [Tailscale](https://tailscale.com) kurup bilgisayarınızın Tailscale IP'sini mobil uygulamaya yazabilirsiniz. Dünyanın her yerinden evinizle güvenle konuşabilirsiniz.

---

### 2. Mobilden Neler Yapabilirsiniz?

#### 🎙️ Sesli Sohbet ve Canlı Asistan
* Ekrandaki mikrofon simgesine basılı tutarak veya dokunarak doğal Türkçe ile konuşun.
* Umay, robotik olmayan akıcı İstanbul Türkçesi ile anında yanıt verir.

#### 📺 Televizyon ve Ev Aletleri Yönetimi
Tabletinizden doğrudan evinizdeki cihazları yönetebilirsiniz:
* **"TV sesini aç"** $\rightarrow$ Televizyonun sesini yükseltir ve ekranda ses kartını günceller.
* **"TV sesini kıs"** $\rightarrow$ Sesi kısar.
* **"Televizyonu kapat"** $\rightarrow$ Televizyonu bekleme moduna alır (Standby).
* **"Sessize al"** veya **"Kanal değiştir"** komutları doğrudan çalışır.
* **"Salon ışıklarını kapat"**, **"Klimayı çalıştır"**, **"Su vanasını kontrol et"** komutlarıyla akıllı ev röleleri ekrandan takip edilir.

#### 📰 Canlı Günün Haberleri ve İçerik Özetleri
* **"Günün öne çıkan haberleri"** dediğinizde; kuru başlıklar yerine her haberin ne olduğunu anlatan **1-2 cümlelik içerik özetlerini** tablette listeler ve seslendirir.
* Brifingin altında canlı **BIST 100, Dolar, Euro, Gram Altın ve Bitcoin** kurları eşzamanlı olarak gösterilir.

#### 👁️ Kamera Vizyonu (Görsel Zeka)
* Ekrandaki kamera ikonuna basarak cihaz kameranızı açabilirsiniz.
* Masanızdaki bir belgeyi, karşınızdaki bir nesneyi Umay'a gösterip *"Bu nedir?", "Önümde ne görüyorsun?"* diye sorabilirsiniz.

#### ☕ Kültürel Modüller ve Bilgelik
* **"Kahve molası verelim"** $\rightarrow$ Kırk yıl hatırı hatırlatan dinlendirici mola rehberliği.
* **"Moralim bozuk bana bir öğüt ver"** $\rightarrow$ Yunus Emre, Aşık Veysel ve Anadolu bilgeliği.
* **"Türkü öner"** $\rightarrow$ Neşet Ertaş ve ozanlarımızdan ezgiler ve hikayeler.

---

## 🧩 Topluluk İçin: Kod Yazmadan Yeni Beceri Ekleme

`skills/` dizinine bir `.json` dosyası ekleyerek Umay'a anında yeni bir yetenek kazandırabilirsiniz:

```json
{
  "id": "skill-ornek-gorev",
  "name": "Örnek Beceri",
  "author": "Geliştirici Adı",
  "version": "1.0.0",
  "enabled": true,
  "description": "Becerinin tanımı",
  "triggers": ["örnek komut", "test et"],
  "action_type": "reply",
  "response_template": "İstediğiniz komut başarıyla tamamlandı!"
}
```
Ayrıntılar için [CONTRIBUTING.md](CONTRIBUTING.md) dosyasını inceleyebilirsiniz.

---

## 📄 Lisans

Bu proje açık kaynaklıdır ve [MIT Lisansı](LICENSE) kapsamında sunulmaktadır.
