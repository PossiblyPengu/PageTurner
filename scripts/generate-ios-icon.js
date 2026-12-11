/**
 * generate-ios-icon.js
 *
 * Renders the iOS app icon: the suite's open book, its right-hand page turning
 * over the left in cream, on the night-blue ground with the blue rim under the
 * book, as a 1024px opaque full-bleed square — iOS applies its own mask.
 *
 * Usage: node scripts/generate-ios-icon.js
 * Requirements: @resvg/resvg-js (devDependency).
 *
 * resvg writes RGBA; an app icon must carry no alpha channel, so flatten it
 * afterwards (the artwork is fully opaque) — e.g. with ImageMagick:
 *   convert icon-1024.png -alpha off icon-1024.png
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { Resvg } from "@resvg/resvg-js";

const here = path.dirname(fileURLToPath(import.meta.url));
const OUT = path.join(here, "..", "Pageturner", "Assets.xcassets", "AppIcon.appiconset");

const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
  <rect width="1024" height="1024" fill="#0A1D36"/>
  <ellipse cx="512" cy="792" rx="300" ry="22" fill="#06101F"/>
  <path d="M170 636 C 270 706 390 748 512 748 C 634 748 754 706 854 636 L 854 704 C 754 774 634 816 512 816 C 390 816 270 774 170 704 Z" fill="#2E5C8A"/>
  <path d="M196 590 C 300 560 430 566 510 620 L 510 700 C 430 656 300 656 196 700 Z" fill="#F7EBD3"/>
  <path d="M828 590 C 724 560 594 566 514 620 L 514 700 C 594 656 724 656 828 700 Z" fill="#F7EBD3"/>
  <g fill="none" stroke="#D8C29C" stroke-width="12" stroke-linecap="round">
    <path d="M252 620 C 310 616 376 626 430 650"/>
    <path d="M252 656 C 310 652 376 662 430 686"/>
    <path d="M252 692 C 310 688 376 698 430 722"/>
    <path d="M566 650 C 620 626 686 616 744 620"/>
    <path d="M566 686 C 620 662 686 652 744 656"/>
  </g>
  <path d="M512 620 L 512 700" stroke="#D8C29C" stroke-width="12" stroke-linecap="round"/>
  <path d="M512 700 C 496 592 538 486 616 406 C 656 366 704 336 760 320 C 782 380 772 446 736 502 C 688 578 606 650 512 700 Z" fill="#FBF0DC" stroke="#3E6F9E" stroke-width="12" stroke-linejoin="round"/>
</svg>
`;

fs.mkdirSync(OUT, { recursive: true });
fs.writeFileSync(path.join(here, "..", "app-icon.svg"), svg);
fs.writeFileSync(
  path.join(OUT, "icon-1024.png"),
  new Resvg(svg, { fitTo: { mode: "width", value: 1024 } }).render().asPng(),
);
console.log("wrote app-icon.svg and AppIcon.appiconset/icon-1024.png");
