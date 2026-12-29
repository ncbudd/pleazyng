# Localization fix list

Audit of 2026-12-28. This was the list of what to fix.

## Status, 2026-12-29

Machine fixes by `gpt-6-luna` were applied: 4,474 translations changed. 17 listed items were judged correct as they stand (mostly names and loanwords) and left alone. Variables and alphabets were checked by script; no native speaker has reviewed the wording. The findings below are the original audit.

## How this was checked

- **Scripted checks, every string:** 253,340 translations across 36 locales.
- **Model review, sample only:** `gpt-6-luna` read 1,440 translations (0.6% of the total). Strings outside the sample have not been reviewed for meaning.
- Findings are machine judgements. Confirm each before changing it.
- `fix-list.json` beside this file lists every item.

## Summary

| Check | Translations | Distinct strings |
| --- | ---: | ---: |
| Corrupted text | 7 | 4 |
| Text in another alphabet | 1 | 1 |
| Placeholders differ | 1 | 1 |
| Left in English or wrong script | 4,254 | 148 |
| Suspiciously long | 5 | 5 |
| Model review: high | 223 | |
| Model review: medium | 67 | |
| Model review: low | 10 | |

## Model review findings

| Severity | Locale | Key | English | Now | Problem | Suggested |
| --- | --- | --- | --- | --- | --- | --- |
| high | ar | `hotkeys / actions / seekBackward` | `Seek Backward (${seconds}s)` | `البحث عن الخلفية (${seconds}s)` | Means searching for a background; it loses the playback seek action. | `الرجوع للخلف (${seconds} ث)` |
| high | ar | `settings / prerollLibraryDescription` | `Choose the library that contains the clips available as movie pre-rolls.` | `اختر المكتبة التي تحتوي على مقاطع الفيديو المتاحة كأفلام مسبقة.` | Describes clips as “movies in advance,” not movie pre-rolls. | `اختر المكتبة التي تحتوي على المقاطع المتاحة كمقاطع تمهيدية قبل الأفلام.` |
| high | ar | `settings / videoPlayerNavigationDescription` | `Use arrow keys to navigate video player controls` | `استخدم مفتاح الرصاص للتحكم في مشغل الفيديو` | “رصاص” means lead or pencil; the arrow keys are mistranslated. | `استخدم مفاتيح الأسهم للتنقل بين عناصر التحكم في مشغل الفيديو` |
| high | ar | `videoSettings / hdrUnsupported` | `HDR isn't available here — this desktop compositor or video output can't carry it.` | `HDR غير متوفر هنا - هذا الكمبيوتر المكتبي أو إنتاج الفيديو لا يمكن أن يحمل.` | “Video output” becomes video production, and the sentence is malformed. | `HDR এখানে উপলভ্য নয়—এই ডেস্কটপ কম্পোজিটর বা ভিডিও আউটপুট HDR সমর্থন করে না।` |
| high | ar | `watchTogether / errors / invalidCode` | `That isn't a room code. Codes have 6 letters and digits, without 0, 1, I, L or O.` | `الرموز لديها 6 أحرف والأرقام، دون 0.1، I، L أو O.` | The count and exclusions are malformed; “0.1” changes the code rule. | `هذا ليس رمز غرفة. تتكون الرموز من 6 أحرف وأرقام، ولا تتضمن 0 أو 1 أو I أو L أو O.` |
| high | az | `common / mediaSessions` | `Media sessions` | `Medya toplantıları` | “Toplantıları” means meetings; media sessions are mistranslated. | `Media sessiyaları` |
| high | az | `settings / prerollLibraryDescription` | `Choose the library that contains the clips available as movie pre-rolls.` | `Filmin hazırlığı kimi mevcut klipləri olan kütüphaneyi seçin.` | The sentence is largely Turkish, not Azerbaijani. | `Film öncəsi göstərilə bilən kliplərin olduğu kitabxananı seçin` |
| high | az | `universalMedia / wifiBrowserTitle` | `Send files to Pleazyng` | `Fəlilə Göndənlər` | This is garbled and does not say to send files to Pleazyng. | `Faylları Pleazyng-ə göndərin` |
| high | bn | `common / mediaSessions` | `Media sessions` | `মিডিয়া সিনেমা` | Means “media movies,” not media sessions. | `মিডিয়া সেশন` |
| high | bn | `hotkeys / actions / seekBackward` | `Seek Backward (${seconds}s)` | `ফেরত চলে যাওয়ার জন্য (${seconds}s)` | Means going back, without conveying the seek control. | `পেছনে যান (${seconds}s)` |
| high | bn | `settings / prerollLibraryDescription` | `Choose the library that contains the clips available as movie pre-rolls.` | `সিনেমা pre-rolls হিসাবে উপলব্ধ ক্লিপগুলি প্রন্তর্ভুক্ত লাইব্রেরি নির্বাচন করুন।` | The sentence is malformed and does not clearly convey movie pre-roll clips. | `মুভি প্রি-রোল হিসেবে ব্যবহারযোগ্য ক্লিপ রয়েছে এমন লাইব্রেরি বেছে নিন` |
| high | bn | `settings / videoPlayerNavigationDescription` | `Use arrow keys to navigate video player controls` | `ভিডিও খেলোয়াড় নিয়ন্ত্রনগুলি নৌকা করার জন্য প্লাইট ক্লিক ব্যবহার করুন` | The translation mentions boating and clicking instead of arrow-key navigation. | `ভিডিও প্লেয়ারের নিয়ন্ত্রণে যেতে অ্যারো কী ব্যবহার করুন` |
| high | bn | `videoSettings / hdrUnsupported` | `HDR isn't available here — this desktop compositor or video output can't carry it.` | `এখানে HDR পাওয়া যায় না - এই ডেভিসপ কম্পিউটার বা ভিডিও উত্পাদন এটি নিতে পারে না।` | The desktop compositor and video output are replaced by garbled terms. | `এখানে HDR পাওয়া যায় না—এই ডেস্কটপ কম্পোজিটর বা ভিডিও আউটপুট এটি সমর্থন করে না।` |
| high | bn | `watchTogether / errors / invalidCode` | `That isn't a room code. Codes have 6 letters and digits, without 0, 1, I, L or O.` | `কোডগুলির মধ্যে 6 চিঠি এবং ডিগ্রী আছে, 0, 1, I, L বা O ছাড়া।` | “ডিগ্রী” means degrees, and the code composition is unclear. | `এটি কোনো রুম কোড নয়। কোডে ৬টি অক্ষর ও সংখ্যা থাকে; 0, 1, I, L বা O থাকে না।` |
| high | cs | `automation / noActivePlayback` | `There is no active video session to control.` | `Neexistuje žádná aktivní videozáznamy k ovládání.` | The plural noun conflicts with the singular construction and is ungrammatical. | `Není k dispozici žádná aktivní relace videa k ovládání.` |
| high | cs | `music / sleepTimerEndOfTrack` | `End of track` | `Konec trasy` | “Trasa” means route, not a music track. | `Konec skladby` |
| high | cs | `profiles / copyAutomationLinkDescription` | `Select this profile from an Android intent or automation. Profile PIN checks still apply.` | `Vyberte tento profil z účelu nebo automatizace Android.` | “Účel” means purpose; Android intent is a technical concept here. | `Vyberte tento profil pomocí intentu Androidu nebo automatizace. Kontrola PINu profilu stál…` |
| high | cs | `romm / pendingSaves` | `Saves waiting to sync` | `Saves waiting to sync` | The entire string remains in English. | `Uložené položky čekající na synchronizaci` |
| high | cs | `romm / savedLocally` | `Progress kept on this device; upload is pending.` | `Progress kept on this device; upload is pending.` | The entire string remains in English. | `Postup uložen v tomto zařízení; čeká se na nahrání.` |
| high | cs | `settings / deinterlaceDescription` | `Remove combing artifacts from interlaced video (mpv player only)` | `Odstranění smíšených artefaktů z interlaceného videa (mpv hráčů pouze)` | “Smíšené artefakty” means mixed artifacts, and the parenthetical is ungrammatical. | `Odstranit hřebenové artefakty z prokládaného videa (pouze přehrávač mpv)` |
| high | cs | `universalMedia / files` | `Device files` | `Přístrojové soubory` | “Přístrojové soubory” means instrument files, not files on the device. | `Soubory v zařízení` |
| high | cs | `universalMedia / title` | `Open media` | `Otevřené média` | The adjective is plural feminine, while “média” is neuter plural. | `Otevřít média` |
| high | da | `automation / noActivePlayback` | `There is no active video session to control.` | `Der er ingen aktive video sessioner til at styre.` | The compound is split, and the plural adjective does not agree with the noun. | `Der er ingen aktive videosessioner at styre.` |
| high | da | `fileSources / lineHeight` | `Line spacing` | `Line af rum` | This is a malformed literal translation of “line spacing.” | `Linjeafstand` |
| high | da | `profiles / copyAutomationLinkDescription` | `Select this profile from an Android intent or automation. Profile PIN checks still apply.` | `Vælg denne profil fra en Android intention eller automatisering. profil PIN-kontroller gæl…` | “Intention” means an intention, not an Android intent; the PIN sentence is also malformed. | `Vælg denne profil via et Android-intent eller automatisering. Profilens PIN-kontrol gælder…` |
| high | da | `romm / pendingSaves` | `Saves waiting to sync` | `Saves waiting to sync` | The entire string remains in English. | `Gemte elementer, der venter på synkronisering` |
| high | da | `romm / savedLocally` | `Progress kept on this device; upload is pending.` | `Progress kept on this device; upload is pending.` | The entire string remains in English. | `Fremskridt gemt på denne enhed; afventer upload.` |
| high | da | `universalMedia / extensionReplaceTitle` | `Update this search service?` | `Opdaterer du denne søgstjeneste?` | The verb form makes this an ungrammatical question. | `Opdater denne søgetjeneste?` |
| high | da | `universalMedia / files` | `Device files` | `Enheder filer` | The words are ungrammatical and do not express “device files.” | `Filer på enheden` |
| high | da | `videoControls / frameCount / other` | `${n: NumberFormat.decimalPattern(LocalePreferences.formattingLocaleName)} frames` | `${n: NumberFormat.decimalPattern(LocalePreferences.formattingLocaleName)} rammer` | “Rammer” means frames as structures, not video frames. | `${n: NumberFormat.decimalPattern(LocalePreferences.formattingLocaleName)} billeder` |
| high | de | `fileSources / lineHeight` | `Line spacing` | `Line Spaziergang` | “Line Spaziergang” means “line walk,” not line spacing. | `Zeilenabstand` |
| high | de | `profiles / copyAutomationLinkDescription` | `Select this profile from an Android intent or automation. Profile PIN checks still apply.` | `Wählen Sie dieses Profil aus einer Android Absicht oder Automatisierung aus. Profil-PIN-Ch…` | “Absicht” means intention, not an Android intent; “Checks gelten noch” is also incorrect. | `Wählen Sie dieses Profil über einen Android-Intent oder eine Automatisierung aus. Die Prof…` |
| high | de | `romm / pendingSaves` | `Saves waiting to sync` | `Saves waiting to sync` | The entire string remains in English. | `Gespeicherte Elemente warten auf Synchronisierung` |
| high | de | `romm / savedLocally` | `Progress kept on this device; upload is pending.` | `Progress kept on this device; upload is pending.` | The entire string remains in English. | `Fortschritt auf diesem Gerät gespeichert; Upload ausstehend.` |
| high | de | `settings / alwaysShowSubtitlesOnDevice` | `Always show subtitles on this device` | `Sie zeigen immer Untertitel auf diesem Gerät` | This says “You always show subtitles,” not that subtitles should always be shown. | `Untertitel auf diesem Gerät immer anzeigen` |
| high | de | `universalMedia / title` | `Open media` | `Öffnete Medien` | “Öffnete Medien” means “you opened media,” not the command “Open media.” | `Medien öffnen` |
| high | es | `fileSources / lineHeight` | `Line spacing` | `Línia de espacio` | This is malformed and uses Catalan “Línia”; the Spanish term is “interlineado.” | `Interlineado` |
| high | es | `liveTv / timelineUnavailable` | `Timeline unavailable` | `Tima de tiempo inaccesible` | “Tima de tiempo” is malformed; the Spanish term is “línea de tiempo.” | `Línea de tiempo no disponible` |
| high | es | `profiles / copyAutomationLinkDescription` | `Select this profile from an Android intent or automation. Profile PIN checks still apply.` | `Seleccione este perfil desde una intención o automatización Android.` | It omits the important note that profile PIN checks still apply. | `Selecciona este perfil desde un intent de Android o una automatización. La comprobación de…` |
| high | es | `romm / pendingSaves` | `Saves waiting to sync` | `Saves waiting to sync` | The entire string remains in English. | `Elementos guardados a la espera de sincronización` |
| high | es | `romm / savedLocally` | `Progress kept on this device; upload is pending.` | `Progress kept on this device; upload is pending.` | The entire string remains in English. | `Progreso guardado en este dispositivo; carga pendiente.` |
| high | es-419 | `romm / authorization_pending` | `Waiting for approval…` | `Waiting for approval…` | The label is still in English. | `Esperando aprobación…` |
| high | es-419 | `romm / cardImportRequired` | `The streaming computer has an existing memory card. Keep it in your RomM account before pl…` | `The streaming computer has an existing memory card. Keep it in your RomM account before pl…` | The full message is still in English. | `La computadora de transmisión ya tiene una tarjeta de memoria. Guárdala en tu cuenta de Ro…` |
| high | es-419 | `romm / chooseCopy` | `Choose an exact game copy` | `Choose an exact game copy` | The label is still in English. | `Elige una copia exacta del juego` |
| high | es-419 | `romm / downloadAgain` | `Download again` | `Download again` | The label is still in English. | `Descargar de nuevo` |
| high | es-419 | `romm / invalidFile` | `This file cannot be used here.` | `This file cannot be used here.` | The message is still in English. | `Este archivo no se puede usar aquí.` |
| high | es-419 | `romm / multiplayer` | `Allow players to join` | `Allow players to join` | The label is still in English. | `Permitir que los jugadores se unan` |
| high | es-419 | `romm / resetControls` | `Reset controls` | `Reset controls` | The label is still in English. | `Restablecer controles` |
| high | es-419 | `romm / slot` | `Save slot` | `Save slot` | The label is still in English. | `Ranura de guardado` |
| high | es-419 | `romm / token` | `Client API token` | `Client API token` | The label is still in English. | `Token de API del cliente` |
| high | fa | `romm / authorization_pending` | `Waiting for approval…` | `Waiting for approval…` | The label is still in English. | `در انتظار تأیید…` |
| high | fa | `romm / cardImportRequired` | `The streaming computer has an existing memory card. Keep it in your RomM account before pl…` | `The streaming computer has an existing memory card. Keep it in your RomM account before pl…` | The full message is still in English. | `رایانهٔ پخش از قبل کارت حافظه دارد. پیش از بازی آن را در حساب RomM خود نگه دارید یا صریحاً…` |
| high | fa | `romm / chooseCopy` | `Choose an exact game copy` | `Choose an exact game copy` | The label is still in English. | `یک نسخهٔ دقیق از بازی انتخاب کنید` |
| high | fa | `romm / downloadAgain` | `Download again` | `Download again` | The label is still in English. | `بارگیری دوباره` |
| high | fa | `romm / invalidFile` | `This file cannot be used here.` | `This file cannot be used here.` | The message is still in English. | `از این فایل نمی‌توان در اینجا استفاده کرد.` |
| high | fa | `romm / multiplayer` | `Allow players to join` | `Allow players to join` | The label is still in English. | `اجازهٔ پیوستن به بازیکنان` |
| high | fa | `romm / resetControls` | `Reset controls` | `Reset controls` | The label is still in English. | `بازنشانی کنترل‌ها` |
| high | fa | `romm / slot` | `Save slot` | `Save slot` | The label is still in English. | `جایگاه ذخیره` |
| high | fa | `romm / token` | `Client API token` | `Client API token` | The label is still in English. | `توکن API کلاینت` |
| high | fr | `romm / authorization_pending` | `Waiting for approval…` | `Waiting for approval…` | The label is still in English. | `En attente d’approbation…` |
| high | fr | `romm / cardImportRequired` | `The streaming computer has an existing memory card. Keep it in your RomM account before pl…` | `The streaming computer has an existing memory card. Keep it in your RomM account before pl…` | The full message is still in English. | `L’ordinateur de diffusion possède déjà une carte mémoire. Conservez-la dans votre compte R…` |
| high | fr | `romm / chooseCopy` | `Choose an exact game copy` | `Choose an exact game copy` | The label is still in English. | `Choisir une copie exacte du jeu` |
| high | fr | `romm / downloadAgain` | `Download again` | `Download again` | The label is still in English. | `Télécharger à nouveau` |
| high | fr | `romm / invalidFile` | `This file cannot be used here.` | `This file cannot be used here.` | The message is still in English. | `Ce fichier ne peut pas être utilisé ici.` |
| high | fr | `romm / multiplayer` | `Allow players to join` | `Allow players to join` | The label is still in English. | `Autoriser les joueurs à rejoindre` |
| high | fr | `romm / resetControls` | `Reset controls` | `Reset controls` | The label is still in English. | `Réinitialiser les commandes` |
| high | fr | `romm / slot` | `Save slot` | `Save slot` | The label is still in English. | `Emplacement de sauvegarde` |
| high | fr | `romm / token` | `Client API token` | `Client API token` | The label is still in English. | `Jeton API du client` |
| high | fr-CA | `romm / authorization_pending` | `Waiting for approval…` | `Waiting for approval…` | The label is still in English. | `En attente d’approbation…` |
| high | fr-CA | `romm / cardImportRequired` | `The streaming computer has an existing memory card. Keep it in your RomM account before pl…` | `The streaming computer has an existing memory card. Keep it in your RomM account before pl…` | The full message is still in English. | `L’ordinateur de diffusion possède déjà une carte mémoire. Conservez-la dans votre compte R…` |
| high | fr-CA | `romm / chooseCopy` | `Choose an exact game copy` | `Choose an exact game copy` | The label is still in English. | `Choisir une copie exacte du jeu` |
| high | fr-CA | `romm / downloadAgain` | `Download again` | `Download again` | The label is still in English. | `Télécharger à nouveau` |
| high | fr-CA | `romm / invalidFile` | `This file cannot be used here.` | `This file cannot be used here.` | The message is still in English. | `Ce fichier ne peut pas être utilisé ici.` |
| high | fr-CA | `romm / multiplayer` | `Allow players to join` | `Allow players to join` | The label is still in English. | `Autoriser les joueurs à se joindre` |
| high | fr-CA | `romm / resetControls` | `Reset controls` | `Reset controls` | The label is still in English. | `Réinitialiser les commandes` |
| high | fr-CA | `romm / slot` | `Save slot` | `Save slot` | The label is still in English. | `Emplacement de sauvegarde` |
| high | fr-CA | `romm / token` | `Client API token` | `Client API token` | The label is still in English. | `Jeton API du client` |
| high | he | `common / moveToSessionTrayHint` | `Keeps this session available without showing its window.` | `הקלד את הפגישה הזאת זמינה ללא הצגת החלון שלה.` | This says “type the meeting,” rather than keeping the session available. | `הפגישה הזו נשארת זמינה בלי להציג את החלון שלה.` |
| high | he | `common / resizeWindow` | `Resize window` | `מחדש חלון` | This means “new window,” not “resize window.” | `שינוי גודל החלון` |
| high | he | `games / gameName` | `Game name` | `Game name` | The full label remains in English. | `שם המשחק` |
| high | he | `liveTv / deleteRule` | `Delete rule` | `הורדת חוק` | This means “download a rule,” reversing the requested delete action. | `מחיקת כלל` |
| high | he | `seerr / noPlexTokenForReauth` | `No Plex token is available to sign in again` | `מספר Plex טוקן זמין להירשם מחדש` | “מספר” means “number”; the message should say no Plex token is available. | `אין אסימון Plex זמין כדי להתחבר שוב` |
| high | he | `universalMedia / captureNoDevices` | `No screen or camera was found. Check FFmpeg capture support and operating-system privacy p…` | `לא נמצאו מסך או מצלמה.בדוק FFmpeg תמיכה בקלטות והרשאות הפרטיות של מערכת ההפעלה.` | “קלטות” means recordings/tapes; the message needs capture support. | `לא נמצא מסך או מצלמה. בדקו את תמיכת הלכידה של FFmpeg ואת הרשאות הפרטיות של מערכת ההפעלה.` |
| high | he | `watchTogether / notices / pressedPlay` | `${name} pressed play` | `${name} משחק דחיסה` | This says “compression game,” not that the person pressed play. | `${name} לחץ על הפעלה` |
| high | hi | `companionRemote / connectedTo` | `Connected to ${name}` | `${name} पर कनेक्ट करें` | This says to connect to the name, not that the connection is established. | `${name} से कनेक्टेड` |
| high | hi | `games / gameName` | `Game name` | `Game name` | The full label remains in English. | `गेम का नाम` |
| high | hi | `seerr / noPlexTokenForReauth` | `No Plex token is available to sign in again` | `नंबर Plex टोकन फिर से साइन अप करने के लिए उपलब्ध है` | “नंबर” means “number,” and the sentence claims a token is available. | `दोबारा साइन इन करने के लिए कोई Plex टोकन उपलब्ध नहीं है` |
| high | hi | `settings / checkForUpdates` | `Check for Updates` | `Updates के लिए जांच करें` | “Updates” remains in English within the label. | `जाँचें कि अपडेट उपलब्ध हैं या नहीं` |
| high | hi | `settings / scopePlaybackSpeed` | `Playback Speed` | `Playback गति` | “Playback” remains in English, leaving the label partly untranslated. | `प्लेबैक गति` |
| high | hi | `watchTogether / notices / pressedPlay` | `${name} pressed play` | `${name} प्रिंट गेम` | This says “print game,” not that the person pressed play. | `${name} ने प्ले दबाया` |
| high | hu | `common / moveToSessionTrayHint` | `Keeps this session available without showing its window.` | `Ez az ülést jeleníti meg, anélkül, hogy ablakát mutatnánk.` | This says the session displays itself, rather than staying available without its window. | `A munkamenet elérhető marad az ablakának megjelenítése nélkül.` |
| high | hu | `common / resizeWindow` | `Resize window` | `Az ablak felújítása` | This means “renovating the window,” not resizing it. | `Ablak átméretezése` |
| high | hu | `games / gameName` | `Game name` | `Game name` | The full label remains in English. | `Játék neve` |
| high | hu | `homeLayout / showCollectionsSelection` | `Show collections (leave all unchecked for every selected library)` | `Megjelenítés gyűjtemények (töltsön ki minden nem ellenőrzött minden kiválasztott könyvtár)` | The wording is ungrammatical and reverses the checkbox instruction. | `Gyűjtemények megjelenítése (hagyja mindet bejelöletlenül minden kiválasztott könyvtárnál)` |
| high | id | `common / resizeWindow` | `Resize window` | `Menarik jendela` | This means “pulling the window,” not resizing it. | `Ubah ukuran jendela` |
| high | id | `companionRemote / connectedTo` | `Connected to ${name}` | `Menghubungkan ke ${name}` | This says “connecting to,” not “connected to.” | `Terhubung ke ${name}` |
| high | id | `downloads / backgroundWarning / reasonBackgroundRestricted` | `Pleazyng's background usage is restricted. Set its battery or background usage to "Unrestr…` | `Penggunaan latar belakang Pleazyng terbatas. menetapkan penggunaan bateri atau latar belak…` | The instruction lacks a subject and starts with lowercase after a sentence break. | `Penggunaan latar belakang Pleazyng dibatasi. Atur penggunaan baterai atau latar belakangny…` |
| high | id | `games / gameName` | `Game name` | `Game name` | The full label remains in English. | `Nama game` |
| high | id | `homeLayout / showCollectionsSelection` | `Show collections (leave all unchecked for every selected library)` | `Menampilkan koleksi (meninggalkan semua yang tidak disemak untuk setiap perpustakaan yang …` | The parenthetical is ungrammatical and unclear about leaving boxes unchecked. | `Tampilkan koleksi (biarkan semua kotak tidak dicentang untuk setiap pustaka yang dipilih)` |
| high | id | `seerr / noPlexTokenForReauth` | `No Plex token is available to sign in again` | `No. Plex token tersedia untuk mendaftar kembali` | “No.” is rendered as a number, and the sentence claims a token is available. | `Tidak ada token Plex yang tersedia untuk masuk kembali` |
| high | id | `watchTogether / notices / pressedPlay` | `${name} pressed play` | `${name} permainan yang ditekan` | This describes a game being pressed, rather than someone pressing play. | `${name} menekan putar` |
| high | it | `common / resizeWindowHint` | `Drag this handle or use the arrow keys to resize the window.` | `Rimuovere questo manuale o utilizzare le chiavi della pistola per ripristinare la finestra…` | The text says to remove a manual and use gun keys to restore the window. | `Trascina questa maniglia o usa i tasti freccia per ridimensionare la finestra.` |
| high | it | `profiles / unlockSettings` | `Unlock settings` | `Sviluppo di disattivazione` | This means “disable development,” not “unlock settings.” | `Sblocca le impostazioni` |
| high | it | `settings / remoteQualityDescription` | `Override Default Quality when connecting to a server over a remote connection.` | `Superare la qualità predefinita quando si connette a un server tramite una connessione rem…` | “Superare” means exceed, rather than override the default quality. | `Ignora la qualità predefinita quando ti connetti a un server tramite una connessione remot…` |
| high | ja | `common / resizeWindowHint` | `Drag this handle or use the arrow keys to resize the window.` | `このマニュアルを押すか、矢の鍵を使用して窓を再編する。` | It says to press a manual and use arrow keys to rearrange a window. | `このハンドルをドラッグするか、矢印キーを使ってウィンドウのサイズを変更します。` |
| high | ja | `profiles / unlockSettings` | `Unlock settings` | `オフロック設定` | The text means “off-lock settings” and is not a valid rendering of “unlock.” | `設定のロックを解除` |
| high | ja | `settings / remoteQualityDescription` | `Override Default Quality when connecting to a server over a remote connection.` | `デフォルト品質を超え、遠隔接続を通じてサーバーに接続する場合。` | It says to exceed the default quality and is an incomplete sentence. | `リモート接続でサーバーに接続するときに、デフォルトの画質を上書きします。` |
| high | kk | `appAccess / trialStartFailed` | `Couldn't save the trial on this device. Please try again.` | `Бұл үшін бір-бірімен танымал, бірақ, бір-бірін бір-бірин бір-бірек келді.` | The translation is garbled and does not convey the source message. | `Сынақ нұсқасын бұл құрылғыда сақтау мүмкін болмады. Қайталап көріңіз.` |
| high | kk | `audiobook / recoveryExport` | `Export encrypted recovery file` | `Експортдық криптовалюттік файл` | It says “cryptocurrency file” and omits the recovery meaning. | `Шифрланған қалпына келтіру файлын экспорттау` |
| high | kk | `common / resizeWindowHint` | `Drag this handle or use the arrow keys to resize the window.` | `Өзі сүйікті жарысы, кеңінен танымал. — Менің білуімше, қазір Геннадий Пак мені сотқа көзде…` | The translation is unrelated to resizing a window. | `Терезенің өлшемін өзгерту үшін осы тұтқаны сүйреңіз немесе көрсеткі пернелерін пайдаланыңы…` |
| high | kk | `common / workspaceWindowLabel` | `Session window: ${title}` | `Өнімдер қауымда: ${title}` | The translation refers to a product community, not a session window. | `Сеанс терезесі: ${title}` |
| high | kk | `fileSources / actualSize` | `Actual size` | `Қазір қазір` | The text repeats “now” and does not mean “actual size.” | `Нақты өлшем` |
| high | kk | `profiles / unlockSettings` | `Unlock settings` | `Оданды` | The text does not mean “unlock settings.” | `Баптаулардың құлпын ашу` |
| high | kk | `settings / remoteQualityDescription` | `Override Default Quality when connecting to a server over a remote connection.` | `Қаланың тұрақты тұрғындарының саны 1 адамды құрайды.` | The translation is unrelated to overriding default quality. | `Серверге қашықтан қосылғанда әдепкі сапаны қайта анықтау.` |
| high | kk | `universalMedia / shareActive` | `The stream is ready on your private network.` | `Ауызды және басқа да оның сетінің сезімдер.` | The translation is garbled and does not convey the source message. | `Ағын жеке желіңізде дайын.` |
| high | ko | `common / resizeWindowHint` | `Drag this handle or use the arrow keys to resize the window.` | `이 손잡이를 끌거나 창을 재구성하기 위해 총 열쇠를 사용하십시오.` | It refers to gun keys and reconstructing the window instead of resizing it. | `이 손잡이를 끌거나 화살표 키를 사용하여 창 크기를 조정하세요.` |
| high | ko | `profiles / unlockSettings` | `Unlock settings` | `닫기 설정` | This means “close settings,” reversing the intended action. | `설정 잠금 해제` |
| high | ko | `settings / remoteQualityDescription` | `Override Default Quality when connecting to a server over a remote connection.` | `원격 연결을 통해 서버에 연결할 때 기본 품질을 초과합니다.` | It says to exceed the default quality instead of overriding it. | `원격 연결을 통해 서버에 연결할 때 기본 화질 재정의` |
| high | ms | `accountPreferences / watchedIndicatorOptions / moviesDescrip…` | `Show watched checkmarks for movies only.` | `Tunjukkan tanda-tanda yang dilihat untuk filem sahaja.` | Refers to checkmarks that are seen, rather than watched-status checkmarks. | `Tunjukkan tanda semak tontonan untuk filem sahaja.` |
| high | ms | `common / floatingWindows` | `Switch to floating windows` | `Switch untuk mengalir tetingkap` | “Switch” is left in English, and “mengalir” means flow rather than float. | `Beralih kepada tetingkap terapung` |
| high | ms | `discover / continueWatchingIn` | `Continue Watching in ${library}` | `Lihat lagi reviu untuk ${library}` | Changes “Continue Watching” to “See more reviews.” | `Teruskan menonton dalam ${library}` |
| high | ms | `fileInfo / defaultSubtitleTrack` | `Default Subtitle Track` | `Perbezaan Subtitle Track` | “Perbezaan” means “difference”; this does not mean default subtitle track. | `Trek sari kata lalai` |
| high | ms | `karaokeUi / fitsMyRange` | `Fits my range` | `Sesuai dengan julat suara saya` | Adds “voice”; the source refers to a range generally. | `Sesuai dengan julat saya` |
| high | ms | `ng / s3 / set / playbackSound / channelLimit` | `Most channels to play` | `Bilangan maksimum saluran` | Adds a maximum; the source asks for the most channels to play. | `Saluran paling banyak untuk dimainkan` |
| high | ms | `romm / connectionHelp` | `Browse your RomM collection and play supported games here.` | `Browse your RomM collection and play supported games here.` | The entire translation is left in English. | `Layari koleksi RomM anda dan mainkan permainan yang disokong di sini.` |
| high | ms | `settings / deinterlaceFilmDescription` | `Restore the original frames of film and animation telecined to 29.97 fps, common on NTSC D…` | `Memulihkan bingkai asal filem dan animasi telecined kepada 29.97 fps, biasa pada DVD NTSC.…` | The final sentence remains partly in English and omits the live TV clause. | `Pulihkan bingkai asal filem dan animasi yang ditukar melalui telecine kepada 29.97 fps, se…` |
| high | ms | `videoControls / bookmarkNameRequired` | `Enter a name for this bookmark.` | `Masukkan nama untuk buku ini.` | “Buku ini” means “this book,” not “this bookmark.” | `Masukkan nama untuk penanda buku ini.` |
| high | nb | `common / floatingWindows` | `Switch to floating windows` | `Switch til å flyte vinduene` | Means “switch to make the windows float,” with an ungrammatical verb form. | `Bytt til flytende vinduer` |
| high | nb | `karaokeUi / fitsMyRange` | `Fits my range` | `Passer stemmeomfanget mitt` | Adds “voice”; the source refers to a range generally. | `Passer området mitt` |
| high | nb | `romm / connectionHelp` | `Browse your RomM collection and play supported games here.` | `Browse your RomM collection and play supported games here.` | The entire translation is left in English. | `Bla gjennom RomM-samlingen din og spill støttede spill her.` |
| high | nb | `universalMedia / extensionSearchFailed` | `The search service did not return a valid response. Check the endpoint and try again.` | `Søketjenesten returnerte ikke et gyldig svar. sjekk slutten og prøv igjen.` | Translates “endpoint” as “the end,” losing the technical meaning. | `Søketjenesten returnerte ikke et gyldig svar. Kontroller endepunktet og prøv igjen.` |
| high | nl | `accountPreferences / watchedIndicatorOptions / moviesDescrip…` | `Show watched checkmarks for movies only.` | `Show watched checkmarks for films alleen.` | The sentence mixes Dutch and English. | `Toon alleen vinkjes voor bekeken films.` |
| high | nl | `common / floatingWindows` | `Switch to floating windows` | `Switch voor het vloeien van ramen` | “Switch” is left in English; “vloeien” means flow, not float. | `Schakel over naar zwevende vensters` |
| high | nl | `karaokeUi / fitsMyRange` | `Fits my range` | `Past bij mijn stembereik` | Adds “vocal”; the source refers to a range generally. | `Past bij mijn bereik` |
| high | nl | `romm / connectionHelp` | `Browse your RomM collection and play supported games here.` | `Browse your RomM collection and play supported games here.` | The entire translation is left in English. | `Blader door je RomM-collectie en speel hier ondersteunde games.` |
| high | nl | `universalMedia / extensionSearchFailed` | `The search service did not return a valid response. Check the endpoint and try again.` | `De zoekdienst heeft geen geldig antwoord teruggegeven. check the endpoint and try again.` | The second sentence is left in English. | `De zoekdienst heeft geen geldig antwoord teruggegeven. Controleer het eindpunt en probeer …` |
| high | pl | `accountPreferences / watchedIndicatorOptions / moviesDescrip…` | `Show watched checkmarks for movies only.` | `Pokaż oglądane znaky kontrolne tylko dla filmów.` | “Znaky kontrolne” is not Polish for checkmarks. | `Pokaż znaczniki obejrzenia tylko przy filmach.` |
| high | pl | `common / floatingWindows` | `Switch to floating windows` | `Switch do przepływu okien` | “Switch” is left in English; “przepływ” means flow, not floating windows. | `Przełącz na pływające okna` |
| high | pl | `karaokeUi / fitsMyRange` | `Fits my range` | `Pasuje do mojej skali głosu` | Adds “vocal”; the source refers to a range generally. | `Pasuje do mojego zakresu` |
| high | pl | `romm / connectionHelp` | `Browse your RomM collection and play supported games here.` | `Browse your RomM collection and play supported games here.` | The entire translation is left in English. | `Przeglądaj swoją kolekcję RomM i graj tutaj w obsługiwane gry.` |
| high | pt | `iptv / moveUp` | `Move channel up` | `Move em cima` | This means “move above,” omitting the channel and direction context. | `Mover canal para cima` |
| high | pt | `romm / accountMismatch` | `This connection belongs to a different RomM account. Add it as a separate library.` | `This connection belongs to a different RomM account. Add it as a separate library.` | The sentence is left in English. | `Esta ligação pertence a outra conta RomM. Adicione-a como uma biblioteca separada.` |
| high | pt | `romm / authorization_pending` | `Waiting for approval…` | `Waiting for approval…` | The status message is left in English. | `A aguardar aprovação…` |
| high | pt | `romm / connectionLimit` | `This profile already has the maximum number of RomM connections.` | `This profile already has the maximum number of RomM connections.` | The sentence is left in English. | `Este perfil já atingiu o número máximo de ligações RomM.` |
| high | pt | `romm / disc` | `Change disc` | `Change disc` | The label is left in English. | `Mudar disco` |
| high | pt | `romm / download` | `Keep offline` | `Keep offline` | The label is left in English. | `Manter offline` |
| high | pt | `romm / invalidFile` | `This file cannot be used here.` | `This file cannot be used here.` | The sentence is left in English. | `Este ficheiro não pode ser usado aqui.` |
| high | pt | `romm / noGames` | `No games found` | `No games found` | The message is left in English. | `Não foram encontrados jogos` |
| high | pt | `romm / openApproval` | `Open approval page` | `Open approval page` | The label is left in English. | `Abrir página de aprovação` |
| high | pt | `romm / openLink` | `Open game link` | `Open game link` | The label is left in English. | `Abrir link do jogo` |
| high | pt | `romm / pendingSaves` | `Saves waiting to sync` | `Saves waiting to sync` | The label is left in English. | `Guardados à espera de sincronização` |
| high | pt | `romm / playWith` | `Play with` | `Play with` | The label is left in English. | `Reproduzir com` |
| high | pt-BR | `iptv / moveUp` | `Move channel up` | `Move em cima` | This means “move above,” omitting the channel and direction context. | `Mover canal para cima` |
| high | pt-BR | `romm / accountMismatch` | `This connection belongs to a different RomM account. Add it as a separate library.` | `This connection belongs to a different RomM account. Add it as a separate library.` | The sentence is left in English. | `Esta conexão pertence a outra conta RomM. Adicione-a como uma biblioteca separada.` |
| high | pt-BR | `romm / authorization_pending` | `Waiting for approval…` | `Waiting for approval…` | The status message is left in English. | `Aguardando aprovação…` |
| high | pt-BR | `romm / connectionLimit` | `This profile already has the maximum number of RomM connections.` | `This profile already has the maximum number of RomM connections.` | The sentence is left in English. | `Este perfil já atingiu o número máximo de conexões RomM.` |
| high | pt-BR | `romm / disc` | `Change disc` | `Change disc` | The label is left in English. | `Trocar disco` |
| high | pt-BR | `romm / download` | `Keep offline` | `Keep offline` | The label is left in English. | `Manter offline` |
| high | pt-BR | `romm / invalidFile` | `This file cannot be used here.` | `This file cannot be used here.` | The sentence is left in English. | `Este arquivo não pode ser usado aqui.` |
| high | pt-BR | `romm / noGames` | `No games found` | `No games found` | The message is left in English. | `Nenhum jogo encontrado` |
| high | pt-BR | `romm / openApproval` | `Open approval page` | `Open approval page` | The label is left in English. | `Abrir página de aprovação` |
| high | pt-BR | `romm / openLink` | `Open game link` | `Open game link` | The label is left in English. | `Abrir link do jogo` |
| high | pt-BR | `romm / pendingSaves` | `Saves waiting to sync` | `Saves waiting to sync` | The label is left in English. | `Salvados aguardando sincronização` |
| high | pt-BR | `romm / playWith` | `Play with` | `Play with` | The label is left in English. | `Reproduzir com` |
| high | pt-PT | `iptv / moveUp` | `Move channel up` | `Move em cima` | This means “move above,” omitting the channel and direction context. | `Mover canal para cima` |
| high | pt-PT | `romm / accountMismatch` | `This connection belongs to a different RomM account. Add it as a separate library.` | `This connection belongs to a different RomM account. Add it as a separate library.` | The sentence is left in English. | `Esta ligação pertence a outra conta RomM. Adicione-a como uma biblioteca separada.` |
| high | pt-PT | `romm / authorization_pending` | `Waiting for approval…` | `Waiting for approval…` | The status message is left in English. | `A aguardar aprovação…` |
| high | pt-PT | `romm / connectionLimit` | `This profile already has the maximum number of RomM connections.` | `This profile already has the maximum number of RomM connections.` | The sentence is left in English. | `Este perfil já atingiu o número máximo de ligações RomM.` |
| high | pt-PT | `romm / disc` | `Change disc` | `Change disc` | The label is left in English. | `Mudar disco` |
| high | pt-PT | `romm / download` | `Keep offline` | `Keep offline` | The label is left in English. | `Manter offline` |
| high | pt-PT | `romm / invalidFile` | `This file cannot be used here.` | `This file cannot be used here.` | The sentence is left in English. | `Este ficheiro não pode ser usado aqui.` |
| high | pt-PT | `romm / noGames` | `No games found` | `No games found` | The message is left in English. | `Não foram encontrados jogos` |
| high | pt-PT | `romm / openApproval` | `Open approval page` | `Open approval page` | The label is left in English. | `Abrir página de aprovação` |
| high | pt-PT | `romm / openLink` | `Open game link` | `Open game link` | The label is left in English. | `Abrir ligação do jogo` |
| high | pt-PT | `romm / pendingSaves` | `Saves waiting to sync` | `Saves waiting to sync` | The label is left in English. | `Guardados à espera de sincronização` |
| high | pt-PT | `romm / playWith` | `Play with` | `Play with` | The label is left in English. | `Reproduzir com` |
| high | ru | `iptv / moveUp` | `Move channel up` | `Перемещаться` | This means “move around,” not moving the channel up. | `Переместить канал вверх` |
| high | ru | `romm / accountMismatch` | `This connection belongs to a different RomM account. Add it as a separate library.` | `This connection belongs to a different RomM account. Add it as a separate library.` | The sentence is left in English. | `Это подключение относится к другой учётной записи RomM. Добавьте его как отдельную библиот…` |
| high | ru | `romm / authorization_pending` | `Waiting for approval…` | `Waiting for approval…` | The status message is left in English. | `Ожидание подтверждения…` |
| high | ru | `romm / connectionLimit` | `This profile already has the maximum number of RomM connections.` | `This profile already has the maximum number of RomM connections.` | The sentence is left in English. | `В этом профиле уже достигнуто максимальное число подключений RomM.` |
| high | ru | `romm / disc` | `Change disc` | `Change disc` | The label is left in English. | `Сменить диск` |
| high | ru | `romm / download` | `Keep offline` | `Keep offline` | The label is left in English. | `Оставить офлайн` |
| high | ru | `romm / invalidFile` | `This file cannot be used here.` | `This file cannot be used here.` | The sentence is left in English. | `Этот файл нельзя использовать здесь.` |
| high | ru | `romm / noGames` | `No games found` | `No games found` | The message is left in English. | `Игры не найдены` |
| high | ru | `romm / openApproval` | `Open approval page` | `Open approval page` | The label is left in English. | `Открыть страницу подтверждения` |
| high | ru | `romm / openLink` | `Open game link` | `Open game link` | The label is left in English. | `Открыть ссылку на игру` |
| high | ru | `romm / pendingSaves` | `Saves waiting to sync` | `Saves waiting to sync` | The label is left in English. | `Сохранённые данные ожидают синхронизации` |
| high | ru | `romm / playWith` | `Play with` | `Play with` | The label is left in English. | `Воспроизвести с помощью` |
| high | sv | `audiobook / undoSeek` | `Undo last seek` | `Senaste sökningen` | This means “latest search” and omits the undo action. | `Ångra senaste sökningen` |
| high | sv | `common / resizeWindowHint` | `Drag this handle or use the arrow keys to resize the window.` | `Dra den här handtaget eller använd pilnycklarna för att återställa fönstret.` | The translation says to restore the window, not resize it; “handtaget” also has the wrong gender. | `Dra i det här handtaget eller använd piltangenterna för att ändra fönstrets storlek.` |
| high | sv | `games / steamEnginePending` | `This build does not include an embedded Steam receiver for this device. You can browse you…` | `This build does not include an embedded Steam receiver for this device. You can browse you…` | The full English sentence is untranslated. | `Den här versionen innehåller ingen inbyggd Steam-mottagare för den här enheten. Du kan blä…` |
| high | sv | `romm / offline` | `Available offline` | `Available offline` | The full English label is untranslated. | `Tillgänglig offline` |
| high | th | `audiobook / undoSeek` | `Undo last seek` | `ล่าสุด ค้นหา` | This means “latest search” and omits the undo action. | `เลิกทำการข้ามล่าสุด` |
| high | th | `common / resizeWindowHint` | `Drag this handle or use the arrow keys to resize the window.` | `ลวดมือนี้หรือใช้คีย์ปืนเพื่อรีไซเคิลหน้าต่าง` | The translation is garbled and does not convey dragging a handle to resize a window. | `ลากที่จับนี้หรือใช้ปุ่มลูกศรเพื่อปรับขนาดหน้าต่าง` |
| high | th | `games / steamEnginePending` | `This build does not include an embedded Steam receiver for this device. You can browse you…` | `This build does not include an embedded Steam receiver for this device. You can browse you…` | The full English sentence is untranslated. | `บิลด์นี้ไม่มีตัวรับ Steam ในตัวสำหรับอุปกรณ์นี้ คุณสามารถเรียกดูคลังและจัดการคอมพิวเตอร์ได…` |
| high | th | `mediaMenu / deleteEpisodeCountWarning / other` | `This deletes all ${n: NumberFormat.decimalPattern(LocalePreferences.formattingLocaleName)}…` | `นี้ลบทั้งหมด ${n: NumberFormat.decimalPattern(LocalePreferences.formattingLocaleName)} epi…` | The translation leaves “episodes” in English and makes the sentence ungrammatical. | `รายการนี้จะลบตอนทั้งหมด ${n: NumberFormat.decimalPattern(LocalePreferences.formattingLocal…` |
| high | th | `podcasts / oldest` | `Oldest first` | `เก่าที่สุดครั้งแรก` | “ครั้งแรก” means first time, not first in sort order. | `เก่าที่สุดก่อน` |
| high | th | `romm / offline` | `Available offline` | `Available offline` | The full English label is untranslated. | `ใช้งานแบบออฟไลน์ได้` |
| high | th | `subtitlingStyling / borderSize` | `Border Size` | `ขนาดชายแดน` | “ชายแดน” means a national border, not a visual border. | `ขนาดเส้นขอบ` |
| high | th | `universalMedia / stream` | `Stream address` | `หมายเลข Stream` | This means “Stream number,” not “Stream address.” | `ที่อยู่สตรีม` |
| high | tr | `audiobook / undoSeek` | `Undo last seek` | `Son arama` | This means “last search” and omits the undo action. | `Son atlamayı geri al` |
| high | tr | `common / resizeWindowHint` | `Drag this handle or use the arrow keys to resize the window.` | `Bu elini çekmek veya pencereyi yeniden şekillendirmek için kurşun anahtarlarını kullanın.` | The translation is garbled and does not convey dragging a handle to resize a window. | `Pencereyi yeniden boyutlandırmak için bu tutamacı sürükleyin veya ok tuşlarını kullanın.` |
| high | tr | `companionRemote / errors / serverStartFailed` | `Failed to start remote server: ${error}` | `Uzaktan kumanda sunucusu başlatılamadı: ${error}` | “Uzaktan kumanda” means remote control, not remote. | `Uzak sunucu başlatılamadı: ${error}` |
| high | tr | `games / steamEnginePending` | `This build does not include an embedded Steam receiver for this device. You can browse you…` | `This build does not include an embedded Steam receiver for this device. You can browse you…` | The full English sentence is untranslated. | `Bu derlemede bu cihaz için yerleşik bir Steam alıcısı bulunmuyor. Kitaplığınıza göz atabil…` |
| high | tr | `romm / offline` | `Available offline` | `Available offline` | The full English label is untranslated. | `Çevrimdışı kullanılabilir` |
| high | uk | `audiobook / undoSeek` | `Undo last seek` | `Останній пошук` | This means “last search” and omits the undo action. | `Скасувати останнє перемотування` |
| high | uk | `common / resizeWindowHint` | `Drag this handle or use the arrow keys to resize the window.` | `Витягніть цю ручку або використовуйте ключі стрілки, щоб відновити вікно.` | The translation says to restore the window, not resize it, and misnames the arrow keys. | `Перетягніть цей маркер або скористайтеся клавішами зі стрілками, щоб змінити розмір вікна.` |
| high | uk | `downloads / syncingFile` | `${file} (syncing ${status})` | `${file} (синціонує ${status})` | “Синціонує” is not the correct term for syncing and reads as an error. | `${file} (синхронізація: ${status})` |
| high | uk | `games / steamEnginePending` | `This build does not include an embedded Steam receiver for this device. You can browse you…` | `This build does not include an embedded Steam receiver for this device. You can browse you…` | The full English sentence is untranslated. | `Ця збірка не містить вбудованого приймача Steam для цього пристрою. Ви можете переглядати …` |
| high | uk | `metadataEdit / metadataUpdated` | `Metadata updated` | `Актуальні метастази` | “Метастази” means metastases, not metadata. | `Метадані оновлено` |
| high | uk | `romm / offline` | `Available offline` | `Available offline` | The full English label is untranslated. | `Доступно офлайн` |
| high | uz | `fileSources / advancedSetup` | `App registration` | `App Registration` | The entire label is left in English. | `Ilova roʻyxatdan oʻtkazilishi` |
| high | uz | `homeLayout / addRowHint` | `Use Add Home row to create one.` | `U'zadi'ni birini yaratmaq üçün Home Row'ni qo‘zadi.` | The translation is corrupted and does not convey the instruction. | `Bitta mục tạo qilish uchun Add Home qatoridan foydalaning.` |
| high | uz | `settings / autoDownloadPreferredSubtitle` | `Fetch missing preferred-language subtitles` | `Yiyiyiyiyiz, preferlik-language subtitles qurtlar` | This is corrupted text and does not convey the English meaning. | `Afzal til uchun yetishmayotgan subtitrlarni olish` |
| high | uz | `settings / shortcutAlreadyAssigned` | `Shortcut already assigned to ${action}` | `Bu birlashma ${action} harakatiga biriktirilgan` | “Birlashma” means a union or association, not a keyboard shortcut. | `Yorliq allaqachon ${action} amaliga biriktirilgan` |
| high | vi | `fileInfo / dynamicRange` | `Dynamic Range` | `Dynamic Range Độ bền` | “Độ bền” means durability, which is unrelated to dynamic range. | `Dải động` |
| high | vi | `fileSources / advancedSetup` | `App registration` | `App đăng ký` | This reads as “registration app,” not app registration. | `Đăng ký ứng dụng` |
| high | vi | `hotkeys / actions / shaderToggle` | `Toggle Shaders` | `Cùng nhau Shaders` | This reads as “shaders together,” losing the toggle action. | `Bật/tắt bộ đổ bóng` |
| high | vi | `matchScreen / fixMatch` | `Fix Match...` | `Đặt trận đấu...` | “Trận đấu” means a sports match, not matching media metadata. | `Sửa thông tin khớp...` |
| high | vi | `settings / audioChannelLimitSurround51Description` | `Mix 7.1 down to 5.1 for TVs and receivers that only take 5.1 PCM. Passthrough is unaffecte…` | `Trộn 7.1 xuống 5.1 cho các TV và máy nhận mà chỉ mất 5.1 PCM.` | It says the devices only lose 5.1 PCM, reversing “only take” and omitting passthrough. | `Trộn âm thanh 7.1 xuống 5.1 cho TV và bộ thu chỉ nhận PCM 5.1. Không ảnh hưởng đến truyền …` |
| high | vi | `settings / autoDownloadPreferredSubtitle` | `Fetch missing preferred-language subtitles` | `Fetch thiếu các subtitles ngôn ngữ thích nhất` | The sentence is mostly English and does not express the requested action clearly. | `Tải phụ đề còn thiếu bằng ngôn ngữ ưu tiên` |
| high | zh | `settings / autoDownloadPreferredSubtitle` | `Fetch missing preferred-language subtitles` | `福克斯缺少偏好语言字幕` | “福克斯” means “Foxes”; it does not translate “Fetch.” | `获取缺失的首选语言字幕` |
| high | zh-Hant | `settings / autoDownloadPreferredSubtitle` | `Fetch missing preferred-language subtitles` | `福克斯缺少偏好語言字幕` | “福克斯” means “Foxes”; it does not translate “Fetch.” | `取得缺少的偏好語言字幕` |
| medium | ar | `explore / relation / parentStory` | `Parent story` | `قصة الوالدين` | Means “the parents’ story,” not a parent story in the media hierarchy. | `القصة الأصلية` |
| medium | az | `deepLinks / openAsProfile` | `Open as ${name}` | `${name} kimi açılır` | Uses a passive form meaning “opens as,” rather than the imperative “open as.” | `${name} kimi açın` |
| medium | bg | `settings / prerollLibraryDescription` | `Choose the library that contains the clips available as movie pre-rolls.` | `Изберете библиотеката, която съдържа клиповете, които са налични като филми.` | Says the clips are available as movies, omitting their pre-roll role. | `Изберете библиотеката, която съдържа клиповете, налични за предварително показване преди ф…` |
| medium | bn | `deepLinks / openAsProfile` | `Open as ${name}` | `${name} হিসাবে খোলা` | Uses a passive form instead of the imperative instruction. | `${name} হিসেবে খুলুন` |
| medium | bn | `explore / relation / parentStory` | `Parent story` | `বাবা-মা গল্প` | The phrase is ungrammatical and lacks the possessive marker. | `মূল গল্প` |
| medium | bn | `hotkeys / actions / speedReset` | `Reset Speed` | `দ্রুত রেসেট` | Means “reset quickly,” rather than resetting playback speed. | `গতি রিসেট করুন` |
| medium | bn | `libraries / sortLabels / releaseDate` | `Release Date` | `Release তারিখ` | “Release” is left in English. | `প্রকাশের তারিখ` |
| medium | de | `liveTv / timelineUnavailable` | `Timeline unavailable` | `Timeline nicht verfügbar` | “Timeline” is left in English in this UI label. | `Zeitleiste nicht verfügbar` |
| medium | es | `discover / findNext / noSharedPick` | `No shared pick yet` | `Aún no hay una opción que encaje a todos` | This suggests no option suits everyone, rather than no shared choice being made. | `Aún no hay ninguna opción compartida` |
| medium | es | `settings / alwaysShowSubtitlesOnDevice` | `Always show subtitles on this device` | `Siempre mostrar subtítulos en este dispositivo` | The infinitive is unnatural as a settings label in this phrasing. | `Mostrar siempre subtítulos en este dispositivo` |
| medium | es | `settings / deinterlaceDescription` | `Remove combing artifacts from interlaced video (mpv player only)` | `Elimina los artefactos de peine del video entrelazado (solo reproductor mpv)` | The parenthetical needs an article before “reproductor.” | `Elimina los artefactos de peine del video entrelazado (solo en el reproductor mpv)` |
| medium | es | `universalMedia / extensionReplaceTitle` | `Update this search service?` | `¿Actualiza este servicio de búsqueda?` | The present-tense question is awkward for an action confirmation prompt. | `¿Actualizar este servicio de búsqueda?` |
| medium | es | `universalMedia / title` | `Open media` | `Medios abiertos` | “Medios abiertos” means “open media” as a state, not the action “Open media.” | `Abrir medios` |
| medium | es-419 | `subtitleCapture / captured` | `Captured speech cues from the watched portion: ${count}.` | `Segmentos de subtítulos capturados de la parte vista: ${count}.` | The translation says subtitle segments, not captured speech cues. | `Indicaciones de voz capturadas en la parte vista: ${count}.` |
| medium | fa | `libraries / sortLabels / premiereDate` | `Premiere Date` | `تاریخ پخش` | «تاریخ پخش» means broadcast date, not premiere date. | `تاریخ آغاز پخش` |
| medium | fa | `subtitleCapture / captured` | `Captured speech cues from the watched portion: ${count}.` | `تعداد قطعه‌های زیرنویس دریافت‌شده از بخش تماشاشده: ${count}.` | The translation says subtitle segments, not captured speech cues. | `نشانه‌های گفتاری ثبت‌شده از بخش تماشاشده: ${count}.` |
| medium | fr | `fileSources / speed` | `Playback speed` | `La vitesse de la playback` | The phrase mixes French with the English word “playback.” | `Vitesse de lecture` |
| medium | fr | `issueReport / privacy` | `The draft includes app version, platform, and connection counts. It excludes server addres…` | `Le brouillon contient la version de l’application, la plateforme et le nombre de connexion…` | The translation omits account and profile names from the excluded data. | `Le brouillon contient la version de l’application, la plateforme et le nombre de connexion…` |
| medium | fr-CA | `issueReport / privacy` | `The draft includes app version, platform, and connection counts. It excludes server addres…` | `Le brouillon contient la version de l’application, la plateforme et le nombre de connexion…` | The translation omits account and profile names from the excluded data. | `Le brouillon contient la version de l’application, la plateforme et le nombre de connexion…` |
| medium | he | `settings / visualEffectsFullDescription` | `Use the full animation and artwork effects on every device.` | `השתמשו בתופעות האנימציה והאמנות המלאות בכל מכשיר.` | “תופעות” means phenomena, not effects. | `השתמשו בכל אפקטי האנימציה והיצירה בכל מכשיר.` |
| medium | hu | `ng / b6 / downloads / auto / empty` | `Nothing is kept up to date yet` | `Még nincs automatikusan frissülő letöltés` | This refers specifically to an automatically refreshing download, narrowing the meaning to downloads. | `Még semmi sem frissül automatikusan` |
| medium | hu | `universalMedia / captureNoDevices` | `No screen or camera was found. Check FFmpeg capture support and operating-system privacy p…` | `Nem találták meg a képernyőt vagy a fényképezőgépet. ellenőrizze a FFmpeg felvételi támoga…` | The second sentence begins lowercase after a period. | `Nem található képernyő vagy kamera. Ellenőrizze az FFmpeg rögzítési támogatását és az oper…` |
| medium | id | `universalMedia / captureNoDevices` | `No screen or camera was found. Check FFmpeg capture support and operating-system privacy p…` | `Tidak ditemukan layar atau kamera. periksa dukungan penangkapan FFmpeg dan izin privasi si…` | The second sentence begins lowercase after a period. | `Layar atau kamera tidak ditemukan. Periksa dukungan perekaman FFmpeg dan izin privasi sist…` |
| medium | it | `appAccess / trialStartFailed` | `Couldn't save the trial on this device. Please try again.` | `Non potevo salvare il test su questo dispositivo. si prega di provare di nuovo.` | “Non potevo” means “I couldn’t”; the lower-case request also breaks sentence capitalization. | `Impossibile salvare la prova su questo dispositivo. Riprova.` |
| medium | it | `romm / adoptCard` | `Keep existing card` | `Keep existing card` | The English source is left untranslated. | `Mantieni la scheda esistente` |
| medium | it | `romm / exitWithoutSaving` | `Exit without saving` | `Exit without saving` | The English source is left untranslated. | `Esci senza salvare` |
| medium | ja | `audiobook / recoveryExport` | `Export encrypted recovery file` | `エクスポート暗号化回復ファイル` | This is an unnatural noun sequence and omits the action “export.” | `暗号化された復旧ファイルをエクスポート` |
| medium | ja | `romm / adoptCard` | `Keep existing card` | `Keep existing card` | The English source is left untranslated. | `既存のカードを保持` |
| medium | ja | `romm / exitWithoutSaving` | `Exit without saving` | `Exit without saving` | The English source is left untranslated. | `保存せずに終了` |
| medium | ja | `universalMedia / shareActive` | `The stream is ready on your private network.` | `流れはあなたのプライベートネットワークで準備が整っています。` | “流れ” means flow, not a media stream in this context. | `プライベートネットワークでストリームを利用できます。` |
| medium | kk | `bonusExtras / aiDevice` | `On this device` | `Бұл приспособления` | The translation uses a Russian word and does not form a grammatical Kazakh phrase. | `Осы құрылғыда` |
| medium | kk | `iptv / additionalGuideEndpointsHelp` | `Optional. Add one guide URL per line to combine schedules from several providers. Up to 8.` | `Міндетті емес. Бірнеше провайдердің кестесін біріктіру үшін әр жолға бір кестенің URL меке…` | “Кесте” means a schedule/table here, not a guide URL. | `Міндетті емес. Бірнеше провайдердің бағдарламаларын біріктіру үшін әр жолға бір нұсқаулық …` |
| medium | kk | `romm / adoptCard` | `Keep existing card` | `Keep existing card` | The English source is left untranslated. | `Бар картаны сақтау` |
| medium | kk | `romm / exitWithoutSaving` | `Exit without saving` | `Exit without saving` | The English source is left untranslated. | `Сақтамай шығу` |
| medium | ko | `audiobook / recoveryExport` | `Export encrypted recovery file` | `수출 암호화 된 복구 파일` | The phrasing is ungrammatical and uses “export” as a noun. | `암호화된 복구 파일 내보내기` |
| medium | ko | `romm / adoptCard` | `Keep existing card` | `Keep existing card` | The English source is left untranslated. | `기존 카드 유지` |
| medium | ko | `romm / exitWithoutSaving` | `Exit without saving` | `Exit without saving` | The English source is left untranslated. | `저장하지 않고 나가기` |
| medium | ms | `ng / b11 / music / histEmptyMost` | `Nothing played twice yet` | `Belum ada lagu yang dimainkan dua kali` | Adds “songs”; the source refers to anything played. | `Belum ada apa-apa yang dimainkan dua kali` |
| medium | ms | `subtitleAiUi / capturedPlaybackCapture` | `Captured playback` | `Main balik ditangkap` | “Ditangkap” means “captured”; this phrasing makes playback sound captured. | `Przechwycone odtwarzanie` |
| medium | ms | `videoControls / pausingIn` | `Pausing in ${seconds}s` | `Berhenti dalam ${seconds}s` | Means “stopping,” not “pausing.” | `Dijeda dalam ${seconds}s` |
| medium | nb | `accountPreferences / watchedIndicatorOptions / moviesDescrip…` | `Show watched checkmarks for movies only.` | `Se sjekkmerker for filmer bare.` | Word order is awkward and “bare” is misplaced. | `Vis sjekkmerker for sette filmer som sett.` |
| medium | nb | `games / textInputSent` | `Text submitted to the streaming computer` | `Teksten ble sendt til datamaskinen som strømmer spillet` | Adds that the streaming computer is streaming a game, which the English does not specify. | `Tekst sendt til strømmedatamaskinen` |
| medium | nb | `ng / s3 / set / playbackSound / channelLimit` | `Most channels to play` | `Maksimalt antall lydkanaler` | Changes the prompt to a maximum number of audio channels. | `Flest kanaler å spille av` |
| medium | nl | `ng / s3 / set / playbackSound / channelLimit` | `Most channels to play` | `Maximaal aantal afspeelkanalen` | Changes the prompt to a maximum number of playback channels. | `Meeste kanalen om af te spelen` |
| medium | pl | `games / textInputSent` | `Text submitted to the streaming computer` | `Wysłano tekst do komputera, z którego strumieniujesz grę` | Adds that the streaming computer is used to stream a game. | `Tekst wysłano do komputera do strumieniowania` |
| medium | pl | `ng / b11 / music / histEmptyMost` | `Nothing played twice yet` | `Żaden utwór nie został jeszcze odtworzony więcej niż raz` | Adds “track/song” and changes “twice” to “more than once.” | `Jeszcze nic nie zostało odtworzone dwa razy` |
| medium | pl | `ng / s3 / set / playbackSound / channelLimit` | `Most channels to play` | `Maksymalna liczba kanałów` | Changes the prompt to a maximum number of channels. | `Najwięcej kanałów do odtwarzania` |
| medium | pl | `videoControls / bookmarkNameRequired` | `Enter a name for this bookmark.` | `Wprowadź nazwę dla tego znaku.` | “Znak” means “sign/character,” not “bookmark.” | `Wprowadź nazwę dla tej zakładki.` |
| medium | pt | `fileSources / fullscreen` | `Full screen` | `Ecrã completa` | “Ecrã” is masculine, so the adjective must be masculine too. | `Ecrã completo` |
| medium | sv | `fileSources / bookmark` | `Add bookmark` | `Lägg till bookmark` | “Bookmark” is left in English instead of using the Swedish UI term. | `Lägg till bokmärke` |
| medium | sv | `universalMedia / shareChooseFile` | `Choose media file` | `Välj media filer` | The compound “media filer” is incorrectly split, and the source is singular. | `Välj mediefil` |
| medium | th | `fileSources / bookmark` | `Add bookmark` | `เพิ่ม Bookmark` | “Bookmark” is left in English instead of a Thai UI term. | `เพิ่มที่คั่นหน้า` |
| medium | tr | `fileSources / bookmark` | `Add bookmark` | `Bookmark eklemek` | The phrase is an infinitive (“to add”), not an imperative button label. | `Yer imi ekle` |
| medium | uk | `fileInfo / remoteSource` | `Remote Source` | `Віддалені джерела` | The plural translation means “Remote sources,” while the English label is singular. | `Віддалене джерело` |
| medium | uk | `fileSources / bookmark` | `Add bookmark` | `Додати книжковий знак` | “Книжковий знак” is not the usual term for a digital bookmark. | `Додати закладку` |
| medium | uk | `subtitlingStyling / borderSize` | `Border Size` | `Гранична величина` | This says “boundary value,” not the size of a visual border. | `Товщина рамки` |
| medium | uk | `universalMedia / extensionInstall` | `Add service` | `Додати послуги` | The plural means “Add services,” while the English label is singular. | `Додати службу` |
| medium | uk | `universalMedia / shareChooseFile` | `Choose media file` | `Вибір медіа файлів` | The translation is plural, while the source asks for one media file. | `Вибрати медіафайл` |
| medium | uk | `universalMedia / stream` | `Stream address` | `Потік адреси` | The word order means “stream of address,” not “stream address.” | `Адреса потоку` |
| medium | vi | `audioTracks / track` | `Audio Track ${n}` | `Âm thanh Track ${n}` | “Track” is left in English and the phrase is awkwardly ordered. | `Rãnh âm thanh ${n}` |
| medium | vi | `homeLayout / addRowHint` | `Use Add Home row to create one.` | `Sử dụng Add Home row để tạo một.` | The translation omits what “one” refers to and leaves the interface label untranslated. | `Dùng hàng Add Home để tạo một hàng.` |
| medium | vi | `settings / resetSettings` | `Reset Settings` | `Cài đặt Reset` | “Reset” remains in English and makes the label read unnaturally. | `Đặt lại cài đặt` |
| medium | vi | `shaders / nvscalerDescription` | `NVIDIA image scaling for sharper video` | `NVIDIA image scaling cho video sắc nét hơn` | “image scaling” is left in English instead of being translated. | `NVIDIA tăng tỷ lệ hình ảnh để video sắc nét hơn` |
| medium | zh | `fileSources / advancedSetup` | `App registration` | `App 登记` | “App” is left in English in this otherwise translated label. | `应用注册` |
| medium | zh | `homeLayout / addRowHint` | `Use Add Home row to create one.` | `使用添加主行创建一个。` | “主行” is an unnatural, misleading rendering of the interface label “Home row.” | `使用「添加首页行」来创建一个。` |
| medium | zh-Hant | `fileSources / advancedSetup` | `App registration` | `App 登記` | “App” is left in English in this otherwise translated label. | `應用程式登記` |
| medium | zh-Hant | `homeLayout / addRowHint` | `Use Add Home row to create one.` | `使用新增主行建立一個。` | “主行” is an unnatural, misleading rendering of the interface label “Home row.” | `使用「新增首頁列」來建立一個。` |
| low | es-419 | `fileSources / continueListening` | `Continue listening` | `Continuar escuchando` | The label means listening, though this UI context is uncertain. | `Seguir escuchando` |
| low | fa | `fileSources / continueListening` | `Continue listening` | `به گوش دادن ادامه دهید` | The label means listening, though this UI context is uncertain. | `به گوش دادن ادامه دهید` |
| low | fr | `fileSources / continueListening` | `Continue listening` | `Continuez à écouter` | The translation changes “continue” to a formal command. | `Continuer à écouter` |
| low | fr-CA | `fileSources / continueListening` | `Continue listening` | `Reprendre l'écoute` | The translation says resume, which differs from continue. | `Continuer à écouter` |
| low | ms | `companionRemote / pairing / sessionNotFound` | `Device not found. Make sure Pleazyng is running on the host.` | `Peranti tidak ditemui. pastikan Pleazyng berjalan pada host.` | The second sentence starts with a lowercase letter. | `Peranti tidak ditemui. Pastikan Pleazyng berjalan pada hos.` |
| low | ms | `fileInfo / dolbyVisionLevel` | `Dolby Vision Level` | `Dolby Vision Peringkat` | “Peringkat” means rank or stage; “level” is better rendered as “tahap” here. | `Tahap Dolby Vision` |
| low | ms | `seerr / quickConnectUnsupported` | `This Seerr instance does not support Quick Connect. It needs Seerr 3.4 or newer.` | `Contoh Seerr ini tidak menyokong Quick Connect.Ia memerlukan Seerr 3.4 atau lebih baru.` | Missing space after the sentence-ending period. | `Contoh Seerr ini tidak menyokong Quick Connect. Ia memerlukan Seerr 3.4 atau lebih baharu.` |
| low | ms | `universalMedia / extensionSearchFailed` | `The search service did not return a valid response. Check the endpoint and try again.` | `Perkhidmatan carian tidak mengembalikan jawapan yang sah. semak titik akhir dan cuba lagi.` | The second sentence starts with a lowercase letter. | `Perkhidmatan carian tidak mengembalikan jawapan yang sah. Semak titik akhir dan cuba lagi.` |
| low | nb | `universalMedia / extensionSearchFailed` | `The search service did not return a valid response. Check the endpoint and try again.` | `Søketjenesten returnerte ikke et gyldig svar. sjekk slutten og prøv igjen.` | The second sentence starts with a lowercase letter. | `Søketjenesten returnerte ikke et gyldig svar. Sjekk endepunktet og prøv igjen.` |
| low | pl | `universalMedia / extensionSearchFailed` | `The search service did not return a valid response. Check the endpoint and try again.` | `Usługa wyszukiwania nie zwróciła ważnej odpowiedzi. sprawdź punkt końcowy i spróbuj ponown…` | The second sentence starts with a lowercase letter. | `Usługa wyszukiwania nie zwróciła prawidłowej odpowiedzi. Sprawdź punkt końcowy i spróbuj p…` |

