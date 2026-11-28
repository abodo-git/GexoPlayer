/// UI language. Strings are looked up by their English text, so a missing
/// translation falls back to English instead of showing a key.
enum GxLang { en, ar }

class GxL10n {
  static GxLang lang = GxLang.en;
  static bool get rtl => lang == GxLang.ar;
}

String tr(String en) => GxL10n.lang == GxLang.ar ? (_ar[en] ?? en) : en;

const _ar = <String, String>{
  'Add files': 'إضافة ملفات',
  'Add folder': 'إضافة مجلد',
  'Cancel sleep timer': 'إلغاء مؤقت النوم',
  'Cancel': 'إلغاء',
  'Clear playlist': 'مسح قائمة التشغيل',
  'Export as M3U': 'تصدير كـ M3U',
  'Import M3U playlist': 'استيراد قائمة M3U',
  'Library': 'المكتبة',
  'Play next': 'تشغيل التالي',
  'Playlist cleared': 'تم مسح القائمة',
  'Remove': 'إزالة',
  'Save playlist': 'حفظ القائمة',
  'Save': 'حفظ',
  'Sort by album': 'ترتيب حسب الألبوم',
  'Sort by artist': 'ترتيب حسب الفنان',
  'Sort by file name': 'ترتيب حسب اسم الملف',
  'Sort by length': 'ترتيب حسب المدة',
  'Sort by title': 'ترتيب حسب العنوان',
  'Name': 'الاسم',
  'Search title, artist, album': 'ابحث بالعنوان أو الفنان أو الألبوم',
  'Undo': 'تراجع',
  'Appearance': 'المظهر',
  'Equalizer': 'المعادل الصوتي',
  'Mute (M)': 'كتم (M)',
  'Next': 'التالي',
  'Previous': 'السابق',
  'Playback speed': 'سرعة التشغيل',
  'Repeat (R)': 'تكرار (R)',
  'ReplayGain': 'ReplayGain',
  'Search (Ctrl+F)': 'بحث (Ctrl+F)',
  'Shuffle (S)': 'عشوائي (S)',
  'Track actions': 'خيارات المقطع',
  'Mini player': 'المشغل المصغر',
  'Full player': 'المشغل الكامل',
  'Pause': 'إيقاف مؤقت',
  'Play': 'تشغيل',
  'Theme': 'السمة',
  'Accent colour': 'لون التمييز',
  'No matches': 'لا توجد نتائج',
  'GexoPlayer ready': 'GexoPlayer جاهز',
  'Add music to start  (menu, top right)': 'أضف موسيقى للبدء (القائمة)',
  'Settings': 'الإعدادات',
  'Language': 'اللغة',
  'Show remaining time': 'عرض الوقت المتبقي',
  'Playlist is empty': 'القائمة فارغة',
  'No files selected': 'لم يتم اختيار ملفات',
  'Sleep': 'نوم',
  'Modern': 'حديث',
  'Classic': 'كلاسيكي',
  'Ocean': 'محيط',
  'Sunset': 'غروب',
  'Forest': 'غابة',
  'Light': 'فاتح',
  'Off': 'إيقاف',
  'Track': 'المقطع',
  'Album': 'الألبوم',
};
