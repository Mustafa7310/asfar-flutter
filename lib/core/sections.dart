class Section {
  final String id, title, icon;
  const Section(this.id, this.title, this.icon);
}

/// Home and bottom-bar section order follows the 0.10.8 page.
const sections = [
  Section('compare', 'مقارنة', '⇄'),
  Section('read', 'قراءة', '▤'),
  Section('library', 'المكتبة', '▥'),
  Section('ai', 'العبد العبراني', '✧'),
  Section('parallel', 'المواضع المتوازية', '⫴'),
  Section('concepts', 'المفاهيم', '◇'),
  Section('notes', 'الملاحظات', '✎'),
  Section('saved', 'المحفوظات', '★'),
];

/// Side-menu only entries (downloads and database live only in the side menu).
const menuOnly = [
  Section('downloads', 'التنزيلات', '⬇'),
  Section('database', 'قاعدة البيانات', '▦'),
  Section('guide', 'دليل المستخدم', '?'),
  Section('licenses', 'التراخيص والمصادر', '©'),
];
