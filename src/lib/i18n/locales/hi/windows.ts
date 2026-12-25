// What Windows says where a Mac says something else, and the words of its own sidebar.
const windows: Record<string, string> = {
  'This file is in OneDrive. If "Files On-Demand" is on, the file is a cloud placeholder until it\'s downloaded. Right-click it in File Explorer and pick':
    'यह फ़ाइल OneDrive में है। अगर "Files On-Demand" चालू है, तो डाउनलोड होने तक फ़ाइल केवल क्लाउड प्लेसहोल्डर रहती है। File Explorer में उस पर राइट-क्लिक करके यह चुनें',
  "The icon in the taskbar updates right away.": "टास्कबार का आइकन तुरंत अपडेट हो जाता है।",
  "Re-apply to the taskbar now": "अभी टास्कबार पर फिर से लागू करें",
  "Fills the screen, but the taskbar stays.": "स्क्रीन भरता है, लेकिन टास्कबार दिखाई देता रहता है।",
  "Covers everything. The taskbar is hidden.": "सब कुछ ढक लेता है। टास्कबार छिप जाता है।",
  "Nothing on this PC is syncing. Sign in again and it carries on.":
    "इस PC पर कुछ भी सिंक नहीं हो रहा है। दोबारा साइन इन करें और सिंक जारी रहेगा।",
  "Harbor now needs an account. Your profiles and settings on this PC move into it.":
    "Harbor के लिए अब खाता ज़रूरी है। इस PC की आपकी प्रोफ़ाइलें और सेटिंग्स उसमें चली जाएँगी।",
  "This deletes {username}, its public page, its friends and everything synced to it. It can't be undone. Its profiles are removed from this PC, and your other devices are signed out. Videos you downloaded stay in their folder. Stremio and your other services keep what they have.":
    "इससे {username}, उसका सार्वजनिक पेज, उसके दोस्त और उससे सिंक की गई हर चीज़ हट जाएगी। इसे वापस नहीं लाया जा सकता। उसकी प्रोफ़ाइलें इस PC से हट जाएँगी और आपके दूसरे डिवाइस साइन आउट हो जाएँगे। डाउनलोड किए गए वीडियो अपने फ़ोल्डर में रहेंगे। Stremio और आपकी दूसरी सेवाओं का डेटा वैसा ही रहेगा।",
  "The terms the Windows app is distributed under, as it includes mpv, FFmpeg and other GPL software.":
    "वे शर्तें जिनके तहत Windows ऐप वितरित किया जाता है, क्योंकि इसमें mpv, FFmpeg और दूसरे GPL सॉफ़्टवेयर शामिल हैं।",
  "Move focus with the arrow keys and Enter.": "ऐरो कीज़ और Enter से फ़ोकस ले जाएँ।",
  "Show sidebar": "साइडबार दिखाएँ",
  "Hide sidebar": "साइडबार छिपाएँ",
  "Show or hide the sidebar": "साइडबार दिखाएँ या छिपाएँ",
  "This one can't be changed.": "यह शॉर्टकट बदला नहीं जा सकता।",
  "Harbor links": "Harbor लिंक",
  "Open harbor:// links in this app": "harbor:// लिंक इस ऐप में खोलें",
  "Invites and shared titles and lists use these links. Turn this off and the app that had them before opens them again.":
    "न्योते और साझा किए गए टाइटल व सूचियाँ इन्हीं लिंक का इस्तेमाल करते हैं। इसे बंद करने पर इन्हें फिर वही ऐप खोलेगा जो पहले खोलता था।",
};

export default windows;
