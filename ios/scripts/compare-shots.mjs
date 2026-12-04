/**
 * compare-shots.mjs — compare the simulator's screenshots against pinned baselines.
 *
 * Node only: PNGs are decoded here with node:zlib (IHDR/IDAT, 8-bit, non-interlaced),
 * so the check needs no npm packages and can run on any macOS or Linux runner.
 *
 * Usage:
 *   node ios/scripts/compare-shots.mjs shots ios/screens-baseline
 *   node ios/scripts/compare-shots.mjs shots ios/screens-baseline --threshold 0.005
 *   node ios/scripts/compare-shots.mjs shots ios/screens-baseline --diff-dir shots/diff
 *
 * Every PNG in the baseline directory must exist under the actual directory with the
 * same dimensions. A pixel counts as differing when any colour channel is more than
 * TOLERANCE (8/255) away; the image fails when the differing fraction is above the
 * threshold (default 0.5%). Images that exist only in the actual directory (new
 * screens, the voices half of the matrix) are ignored — baselines are what is pinned.
 *
 * Exit codes: 0 pass (or no baselines), 1 a screenshot differs/is missing, 2 usage
 * or a PNG this decoder cannot read.
 */
import { inflateSync, deflateSync } from "node:zlib";
import { Buffer } from "node:buffer";
import process from "node:process";
import { readFileSync, readdirSync, mkdirSync, writeFileSync, existsSync } from "node:fs";
import { join, basename } from "node:path";
import { pathToFileURL } from "node:url";

const SIGNATURE = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
const DEFAULT_THRESHOLD = 0.005; // 0.5% of pixels
const TOLERANCE = 8; // per-channel, 0–255

// ---------------------------------------------------------------------------
// PNG decoding

function paeth(a, b, c) {
  const p = a + b - c;
  const pa = Math.abs(p - a);
  const pb = Math.abs(p - b);
  const pc = Math.abs(p - c);
  if (pa <= pb && pa <= pc) return a;
  if (pb <= pc) return b;
  return c;
}

/** Decode an 8-bit, non-interlaced PNG into { width, height, pixels } as RGBA. */
export function decodePng(buffer, name = "image") {
  if (buffer.length < 8 || !buffer.subarray(0, 8).equals(SIGNATURE)) {
    throw new Error(`${name}: not a PNG (bad signature)`);
  }
  let offset = 8;
  let header = null;
  const idat = [];
  while (offset + 8 <= buffer.length) {
    const length = buffer.readUInt32BE(offset);
    const type = buffer.toString("ascii", offset + 4, offset + 8);
    const data = buffer.subarray(offset + 8, offset + 8 + length);
    if (data.length !== length) throw new Error(`${name}: truncated ${type} chunk`);
    if (type === "IHDR") {
      header = {
        width: data.readUInt32BE(0),
        height: data.readUInt32BE(4),
        bitDepth: data[8],
        colorType: data[9],
        compression: data[10],
        filter: data[11],
        interlace: data[12],
      };
    } else if (type === "IDAT") {
      idat.push(data);
    } else if (type === "IEND") {
      break;
    }
    offset += 12 + length; // length + type + data + CRC
  }
  if (!header) throw new Error(`${name}: no IHDR chunk`);

  const { width, height, bitDepth, colorType, compression, filter, interlace } = header;
  if (bitDepth !== 8) {
    throw new Error(`${name}: ${bitDepth}-bit PNGs are not supported (re-save as 8-bit)`);
  }
  if (compression !== 0 || filter !== 0) {
    throw new Error(`${name}: unknown PNG compression/filter method`);
  }
  if (interlace !== 0) {
    throw new Error(`${name}: interlaced PNGs are not supported`);
  }
  if (colorType === 3) throw new Error(`${name}: palette PNGs are not supported (re-save as RGB/RGBA)`);
  const channels = { 0: 1, 2: 3, 4: 2, 6: 4 }[colorType];
  if (!channels) throw new Error(`${name}: unsupported PNG colour type ${colorType}`);
  if (!idat.length) throw new Error(`${name}: no IDAT data`);

  const raw = inflateSync(Buffer.concat(idat));
  const stride = width * channels;
  if (raw.length < (stride + 1) * height) {
    throw new Error(`${name}: image data is shorter than its header says`);
  }

  const pixels = new Uint8Array(width * height * 4);
  let previous = new Uint8Array(stride);
  let position = 0;
  for (let y = 0; y < height; y++) {
    const method = raw[position++];
    const line = Uint8Array.from(raw.subarray(position, position + stride));
    position += stride;
    for (let i = 0; i < stride; i++) {
      const left = i >= channels ? line[i - channels] : 0;
      const up = previous[i];
      const upLeft = i >= channels ? previous[i - channels] : 0;
      switch (method) {
        case 0: break;
        case 1: line[i] = (line[i] + left) & 0xff; break;
        case 2: line[i] = (line[i] + up) & 0xff; break;
        case 3: line[i] = (line[i] + ((left + up) >> 1)) & 0xff; break;
        case 4: line[i] = (line[i] + paeth(left, up, upLeft)) & 0xff; break;
        default: throw new Error(`${name}: unknown scanline filter ${method}`);
      }
    }
    // Expand to RGBA so a grey/RGB PNG can be compared with an RGBA one.
    for (let x = 0; x < width; x++) {
      const source = x * channels;
      const target = (y * width + x) * 4;
      if (channels === 1) {
        pixels[target] = pixels[target + 1] = pixels[target + 2] = line[source];
        pixels[target + 3] = 255;
      } else if (channels === 2) {
        pixels[target] = pixels[target + 1] = pixels[target + 2] = line[source];
        pixels[target + 3] = line[source + 1];
      } else if (channels === 3) {
        pixels[target] = line[source];
        pixels[target + 1] = line[source + 1];
        pixels[target + 2] = line[source + 2];
        pixels[target + 3] = 255;
      } else {
        pixels[target] = line[source];
        pixels[target + 1] = line[source + 1];
        pixels[target + 2] = line[source + 2];
        pixels[target + 3] = line[source + 3];
      }
    }
    previous = line;
  }
  return { width, height, pixels };
}

