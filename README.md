<p align="center">
  <img src="Assets/AppIcon-1024.png" width="128" alt="Toggly ikonu">
</p>

<h1 align="center">Toggly</h1>

<p align="center">Mac'in, tek tıkla. Menü çubuğunda.</p>

Toggly, macOS menü çubuğunda yaşayan küçük bir kontrol paneli. Sık kullandığın sistem ayarlarını ve küçük
araçları tek bir panelde toplar.

## Özellikler

- **Mikrofon:** tek tıkla sessize al ya da aç.
- **Klavye ışığı:** aç / kapat; açılış seviyesi ayarlardan seçilir.
- **Koyu / açık mod:** Mac'in görünümünü tek tıkla değiştir.
- **Çöpü boşalt:** isteğe bağlı onayla.
- **Diskleri çıkar:** tüm harici diskleri tek seferde.
- **Gizli dosyalar:** Finder'da göster ya da gizle.
- **Metin kopyala:** ekranda bir alan seç, içindeki yazı (Türkçe ve İngilizce) panoya gelsin.
- **Pencere yerleştirme:** kendi kısayolunla aktif pencereyi tam ya da neredeyse tam kapla.
- **Uygulama kaldırıcı:** uygulamayı ve yalnızca ona ait kalıntıları bul; neyin silineceğini sen seç.
- **Sistem temizliği:** önbellek, günlük, çökme raporu ve geçici dosyaları tara; seçtiklerini çöpe taşı.
- **Bellek temizliği:** açık uygulamaları RAM kullanımına göre gör, seçtiklerini kapat; istediklerini kilitleyip koru.
- **Başlangıç ve arka plan:** Mac açılınca başlayanları kapat, geri aç; arka planda çalışan uygulamaları kapat.
- **Açık sunucular:** terminalde unuttuğun yerel sunucuları proje adı ve portuyla gör, aç ya da durdur.
- **Büyük ve kopya dosyalar:** yer kaplayan dosyaları, unutulmuş kurulum dosyalarını ve birebir kopyaları bul.
- **Temizlik modu:** klavyeyi silerken ekranı karart ve tuşları kilitle.
- **Rutin:** günlük görevler, haftalık ve aylık ilerleme.
- **Paneli özelleştir:** kutucukları sırala, kaldır, geri ekle; kompakt mod.

## Gizlilik

- Ekran görüntüsü yalnızca sen bir alan seçtiğinde alınır ve yazı okunur okunmaz silinir.
- Toggly internete bağlanmaz; ayarların ve rutin verilerin yalnızca Mac'inde saklanır.
- Silme işlemleri dosyaları önce Çöp Sepeti'ne taşır.

Güvenmiyor musun? Haklısın. Kodun tamamı burada: indir, istediğin yapay zekâya tarat, ne yaptığını sor ya da
kendin incele ve derle.

## Derleme

Gereken tek şey Xcode Komut Satırı Araçları (`xcode-select --install`). Xcode gerekmez.

```bash
./build.sh            # build/Toggly.app oluşturur
./build.sh install    # derler, /Applications'a kurar ve başlatır
```

İzinlerin her derlemeden sonra korunması için anahtar zincirinde `Toggly Local Signing` adlı bir kod imzalama
sertifikası oluşturabilirsin; bulunamazsa geçici imza kullanılır.

İkonları kaynak görsellerden yeniden üretmek için:

```bash
swift tools/make_icons.swift
```

## Proje yapısı

```
Sources/
  App/         uygulama girişi ve menü çubuğu simgesi
  Core/        ayarlar, pencere temeli, uyarılar, kabuk yardımcıları
  System/      sistem servisleri (mikrofon, klavye ışığı, görünüm, çöp, diskler, gizli dosyalar)
  Panel/       menü çubuğu paneli ve özelleştirme penceresi
  Settings/    ayarlar penceresi
  Features/    rutin, temizlik, bellek, başlangıç, sunucular, dosyalar, kaldırıcı, pencere yerleştirme, metin kopyalama, temizlik modu
```

## Gereksinimler

macOS 13 Ventura veya sonrası. Klavye ışığı için arkadan aydınlatmalı klavyesi olan bir MacBook.

## Lisans

MIT. Ayrıntılar için [LICENSE](LICENSE) dosyasına bak.
