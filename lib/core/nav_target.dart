/// One-shot position handed to a reader screen when another screen opens it (parallels, concepts, search).
class NavTarget {
  static int? bibleBook; // 1..66
  static int? bibleChapter;
  static int? quranSurah;
  static int? downloadsTab;
  static void clear() { bibleBook = bibleChapter = quranSurah = downloadsTab = null; }
}
