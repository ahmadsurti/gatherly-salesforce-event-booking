import { LightningElement, api } from 'lwc';
import VESSELS from '@salesforce/resourceUrl/GatherlyVessels';

/**
 * A hand-drawn vessel or bottle that fills as an event sells out.
 *   filled = share of the public tickets that are paid for (0 to 1)
 *   held   = share held for guests who are paying right now (0 to 1), a paler layer on top that drains if they do not pay
 * Levels are by VOLUME, not height: `levels` is where the surface sits (in drawing units) for 0, 2, 4 ... 100 percent of the
 * inside volume, measured from the artwork, so a half full bottle looks half full even though its neck is narrow.
 * The drawing's own ink is a plain image on top; the liquid is clipped to the inside shape traced from that ink
 * (the levels and the *-mask.svg shapes were generated from branding/vessel.svg and branding/bottle.svg).
 */
const SHAPES = {"vessel":{"viewBox":"240 30 520 870","w":520,"h":870,"levels":[864.0,831.0,808.0,786.0,766.0,747.0,730.0,715.0,699.0,685.0,670.0,656.0,642.0,629.0,616.0,603.0,590.0,577.0,565.0,553.0,541.0,529.0,517.0,505.0,494.0,482.0,471.0,460.0,449.0,438.0,427.0,417.0,406.0,395.0,384.0,373.0,362.0,350.0,339.0,327.0,316.0,303.0,291.0,278.0,265.0,251.0,236.0,220.0,206.0,192.0,171.0],"bottom":863.0,"mouth":[500,100]},"bottle":{"viewBox":"70 40 262 830","w":262,"h":830,"levels":[842.5,827.0,814.0,801.0,791.0,781.0,771.5,761.5,752.0,742.5,732.5,722.5,713.0,702.5,692.0,682.0,671.5,661.5,651.5,641.5,631.0,621.0,611.0,601.0,591.0,581.0,571.5,561.5,551.0,541.0,531.0,521.0,511.0,500.5,488.5,476.5,464.5,452.0,439.5,426.5,412.5,397.5,381.5,364.5,346.0,324.5,300.5,269.5,234.0,196.0,156.0],"bottom":842.0,"mouth":[200,90]}};


export default class GatherlyVessel extends LightningElement {
    @api kind = 'vessel';
    @api filled = 0;
    @api held = 0;
    @api color = '#0f3b27';
    @api label = '';
    mounted = false;

    connectedCallback() {
        // draw empty first, then let the level rise on the next frame
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        requestAnimationFrame(() => {
            this.mounted = true;
        });
    }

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
    levelY(p) {
        const levels = this.shape.levels;
        const at = Math.max(0, Math.min(1, p)) * (levels.length - 1);
        const i = Math.floor(at);
        const next = levels[Math.min(i + 1, levels.length - 1)];
        return levels[i] + (next - levels[i]) * (at - i);
    }
    layerStyle(p) {
        const [, top, , h] = this.shape.viewBox.split(' ').map(Number);
        const y = this.mounted ? this.levelY(p) : this.shape.bottom + 30;
        return `transform:translateY(${(((y - top) / h) * 100).toFixed(2)}%)`;
    }
    get bookedStyle() {
        return this.layerStyle(this.filled);
    }
    get heldStyle() {
        return this.layerStyle(Math.min(1, this.filled + this.held));
    }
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
