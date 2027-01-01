# Externity icon studies

Open the [contact sheet](contact-sheet.png) at 100% to compare native 176, 32, and 16 px renders on light and dark backgrounds. The numbered PNGs are 1024 × 1024 Display P3 previews. Use the matching `.icon` package as the editable source or Xcode asset, not the already-masked preview PNG. Each package includes its separate SVG layers under `Assets/`.

**Recommendation: [01 Focus](01-focus.png).** The white test patch is specific to display calibration, not just brightness or display settings. The teal optic gives it a distinctive silhouette, and the patch is still separable at 16 px in both Default and Dark. **02 Range** is the strongest alternative if the icon should emphasize dynamic range rather than the calibration workflow.

| Concept | Idea and vector treatment |
| --- | --- |
| [01 Focus](01-focus.png) | Two interlocking teal Bézier forms frame a white calibration patch on its own layer. |
| [02 Range](02-range.png) | Three overlapping coral-to-apricot crescents step from shadow to peak brightness. |
| [03 Continuum](03-continuum.png) | Two cobalt and lilac ribbon passes form a tilted infinity loop, a nod to the “eternity” in the name. |
| [04 Black Floor](04-black-floor.png) | An offset dark disk partly occludes a warm white disk: black level and peak white in one image. |
| [05 Response](05-response.png) | A continuous filled cyan tone-mapping ramp rises to a separate amber peak marker. |
| [06 Prism](06-prism.png) | Two pink and peach facets form a rounded triangular prism with a diagonal opening. |

## Process and Apple guidance

- Artwork started with [image generation](references/image-gen-concepts.png) using the configured GPT Image 2 model. A [second pass](references/image-gen-fluid.png) explored more curved, sculptural silhouettes, and a [separate prism study](references/image-gen-prism.png) gave that concept its own shape. The final icons were redrawn as vectors; no generated pixels or lighting effects were carried into the layers.
- [Apple HIG: App icons](https://developer.apple.com/design/human-interface-guidelines/app-icons) specifies a 1024 × 1024 square macOS layout, an opaque full-bleed background, centered foreground shapes, and system-applied corner masking. The foregrounds use crisp filled forms, with no text, monograms, hardware replicas, or third-party marks. For comparison, I checked the [current BetterDisplay icon](https://betterdisplay.pro/guide/licensing/early-backers/#from-betterdummy-to-betterdisplay); none uses its dual switches or device bezel.
- [Icon Composer](https://developer.apple.com/icon-composer/) and the [Xcode guide](https://developer.apple.com/documentation/xcode/creating-your-app-icon-using-icon-composer) recommend unmasked SVG layers and leaving highlights, refraction, shadows, and the background to Composer. The packages use two or three foreground groups, with the same geometry in every appearance. Default and Dark have different background gradients; macOS renders the Clear and Tinted appearances from the same layers. See also [Apple Design Resources](https://developer.apple.com/design/resources/#macos-apps) for the current design kit and grid.

## Checks run

- Exported all six packages with Xcode 27.3’s bundled `ictool` in macOS 27 mode: 66 renders across Default, Dark, Clear Light/Dark, and Tinted Light/Dark. Checked the requested dimensions, transparent corners, nonempty center, and that Default and Dark render differently. `sips` confirmed 1024 × 1024 and Display P3 for all six delivery PNGs.
- Rasterized each foreground SVG to check extent: artwork stays at least 144 px from each edge on the unmasked canvas. This is measured design clearance, not an Apple-prescribed margin. Visually checked the native mask for clipping and inspected each full-size delivery PNG for letters, numbers, monograms, and pseudo-text; none were present.
- Compared Default and Dark at 176, 32, and 16 px. At 16 px the Response dot is faint and Black Floor reads mostly as a crescent. All six silhouettes also survived the separate 176 px Clear and Tinted checks; the blue Dark Tint reduced separation most noticeably in Black Floor.
- Not tested in an installed app, against live wallpapers or arbitrary user tints, or on earlier macOS versions. The chosen package still needs a Dock/Finder check after integration.
