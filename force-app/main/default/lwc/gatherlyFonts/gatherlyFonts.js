// Loads the Forum and Comfortaa fonts (static resource GatherlyFonts). Every screen calls loadFonts(this) from connectedCallback.
// Until the fonts arrive (or if they cannot load) the text shows in Georgia / system fonts, so nothing ever blocks.
//
// How it connects
//   This is a plain helper module (no template, not exposed to App Builder). Importers: c-gatherly-site, c-gatherly-approval-inbox,
//   c-gatherly-organizer-dashboard and c-gatherly-event-seat-map, each calling loadFonts(this) once in connectedCallback.
//   The other components (filters, pass, mark, quip, vessel, seat map) are always shown inside one of those four, so they do not load fonts.
//   The static resource GatherlyFonts holds fonts.css and the two .woff2 files. The CSS file declares the font families 'Forum' and
//   'Comfortaa', which the theme (c/gatherlyTheme) and the logo (c/gatherlyMark) then use by name.
//   loadStyle ignores a file that is already loaded, so many components calling it is harmless. The .catch(() => {}) is deliberate:
//   a failed font download must never break a screen.
import { loadStyle } from 'lightning/platformResourceLoader';
import FONTS from '@salesforce/resourceUrl/GatherlyFonts';

export const loadFonts = (cmp) => loadStyle(cmp, FONTS + '/fonts.css').catch(() => {});