## Corrupted text

Contains an unknown-token or replacement character.

By locale: zh 3, zh-Hant 3, ms 1

| Catalog | Key | English | Locales |
| --- | --- | --- | --- |
| `flutter` | `subtitlingStyling / previewSample` | `The quick brown fox jumps over the lazy dog` | zh, zh-Hant |
| `flutter` | `themeEditor / themeEmberDescription` | `Use warm red and amber accent colors.` | zh, zh-Hant |
| `flutter` | `themeEditor / themePlumDescription` | `Use violet and plum accent colors.` | zh, zh-Hant |
| `flutter` | `videoControls / forcedTrack` | `${label} (Forced)` | ms |

## Text in another alphabet

Contains characters that do not belong to this language.

By locale: uz 1

| Catalog | Key | English | Locales |
| --- | --- | --- | --- |
| `flutter` | `fileSources / searchBook` | `Search in book` | uz |

## Placeholders differ

A variable or tag does not match the english.

By locale: az 1

| Catalog | Key | English | Locales |
| --- | --- | --- | --- |
| `flutter` | `ng / b6 / downloads / pausedAt` | `Paused at ${percent}%` | az |

## Left in English or wrong script

Identical to english, or no characters of the language's script; check, some are names.

By locale: kk 141, uz 131, az 125, ja 124, ko 123, ru 122, nl 122, hi 122, he 122, fr 122, fa 122, zh 121, th 121, de 121, bn 121, bg 121, ar 121, zh-Hant 120, uk 120, tr 120, sv 120, pt 120, pl 120, it 120, id 120, es 120, da 120, vi 119, nb 119, ms 119, hu 119, cs 119, pt-PT 90, pt-BR 89, fr-CA 89, es-419 89