// ---------------------------------------------------------------------------
// Comparing

/** Compare two decoded images; returns { differing, total, fraction }. */
export function comparePixels(actual, baseline) {
  if (actual.width !== baseline.width || actual.height !== baseline.height) {
    throw new Error(
      `size ${actual.width}x${actual.height} does not match the baseline's ${baseline.width}x${baseline.height}`,
    );
  }
  const total = actual.width * actual.height;
  let differing = 0;
  for (let i = 0; i < total; i++) {
    const p = i * 4;
    if (
      Math.abs(actual.pixels[p] - baseline.pixels[p]) > TOLERANCE ||
      Math.abs(actual.pixels[p + 1] - baseline.pixels[p + 1]) > TOLERANCE ||
      Math.abs(actual.pixels[p + 2] - baseline.pixels[p + 2]) > TOLERANCE ||
      Math.abs(actual.pixels[p + 3] - baseline.pixels[p + 3]) > TOLERANCE
    ) {
      differing++;
    }
  }
  return { differing, total, fraction: differing / total };
}

/** Compare two PNG files. Returns { differing, total, fraction }. */
export function comparePngFiles(actualPath, baselinePath, actualName = basename(actualPath)) {
  return comparePixels(
    decodePng(readFileSync(actualPath), actualName),
    decodePng(readFileSync(baselinePath), basename(baselinePath)),
  );
}

const pngCrcTable = (() => {
  const table = new Int32Array(256);
  for (let n = 0; n < 256; n++) {
    let c = n;
    for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    table[n] = c;
  }
  return table;
})();

function pngChunk(type, data) {
  const length = Buffer.alloc(4);
  length.writeUInt32BE(data.length);
  const body = Buffer.concat([Buffer.from(type, "ascii"), data]);
  let crc = -1;
  for (const byte of body) crc = pngCrcTable[(crc ^ byte) & 0xff] ^ (crc >>> 8);
  const checksum = Buffer.alloc(4);
  checksum.writeUInt32BE((crc ^ -1) >>> 0);
  return Buffer.concat([length, body, checksum]);
}

/** Encode an RGBA PNG (used for the optional diff heatmap). */
export function encodePng(width, height, pixels) {
  const header = Buffer.alloc(13);
  header.writeUInt32BE(width, 0);
  header.writeUInt32BE(height, 4);
  header[8] = 8; // bit depth
  header[9] = 6; // RGBA
  const stride = width * 4;
  const raw = Buffer.alloc((stride + 1) * height);
  for (let y = 0; y < height; y++) {
    raw[y * (stride + 1)] = 0;
    Buffer.from(pixels.buffer, pixels.byteOffset + y * stride, stride).copy(
      raw, y * (stride + 1) + 1,
    );
  }
  return Buffer.concat([
    SIGNATURE,
    pngChunk("IHDR", header),
    pngChunk("IDAT", deflateSync(raw)),
    pngChunk("IEND", Buffer.alloc(0)),
  ]);
}

/** A heatmap: unchanged pixels dimmed, differing pixels red. */
function diffPixels(actual, baseline) {
  const out = new Uint8Array(actual.pixels.length);
  for (let i = 0; i < actual.width * actual.height; i++) {
    const p = i * 4;
    const differs =
      Math.abs(actual.pixels[p] - baseline.pixels[p]) > TOLERANCE ||
      Math.abs(actual.pixels[p + 1] - baseline.pixels[p + 1]) > TOLERANCE ||
      Math.abs(actual.pixels[p + 2] - baseline.pixels[p + 2]) > TOLERANCE ||
      Math.abs(actual.pixels[p + 3] - baseline.pixels[p + 3]) > TOLERANCE;
    if (differs) {
      out[p] = 255; out[p + 1] = 0; out[p + 2] = 0; out[p + 3] = 255;
    } else {
      const grey = (actual.pixels[p] + actual.pixels[p + 1] + actual.pixels[p + 2]) / 3;
      const dim = Math.round(grey * 0.35 + 40);
      out[p] = out[p + 1] = out[p + 2] = dim; out[p + 3] = 255;
    }
  }
  return out;
}

