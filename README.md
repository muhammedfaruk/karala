<p align="center">
  <img src="docs/icon.png" width="128" alt="Karala simgesi">
</p>

<h1 align="center">Karala</h1>

<p align="center">Ekranı yakala, üzerine işaretle, paylaş. macOS için küçük ve yerel bir uygulama.</p>

<p align="center"><a href="https://github.com/muhammedfaruk/karala/releases/latest/download/Karala.dmg"><b>⬇ Karala.dmg indir</b></a><br><sub>macOS 14 veya üstü · Apple Silicon ve Intel</sub></p>

![Karala düzenleyicisi: ok, daire, dikdörtgen, serbest çizim, numara ve metin eklenmiş bir resim](docs/editor.png)

## Özellikler

- **Yakalama:** seçilen alan, pencere veya tüm ekran. Var olan bir resmi dosyadan ya da panodan da açabilirsin.
- **Video:** seçtiğin alanı veya tüm ekranı MP4 olarak kaydeder. İstersen bilgisayarın sesini de ekler.
- **Videoda işaretleme:** resimdeki ok, şekil, çizim, metin ve numaraları videoya da ekler. Her işaretin ne zaman görüneceğini sen belirlersin.
- **İşaretler:** ok, çizgi, dikdörtgen, yuvarlak, serbest çizim, fosforlu kalem, metin ve sırayla artan numaralar.
- **Gizleme ve kırpma:** seçilen bölgeyi mozaikler, resmi istediğin alana kırpar.
- **Sonradan düzenleme:** işaretleri taşı, yeniden renklendir, kalınlığını değiştir veya sil. Her adım geri alınabilir.
- **Çıktı:** özgün çözünürlükte panoya kopyalama, PNG veya JPEG olarak kaydetme.

> [!WARNING]
> Mozaiklenmiş yazı bazı durumlarda geri çözülebilir. Parola gibi gizli bilgileri "İçi dolu" seçeneği açık bir dikdörtgenle kapat.

## Kurulum

