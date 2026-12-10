import { LightningElement, api } from 'lwc';
import VESSELS from '@salesforce/resourceUrl/GatherlyVessels';

/**
 * A hand-drawn vessel or bottle that fills as an event sells out.
 *
 * How it connects
 *   Placed by c-gatherly-site on the event page as <c-gatherly-vessel kind filled held color label>. Not exposed to App Builder; it calls no Apex and
 *   fires no events. The site works the numbers out from the event data it gets from GatherlySiteController (getEvent, then pulse every
 *   20 seconds): filled = seatsBooked / capacity, held = seatsHeld / capacity, kind = the event type's vessel ("vessel" or "bottle"),
 *   color = the type's liquid colour. When the numbers change the liquid moves up or down with a CSS transition.
 *   The drawings are in the static resource GatherlyVessels: <kind>.svg (the ink outline, shown on top) and <kind>-mask.svg (the inside
 *   shape that clips the liquid). Markup: gatherlyVessel.html. Style: gatherlyVessel.css.
 *
 *   filled = share of the public tickets that are paid for (0 to 1)
 *   held   = share held for guests who are paying right now (0 to 1), a paler layer on top that drains if they do not pay
 * Levels are by VOLUME, not height: `levels` is where the surface sits (in drawing units) for 0, 2, 4 ... 100 percent of the
 * inside volume, measured from the artwork, so a half full bottle looks half full even though its neck is narrow.
 * The drawing's own ink is a plain image on top; the liquid is clipped to the inside shape traced from that ink
 * (the levels and the *-mask.svg shapes were generated from branding/vessel.svg and branding/bottle.svg).
 */
// Measurements for each drawing. viewBox, w and h are the drawing size; `levels` has 51 surface heights (0 to 100 percent in steps of 2);
// `bottom` is the lowest point of the inside; `mouth` is where the steam starts. Generated from the artwork, so do not edit by hand.
const SHAPES = {"vessel":{"viewBox":"240 30 520 870","w":520,"h":870,"levels":[864.0,831.0,808.0,786.0,766.0,747.0,730.0,715.0,699.0,685.0,670.0,656.0,642.0,629.0,616.0,603.0,590.0,577.0,565.0,553.0,541.0,529.0,517.0,505.0,494.0,482.0,471.0,460.0,449.0,438.0,427.0,417.0,406.0,395.0,384.0,373.0,362.0,350.0,339.0,327.0,316.0,303.0,291.0,278.0,265.0,251.0,236.0,220.0,206.0,192.0,171.0],"bottom":863.0,"mouth":[500,100]},"bottle":{"viewBox":"70 40 262 830","w":262,"h":830,"levels":[842.5,827.0,814.0,801.0,791.0,781.0,771.5,761.5,752.0,742.5,732.5,722.5,713.0,702.5,692.0,682.0,671.5,661.5,651.5,641.5,631.0,621.0,611.0,601.0,591.0,581.0,571.5,561.5,551.0,541.0,531.0,521.0,511.0,500.5,488.5,476.5,464.5,452.0,439.5,426.5,412.5,397.5,381.5,364.5,346.0,324.5,300.5,269.5,234.0,196.0,156.0],"bottom":842.0,"mouth":[200,90]}};


export default class GatherlyVessel extends LightningElement {
    @api kind = 'vessel'; // 'vessel' or 'bottle'; anything else falls back to 'vessel'
    @api filled = 0;
    @api held = 0;
    @api color = '#0f3b27'; // liquid colour, passed to the CSS as --liquid
    @api label = ''; // spoken text for screen readers, e.g. "12 of 40 spots taken"; if empty a percentage is read out
    mounted = false; // false for the first frame so the vessel draws empty and then fills

    connectedCallback() {
        // draw empty first, then let the level rise on the next frame
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        requestAnimationFrame(() => {
            this.mounted = true;
        });
    }

    // The measurements for the chosen drawing.
    get shape() {
        return SHAPES[this.kind] || SHAPES.vessel;
    }
    get viewBox() {
        return this.shape.viewBox;
    }
    get inkUrl() {
        return `${VESSELS}/${SHAPES[this.kind] ? this.kind : 'vessel'}.svg`;
    }
    get frameStyle() {
        return `aspect-ratio:${this.shape.w}/${this.shape.h};--liquid:${this.color}`;
    }
    // the liquid is plain HTML masked by the inside shape (a static resource; SVG ids cannot be used inside LWC templates)
    get liquidStyle() {
        const url = `url(${VESSELS}/${SHAPES[this.kind] ? this.kind : 'vessel'}-mask.svg)`;
        return `-webkit-mask-image:${url};mask-image:${url}`;
    }
    // Where the liquid surface sits (drawing units from the top) for a fill share p between 0 and 1, by blending between the nearest two
    // measured levels.
    levelY(p) {
        const levels = this.shape.levels;
        const at = Math.max(0, Math.min(1, p)) * (levels.length - 1);
        const i = Math.floor(at);
        const next = levels[Math.min(i + 1, levels.length - 1)];
        return levels[i] + (next - levels[i]) * (at - i);
    }
    // Moves a liquid layer down by the right percentage of its height so its top edge sits at the level for p. Before mounting it is parked
    // below the bottom, which makes the first fill animate upwards.
    layerStyle(p) {
        const [, top, , h] = this.shape.viewBox.split(' ').map(Number);
        const y = this.mounted ? this.levelY(p) : this.shape.bottom + 30;
        return `transform:translateY(${(((y - top) / h) * 100).toFixed(2)}%)`;
    }
    // The solid layer: tickets already paid for.
    get bookedStyle() {
        return this.layerStyle(this.filled);
    }
    // The paler layer on top: seats held for people paying right now (it drops again if they do not pay).
    get heldStyle() {
        return this.layerStyle(Math.min(1, this.filled + this.held));
    }
    // Steam rises from the mouth when the vessel is at least 85% full (booked plus held) but not yet full.
    get steamClass() {
        return this.filled + this.held >= 0.85 && this.filled < 1 ? 'steam steam--on' : 'steam';
    }
    get steamStyle() {
        const [x, y] = this.shape.mouth;
        return `transform:translate(${x}px,${y}px)`;
    }
    get ariaLabel() {
        return this.label || `${Math.round(this.filled * 100)} percent full`;
    }
}
