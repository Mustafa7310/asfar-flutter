# فكّ حزم eBook Workshop (ملفات exe بترويسة MZP)

بعض كتب المكتبة وصلت ملفات تنفيذية بترويسة `MZP` من eBook Workshop 1.4 (Ada99.com).
هي حزم لا برامج: بداخلها صفحات HTML مضغوطة بـzlib مع صورها وملف إعداد `[ebook]`.

    python3 tools/ebw_extract.py FILE.exe out.html
    google-chrome --headless --no-sandbox --disable-gpu --disable-dev-shm-usage \
      --print-to-pdf=out.pdf --no-pdf-header-footer file:///absolute/path/out.html

الخطوات: مسح تدفقات zlib في الملف، تمييز صفحات HTML عن الصور بالبصمة، تحويل ترميز
الصفحة من cp1256 إلى UTF-8، دمج الصور داخل الصفحات، ثم الطبع PDF بخط نسخ عربي.
لا يُشغَّل أي ملف ويندوز، والملف الأصلي لا يُعدَّل.
