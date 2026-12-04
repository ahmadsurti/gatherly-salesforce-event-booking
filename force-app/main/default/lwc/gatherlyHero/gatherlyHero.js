import { LightningElement, api } from 'lwc';

/**
 * The Gatherly hero card (branding/index.html), used as supplied. The markup is built as-is so its SVG filter ids
 * stay untouched; the number is the live count of upcoming events.
 */
const SVG_NS = 'http://www.w3.org/2000/svg';

// The card's markup from branding/index.html as a tree (t = tag, s = svg, a = attributes, c = children).
// It is built with createElement because Salesforce's security layer strips SVG filters from innerHTML.
const TREE = [{"t":"svg","s":1,"a":{"width":"0","height":"0","style":"position:absolute","aria-hidden":"true","focusable":"false"},"c":[{"t":"path","s":1,"a":{"id":"gLogoPath","d":"M 121.16,9.33 119.03,9.91 116.79,10.07 114.41,9.98 112.07,9.96 110.06,10.73 107.82,10.98 105.67,11.41 103.62,12.09 101.62,12.89 99.35,13.05 97.45,14.09 95.44,14.85 93.40,15.57 91.45,16.48 89.42,17.21 87.40,17.96 85.51,19.05 83.55,19.93 81.63,20.93 79.81,22.17 77.93,23.25 76.04,24.33 74.19,25.50 72.38,26.76 70.56,27.99 68.69,29.12 66.91,30.45 65.17,31.88 63.39,33.22 61.65,34.64 59.96,36.18 58.23,37.64 56.45,38.98 54.70,40.38 53.02,41.95 51.37,43.61 49.71,45.27 48.08,46.92 46.60,48.64 45.27,50.42 43.86,52.17 42.28,53.85 40.68,55.52 39.29,57.28 38.06,59.10 36.78,60.90 35.36,62.64 34.00,64.41 32.84,66.27 31.59,68.08 30.40,69.92 29.15,71.73 27.94,73.56 27.03,75.52 25.75,77.32 24.62,79.19 23.68,81.13 22.73,83.07 21.74,84.99 20.81,86.94 19.77,88.84 19.03,90.86 18.36,92.92 17.30,94.81 16.82,96.95 15.77,98.84 15.02,100.86 14.77,103.09 13.94,105.08 13.25,107.13 12.63,109.21 11.92,111.24 11.98,113.60 10.99,115.52 11.04,117.87 10.28,119.90 9.93,122.08 10.13,124.48 9.73,126.67 9.11,128.77 8.94,130.99 9.02,133.32 9.06,135.70 8.89,138.08 9.10,140.29 9.89,142.32 9.99,144.62 9.96,146.95 10.80,148.94 11.00,151.18 11.86,153.16 12.04,155.42 12.96,157.37 13.79,159.36 14.49,161.40 15.35,163.38 16.50,165.23 17.73,167.05 18.88,168.93 20.12,170.74 21.54,172.45 23.10,174.14 24.75,175.85 26.46,177.46 28.20,178.83 30.10,179.85 32.00,180.93 33.81,182.18 35.72,183.19 37.76,183.90 39.78,184.64 41.87,185.26 43.93,185.83 46.05,186.51 48.20,186.95 50.45,187.02 52.76,186.94 55.11,186.94 57.48,187.01 59.84,187.08 62.18,187.11 64.48,187.03 66.71,186.79 68.86,186.33 71.10,186.13 73.18,185.52 75.33,185.07 77.44,184.53 79.49,183.85 81.54,183.18 83.56,182.41 85.66,181.86 87.62,180.97 89.52,179.92 91.53,179.14 93.59,178.49 95.51,177.47 97.46,176.55 99.35,175.51 101.12,174.14 103.09,173.27 104.92,172.04 106.75,170.84 108.58,169.63 110.39,168.37 112.17,167.03 113.92,165.63 115.71,164.32 117.53,163.07 119.28,161.68 120.94,160.06 122.58,158.39 124.39,157.06 125.93,155.73 127.17,154.10 129.10,152.93 130.79,151.38 132.21,149.57 133.53,147.75 134.92,146.03 136.55,144.39 138.33,142.76 139.75,141.03 140.75,139.12 142.62,137.50 143.86,138.08 144.04,140.51 144.00,142.97 143.99,145.19 144.00,147.49 144.02,149.86 144.00,152.23 143.96,154.54 144.06,156.83 144.54,158.99 145.34,160.97 146.25,162.92 147.44,164.81 148.75,166.45 150.49,167.70 152.35,168.86 154.22,169.99 156.23,170.75 158.42,171.05 160.78,171.07 163.16,170.98 165.43,170.94 167.77,171.03 170.23,171.08 170.98,169.53 171.01,167.23 171.02,164.90 171.01,162.56 171.00,160.22 171.00,157.88 170.99,155.54 170.99,153.21 170.99,150.88 171.00,148.55 171.00,146.22 171.00,143.89 171.00,141.56 171.00,139.23 171.00,136.90 171.00,134.56 171.00,132.23 171.00,129.90 171.00,127.56 171.00,125.23 171.00,122.90 171.00,120.56 171.00,118.23 171.00,115.90 171.00,113.57 171.00,111.24 171.00,108.91 171.00,106.58 171.00,104.24 171.00,101.91 171.00,99.58 171.00,97.24 171.01,94.91 171.00,92.57 171.00,90.24 170.99,87.92 170.98,85.60 171.00,83.25 171.07,80.84 169.66,79.93 167.23,80.02 164.92,80.00 162.59,79.99 160.26,80.00 157.92,80.00 155.59,80.00 153.26,80.00 150.92,80.00 148.59,80.00 146.26,80.00 143.93,80.00 141.60,80.00 139.27,80.00 136.93,80.00 134.60,80.00 132.27,80.00 129.94,80.00 127.60,80.00 125.27,80.00 122.94,80.00 120.61,80.00 118.27,80.00 115.94,80.00 113.61,80.00 111.27,80.00 108.94,80.00 106.61,80.00 104.28,80.00 101.95,80.00 99.61,80.00 97.28,80.00 94.95,80.00 92.62,80.00 90.29,80.00 87.96,80.01 85.63,80.01 83.30,80.01 80.96,80.01 78.62,79.99 76.25,79.94 73.98,80.04 72.86,81.25 73.00,83.64 73.07,86.11 72.95,88.43 73.00,90.64 73.52,92.80 74.32,94.86 75.09,96.82 76.10,98.73 77.48,100.54 79.12,102.18 80.89,103.61 82.73,104.77 84.72,105.58 86.88,106.01 89.19,106.07 91.55,105.97 93.89,105.97 96.21,106.01 98.54,106.04 100.87,105.99 103.22,105.95 105.55,106.01 107.64,106.53 108.02,108.81 106.41,110.48 105.18,112.28 103.85,114.08 102.43,115.81 101.24,117.66 99.69,119.35 98.09,121.01 96.72,122.78 95.41,124.58 93.88,126.27 92.16,127.88 90.43,129.49 88.79,131.16 87.18,132.84 85.57,134.50 83.89,136.11 82.14,137.58 80.35,138.86 78.61,140.27 76.88,141.75 75.08,143.05 73.22,144.17 71.38,145.35 69.58,146.65 67.75,147.86 65.83,148.84 63.89,149.80 61.96,150.77 59.86,151.32 57.82,152.04 55.84,152.89 53.52,152.93 51.47,153.56 49.31,154.09 47.05,153.78 45.07,152.99 42.81,152.75 40.92,151.77 39.02,150.65 37.19,149.35 35.69,147.65 34.55,145.69 33.69,143.75 32.58,141.90 31.99,139.79 31.95,137.49 31.02,135.49 31.05,133.25 31.00,130.86 30.90,128.50 31.22,126.31 32.00,124.29 31.92,121.93 32.82,119.97 32.95,117.69 33.45,115.57 34.15,113.52 34.82,111.47 35.57,109.45 36.16,107.36 36.93,105.35 37.55,103.27 38.59,101.37 39.21,99.29 40.04,97.31 41.06,95.39 42.04,93.47 42.99,91.53 43.92,89.58 44.93,87.67 46.09,85.82 47.32,83.99 48.21,82.03 49.53,80.24 50.73,78.41 51.93,76.57 53.17,74.75 54.42,72.94 55.70,71.14 57.08,69.38 58.53,67.65 59.69,65.79 61.03,64.01 62.73,62.40 64.20,60.66 65.38,58.79 66.91,57.16 68.54,55.51 70.17,53.80 71.80,52.09 73.46,50.44 75.16,48.91 76.90,47.51 78.65,46.11 80.37,44.61 82.13,43.22 83.96,42.03 85.66,40.50 87.52,39.35 89.32,38.08 91.27,37.15 93.10,35.94 94.94,34.73 96.88,33.80 98.88,32.99 100.96,32.39 102.99,31.68 105.04,30.95 107.08,30.26 109.26,30.00 111.64,29.92 113.99,30.00 116.14,30.34 118.22,31.00 120.12,32.03 121.94,33.27 123.72,34.66 125.04,36.43 126.18,38.35 127.37,40.14 128.14,42.18 128.77,44.25 129.00,46.45 129.05,48.78 129.01,51.17 128.98,53.51 128.99,55.74 128.99,58.12 129.07,60.61 130.10,61.61 132.33,60.93 134.64,60.99 136.97,61.03 139.30,61.01 141.64,61.00 143.97,60.99 146.31,60.99 148.64,60.99 150.97,60.99 153.30,61.01 155.63,61.03 157.96,61.02 160.30,60.98 162.65,60.91 164.88,61.27 166.82,61.87 168.60,61.51 170.50,61.67 171.01,59.38 170.01,57.43 169.96,55.14 170.12,52.73 169.79,50.54 169.18,48.46 168.93,46.23 168.49,44.08 167.61,42.11 167.07,40.00 166.24,38.01 165.34,36.05 164.65,34.01 163.47,32.17 162.34,30.30 161.37,28.37 160.06,26.59 158.71,24.80 157.20,23.07 155.54,21.45 153.78,19.96 151.97,18.61 150.16,17.39 148.34,16.23 146.49,15.05 144.59,13.96 142.60,13.16 140.51,12.57 138.51,11.76 136.43,11.16 134.26,10.77 132.22,10.06 129.94,9.92 127.55,10.09 125.31,9.87 123.30,8.91 Z"}},{"t":"mask","s":1,"a":{"id":"gReveal","maskUnits":"userSpaceOnUse","x":"5","y":"5","width":"170","height":"186"},"c":[{"t":"path","s":1,"a":{"class":"pen stem","pathLength":"100","stroke-width":"50","d":"M150.0,63.0C149.8,60.4 150.2,52.4 149.0,47.4C147.7,42.3 145.5,37.0 142.3,33.0C139.0,28.9 134.2,25.1 129.7,23.0C125.1,20.8 119.9,20.1 114.9,20.1C109.9,20.2 104.6,21.6 99.6,23.2C94.6,24.9 89.6,27.5 84.9,30.2C80.2,32.8 75.8,35.8 71.7,39.0C67.5,42.2 63.6,45.7 59.9,49.4C56.3,53.1 52.9,57.0 49.7,61.1C46.4,65.2 43.5,69.5 40.7,74.0C37.9,78.5 35.3,83.2 32.9,87.9C30.5,92.7 28.2,97.7 26.3,102.7C24.4,107.8 22.5,113.0 21.4,118.1C20.3,123.2 19.5,128.5 19.8,133.6C20.1,138.6 21.1,143.9 23.1,148.6C25.1,153.3 28.2,158.1 31.8,161.7C35.4,165.2 39.9,168.3 44.7,169.7C49.4,171.1 55.1,170.9 60.3,170.0C65.6,169.2 71.3,166.9 76.2,164.7C81.1,162.6 85.6,160.2 89.9,157.3C94.2,154.5 98.0,151.1 101.8,147.6C105.6,144.1 109.2,140.0 112.9,136.2C116.6,132.5 119.6,129.3 124.1,125.1C128.6,120.9 134.0,116.7 140.0,111.0C146.0,105.3 156.7,94.3 160.0,91.0L171,80"}},{"t":"path","s":1,"a":{"class":"pen wing","pathLength":"100","stroke-width":"31","d":"M174,93H69"}},{"t":"path","s":1,"a":{"class":"pen wing","pathLength":"100","stroke-width":"31","d":"M157.5,77V175"}}]},{"t":"filter","s":1,"a":{"id":"innerGlow","x":"-30%","y":"-80%","width":"160%","height":"260%","color-interpolation-filters":"sRGB"},"c":[{"t":"feComponentTransfer","s":1,"a":{"in":"SourceAlpha","result":"inv"},"c":[{"t":"feFuncA","s":1,"a":{"type":"table","tableValues":"1 0"}}]},{"t":"feGaussianBlur","s":1,"a":{"id":"gWide","in":"inv","stdDeviation":"8","result":"blurWide"}},{"t":"feGaussianBlur","s":1,"a":{"id":"gTight","in":"inv","stdDeviation":"2","result":"blurTight"}},{"t":"feFlood","s":1,"a":{"flood-color":"#bff23a","flood-opacity":".95","result":"c1"}},{"t":"feComposite","s":1,"a":{"in":"c1","in2":"blurWide","operator":"in","result":"glowWide"}},{"t":"feFlood","s":1,"a":{"flood-color":"#eaffa0","flood-opacity":"1","result":"c2"}},{"t":"feComposite","s":1,"a":{"in":"c2","in2":"blurTight","operator":"in","result":"glowTight"}},{"t":"feMerge","s":1,"a":{"result":"glow"},"c":[{"t":"feMergeNode","s":1,"a":{"in":"glowWide"}},{"t":"feMergeNode","s":1,"a":{"in":"glowTight"}}]},{"t":"feComposite","s":1,"a":{"in":"glow","in2":"SourceAlpha","operator":"in"}}]},{"t":"filter","s":1,"a":{"id":"flute","x":"-4%","y":"-6%","width":"108%","height":"112%","color-interpolation-filters":"sRGB"},"c":[{"t":"feImage","s":1,"a":{"id":"fluteMap","preserveAspectRatio":"none","result":"map"}},{"t":"feDisplacementMap","s":1,"a":{"id":"fluteX","in":"SourceGraphic","in2":"map","scale":"-24","xChannelSelector":"R","yChannelSelector":"B","result":"lens"}},{"t":"feDisplacementMap","s":1,"a":{"id":"fluteY","in":"lens","in2":"map","scale":"40","xChannelSelector":"B","yChannelSelector":"G","result":"wavy"}},{"t":"feGaussianBlur","s":1,"a":{"in":"wavy","stdDeviation":".7"}}]}]},{"t":"div","a":{"class":"wrap"},"c":[{"t":"div","a":{"class":"card plain","id":"card","aria-label":"14 upcoming events"},"c":[{"t":"div","a":{"class":"scene","aria-hidden":"true"},"c":[{"t":"div","a":{"class":"bg"},"c":[{"t":"i","a":{"class":"blob b1"}},{"t":"i","a":{"class":"blob b2"}},{"t":"i","a":{"class":"blob b3"}},{"t":"i","a":{"class":"blob b4"}},{"t":"i","a":{"class":"blob b5"}},{"t":"i","a":{"class":"blob b6"}},{"t":"i","a":{"class":"blob b7"}},{"t":"i","a":{"class":"blob b8"}},{"t":"i","a":{"class":"blob b9"}}]},{"t":"div","a":{"class":"num"},"c":[{"t":"div","a":{"class":"layer l-far"}},{"t":"div","a":{"class":"layer l-near"}},{"t":"div","a":{"class":"layer l-fill"}},{"t":"div","a":{"class":"layer l-inner"}}]}]},{"t":"div","a":{"class":"ribs","aria-hidden":"true"}},{"t":"div","a":{"class":"frost","aria-hidden":"true"}},{"t":"div","a":{"class":"vignette","aria-hidden":"true"}},{"t":"div","a":{"class":"grain","aria-hidden":"true"}},{"t":"div","a":{"class":"pill p1"},"c":[{"t":"i","a":{"class":"dot","title":"Drag me"}},{"t":"span","a":{"class":"txt"},"c":["Upcoming events"]}]},{"t":"div","a":{"class":"pill p2"},"c":[{"t":"i","a":{"class":"dot","title":"Drag me"}},{"t":"span","a":{"class":"txt"},"c":["Talks"]}]},{"t":"div","a":{"class":"pill p3"},"c":[{"t":"i","a":{"class":"dot","title":"Drag me"}},{"t":"span","a":{"class":"txt"},"c":["Long-table dinners"]}]},{"t":"div","a":{"class":"pill p4"},"c":[{"t":"i","a":{"class":"dot","title":"Drag me"}},{"t":"span","a":{"class":"txt"},"c":["Hands-on workshops"]}]},{"t":"div","a":{"class":"pill p5"},"c":[{"t":"i","a":{"class":"dot","title":"Drag me"}},{"t":"span","a":{"class":"txt"},"c":["Pick your exact seat"]}]},{"t":"div","a":{"class":"pill p6"},"c":[{"t":"i","a":{"class":"dot","title":"Drag me"}},{"t":"span","a":{"class":"txt"},"c":["Plan · Register · Gather"]}]},{"t":"div","a":{"class":"headline"},"c":[{"t":"span","a":{"class":"ln"},"c":[{"t":"button","a":{"type":"button","class":"gmark","id":"gMark","aria-pressed":"false","aria-label":"Gatherly logo: toggle the glass effect (currently off)"},"c":[{"t":"svg","s":1,"a":{"viewBox":"8.9 8.9 162.2 178.3","aria-hidden":"true","focusable":"false"},"c":[{"t":"use","s":1,"a":{"class":"g-track","href":"#gLogoPath"}},{"t":"use","s":1,"a":{"class":"g-live","href":"#gLogoPath"}}]}]},{"t":"span","a":{"aria-hidden":"true"},"c":["atherly"]}," turns"]},{"t":"span","a":{"class":"ln"},"c":["strangers into"]},{"t":"span","a":{"class":"ln"},"c":["tablemates."]}]}]}]}];

