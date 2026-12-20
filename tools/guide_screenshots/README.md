# Kılavuz ekran görüntüleri ve PDF

`docs/kilavuz/` altındaki kılavuzlar aynı ekran görüntülerinden üretilir:

| `--guide` | Dosya | İçerik |
| --- | --- | --- |
| `tam` | `kan-tahlili-notu-ve-sohbette-diyet.pdf` | Kan tahlili notu ve sohbette diyet: tüm akışlar ve durumlar |
| `kullanim` | `kan-tahlili-notu-kullanim.pdf` | Kan tahlili notunun kısa kullanım kılavuzu |
| `durumlar` | `kan-tahlili-notu-durumlar.pdf` | Notun ve danışanın verdiği tarihin hatırlatmalara etkisi, durum durum |

Ekran görüntüleri uygulamanın gerçek sayfalarından, örnek verilerle (fake
Firestore) alınır; tarihler çalıştırıldığı güne göre hesaplanır. Kılavuzlar
iki adımda üretilir.

1. Ekran görüntüleri (Xcode Cloud'daki Flutter sürümüyle):

   ```
   flutter test test/guide_screenshots/guide_screenshots.dart
   ```

   Dosya adı `_test.dart` ile bitmediği için normal `flutter test` turunda
   çalışmaz; yalnızca adıyla çağrılınca çalışır. Görüntüler ve işaret
   kutularının konumları (`.png` + `.json`) `build/guide_screenshots/`
   klasörüne yazılır (`GUIDE_SHOTS_DIR` ile değiştirilebilir).

2. PDF'ler (Python 3, `reportlab` ve `Pillow` gerekir; Roboto yazı tipi
   Flutter'ın `bin/cache/artifacts/material_fonts` klasöründen alınır):

   ```
   python3 tools/guide_screenshots/build_pdf.py
   ```

   Verilmezse üç kılavuz da üretilir; yalnızca birini üretmek için
   `--guide kullanim` gibi `--guide` verilir (birden çok kez verilebilir).
   `--shots` ile görüntü klasörü, `--out-dir` ile PDF'lerin yazılacağı klasör
   verilebilir.

Ekranlar değişince iki adım yeniden çalıştırılır. Görselde gösterilen her
işaretin PDF'de bir açıklaması olmalıdır; eksik ya da fazla işaret olursa ya da
işaret kırpılan alanın dışında kalırsa PDF üretilmez.
