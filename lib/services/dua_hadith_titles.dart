/// দুআ ও হাদিসের বাংলা title + "কখন পড়বে" — id অনুযায়ী app-এর ভেতরের map।
///
/// islamic_data JSON-এ এখনো বেশিরভাগ item-এ title নেই; JSON-এ title এলে
/// সেটাই অগ্রাধিকার পায় (DeenSeed parse করে), না থাকলে এই map থেকে আসে।
class LibraryTitle {
  final String title;
  final String when;
  const LibraryTitle(this.title, [this.when = '']);
}

const duaTitles = <String, LibraryTitle>{
  // ঘুম ও ঘুম থেকে ওঠা
  'dua_bismik_allahumma': LibraryTitle('ঘুমানোর আগের দোয়া', 'রাতে ঘুমাতে যাওয়ার সময়'),
  'dua_qini_adabaka': LibraryTitle('কবরের শাস্তি থেকে আশ্রয়', 'ঘুমানোর আগে, ডান পাশে শুয়ে'),
  'dua_ayatul_kursi': LibraryTitle('আয়াতুল কুরসি', 'ঘুমানোর আগে ও প্রতি নামাজের পর'),
  'dua_3qul': LibraryTitle('তিন কুল (ইখলাস, ফালাক, নাস)', 'রাতে ঘুমানোর আগে তিনবার'),
  'dua_wake_hamd': LibraryTitle('ঘুম থেকে ওঠার দোয়া', 'সকালে ঘুম ভাঙলেই'),
  // ওযু ও টয়লেট
  'dua_toilet_enter': LibraryTitle('টয়লেটে প্রবেশের দোয়া', 'টয়লেটে ঢোকার আগে'),
  'dua_toilet_exit': LibraryTitle('টয়লেট থেকে বের হওয়ার দোয়া', 'টয়লেট থেকে বের হয়ে'),
  'dua_wudu_after': LibraryTitle('ওযুর পরের দোয়া', 'ওযু শেষ করে কালেমায়ে শাহাদাত'),
  // ঘরে প্রবেশ/বের হওয়া
  'dua_leave_home': LibraryTitle('ঘর থেকে বের হওয়ার দোয়া', 'ঘর থেকে বের হওয়ার সময়'),
  'dua_enter_home': LibraryTitle('ঘরে প্রবেশের দোয়া', 'ঘরে ঢোকার সময়'),
  // মসজিদ ও আযান
  'dua_masjid_enter': LibraryTitle('মসজিদে প্রবেশের দোয়া', 'মসজিদে ঢোকার সময় ডান পা দিয়ে'),
  'dua_masjid_exit': LibraryTitle('মসজিদ থেকে বের হওয়ার দোয়া', 'মসজিদ থেকে বের হওয়ার সময়'),
  'dua_adhan': LibraryTitle('আযানের পরের দোয়া (ওসিলা)', 'আযান শেষ হলে'),
  // সালাতের ভিতরের যিকির
  'dua_salaf_takbir_iftah': LibraryTitle('তাকবীরে তাহরিমা', 'নামাজ শুরুর তাকবীর'),
  'dua_salaf_thana': LibraryTitle('সানা (নামাজ শুরুর দোয়া)', 'তাকবীরের পর, কিরাতের আগে'),
  'dua_salaf_istiftah_sami': LibraryTitle('রুকু থেকে ওঠার দোয়া', 'রুকু থেকে সোজা হয়ে দাঁড়িয়ে'),
  'dua_salaf_ruku': LibraryTitle('রুকুর তাসবিহ', 'রুকুতে অন্তত তিনবার'),
  'dua_salaf_sujud': LibraryTitle('সিজদার তাসবিহ', 'সিজদায় অন্তত তিনবার'),
  'dua_salaf_between_sujud': LibraryTitle('দুই সিজদার মাঝের দোয়া', 'দুই সিজদার মাঝে বসে'),
  'dua_salaf_tashahhud': LibraryTitle('তাশাহহুদ (আত্তাহিয়্যাতু)', 'নামাজে বসা অবস্থায়'),
  'dua_salaf_tahiyyat': LibraryTitle('তাশাহহুদের আরেক রূপ', 'নামাজে বসা অবস্থায়'),
  'dua_salaf_durood': LibraryTitle('দরূদে ইবরাহিমি (নামাজে)', 'তাশাহহুদের পর'),
  'dua_salaf_before_salam': LibraryTitle('সালামের আগের দোয়া', 'চার বিপদ থেকে আশ্রয়, সালামের আগে'),
  'dua_sajdah': LibraryTitle('সিজদায় দোয়া কবুলের সময়', 'সিজদায় বেশি বেশি দোয়া করুন'),
  // খাবার ও পান
  'dua_bismillah': LibraryTitle('খাবার শুরুর দোয়া (বিসমিল্লাহ)', 'খাওয়া শুরুর আগে'),
  'dua_forgot_bismillah': LibraryTitle('বিসমিল্লাহ ভুলে গেলে', 'খাবারের মাঝে মনে পড়লে'),
  'dua_after_food': LibraryTitle('খাবার শেষের দোয়া', 'খাওয়া শেষ করে'),
  // সফর ও যানবাহন
  'dua_travel': LibraryTitle('যানবাহনে ওঠার দোয়া', 'যানবাহনে উঠে সফর শুরুতে'),
  'dua_return_travel': LibraryTitle('সফর থেকে ফেরার দোয়া', 'সফর শেষে ফিরে আসার সময়'),
  // আবহাওয়া
  'dua_rain': LibraryTitle('বৃষ্টির দোয়া', 'বৃষ্টি নামলে'),
  'dua_rain_after': LibraryTitle('বৃষ্টি হলে বলার দোয়া', 'বৃষ্টি হওয়ার পর'),
  'dua_wind': LibraryTitle('ঝড়ো বাতাসের দোয়া', 'প্রবল বাতাস বইলে'),
  // বিপদ ও দুশ্চিন্তা
  'dua_auzu_ham': LibraryTitle('দুশ্চিন্তা ও ঋণ থেকে মুক্তির দোয়া', 'দুশ্চিন্তা, অলসতা ও ঋণের বোঝায়'),
  'dua_hasbunallahu': LibraryTitle('হাসবুনাল্লাহু ওয়া নি\'মাল ওয়াকিল', 'বিপদ ও ভয়ের সময়'),
  'dua_auth_bikalimat': LibraryTitle('আল্লাহর কালেমার আশ্রয়', 'সন্ধ্যায় তিনবার, অনিষ্ট থেকে বাঁচতে'),
  'dua_hasbiyallah': LibraryTitle('হাসবিয়াল্লাহ', 'সকাল-সন্ধ্যায় সাতবার'),
  // অসুস্থতা ও সুস্থতা
  'dua_sickness_visit': LibraryTitle('রোগীর জন্য আরোগ্যের দোয়া', 'অসুস্থ কারো জন্য দোয়া করতে'),
  'dua_self_heal': LibraryTitle('রোগী দেখতে গিয়ে পড়ার দোয়া', 'রোগী দেখতে গিয়ে সাতবার'),
  // ক্ষমা ও তাওবা
  'dua_sayyidul_istighfar': LibraryTitle('সাইয়্যিদুল ইস্তিগফার', 'সকাল-সন্ধ্যায়, ইস্তিগফারের সেরা দোয়া'),
  'dua_allahumma_aun': LibraryTitle('তাওবা কবুলের দোয়া', 'বেশি বেশি ইস্তিগফার করতে'),
  // পরিবার
  'dua_parents': LibraryTitle('পিতা-মাতার জন্য দোয়া', 'পিতা-মাতার জন্য প্রতিদিন'),
  'dua_spouse_children': LibraryTitle('স্ত্রী-সন্তানের জন্য দোয়া', 'পরিবারের কল্যাণের জন্য'),
  // জ্ঞান ও পড়াশোনা
  'dua_rowbi_zidni': LibraryTitle('জ্ঞান বৃদ্ধির দোয়া', 'পড়াশোনা শুরুর আগে'),
  'dua_rabbishrah': LibraryTitle('বক্ষ প্রশস্ত করার দোয়া', 'কাজ ও কথা সহজ হওয়ার জন্য'),
  // রিজিক ও ঋণ
  'dua_matham_maghram': LibraryTitle('পাপ ও ঋণ থেকে আশ্রয়', 'নামাজে ও ঋণের চিন্তায়'),
  'dua_akfini_halal': LibraryTitle('হালাল রিজিকের দোয়া', 'ঋণমুক্তি ও হালাল রিজিকের জন্য'),
  // কুরআনের দোয়া
  'dua_rabbana_hasana': LibraryTitle('দুনিয়া ও আখিরাতের কল্যাণ', 'রব্বানা আতিনা — সবচেয়ে বেশি পড়া দোয়া'),
  'dua_yunus': LibraryTitle('ইউনুস (আ.)-এর দোয়া', 'বিপদ-কষ্টের সময়'),
  'dua_rabbana_tuzigh': LibraryTitle('অন্তর সত্যের ওপর রাখার দোয়া', 'হিদায়াতের ওপর অটল থাকতে'),
  'dua_rabbana_tuakhizna': LibraryTitle('ভুল-ভ্রান্তির জন্য ক্ষমার দোয়া', 'সূরা বাকারার শেষ আয়াত'),
  'dua_taqabbal_minna': LibraryTitle('আমল কবুলের দোয়া', 'ভালো কাজের পর কবুলের আশায়'),
  'dua_hidayah': LibraryTitle('হিদায়াত ও তাকওয়ার দোয়া', 'হিদায়াত, পবিত্রতা ও অভাবমুক্তির জন্য'),
  // দুরুদ ও সালাত
  'dua_durud_ibrahimi': LibraryTitle('দরূদে ইবরাহিমি', 'নামাজে ও যেকোনো সময়'),
  'dua_tashahhud': LibraryTitle('তাশাহহুদ', 'নামাজে বসা অবস্থায়'),
  // জুমুআর বিশেষ আমল
  'dua_jummah_surah_kahf': LibraryTitle('জুমুআয় সূরা কাহফের ফজিলত', 'জুমুআর দিনে সূরা কাহফ পড়ুন'),
  'dua_jummah_salawat': LibraryTitle('জুমুআয় বেশি দরূদ', 'জুমুআর দিনে বেশি বেশি দরূদ'),
  'dua_jummah_hour': LibraryTitle('জুমুআর দোয়া কবুলের সময়', 'জুমুআর বিশেষ মুহূর্তে দোয়া করুন'),
};

