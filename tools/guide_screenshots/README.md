# Kılavuz ekran görüntüleri ve PDF

`docs/kilavuz/kan-tahlili-notu-ve-sohbette-diyet.pdf` kılavuzu iki adımda
üretilir. Ekran görüntüleri uygulamanın gerçek sayfalarından, örnek verilerle
(fake Firestore) alınır; tarihler çalıştırıldığı güne göre hesaplanır.

1. Ekran görüntüleri (Xcode Cloud'daki Flutter sürümüyle):

   ```
   flutter test test/guide_screenshots/guide_screenshots.dart
   ```

   Dosya adı `_test.dart` ile bitmediği için normal `flutter test` turunda
   çalışmaz; yalnızca adıyla çağrılınca çalışır. Görüntüler ve işaret
   kutularının konumları (`.png` + `.json`) `build/guide_screenshots/`
   klasörüne yazılır (`GUIDE_SHOTS_DIR` ile değiştirilebilir).

2. PDF (Python 3, `reportlab` ve `Pillow` gerekir; Roboto yazı tipi Flutter'ın
   `bin/cache/artifacts/material_fonts` klasöründen alınır):

   ```
   python3 tools/guide_screenshots/build_pdf.py
   ```

   `--shots` ile görüntü klasörü, `--out` ile PDF'nin yeri verilebilir.

Ekranlar değişince iki adım yeniden çalıştırılır. Görseldeki her işaretin
PDF'de bir açıklaması olmalıdır; eksik ya da fazla işaret olursa ve işaret
kırpılan alanın dışında kalırsa PDF üretilmez.