| Catalog | Key | English | Locales |
| --- | --- | --- | --- |
| `flutter` | `romm / access_denied` | `Device access was declined.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / accountMismatch` | `This connection belongs to a different RomM account. Add it as a separate library.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / achievementsHelp` | `Achievement information comes from RomM. The browser player does not earn new achievements…` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / adoptCard` | `Keep existing card` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / authorization_pending` | `Waiting for approval…` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / browser` | `In-app browser player` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / browserSaveHelp` | `Use the player’s save and exit controls first. Then close this screen. Pending browser sav…` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / browserUnavailable` | `An embedded browser player is not available in this build.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / busy` | `The streaming computer is occupied.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / cached` | `Showing saved library information.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / cardImportRequired` | `The streaming computer has an existing memory card. Keep it in your RomM account before pl…` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / cardUnreadable` | `The existing memory card could not be read. Cancel to recover it in RomM, or explicitly er…` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / checksumFailed` | `The downloaded file did not match the server checksum.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / chooseCopy` | `Choose an exact game copy` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / chooseFile` | `Choose a game file` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / compatibilityHelp` | `Save states require the same emulator and compatible core version. Choose the exact game c…` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / conflict` | `The server copy changed. Review both versions before replacing anything.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / connectingStream` | `Waiting for the server emulator…` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / connectionFailed` | `Could not connect to RomM. Check the server and try again.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / connectionHelp` | `Browse your RomM collection and play supported games here.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / connectionLimit` | `This profile already has the maximum number of RomM connections.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / copyLink` | `Copy game link` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / copyMismatch` | `This link identifies a different copy. Choose the intended game from your library.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / coreVersionDifferent` | `This state belongs to another core version. Use a compatible in-game save or start from th…` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / discardContainerCard` | `Erase existing card` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / downloadChanged` | `This game file changed during the download. Refresh and try again.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / exitConfirm` | `Finish this game session?` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / exitWithoutSaving` | `Exit without saving` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / expired_token` | `This pairing code expired. Start pairing again.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / firmwareHelp` | `Some systems need firmware. Manage it in RomM; the selected emulator reports any missing r…` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / httpHelp` | `This server uses unencrypted HTTP. Connect on a network you trust.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / invalidAddress` | `Enter an HTTP or HTTPS server address without a password, query or fragment.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / invalidConnection` | `This connection is invalid. Connect the server again.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / invalidFile` | `This file cannot be used here.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / invalidResponse` | `The server returned an unsupported response.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / invalidToken` | `Enter a valid client token.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / linkCopied` | `Game link copied` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / linkHelp` | `Paste a Pleazyng game link. Connect the matching RomM server before opening it.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / manualToken` | `Use a client token` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / manualTokenHelp` | `Create a personal client token in RomM with library, save and device permissions.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / missing` | `This copy has no game files on the server.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / more` | `Load more games` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / multiplayer` | `Allow players to join` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / native` | `On this device` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / nativeCloudResume` | `Resume saved progress` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / nativeError` | `The emulator could not start this copy. Check its core and firmware requirements.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / nativeUnavailable` | `The native emulator core is not installed in this build.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / netplayHelp` | `Shared server sessions support joining. Browser netplay requires RomM’s own session authen…` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / noGames` | `No games found` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / noJoinable` | `No games are accepting players.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / noLocalSave` | `There is no compatible local progress to restore.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / noRoute` | `No compatible in-app player is available for this copy.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / noSaves` | `No saves yet` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / notConnected` | `Connect this RomM library first.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / notFound` | `This item is no longer available.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / notIndexed` | `The requested game is not indexed in this library yet.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / offlineUnverified` | `Saved offline. This server did not provide a checksum; only the local file fingerprint is …` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / openApproval` | `Open approval page` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / openLink` | `Open game link` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / pair` | `Pair this device` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / pairHelp` | `Open the approval page on a signed-in device, review the requested access, and approve thi…` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / pairing` | `Waiting for approval…` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / pendingSaves` | `Saves waiting to sync` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / permissionDenied` | `Your RomM account or client token does not permit this action.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / quotaExceeded` | `There is not enough space within the offline storage limit.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / refreshBeforePlay` | `Refresh this library to check available players.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / removeHelp` | `Remove this connection from this profile? Your server library and saves will remain availa…` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / removeOffline` | `Remove offline copy` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / replaceServer` | `Replace server copy` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / responseTooLarge` | `The server response exceeded the supported size.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / saveAndExit` | `Save and exit` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / saveConflict` | `Both copies changed. Keep both versions, use the server copy, or explicitly replace it.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / saveExitHelp` | `Save your progress before leaving. Keep this screen open until saving finishes.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / saveFailed` | `Saving did not finish. Keep this session open and try again.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / saveInProgress` | `A save is still being captured. Keep the game open and try again.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / saveUploadFailed` | `The save could not be uploaded.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / savedClose` | `I saved; close the player` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / savedLocally` | `Progress kept on this device; upload is pending.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / saves` | `Saves and states` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / serverError` | `The RomM server could not complete this request.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / sessionOnly` | `Signed in for this session. Sign in again after restarting this device.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / signInAgain` | `Sign in to this library again.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / slow_down` | `Waiting for approval…` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / startFresh` | `Start from the beginning` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / stream` | `Stream from server` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / streamEnded` | `The streaming session ended.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / streamSaving` | `The server is saving. Wait for it to finish before exiting.` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / unsupportedArchive` | `Native play needs extracted game files. Choose an extracted copy or use the browser player…` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `romm / useServer` | `Use server copy` | ar, az, bg, bn, cs, da, de, es +28 |
| `flutter` | `games / addGame` | `Add game shortcut` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `games / address` | `IP address or hostname` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `games / enable` | `Show Games for this profile` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `games / engineUnavailable` | `In-app streaming is not available here yet` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `games / forgetDescription` | `Remove this computer and its game shortcuts from this profile? To revoke this device’s aut…` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `games / invalidAddress` | `Enter a valid hostname or IP address, without a URL, and a port from 1 to 65534.` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `games / invalidGame` | `Enter a game name and a positive numeric host application ID.` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `games / mac` | `MAC address (optional)` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `games / manualHint` | `For Moonlight use the host’s GameStream HTTP port (usually 47989), not its web settings po…` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `games / nativeEnginePending` | `This build does not include a streaming engine for this platform. You can save the compute…` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `games / noMatches` | `No games match this search.` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `games / noNearby` | `No computers found on this network. You can enter an address manually.` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `games / pairHelp` | `Connect this computer again to approve or renew pairing.` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `games / pairInstructions` | `Enter this code in the host’s pairing prompt. For Sunshine, use the PIN page below. Keep t…` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `games / pairTitle` | `Approve this device` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `games / qrHelp` | `Scan to open the PIN page. The QR code contains only the computer address, never a passwor…` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `games / scanHint` | `Keep Steam Remote Play or Sunshine running on the same network. VPNs and guest networks ma…` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `games / scanning` | `Looking for computers…` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `games / steamAccountLinked` | `Steam account linked. Games imported.` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `games / steamEnginePending` | `This build does not include an embedded Steam receiver for this device. You can browse you…` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `games / steamLibraryPrivate` | `Steam account linked. Its library is private or unavailable, so no games were imported.` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `games / steamLibraryStale` | `Steam could not refresh the library. Showing the last available catalog.` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `games / steamLibraryTruncated` | `Showing up to 2,000 games. The Steam catalog was truncated.` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `games / steamPairInstructions` | `Enter this code in Steam’s Remote Play pairing prompt on your computer. Keep this screen o…` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `games / timeout` | `Connection timed out. Check the computer, pairing code and network before trying again.` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `games / touchDescription` | `Show the on-screen controller during a stream. It supports multiple fingers, sticks, butto…` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `games / touchSetupHint` | `Moonlight’s controller settings support position and opacity changes. During a Steam strea…` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `games / unavailable` | `The connection could not complete. Check that the computer is awake and paired, then try a…` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `games / unlinkSteamAccountConfirm` | `Remove this account and its imported catalog from this profile? Your paired computers and …` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `games / wakeSent` | `Wake request sent. The computer must support Wake-on-LAN on this network.` | ar, az, bg, bn, cs, da, de, es +24 |
| `flutter` | `mpvConfig / configPlaceholder` | `gpu-api=vulkan hwdec=auto # comment` | bg, da, de, es, fr, he, it, ja +8 |
| `flutter` | `games / touchControls` | `On-screen controller` | ar, bg, bn, fa, he, hi, ja, kk +6 |
| `flutter` | `universalMedia / captureWaylandHelp` | `Wayland limits this XWayland capture to the X display. Windows outside XWayland may not ap…` | az, bn, fa, he, ja, kk, ko, tr |
| `flutter` | `universalMedia / shareHttpHint` | `This stream uses unencrypted HTTP. In Pleazyng, allow HTTP before opening it.` | az, de, fa, kk, nl, ru, uz |
| `flutter` | `universalMedia / captureIntro` | `Record your screen or a camera to an MP4 file, or preview a live input in the player. FFmp…` | hi, ja, kk, ko |
| `flutter` | `universalMedia / mediaToolsIntro` | `Choose a focused tool. Capture and stream-out use FFmpeg installed on this desktop. Extens…` | az, ja, kk, uz |
| `flutter` | `universalMedia / extensionsIntro` | `Add a data-only search extension to find media. Choose a result to load it into the famili…` | az, kk, uz |
| `flutter` | `universalMedia / shareFailed` | `The stream could not start or stopped unexpectedly. Check FFmpeg and network access.` | az, kk, uz |
| `flutter` | `universalMedia / captureAudioHelp` | `Add audio from a microphone or available input. Device choices depend on FFmpeg and system…` | kk, uz |
| `flutter` | `universalMedia / captureNoDevices` | `No screen or camera was found. Check FFmpeg capture support and operating-system privacy p…` | az, kk |
| `flutter` | `universalMedia / cliHelp` | `Use the plezyctl guide to validate a manifest or search the same extension. Review its HTT…` | kk, uz |
| `flutter` | `universalMedia / extensionEmpty` | `No search services yet. Choose a trusted manifest JSON file to add one.` | kk, uz |
| `flutter` | `universalMedia / extensionInvalidManifest` | `This file is not a supported extension manifest. See the Open media guide for the format.` | kk, uz |
| `flutter` | `universalMedia / extensionsPrivacy` | `A manifest can define one HTTPS search endpoint and map response fields. It cannot run cod…` | ar, kk |
| `flutter` | `universalMedia / shareFfmpegMissing` | `FFmpeg or the H.264/AAC encoders are unavailable. Install FFmpeg with H.264 and AAC encode…` | kk, uz |
| `flutter` | `universalMedia / shareIntro` | `Send a local media file to another device on your private network. Pleazyng creates a temp…` | kk, uz |
| `flutter` | `universalMedia / skippedEntries(count) / one` | `Skipped ${count} unsupported or unsafe playlist entry.` | fr, kk |
| `flutter` | `universalMedia / skippedEntries(count) / other` | `Skipped ${count} unsupported or unsafe playlist entries.` | fr, kk |
| `flutter` | `homeLayout / moveRowHint` | `Up/Down: move row · Select: drop it here · Back: cancel` | hi |
| `flutter` | `settings / musicQualityOriginalDescription` | `Play the source audio without a bitrate-capped transcode.` | th |
| `flutter` | `universalMedia / captureAudioSource` | `Audio input (optional)` | id |
| `flutter` | `universalMedia / captureExtensionMismatch` | `Choose a filename ending in .mp4.` | kk |
| `flutter` | `universalMedia / captureFailed` | `The recording could not be saved. Check device permission, available storage, and FFmpeg s…` | uz |
| `flutter` | `universalMedia / captureFfmpegMissing` | `FFmpeg or the H.264 video encoder is unavailable. Install a supported FFmpeg build, then t…` | kk |
| `flutter` | `universalMedia / capturePrivacy` | `The recording is saved only to the file you choose. Microphone capture is optional. Pleazy…` | kk |
| `flutter` | `universalMedia / extensionRemoveHelp` | `This removes the service from this profile. Pleazyng does not contact its endpoint.` | kk |
| `flutter` | `universalMedia / extensionSearchConsent` | `Each search sends your words to this HTTPS service. Results open only after you select one…` | kk |
| `flutter` | `universalMedia / recordStream` | `Record live stream` | nl |
| `flutter` | `universalMedia / wifiTransferHelp` | `Transfer supported files from a browser on the same trusted network.` | uz |

## Suspiciously long

Far longer than the english.

By locale: uz 3, kk 1, he 1

| Catalog | Key | English | Locales |
| --- | --- | --- | --- |
| `flutter` | `audiobook / speedHelp` | `Choose a speed from 0.25× to 4×.` | uz |
| `flutter` | `audiobook / unknownRemaining` | `Total time available as parts are played` | uz |
| `flutter` | `settings / downmixCenterBoost` | `Center Channel Boost` | he |
| `flutter` | `universalMedia / extensionSaveFailed` | `The extension could not be saved to the active profile.` | uz |
| `flutter` | `universalMedia / extensionSearchFailed` | `The search service did not return a valid response. Check the endpoint and try again.` | kk |