const hadithTitles = <String, LibraryTitle>{
  'hadith_niyyah': LibraryTitle('নিয়তের হাদিস', 'সব কাজের ভিত্তি নিয়ত'),
  'hadith_kitab': LibraryTitle('কুরআনের এক হরফে দশ নেকি', 'কুরআন তিলাওয়াতের ফজিলত'),
  'hadith_good_silence': LibraryTitle('ভালো কথা বলো, নইলে চুপ থাকো', 'কথা বলার আদব'),
  'hadith_most_loved': LibraryTitle('ধারাবাহিক আমলই প্রিয়', 'অল্প হলেও নিয়মিত আমল'),
  'hadith_istighfar_rizq': LibraryTitle('ইস্তিগফারে রিজিক ও মুক্তি', 'দুশ্চিন্তা ও সংকটে ইস্তিগফার'),
  'hadith_allah_help': LibraryTitle('ভাইয়ের সাহায্যে আল্লাহর সাহায্য', 'অন্যের উপকারে এগিয়ে আসা'),
  'hadith_sunna_hasana': LibraryTitle('ভালো রীতির সওয়াব', 'ভালো কাজের সূচনা করা'),
  'hadith_deen_ease': LibraryTitle('দ্বীন সহজ', 'ধর্মে বাড়াবাড়ি নয়'),
  'hadith_parents_pleasure': LibraryTitle('পিতা-মাতার সন্তুষ্টিতে আল্লাহর সন্তুষ্টি', 'পিতা-মাতার খেদমত'),
  'hadith_mercy': LibraryTitle('ছোটদের স্নেহ, বড়দের সম্মান', 'পারস্পরিক আচরণ'),
  'hadith_leave_what_no_concern': LibraryTitle('অপ্রয়োজনীয় বিষয় ছেড়ে দেওয়া', 'ইসলামের সৌন্দর্য'),
  'hadith_all_men_err': LibraryTitle('সর্বোত্তম ভুলকারী তাওবাকারী', 'ভুল হলে তাওবা'),
  'hadith_tahur': LibraryTitle('পবিত্রতা ঈমানের অর্ধেক', 'ওযু ও পবিত্রতার গুরুত্ব'),
  'hadith_dhikr_100': LibraryTitle('দিনে ১০০ বার সুবহানাল্লাহি ওয়া বিহামদিহি', 'গুনাহ মাফের যিকির'),
  'hadith_two_words': LibraryTitle('জবানে হালকা, পাল্লায় ভারী দুটি কলেমা', 'সহজ যিকির, ভারী সওয়াব'),
  'hadith_sadaqah_not_decrease': LibraryTitle('সদকায় সম্পদ কমে না', 'দান ও ক্ষমার ফজিলত'),
  'hadith_look_at_heart': LibraryTitle('আল্লাহ অন্তর ও আমল দেখেন', 'বাহ্যিক রূপ নয়, অন্তর'),
  'hadith_shyness_iman': LibraryTitle('লজ্জা ঈমানের শাখা', 'লজ্জা-শরমের গুরুত্ব'),
  'hadith_best_people': LibraryTitle('পরিবারের কাছে সর্বোত্তম ব্যক্তি', 'পরিবারের সঙ্গে উত্তম আচরণ'),
  'hadith_salah_burhan': LibraryTitle('নামাজ আলো, ধৈর্য উজ্জ্বল আলো', 'নামাজ, সদকা ও ধৈর্য'),
};

