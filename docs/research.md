# Externity: rešerše a návrh

Stav k 1. 1. 2027. Rešerše: Claude Opus 5.6 (systém, API) a Claude Fable 5.2 (web).

Značky: **[M]** změřeno nebo přečteno na tomto Macu, **[Z]** tvrdí zdroj, **[O]** náš odhad.

## Závěr

- Maximální jas HDR na macOS určuje luminance, kterou displej hlásí systému, ne ICC profil.
- Systém má pro její přepsání klíč `DisplayMaxLuminance`. Na testovací TV funguje, bez restartu a vratně.
- Vlastní ICC profil v HDR je rizikový: podle několika zdrojů může HDR oříznout na SDR.
- Externity proto má jas řešit přepisem luminance.
- Sytost je požadavek uživatele. Kandidátem je ICC profil s upravenými primárními barvami, který musí nejdřív projít testem.

## Zjištění na testovacím Macu

Mac M6, macOS 27.2, TV „Beyond TV“ (vendor `51ec`, product `9653`), HDR zapnuté.

- **[M]** IORegistry `DisplayLuminance.Max` = 90925529 / 65536 = 1387,4 nitu. Potenciální headroom v `NSScreen` = 13,874, tedy totéž číslo / 100.
- **[M]** Přiřazený profil je systémový Display P3.
- **[M]** Apple dodává přepisy v `/System/Library/Displays/Contents/Resources/Overrides`: `DisplayMaxLuminance` u 1 modelu, `DisplayMaxFullScreenWhite` u 8, `DisplayMinUsableWhite` u 2. Žádný se netýká této TV.
- **[M]** `/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-51ec` existuje, ale je prázdná.

## ICC profil v režimu HDR

