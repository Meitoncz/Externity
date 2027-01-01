# Research and measurements

As of January 1, 2027. Research by Claude Opus 5.6 (system and APIs) and Claude Fable 5.2 (web).

Labels: **[M]** measured or read on the test Mac, **[S]** stated by a source, **[I]** our inference.

## Summary

- HDR peak brightness on macOS comes from the luminance the display reports to the system, not from the ICC profile.
- The system key `DisplayMaxLuminance` overrides it. On the test TV this works without a restart and can be undone.
- Saturation can be raised with an ICC profile, but only slightly. A stronger profile makes macOS stop offering HDR video.

## Test setup

Mac with M6, macOS 27.2, a TCL 55Q7C TV that reports itself as "Beyond TV" (vendor `51ec`, product `9653`), HDR on.

- **[M]** IORegistry `DisplayLuminance.Max` = 90925529 / 65536 = 1387.4 nits. Potential headroom in `NSScreen` = 13.874, the same number divided by 100.
- **[M]** The assigned profile was the system Display P3.
- **[M]** Apple ships overrides in `/System/Library/Displays/Contents/Resources/Overrides`: `DisplayMaxLuminance` for 1 model, `DisplayMaxFullScreenWhite` for 8, `DisplayMinUsableWhite` for 2. None concern this TV.

## ICC profiles in HDR mode

