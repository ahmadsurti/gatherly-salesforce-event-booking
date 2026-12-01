import { LightningElement, api } from 'lwc';

/**
 * The Gatherly G mark (branding/g_mark.svg). Takes its colour from the surrounding text colour.
 *   active    - loop the loader (branding/g_loader.svg): the G dims to a faint track and a pen redraws it.
 *   drawOnce  - the pen draws the G once when it appears, then it stays drawn.
 */
export default class GatherlyMark extends LightningElement {
    @api active = false;
    @api drawOnce = false;

    get svgClass() {
        if (this.drawOnce) return 'is-once';
        return this.active ? 'is-live' : '';
    }

    // LWC renames element ids (g-reveal becomes g-reveal-25) but not the url(#...) inside the mask attribute,
    // so the link to the mask is made here from the real id.
    renderedCallback() {
        const mask = this.template.querySelector('mask');
        const live = this.template.querySelector('.live');
        if (mask && live) {
            live.setAttribute('mask', 'url(#' + mask.id + ')');
        }
    }
}
