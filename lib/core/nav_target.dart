/// One-shot position handed to a reader screen when another screen opens it (parallels, concepts, search).
class NavTarget {
  static int? bibleBook; // 1..66
  static int? bibleChapter;
  static int? quranSurah;
  static int? downloadsTab;
  static int? notesTab;
  static int? compareBook; // 0-based index into BibleRepo books
  static int? compareChapter;
  static int? compareVerse; // 0 = all
  static String? riwayaKey;
  static bool abdSettings = false; // open the Abd settings panel when entering the AI section // a downloaded riwaya the Quran reader should open
  static void clear() { bibleBook = bibleChapter = quranSurah = downloadsTab = compareBook = compareChapter = compareVerse = null; riwayaKey = null; abdSettings = false; }
}