- **[S]** Greg Benz: a custom profile in HDR causes clipping to SDR. [source](https://gregbenzphotography.com/hdr-setup-and-troubleshooting/)
- **[S]** EIZO Japan: the cause is the gamma description in the profile. Only the DCI-P3 gamut is supported. [source](https://www.eizo.co.jp/support/db/faq/1988)
- **[S]** bd-hdr-unclamp (one display, macOS 27.2, measured with a probe): the profile's tone curve is ignored in HDR. Changing brightness above 1.0, gamma or temperature through the gamma table clips HDR, saturation doesn't. [source](https://github.com/adurham/bd-hdr-unclamp)
- **[S]** LG (2021): macOS takes HDR peak luminance from EDID; ICC doesn't carry the data needed. [source](https://gscs-b2c.lge.com/open/downloadFile?fileId=czzo0jplflCc7Dyvefklg)
- **[S]** macOS remembers separate profiles for SDR and HDR (Benz). Light Illusion says the opposite. [source](https://lightillusion.com/mac_colour_management.html)
- **[I]** Ordinary calibration profiles carry a non-identity `vcgt`, which would explain the clipping. Our profile must not contain one.

## The model: Windows HDR Calibration

- **[S]** Steps: minimum luminance, maximum luminance, maximum full-frame luminance, saturation, before/after comparison, name. You drag a slider until the pattern disappears. [source](https://support.microsoft.com/en-us/windows/calibrate-your-hdr-display-using-the-windows-hdr-calibration-app-f30f4809-3369-43e4-9b02-9eabebd23f19)
- **[S]** HGIG: peak and minimum on 10 % of the screen, full frame on 100 %. The pattern is a checkerboard. [source](https://www.hgig.org/doc/ForBetterHDRGaming.pdf)
- **[S]** The result is an ICC profile with `lumi` and `MHC2` tags. We found no macOS equivalent of `MHC2`. [source](https://learn.microsoft.com/en-us/windows/win32/wcs/display-calibration-mhc)
- **[S]** The display's dynamic tone mapping has to be off or set to HGiG, otherwise the pattern disappears late or never. [source](https://github.com/chris151089/Windows-10-HDR-Calibration-Tool)
- We found no published exact sizes or values of Microsoft's patterns.

## Existing macOS tools

| Tool | Has | Lacks |
|---|---|---|
| BetterDisplay (closed source) | writing luminance | test patterns |
| PatternSpace (closed source) | HDR patterns | writing luminance to the system |
| macos-display-gamma-calibrator (MIT) | calibration by eye, saving ICC | HDR |
| Crisp (MIT) | HDR switch, writing override files | calibration |

**[I]** We found no tool that combines calibration by eye with writing the result to the system.

## Living with BetterDisplay

- **[S]** It writes the same keys to the same folder. An override applies to every display with the same vendor and product ID and needs activation or a restart. [source](https://betterdisplay.pro/guide/interface-reference/settings/displays/display/system-configuration/)
- **[S]** When any display uses a custom ICC profile, BetterDisplay by default turns off color-table adjustments on all displays. [source](https://betterdisplay.pro/guide/interface-reference/app-menu/device-menu/color-profile/)
- **[S]** Profile protection (Pro) puts its saved profile back. [source](https://betterdisplay.pro/guide/integration/cli-reference/)
- **[S]** The 5.4.2 CLI reference has no parameter for writing luminance.

Rules for Externity:

1. Change only our own key in the override file and remember the original value.
2. Leave the gamma table alone.
3. Don't run in the background or enforce settings.
4. Warn about active picture adjustments before calibrating.
5. Be able to undo everything.

## Design

1. Prepare the display. It stays in the mode it is normally used in, including dynamic tone mapping.
2. Peak brightness on 10 % of the screen, with the original profile.
3. Ordinary content brightness (SDR white in HDR). This is the normal system brightness and changes live.
4. Saturation, only within the range that keeps HDR working.
5. Before/after comparison, name, save, activate.

Full-frame and minimum luminance were dropped: they weren't written to the system and only confused people.

Saturation comes from moving the primaries (`rXYZ`, `gXYZ`, `bXYZ`) of a Display P3 copy toward white, keeping its tone curves and adding no `vcgt`.

Patterns are drawn with `CAMetalLayer`, `rgba16Float`, an extended linear color space and no `edrMetadata`. The system clips values to the current `maximumExtendedDynamicRangeColorComponentValue` ([Apple](https://developer.apple.com/documentation/metal/performing-your-own-tone-mapping)), so nothing above the reported maximum can be measured without raising the override temporarily.

## Tests

1. **[M] Peak brightness:** an override with `DisplayMaxLuminance = 1000` changed the potential headroom from 13.874 to 10.0. Deleting the file brought back 13.874. IORegistry keeps reporting the EDID value, so the effect has to be read from `NSScreen`.
2. **[M] Saturation:** a Display P3 copy with primaries moved 20 % toward white (same sum of primaries, same tone curves, no `vcgt`) looked visibly more saturated. The current headroom stayed the same with the original profile, an exact copy and the saturated version, so the system didn't turn EDR off. The panel's real luminance wasn't measured with a probe.
3. **[M] Activation:** `IOAVServiceSetVirtualEDIDMode(service, 0, nil)` on the `DCPAVServiceProxy` service reloads the display, and macOS picks up the changed override. The API is undocumented. Mode 0 also clears a virtual EDID, including one set in BetterDisplay.
4. **[M] Converting to nits:** when content asks for the maximum, the current headroom is 8.532. At 1387.4 nits that puts SDR white at about 163 nits (**[I]** assuming only peak brightness limits the headroom).
5. **[M] A saturated profile turns off HDR video:** with primaries moved by 5 % or more, WebKit reported both `dynamic-range: high` and `color-gamut: p3` as false, and HDR on YouTube stopped working in Safari. Up to 1 %, and with the original profile, both are true. The limit of `CGColorSpace.isWideGamutRGB` works out to 93.5 % of the P3 area, a shift of about 3.2 %. Removing or changing `chad` didn't help, and a `cicp` tag cancelled the saturation. The app's range is therefore 0 to 3 %. A peak brightness of 2600 nits doesn't affect HDR detection.
6. **[M] Saturation through a color table, rejected:** a profile with the original P3 primaries and the boost in `mAB`/`mBA` tables gives the same SDR values as the matrix profile (20 %: red 0.800/0.302/0.302 → 0.851/0.188/0.188, gray unchanged), and WebKit keeps reporting `dynamic-range: high`. In a numbered test where the viewer didn't know which profile was which, white turned yellow with both table profiles, even at zero saturation. It didn't with Display P3 or the matrix profile. The cause is unknown. An HDR screenshot (`screencapture -H`) doesn't show it, because it came out identical for all profiles.

The current headroom only updates in a process with a running `NSApplication` event loop.

## Decisions

- The reported maximum isn't a limit: the test TV reports 1387 nits, while its manufacturer states 2600. Peak brightness can therefore go up to 4000 nits and can be typed in.
- Saturation stays within 0 to 3 %. The 20 % matrix profile looked best in the test, but it turns off HDR in Safari. Stronger saturation belongs in the display's own settings.

## Open questions

1. Does BetterDisplay keep keys it doesn't know when it applies its override file?
2. Do `DisplayMaxFullScreenWhite` and `DisplayMinUsableWhite` have a visible effect on macOS?
