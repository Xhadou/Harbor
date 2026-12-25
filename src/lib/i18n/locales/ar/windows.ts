// What Windows says where a Mac says something else, and the words of its own sidebar.
const windows: Record<string, string> = {
  'This file is in OneDrive. If "Files On-Demand" is on, the file is a cloud placeholder until it\'s downloaded. Right-click it in File Explorer and pick':
    'هذا الملف في OneDrive. إذا كانت ميزة "الملفات عند الطلب" مفعّلة، فالملف عنصر نائب سحابي حتى يُنزَّل. انقر عليه بزرّ الفأرة الأيمن في مستكشف الملفات واختر',
  "The icon in the taskbar updates right away.": "تتحدّث الأيقونة في شريط المهام فورًا.",
  "Re-apply to the taskbar now": "إعادة التطبيق على شريط المهام الآن",
  "Fills the screen, but the taskbar stays.": "يملأ الشاشة مع بقاء شريط المهام.",
  "Covers everything. The taskbar is hidden.": "يغطي كل شيء، ويختفي شريط المهام.",
  "Nothing on this PC is syncing. Sign in again and it carries on.":
    "لا تتم مزامنة أي شيء على هذا الكمبيوتر. سجّل الدخول مرة أخرى لتستأنف المزامنة.",
  "Harbor now needs an account. Your profiles and settings on this PC move into it.":
    "أصبح Harbor يتطلب حسابًا. ستنتقل إليه ملفاتك الشخصية وإعداداتك على هذا الكمبيوتر.",
  "This deletes {username}, its public page, its friends and everything synced to it. It can't be undone. Its profiles are removed from this PC, and your other devices are signed out. Videos you downloaded stay in their folder. Stremio and your other services keep what they have.":
    "سيؤدي هذا إلى حذف {username} وصفحته العامة وأصدقائه وكل ما تمت مزامنته معه. لا يمكن التراجع عن ذلك. تُزال ملفاته الشخصية من هذا الكمبيوتر، ويُسجَّل خروج أجهزتك الأخرى. تبقى الفيديوهات التي نزّلتها في مجلدها. ويحتفظ Stremio وخدماتك الأخرى بما لديها.",
  "The terms the Windows app is distributed under, as it includes mpv, FFmpeg and other GPL software.":
    "الشروط التي يُوزَّع تطبيق Windows بموجبها، لأنه يتضمن mpv وFFmpeg وبرامج أخرى برخصة GPL.",
  "Move focus with the arrow keys and Enter.": "حرّك التركيز بمفاتيح الأسهم ومفتاح Enter.",
  "Show sidebar": "إظهار الشريط الجانبي",
  "Hide sidebar": "إخفاء الشريط الجانبي",
  "Show or hide the sidebar": "إظهار الشريط الجانبي أو إخفاؤه",
  "This one can't be changed.": "لا يمكن تغيير هذا الاختصار.",
  "Harbor links": "روابط Harbor",
  "Open harbor:// links in this app": "فتح روابط harbor:// في هذا التطبيق",
  "Invites and shared titles and lists use these links. Turn this off and the app that had them before opens them again.":
    "تستخدم الدعوات والعناوين والقوائم المشتركة هذه الروابط. أوقف هذا الخيار ليعود فتحها إلى التطبيق الذي كان يفتحها من قبل.",
};

export default windows;