- **[Z]** Greg Benz: vlastní profil v HDR způsobí oříznutí na SDR. [zdroj](https://gregbenzphotography.com/hdr-setup-and-troubleshooting/)
- **[Z]** EIZO Japan: příčinou je popis gammy v profilu. Podporovaný gamut je jen DCI-P3. [zdroj](https://www.eizo.co.jp/support/db/faq/1988)
- **[Z]** bd-hdr-unclamp (jeden displej, macOS 27.2, měřeno sondou): tónová křivka profilu se v HDR ignoruje. Úprava jasu nad 1,0, gammy nebo teploty přes gamma tabulku ořízne HDR, sytost ne. [zdroj](https://github.com/adurham/bd-hdr-unclamp)
- **[Z]** LG (2021): macOS bere pro HDR peak luminance z EDID, ICC potřebná data nenese. [zdroj](https://gscs-b2c.lge.com/open/downloadFile?fileId=czzo0jplflCc7Dyvefklg)
- **[Z]** macOS si pamatuje profil zvlášť pro SDR a HDR (Benz). Light Illusion tvrdí opak. [zdroj](https://lightillusion.com/mac_colour_management.html)
- **[O]** Běžné kalibrační profily nesou neidentickou `vcgt`, a ta by oříznutí vysvětlila. Náš profil ji nesmí obsahovat.

## Předloha: Windows HDR Calibration

- **[Z]** Kroky: minimální jas, maximální jas, maximální jas celé plochy, sytost, porovnání před/po, pojmenování. U jasu se táhne posuvníkem, dokud vzor nezmizí. [zdroj](https://support.microsoft.com/en-us/windows/calibrate-your-hdr-display-using-the-windows-hdr-calibration-app-f30f4809-3369-43e4-9b02-9eabebd23f19)
- **[Z]** HGIG: peak a minimum v 10 % plochy, full-frame ve 100 %. Vzor je šachovnice. [zdroj](https://www.hgig.org/doc/ForBetterHDRGaming.pdf)
- **[Z]** Výsledek je ICC s tagy `lumi` a `MHC2`. Na macOS jsme pro `MHC2` žádný ekvivalent nenašli. [zdroj](https://learn.microsoft.com/en-us/windows/win32/wcs/display-calibration-mhc)
- **[Z]** Dynamický tone mapping displeje je potřeba vypnout nebo zvolit HGiG, jinak vzor zmizí pozdě nebo vůbec. [zdroj](https://github.com/chris151089/Windows-10-HDR-Calibration-Tool)
- Přesné velikosti a hodnoty vzorů Microsoft podle našeho hledání nezveřejnil.

## Existující nástroje na macOS

| Nástroj | Má | Chybí |
|---|---|---|
| BetterDisplay (uzavřený) | zápis luminance | testovací vzory |
| PatternSpace (uzavřený) | HDR vzory | zápis luminance do systému |
| macos-display-gamma-calibrator (MIT) | průvodce od oka, uložení ICC | HDR |
| Crisp (MIT) | HDR přepínač, zápis override souborů | kalibrace |

**[O]** Kombinaci průvodce od oka a zápisu výsledku do systému jsme nenašli.

## Soužití s BetterDisplay

- **[M]** Běží verze 5.4.1, systémové přepisy pro TV jsou vypnuté.
- **[Z]** Píše stejné klíče do stejné složky. Přepis platí pro všechny displeje se stejným vendor/product ID a vyžaduje aktivaci nebo restart. [zdroj](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/system-configuration/)
- **[Z]** Když kterýkoli displej používá vlastní ICC, BetterDisplay ve výchozím stavu vypne color-table úpravy na všech displejích. [zdroj](https://betterdisplay.pro/guide/interface-reference/app-menu/device-menu/color-profile/)
- **[Z]** Ochrana profilů (Pro) vrací uložený profil zpět. [zdroj](https://betterdisplay.pro/guide/integration/cli-reference/)
- **[Z]** V CLI referenci 5.4.2 není parametr pro zápis luminance.
- Nevíme, zda při Apply zachová cizí klíče.

Pravidla pro Externity:

1. V override souboru měnit jen vlastní klíče, ostatní zachovat, předem zálohovat.
2. Cizí hodnotu luminance nepřepsat bez potvrzení.
3. Nesahat na gamma tabulku.
4. Neběžet na pozadí a nevynucovat nastavení.
5. Před kalibrací upozornit na aktivní úpravy obrazu.
6. Umět všechno vrátit zpět.

## Navržený postup v aplikaci

1. Výběr displeje, kontrola HDR. Displej zůstává v běžně používaném režimu, i s dynamickým mapováním tónů.
2. Maximální jas v 10 % plochy, s původním profilem.
3. Jas běžného obsahu (SDR bílá v HDR). Je to běžný systémový jas, mění se živě.
4. Sytost barev v procentech, jen v rozsahu, který neruší HDR.
5. Porovnání před/po, pojmenování, uložení, aktivace.

Jas celé plochy a minimální jas v průvodci nejsou: do systému se nezapisovaly a mátly.

Sytost (požadavek uživatele): **[O]** upravit primární barvy (`rXYZ`, `gXYZ`, `bXYZ`) v kopii Display P3, zachovat její TRC a nepřidávat `vcgt`. Opora: bd-hdr-unclamp naměřil, že se matice profilu v HDR aspoň částečně uplatní, a BetterDisplay mění sytost úpravou maticového profilu. Proti: EIZO uvádí jako podporovaný gamut jen DCI-P3. Důsledek: vlastní profil ve výchozím stavu vypne color-table úpravy BetterDisplay, uživatel to musí vědět před uložením.

Vykreslování: `CAMetalLayer`, `rgba16Float`, rozšířený lineární prostor, bez `edrMetadata`. Systém hodnoty ořezává na aktuální `maximumExtendedDynamicRangeColorComponentValue` ([Apple](https://developer.apple.com/documentation/metal/performing-your-own-tone-mapping)), takže nad hlášené maximum nelze měřit bez dočasného zvýšení přepisu.

## Provedené testy (Beyond TV, macOS 27.2)

1. **[M] Maximální jas:** override s `DisplayMaxLuminance = 1000` změnil potenciální headroom z 13,874 na 10,0. Po smazání souboru se vrátil na 13,874. Aktivace bez restartu přes `BetterDisplay perform -nameLike="Beyond TV" -reinitialize`. IORegistry dál hlásí hodnotu z EDID, účinek je proto nutné číst z `NSScreen`.
2. **[M] Sytost:** kopie Display P3 s primárními barvami posunutými o 20 % k bílé (součet primárních barev zachovaný, TRC beze změny, bez `vcgt`). Uživatel potvrdil viditelně sytější barvy. Aktuální headroom zůstal 4,0 (obsah si žádal 4,0) s původním profilem, přesnou kopií i sytější verzí, systém tedy EDR nevypnul. Skutečný jas panelu sondou změřen nebyl. Bílá se uživateli se sytějším profilem zdála mírně jasnější, příčinu neznáme.

3. **[M] Aktivace bez BetterDisplay:** `IOAVServiceSetVirtualEDIDMode(service, 0, nil)` na službě `DCPAVServiceProxy` displej znovu načte a macOS převezme změněný override (13,874 → 10,0 → 13,874). Jde o nezdokumentované API. Režim 0 zároveň ruší virtuální EDID, takže by zrušil i vlastní EDID nastavené v BetterDisplay.
4. **[M] Převod na nity:** když si obsah vyžádá maximum, aktuální headroom je 8,532. Při 1387,4 nitu tomu odpovídá SDR bílá asi 163 nitů (**[O]** za předpokladu, že headroom omezuje jen maximální jas).

Poznámka k měření: aktuální headroom se v procesu aktualizuje jen při běžící smyčce událostí `NSApplication`.

5. **[M] Sytost přes profil ruší HDR video.** S profilem, jehož primární barvy byly posunuté o 5 % a víc, WebKit hlásil `dynamic-range: high` i `color-gamut: p3` jako false a uživateli přestalo fungovat HDR na YouTube v Safari. Do 1 % a s původním profilem je obojí true. Výpočtem vychází hranice `CGColorSpace.isWideGamutRGB` na ploše 93,5 % P3, tedy posunu asi 3,2 %. Odstranění nebo změna `chad` nepomohly, tag `cicp` naopak sytost zrušil. Rozsah v aplikaci je proto 0 až 3 %. Maximální jas 2600 nitů HDR detekci nevadí.

6. **[M] Sytost přes barevnou tabulku, zamítnuto.** Profil s původními primárními barvami P3 a zesycením v tabulkách `mAB`/`mBA` dá v SDR stejné hodnoty jako maticový profil (20 %: červená 0,800/0,302/0,302 → 0,851/0,188/0,188, šedá beze změny) a WebKit dál hlásí `dynamic-range: high`, zatímco maticový profil se stejnou sytostí ne. V očíslovaném testu, při kterém uživatel nevěděl, co které číslo znamená, ale bílá zežloutla u obou profilů s tabulkou, i s nulovou sytostí. U Display P3 a maticového profilu ne. Příčinu neznáme. HDR snímek (`screencapture -H`) to neukáže, protože vyšel u všech profilů stejně.

## Rozhodnutí

- Název: Externity.
- Hlášené maximum není strop: uživatelova TV hlásí 1387 nitů, ale podle něj s dynamickým mapováním zobrazí až 3000. Maximální jas jde proto nastavit do 4000 nitů i zadat číslem.
- Testovací TV je TCL 55Q7C. Uživatel s dynamickým mapováním tónů přestává rozlišovat čtverce kolem 2700 nitů, výrobce uvádí 2600.
- Ikona: `design/icon/02-range.icon`.
- Sytost v aplikaci zůstává v rozsahu 0 až 3 %. Maticový profil s 20 % se uživateli líbil nejvíc, ale vypíná HDR v Safari. Výraznější sytost se proto nastavuje přímo na displeji.

## Otevřené otázky

1. Zachová BetterDisplay cizí klíče v override souboru při Apply?
2. Mají `DisplayMaxFullScreenWhite` a `DisplayMinUsableWhite` na macOS viditelný efekt?