/**
 * Compare a directory's PNGs against the baseline directory.
 * Returns { results, failures } where each result has { name, status, fraction, message }.
 */
export function compareDirectories(actualDir, baselineDir, options = {}) {
  const threshold = options.threshold ?? DEFAULT_THRESHOLD;
  const diffDir = options.diffDir ?? null;
  if (!existsSync(baselineDir)) {
    throw new Error(`baseline directory not found: ${baselineDir}`);
  }
  const baselines = readdirSync(baselineDir).filter((f) => f.toLowerCase().endsWith(".png")).sort();
  if (!baselines.length) {
    return { results: [], failures: 0, empty: true, threshold };
  }
  const results = [];
  let failures = 0;
  for (const name of baselines) {
    const baselinePath = join(baselineDir, name);
    const actualPath = join(actualDir, name);
    if (!existsSync(actualPath)) {
      results.push({ name, status: "missing", message: "not in the actual screenshots" });
      failures++;
      continue;
    }
    try {
      const baseline = decodePng(readFileSync(baselinePath), name);
      const actual = decodePng(readFileSync(actualPath), name);
      const { differing, total, fraction } = comparePixels(actual, baseline);
      const passed = fraction <= threshold;
      results.push({ name, status: passed ? "pass" : "fail", differing, total, fraction });
      if (!passed) {
        failures++;
        if (diffDir) {
          mkdirSync(diffDir, { recursive: true });
          const heat = diffPixels(actual, baseline);
          writeFileSync(join(diffDir, name.replace(/\.png$/i, "-diff.png")), encodePng(actual.width, actual.height, heat));
        }
      }
    } catch (error) {
      results.push({ name, status: "error", message: error.message });
      failures++;
    }
  }
  return { results, failures, empty: false, threshold };
}

// ---------------------------------------------------------------------------
// CLI

function usage(message) {
  if (message) console.error(`compare-shots: ${message}\n`);
  console.error(
    "usage: node ios/scripts/compare-shots.mjs <actual-dir> <baseline-dir> " +
    "[--threshold 0.005] [--diff-dir <dir>]",
  );
  process.exit(2);
}

function main(argv) {
  const positional = [];
  let threshold = DEFAULT_THRESHOLD;
  let diffDir = null;
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === "--threshold" || arg.startsWith("--threshold=")) {
      const value = arg.includes("=") ? arg.split("=")[1] : argv[++i];
      threshold = Number(value);
      if (!Number.isFinite(threshold) || threshold < 0 || threshold > 1) {
        usage(`--threshold must be a fraction between 0 and 1 (got ${value})`);
      }
    } else if (arg === "--diff-dir" || arg.startsWith("--diff-dir=")) {
      diffDir = arg.includes("=") ? arg.split("=")[1] : argv[++i];
      if (!diffDir) usage("--diff-dir needs a directory");
    } else if (arg === "-h" || arg === "--help") {
      usage();
    } else if (arg.startsWith("--")) {
      usage(`unknown option ${arg}`);
    } else {
      positional.push(arg);
    }
  }
  if (positional.length !== 2) usage("expected an actual and a baseline directory");

  const [actualDir, baselineDir] = positional;
  let outcome;
  try {
    outcome = compareDirectories(actualDir, baselineDir, { threshold, diffDir });
  } catch (error) {
    console.error(`compare-shots: ${error.message}`);
    process.exit(2);
  }

  if (outcome.empty) {
    console.log(`compare-shots: no baseline PNGs in ${baselineDir} — nothing to compare`);
    return;
  }

  for (const r of outcome.results) {
    if (r.status === "pass" || r.status === "fail") {
      const pct = (r.fraction * 100).toFixed(2);
      const extra = r.status === "fail" ? `  (limit ${(outcome.threshold * 100).toFixed(2)}%)` : "";
      console.log(`${r.name}: ${pct}% differing${extra}`);
    } else if (r.status === "missing") {
      console.log(`${r.name}: MISSING — ${r.message}`);
    } else {
      console.log(`${r.name}: ERROR — ${r.message}`);
    }
  }
  const passed = outcome.results.length - outcome.failures;
  console.log(
    `\n${outcome.results.length} image(s), ${passed} within tolerance, ${outcome.failures} failed` +
    (outcome.failures ? "" : " — screenshots match the baselines"),
  );
  process.exitCode = outcome.failures ? 1 : 0;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main(process.argv.slice(2));
}
