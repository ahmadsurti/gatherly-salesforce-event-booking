// Loads the Forum and Comfortaa fonts (static resource GatherlyFonts). Every screen calls loadFonts(this) from connectedCallback.
// Until the fonts arrive (or if they cannot load) the text shows in Georgia / system fonts, so nothing ever blocks.
import { loadStyle } from 'lightning/platformResourceLoader';
import FONTS from '@salesforce/resourceUrl/GatherlyFonts';

export const loadFonts = (cmp) => loadStyle(cmp, FONTS + '/fonts.css').catch(() => {});
