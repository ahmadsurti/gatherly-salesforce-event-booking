// The Gatherly logo: the refined G (branding/G.svg) followed by "atherly" in Forum.
// It takes the colour of the surrounding text, and its size from the surrounding font-size.
//
// How it connects
//   No properties, events or Apex. The drawing is in gatherlyMark.html and the sizing in gatherlyMark.css. The "atherly" text uses the Forum
//   font, which is loaded by whichever screen contains the logo (via c/gatherlyFonts); without it the text falls back to Georgia.
//   Placed by: c-gatherly-site (the header of the public site) as <c-gatherly-mark>. It is not exposed to App Builder.
import { LightningElement } from 'lwc';

export default class GatherlyMark extends LightningElement {}
