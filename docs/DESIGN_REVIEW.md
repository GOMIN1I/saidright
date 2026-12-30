# Design review of 2.0

29 December 2026. One reviewer did all of it in one pass, on pictures of the running app and the page in a browser. No outside person has used 2.0 yet. The review began on a flat two-colour draft that was dropped; the rows below are the findings that also apply to the present look, plus what was checked again after the change.

## What each check found

| Check | Found | Now |
|---|---|---|
| Difficult data in the app: long mode names, long language names, long and very short dictations, Arabic and Thai, German and Russian | A long mode name pushed the main window out of its frame | Shortened in the title; the full name stays in the menu and for VoiceOver |
| | Grey text on the tinted windows was about 3.9:1 | Own greys, at least 4.5:1 |
| | Small label on the dark tip card was too dim | Fixed |
| | The Glass style turned grey and hard to read, because macOS draws no tint in a panel that is never active | The window's tone lies over the glass; colours get darker on light glass (tested, at least 4:1 for every palette) |
| | A Russian interface showed American dates, a German one showed Russian file sizes | Dates, numbers and sizes follow the interface language |
| | Installed models were still described as "download once" | They show the space they take |
| | The language menu in Modes had two arrows | One |
| Accessibility, app | A mode could be picked with the mouse only | A real button, with its selected state |
| Accessibility, page (WCAG 2.1 AA) | Text enlarged to 200 % ran out of the header | Wraps |
| | Keyboard order, focus ring, labels, headings, 320 px, 200 % zoom | No problem found |
| Present look, app | The mode's name was dark blue on dark silk | Lighter blue, readable on every fold |
| Present look, page | The bar at the top turned grey over the light sections | Almost opaque indigo |
| | Two grey labels on paper were about 3.3:1 | At least 4.5:1 |
| Copy | Four English sentences joined with dashes | Rewritten |

## Not checked

- VoiceOver by ear, and Increase Contrast and Reduce Transparency switched on in macOS.
- macOS 14 and 15. Glass falls back to the system material there.
- The menu bar icon next to other icons, and the app icon at 16 and 32 px in Finder.