/// section/topic থেকে সাধারণ "কখন পড়বে" — নির্দিষ্টটা map-এ না থাকলে।
const duaSectionWhen = <String, String>{
  'ঘুম ও ঘুম থেকে ওঠা': 'ঘুমের আগে ও ঘুম থেকে উঠে',
  'ওযু ও টয়লেট': 'ওযু ও টয়লেটের সময়',
  'ঘরে প্রবেশ/বের হওয়া': 'ঘরে ঢোকা-বের হওয়ার সময়',
  'মসজিদ ও আযান': 'মসজিদ ও আযানের সময়',
  'সালাতের ভিতরের যিকির': 'নামাজের ভেতরে',
  'খাবার ও পান': 'খাওয়া-পানের সময়',
  'সফর ও যানবাহন': 'সফরের সময়',
  'আবহাওয়া': 'বৃষ্টি ও বাতাসের সময়',
  'বিপদ ও দুশ্চিন্তা': 'বিপদ ও দুশ্চিন্তায়',
  'অসুস্থতা ও সুস্থতা': 'অসুস্থতার সময়',
  'ক্ষমা ও তাওবা': 'ক্ষমা চাওয়ার সময়',
  'পরিবার': 'পরিবারের জন্য',
  'জ্ঞান ও পড়াশোনা': 'পড়াশোনার সময়',
  'রিজিক ও ঋণ': 'রিজিক ও ঋণের চিন্তায়',
  'কুরআনের দোয়া': 'কুরআনে বর্ণিত দোয়া',
  'দুরুদ ও সালাত': 'দরূদ পাঠের সময়',
  'জুমুআর বিশেষ আমল': 'জুমুআর দিনে',
};
