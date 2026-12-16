Weapon and Scope Skin Changer Plus - translating the mod
=========================================================

Every line of text the mod shows is in en.json, in this folder. To translate it:

1. Copy en.json and name the copy after the game's language code (the language set under
   Settings > Language > On-screen text):

      zh-cn.json  Simplified Chinese        zh-tw.json  Traditional Chinese
      jp-jp.json  Japanese                  kr-kr.json  Korean
      ru-ru.json  Russian                   ua-ua.json  Ukrainian
      pl-pl.json  Polish                    cz-cz.json  Czech
      de-de.json  German                    fr-fr.json  French
      it-it.json  Italian                   es-es.json  Spanish (Spain)
      es-mx.json  Spanish (Latin America)   pt-br.json  Portuguese (Brazil)
      tr-tr.json  Turkish                   hu-hu.json  Hungarian
      th-th.json  Thai                      ar-ar.json  Arabic

   A two-letter file (for example de.json) also works and covers every variant of that language.

2. Translate the text on the RIGHT of each line. Do not change the part on the left (the key).

      "button.apply": "APPLY",        <- translate APPLY only

3. Keep anything in curly brackets exactly as it is - the mod fills it in:
      {look}   the name of a look, e.g. "Neon 2"
      {model}  the weapon's or scope's name
      {baseId} the weapon's internal name

4. Lines starting with "look." are single words of a look's name. The mod joins them with the
   numbers ("Neon" + "2"). Names of gangs and characters (Valentinos, Maelstrom, Panam...) are
   usually left as they are.

5. Save the file as UTF-8 (in Notepad: Save As > Encoding: UTF-8). Characters can be typed
   directly; \u escapes written by JSON tools work too.

6. Lines you leave out simply show in English, so a partial translation is fine.

The mod picks the file that matches the game's on-screen text language. To try a translation
without changing the game's language, create ui_locale.json one folder up (next to init.lua):

      { "language": "zh-cn" }

Delete that file to go back to following the game's language. Russian, Ukrainian, Chinese,
Japanese, Korean, Thai and Arabic only draw correctly when the game itself is set to that
language, because the game swaps in the matching font then.

Every language the game offers already has a file here (made in October 2026, partly by machine
translation and checked against the game's own words). If a line reads wrong in your language,
tell gramersssss on Nexus Mods (comment or message) - corrections are very welcome.

Want your translation in the official download? Send it to gramersssss on Nexus Mods - it will
be included with credit.