function buildTree(parent, nodes) {
    nodes.forEach((n) => {
        if (typeof n === 'string') {
            parent.appendChild(document.createTextNode(n));
            return;
        }
        const el = n.s ? document.createElementNS(SVG_NS, n.t) : document.createElement(n.t);
        Object.keys(n.a || {}).forEach((k) => el.setAttribute(k, n.a[k]));
        if (n.c) buildTree(el, n.c);
        parent.appendChild(el);
    });
}

export default class GatherlyHero extends LightningElement {
    _count;
    api;
    rendered = false;
    observers = [];

    @api
    get count() {
        return this._count;
    }
    set count(value) {
        this._count = value;
        if (this.api && value !== undefined && value !== null) {
            this.api.layout(String(value));
        }
    }

    renderedCallback() {
        if (this.rendered) return;
        this.rendered = true;
        const root = this.template.querySelector('.root');
        buildTree(root, TREE);
        this.api = this.start(root);
        if (this._count !== undefined && this._count !== null) {
            this.api.layout(String(this._count));
        }
    }

    disconnectedCallback() {
        this.observers.forEach((o) => o.disconnect());
        this.observers = [];
    }

    start(root) {
        const observe = (fn) => {
            const o = new ResizeObserver(fn);
            this.observers.push(o);
            return o;
        };
        // ---- below: the card's own script, unchanged apart from where it finds its elements ----
        
          /* ───── Change these ───── */
            const FLUTED = true;           // false = no glass refraction (ribs stay)
          const GLASS  = 0.4;            // how much each rib magnifies / smears   (0 – 0.8)
          const WAVE   = 0.026;           // how far the vertical liquid ripple travels (fraction of card height, 0 – 0.12)
          const SEAM   = 0.2;            // softness of the seam between ribs      (0.04 sharp – 0.25 very soft)
        
          const card   = root.querySelector("#card");
          const layers = [...card.querySelectorAll(".layer")];
          const fillL  = card.querySelector(".l-fill");
          
          if (!FLUTED) card.classList.add("no-flute");
        
          /* ── inner-glow blur radii are px: derive them from the number's rendered size ── */
          const gWide = root.querySelector("#gWide"), gTight = root.querySelector("#gTight");
          const fsPx  = () => parseFloat(getComputedStyle(fillL).fontSize) || 100;
          function sizeGlow(){
            const f = fsPx();
            gWide.setAttribute("stdDeviation",  (0.0152 * f).toFixed(2));
            gTight.setAttribute("stdDeviation", (0.0042 * f).toFixed(2));
          }
        
          /* ── fluid fluted glass ── */
          const fluteMap = root.querySelector("#fluteMap");
          const fluteX   = root.querySelector("#fluteX");
          const fluteY   = root.querySelector("#fluteY");
          const ribsEl   = card.querySelector(".ribs");
          let lastN = 0;
        
          function rnd(i){ let t = (i + 1) * 0x6D2B79F5; t = Math.imul(t ^ t >>> 15, t | 1); t ^= t + Math.imul(t ^ t >>> 7, t | 61); return ((t ^ t >>> 14) >>> 0) / 4294967296; }
        
          /* fewer, wider ribs on small screens (≈64px each) → more like 46px on big ones */
          function ribCount(W){
            const k  = Math.max(0, Math.min(1, (W - 420) / 580));
            const sw = 64 - 18 * k;
            return Math.max(6, Math.min(28, Math.round((W * 1.08) / sw)));
          }
        
          /* the displacement map: R = ramp across each rib (with soft return), G = per-rib vertical wave */
          function buildMap(N){
            const ppr = 96, w = N * ppr, h = 160;
            const cv = document.createElement("canvas"); cv.width = w; cv.height = h;
            const ctx = cv.getContext("2d");
            const img = ctx.createImageData(w, h), d = img.data;
            const RAMP = 1 - SEAM;
        
            const prof = new Float32Array(ppr);                         // -1 … +1 across one rib
            for (let x = 0; x < ppr; x++){
              const u = x / ppr;
              if (u < RAMP) prof[x] = -1 + 2 * (u / RAMP);
              else { const t = (u - RAMP) / (1 - RAMP), s = t * t * (3 - 2 * t); prof[x] = 1 - 2 * s; }
            }
            const ph = [], f1 = [], f2 = [];
            for (let i = 0; i < N; i++){ ph.push(rnd(i + 5) * 6.2832); f1.push(0.9 + rnd(i + 31) * 0.9); f2.push(2.1 + rnd(i + 57) * 1.4); }
        
            for (let y = 0; y < h; y++){
              const v = y / (h - 1);
              const gRow = new Float32Array(N);
              for (let i = 0; i < N; i++)
                gRow[i] = .62 * Math.sin(6.2832 * (f1[i] * v) + ph[i]) + .38 * Math.sin(6.2832 * (f2[i] * v) + ph[i] * 1.7);
              for (let x = 0; x < w; x++){
                const i = (x / ppr) | 0, o = (y * w + x) * 4;
                // wave height is blended smoothly between neighbouring rib centres -> no stepped edges
                const xf = x / ppr - 0.5, i0 = Math.max(0, Math.floor(xf)), i1 = Math.min(N - 1, i0 + 1);
                let t = Math.min(1, Math.max(0, xf - i0)); t = t * t * (3 - 2 * t);
                const g = gRow[i0] * (1 - t) + gRow[i1] * t;
                d[o]     = 128 + 127 * prof[x - i * ppr];
                d[o + 1] = 128 + 127 * g;
                d[o + 2] = 128;
                d[o + 3] = 255;
              }
            }
            ctx.putImageData(img, 0, 0);
            return cv.toDataURL("image/png");
          }
        
          function flute(){
            const r = card.getBoundingClientRect();
            if (card.classList.contains("plain")) return;               // glass is off → don't build anything
            const N = ribCount(r.width);
            const sw = (r.width * 1.08) / N;                            // rib width in px
            fluteX.setAttribute("scale", (-GLASS * sw).toFixed(2));
            fluteY.setAttribute("scale", (WAVE * r.height).toFixed(2));
            if (N === lastN) return;
            lastN = N;
        
            const href = buildMap(N);
            fluteMap.setAttribute("href", href);
            fluteMap.setAttributeNS("http://www.w3.org/1999/xlink", "href", href);
        
            ribsEl.textContent = "";
            for (let i = 0; i < N; i++){
              const a = rnd(i), s = rnd(i + 97);
              const el = document.createElement("i");
              const light = s > .7;                                     // a few frosty ribs, most slightly dark
              el.style.setProperty("--c", light ? "214,255,190" : "0,8,4");
              el.style.setProperty("--a", (light ? .03 + a * .09 : .02 + a * .24).toFixed(3));
              ribsEl.appendChild(el);
            }
          }
        
          observe(() => { flute(); sizeGlow(); }).observe(card);
          flute();
        
          /* ── build the digits ── */
          function layout(str){
            const chars = [...str], n = chars.length;
            card.style.setProperty("--ds", n > 3 ? 2.5 / n : 1);         // long numbers shrink to fit
            card.style.setProperty("--sh", n < 3 ? (3 - n) * 0.227 : 0); // short numbers nudge toward the centre (em)
            card.setAttribute("aria-label", str + " upcoming events");
            const step = n > 1 ? Math.min(0.105, 0.21 / (n - 1)) : 0;    // em – each digit steps down a touch
        
            layers.forEach(layer => {
              layer.textContent = "";
              chars.forEach((ch, i) => {
                const dgt = document.createElement("span");
                dgt.className = "d";
                dgt.textContent = ch;
                dgt.style.transform = `translateY(${((i - (n - 1)) * step).toFixed(3)}em)`;
                layer.appendChild(dgt);
              });
            });
            sizeGlow();
          }
        
        
          /* ── easter egg #1: click the G → glass off / on ── */
          const gMark = root.querySelector("#gMark");
          gMark.addEventListener("click", () => {
            const plain = card.classList.toggle("plain");        // page starts plain; the glass is the secret
            if (!plain){ lastN = 0; flute(); }                    // build the ribs + map only when first needed
            gMark.setAttribute("aria-pressed", plain ? "false" : "true");
            gMark.setAttribute("aria-label", "Gatherly logo: toggle the glass effect (currently " + (plain ? "off" : "on") + ")");
          });
        
          /* ── easter egg #2: drag the pills by their green dot.  Let go outside the card / viewport → they bounce home ── */
          const pills = [...card.querySelectorAll(".pill")];
          const px2cq = () => card.getBoundingClientRect().width / 100;            // 1cqw in px
          function inBounds(el){
            const r = el.getBoundingClientRect(), c = card.getBoundingClientRect();
            const vw = root.clientWidth, vh = window.innerHeight;
            const L = Math.max(c.left, 0), T = Math.max(c.top, 0), R = Math.min(c.right, vw), B = Math.min(c.bottom, vh);
            if (r.left < L || r.right > R || r.top < T || r.bottom > B) return false;
            // a pill dropped on top of the headline would hide behind it for good, so that counts as out of bounds too
            const h = card.querySelector(".headline");
            const hasText = [...h.querySelectorAll(".ln")].some(ln => { const t = ln.getBoundingClientRect(); return r.left < t.right && r.right > t.left && r.top < t.bottom && r.bottom > t.top; });
            return !hasText;
          }
          function goHome(el, animate){
            if (animate){
              el.classList.add("settling");
              el.addEventListener("transitionend", function end(e){
                if (e.propertyName !== "transform") return;
                el.classList.remove("settling"); el.removeEventListener("transitionend", end);
              });
            } else el.classList.remove("settling");
            el.style.setProperty("--dx", 0); el.style.setProperty("--dy", 0);
            el.classList.remove("oob");
          }
        
          pills.forEach(el => {
            const dot = el.querySelector(".dot");
            let drag = null;
            dot.addEventListener("pointerdown", e => {
              if (e.button !== 0 && e.pointerType === "mouse") return;
              e.preventDefault();
              dot.setPointerCapture(e.pointerId);
              el.classList.remove("settling");
              el.classList.add("dragging");
              drag = { x: e.clientX, y: e.clientY, dx: parseFloat(el.style.getPropertyValue("--dx")) || 0, dy: parseFloat(el.style.getPropertyValue("--dy")) || 0, u: px2cq() };
            });
            dot.addEventListener("pointermove", e => {
              if (!drag) return;
              el.style.setProperty("--dx", (drag.dx + (e.clientX - drag.x) / drag.u).toFixed(3));
              el.style.setProperty("--dy", (drag.dy + (e.clientY - drag.y) / drag.u).toFixed(3));
              el.classList.toggle("oob", !inBounds(el));
            });
            const end = () => {
              if (!drag) return;
              drag = null;
              el.classList.remove("dragging");
              if (!inBounds(el)) goHome(el, true);
              else el.classList.remove("oob");
            };
            dot.addEventListener("pointerup", end);
            dot.addEventListener("pointercancel", end);
            dot.addEventListener("lostpointercapture", end);
          });
          /* a resize can strand a moved pill outside the card (layout changes on phones) → send it home quietly */
          observe(() => pills.forEach(el => { if (!inBounds(el) && (el.style.getPropertyValue("--dx") || el.style.getPropertyValue("--dy")) && getComputedStyle(el).display !== "none") goHome(el, false); })).observe(card);
        
        
        
          /* ── G intro: play the loader draw/erase twice then a final draw, end on the solid logo, then drop the mask ── */
          (function(){
            const live = gMark.querySelector(".g-live");
            if (matchMedia("(prefers-reduced-motion: reduce)").matches) return;   // stays solid
            gMark.classList.add("intro");
            live.setAttribute("mask", "url(#gReveal)");
            const pens = root.querySelectorAll("#gReveal .pen");
            let ended = 0;
            const finish = () => { live.removeAttribute("mask"); gMark.classList.remove("intro"); root.classList.remove("g-go"); };
            pens.forEach(pn => pn.addEventListener("animationend", e => { if (/End$/.test(e.animationName) && ++ended === pens.length) finish(); }));
            window.__startGIntro = () => requestAnimationFrame(() => root.classList.add("g-go"));
            setTimeout(() => { if (!root.classList.contains("g-go") && gMark.classList.contains("intro")) window.__startGIntro(); }, 2600);  // safety net
          })();
        // ---- end of the card's script ----
        const fontsReady = Promise.race([
            Promise.all([document.fonts.load('800 66px "Sora"'), document.fonts.load('600 30px "Inter Tight"'), document.fonts.ready]),
            new Promise((r) => setTimeout(r, 2500))
        ]).then(() => {
            flute();
            if (root.__startGIntro) root.__startGIntro();
            else if (window.__startGIntro) window.__startGIntro();
        });
        return {
            layout: (str) => {
                layout(str);
                fontsReady.then(() => {
                    layout(str);
                    flute();
                });
            }
        };
    }
}