1. [Karala.dmg](https://github.com/muhammedfaruk/karala/releases/latest/download/Karala.dmg) dosyasını indir ve aç.
2. Karala'yı **Applications** (Uygulamalar) klasörüne sürükle.
3. Karala'yı aç. Uygulama Apple tarafından noter onaylı olmadığı için macOS ilk açılışı engeller. Sistem Ayarları › Gizlilik ve Güvenlik bölümünün altında **Yine de Aç** düğmesine bas.

İlk yakalamada macOS **Ekran Kaydı** izni ister. Sistem Ayarları › Gizlilik ve Güvenlik › Ekran Kaydı bölümünde Karala'yı aç, ardından uygulamayı yeniden başlat.

## Kısayollar

### Her yerde

| Tuş | İşlev |
|---|---|
| <kbd>⌃</kbd><kbd>⇧</kbd><kbd>4</kbd> | Alan yakala (<kbd>Boşluk</kbd> ile pencere seç) |
| <kbd>⌃</kbd><kbd>⇧</kbd><kbd>3</kbd> | Farenin bulunduğu ekranı yakala |
| <kbd>⌃</kbd><kbd>⇧</kbd><kbd>5</kbd> | Video kaydını başlat / durdur |

#### Video kaydetmek

<kbd>⌃</kbd><kbd>⇧</kbd><kbd>5</kbd> tuşlarına bas ve kaydedilecek alanı sürükleyerek seç. Tüm ekran için sürüklemeden tıkla. Kayıt hemen başlar. Durdurmak için **Durdur** düğmesine veya yine <kbd>⌃</kbd><kbd>⇧</kbd><kbd>5</kbd> tuşlarına bas. Videolar `Filmler/Karala` klasörüne kaydedilir. Karala'nın kendi pencereleri videoda görünmez, mikrofon kaydedilmez.

#### Videoya işaret eklemek

Kayıt bitince video düzenleyicide açılır. Var olan bir videoyu da <kbd>⌘</kbd><kbd>O</kbd> ile açabilirsin.

1. İstediğin yerde çizmeye başla. Video kendiliğinden durur ve işaret o andan itibaren 3 saniye görünür.
2. Süreyi değiştirmek için zaman çizelgesindeki renkli çubuğu uçlarından çek veya kaydır.
3. <kbd>⌘</kbd><kbd>S</kbd> ile işaretli videoyu ayrı bir dosya olarak kaydet. Özgün video değişmez.

<kbd>Boşluk</kbd> oynatır ve duraklatır. Seçili işaret yokken <kbd>←</kbd> <kbd>→</kbd> kare kare, <kbd>⇧</kbd> ile birer saniye ilerletir. Mozaik ve kırpma yalnızca resimlerde kullanılabilir.

#### ⌘⇧4 ile kullanmak

Karala <kbd>⌘</kbd><kbd>⇧</kbd><kbd>4</kbd> kısayolunu da dinler, ama macOS bu tuşları kendine ayırır. Sistem Ayarları › Klavye › Klavye Kısayolları › Ekran Resimleri bölümünde "Seçilen alanın resmini dosya olarak kaydet" seçeneğini kapatırsan kısayol Karala'ya geçer. Karala'nın açık olması gerekir; bunun için menü çubuğu simgesinden **Oturum Açılınca Başlat** seçeneğini işaretleyebilirsin.

### Araçlar

| Tuş | Araç | Tuş | Araç |
|---|---|---|---|
| <kbd>V</kbd> | Seç / taşı | <kbd>H</kbd> | Fosforlu kalem |
| <kbd>A</kbd> | Ok | <kbd>T</kbd> | Metin |
| <kbd>L</kbd> | Çizgi | <kbd>N</kbd> | Numara |
| <kbd>R</kbd> | Dikdörtgen | <kbd>B</kbd> | Mozaikle gizle |
| <kbd>O</kbd> | Yuvarlak | <kbd>C</kbd> | Kırp (<kbd>Enter</kbd> uygular) |
| <kbd>P</kbd> | Serbest çizim | | |

### Düzenleme

| Tuş | İşlev |
|---|---|
| <kbd>⇧</kbd> + sürükle | Tam daire veya kare, 45° açılı çizgi |
| <kbd>⌘</kbd> + sürükle | Araç değiştirmeden işareti taşı |
| <kbd>Delete</kbd> | Seçili işareti sil |
| Yön tuşları | Seçili işareti kaydır (<kbd>⇧</kbd> ile 10 kat) |
| <kbd>⌘</kbd><kbd>Z</kbd> / <kbd>⇧</kbd><kbd>⌘</kbd><kbd>Z</kbd> | Geri al / yinele |
| <kbd>⌘</kbd><kbd>C</kbd> / <kbd>⌘</kbd><kbd>S</kbd> | Panoya kopyala / kaydet |
| <kbd>⌘</kbd><kbd>+</kbd> / <kbd>⌘</kbd><kbd>-</kbd> / <kbd>⌘</kbd><kbd>0</kbd> | Yakınlaştır / uzaklaştır / sığdır |

## Geliştirme

Kaynaktan derlemek için Xcode 16 veya üstü gerekir:

```sh
git clone https://github.com/muhammedfaruk/karala.git
cd karala
./derle.sh   # dist/Karala.app
./dmg.sh     # dist/Karala.dmg
```

Swift, AppKit ve SwiftUI ile yazıldı, dış bağımlılığı yok. `Karala.xcodeproj` dosyasını Xcode ile açabilirsin.

| Dosya | Görevi |
|---|---|
| `Capture.swift` | Ekran yakalama, izin ve genel kısayollar |
| `RegionSelector.swift` | Videoda kaydedilecek alanı seçme |
| `ScreenRecorder.swift` | ScreenCaptureKit ile ekran kaydı |
| `MovieWriter.swift` | Kareleri ve sesi MP4 dosyasına yazma |
| `RecordingController.swift` | Kayıt akışı ve durdurma düğmesi |
| `VideoEditorController.swift` | Video düzenleyici penceresi ve oynatma |
| `VideoTimelineView.swift` | İşaretlerin görünme sürelerini ayarlama |
| `VideoExporter.swift` | İşaretleri videoya işleme |
| `CanvasScrollView.swift` | Yakınlaştırma ve sığdırma |
| `CanvasView.swift` | Fare, klavye ve metin girişi |
| `Annotation.swift` | İşaretlerin geometrisi |
| `Renderer.swift` | Çizim, mozaik ve dışa aktarma |
| `EditorModel.swift` | Durum, seçim ve geri alma |
| `EditorWindowController.swift` | Düzenleyici penceresi, kopyalama ve kaydetme |
| `ToolbarView.swift` | Araç çubuğu ve başlangıç ekranı |

## Lisans

[MIT](LICENSE)
