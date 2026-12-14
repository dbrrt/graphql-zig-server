// What the brush art shows. Coordinates are art units, 1440 to the full width of the page.
import { hue } from "./palette.mjs";

function tone(sat, light) {
  const s = sat / 100;
  const l = light / 100;
  const a = s * Math.min(l, 1 - l);
  const f = (n) => {
    const k = (n + hue / 30) % 12;
    const channel = l - a * Math.max(Math.min(k - 3, 9 - k, 1), -1);
    return Math.round(255 * channel).toString(16).padStart(2, "0");
  };
  return `#${f(0)}${f(8)}${f(4)}`;
}

const lilac = [
  [0, tone(62, 80)],
  [0.5, tone(55, 84)],
  [1, tone(48, 88)],
];
const gold = [
  [0, tone(78, 72)],
  [0.55, tone(82, 64)],
  [1, tone(80, 58)],
];
const ember = [
  [0, tone(80, 62)],
  [1, tone(76, 54)],
];

const lilacStrands = [
  { ink: lilac, opacity: 0.84, soft: 0.78, dry: 0.36, glow: 0.3, shade: 0.34, dark: tone(42, 58) },
  { shift: 0.27, share: 0.34, sway: 0.06, ink: tone(40, 68), opacity: 0.46, soft: 0.95, dry: 0.55 },
  { shift: -0.2, share: 0.42, sway: 0.08, ink: "#ffffff", opacity: 0.42, soft: 1, dry: 0.5 },
  { shift: 0.04, share: 0.24, sway: 0.16, span: [0.04, 0.58], ink: tone(55, 86), opacity: 0.62, soft: 1, dry: 0.5 },
  { shift: -0.1, share: 0.2, sway: 0.14, span: [0.5, 1], ink: tone(55, 86), opacity: 0.55, soft: 1, dry: 0.5 },
];
const goldStrands = [
  { ink: gold, opacity: 0.93, soft: 0.7, dry: 0.34, glow: 0.3, light: tone(70, 94), shade: 0.3, dark: tone(72, 46) },
  { shift: 0.24, share: 0.36, sway: 0.12, ink: ember, opacity: 0.66, soft: 0.95, dry: 0.5 },
  { shift: -0.18, share: 0.3, sway: 0.16, span: [0, 0.62], ink: tone(65, 91), opacity: 0.72, soft: 1, dry: 0.55 },
  { shift: -0.24, share: 0.26, sway: 0.14, span: [0.5, 1], ink: tone(65, 91), opacity: 0.7, soft: 1, dry: 0.55 },
];
const pearlStrands = [
  { ink: tone(45, 95), opacity: 0.85, soft: 0.85, dry: 0.5, shade: 0.4, dark: tone(32, 74) },
  { shift: -0.18, share: 0.4, sway: 0.08, ink: "#ffffff", opacity: 0.9, soft: 0.9, dry: 0.5 },
];
const coralStrands = [
  { ink: [[0, tone(84, 68)], [1, tone(78, 60)]], opacity: 0.85, soft: 0.85, dry: 0.5, glow: 0.3, light: tone(75, 92), fadeOut: 0.2 },
  { shift: -0.2, share: 0.36, sway: 0.1, ink: tone(70, 90), opacity: 0.7, soft: 1, dry: 0.6 },
];

// The hero keeps its top 230 units clear of the page content, where the crest of the brush lives.
// Lower down, strokes stay left of x = 300 or right of x = 1150.
export const hero = {
  box: [0, 0, 1440, 700],
  scale: 1.25,
  layers: [
    {
      id: "lilac",
      seed: 3,
      delay: 0,
      time: 950,
      pts: [[-43, 522], [-30, 532], [-11, 532], [9, 521], [21, 497], [19, 467], [-2, 440], [-38, 426], [-80, 433], [-116, 465], [-131, 516], [-116, 572], [-70, 616], [-2, 631], [69, 606], [121, 543], [133, 456], [96, 369], [14, 310], [40, 170], [96, 100], [146, 160], [160, 300], [190, 384], [236, 322], [270, 236], [340, 176], [470, 152], [610, 142], [750, 138], [880, 140], [1000, 150], [1100, 170], [1190, 210], [1270, 280], [1350, 370], [1470, 440], [1570, 474]],
      width: [[0, 0], [0.03, 22], [0.06, 36], [0.1, 50], [0.18, 92], [0.28, 108], [0.39, 96], [0.49, 74], [0.57, 84], [0.7, 72], [0.85, 76], [0.91, 104], [1, 70]],
      strands: lilacStrands,
    },
    {
      id: "pearl",
      seed: 5,
      delay: 0,
      time: 1000,
      pts: [[-100, 404], [30, 352], [130, 392], [226, 440], [290, 372], [332, 262], [420, 204], [540, 174], [680, 160], [820, 157], [960, 164], [1080, 182], [1180, 226], [1250, 300], [1320, 400], [1420, 470], [1540, 500]],
      width: [[0, 0], [0.1, 34], [0.5, 44], [0.85, 38], [1, 20]],
      strands: pearlStrands,
    },
    {
      id: "gold",
      seed: 7,
      delay: 0,
      time: 1000,
      pts: [[-130, 292], [-10, 336], [110, 332], [220, 284], [320, 240], [430, 206], [550, 186], [680, 178], [810, 175], [940, 180], [1050, 194], [1150, 222], [1240, 274], [1330, 356], [1440, 440], [1560, 500]],
      width: [[0, 0], [0.07, 56], [0.3, 80], [0.46, 56], [0.6, 52], [0.72, 54], [0.86, 80], [1, 50]],
      strands: goldStrands,
    },
    {
      id: "coral",
      seed: 9,
      delay: 520,
      time: 480,
      pts: [[560, 176], [700, 160], [840, 155], [960, 162], [1070, 182], [1160, 220], [1235, 286], [1300, 368], [1380, 440]],
      width: [[0, 0], [0.3, 32], [0.7, 28], [1, 0]],
      strands: coralStrands,
    },
  ],
};

// Band coordinates are measured from the bottom edge of the section the band hangs from.
// A band crosses the page in the gap between two sections and swings away in the side gutters.
export const bands = {
  install: {
    box: [0, -290, 1440, 610],
    scale: 1,
    layers: [
      {
        id: "lilac",
        seed: 13,
        delay: 0,
        time: 1300,
        pts: [[1530, -260], [1420, -200], [1340, -110], [1250, -36], [1120, 6], [960, 18], [760, 20], [560, 24], [380, 38], [220, 66], [90, 110], [-20, 170], [-120, 230]],
        width: [[0, 46], [0.25, 92], [0.5, 70], [0.68, 70], [0.86, 100], [1, 60]],
        strands: lilacStrands,
      },
      {
        id: "gold",
        seed: 15,
        delay: 140,
        time: 1300,
        pts: [[1530, -200], [1430, -150], [1350, -70], [1260, -14], [1120, 22], [960, 36], [760, 40], [560, 40], [380, 50], [230, 80], [100, 130], [-10, 200], [-120, 270]],
        width: [[0, 20], [0.3, 40], [0.7, 34], [1, 22]],
        strands: goldStrands,
      },
    ],
  },
  bench: {
    box: [0, -260, 1440, 590],
    scale: 1,
    layers: [
      {
        id: "gold",
        seed: 17,
        delay: 0,
        time: 1300,
        pts: [[-120, -230], [-20, -170], [70, -96], [170, -40], [320, -10], [520, 0], [720, -6], [920, -12], [1100, 0], [1240, 34], [1340, 96], [1420, 176], [1540, 250]],
        width: [[0, 50], [0.2, 84], [0.4, 64], [0.62, 62], [0.86, 90], [1, 56]],
        strands: goldStrands,
      },
      {
        id: "pearl",
        seed: 19,
        delay: 140,
        time: 1300,
        pts: [[-120, -170], [0, -130], [100, -70], [220, -36], [400, -24], [600, -22], [800, -26], [980, -18], [1120, 6], [1230, 50], [1320, 120], [1400, 210], [1520, 290]],
        width: [[0, 22], [0.3, 42], [0.7, 36], [1, 24]],
        strands: [
          { ink: lilac, opacity: 0.8, soft: 0.85, dry: 0.45, glow: 0.3 },
          { shift: -0.18, share: 0.4, sway: 0.1, ink: "#ffffff", opacity: 0.6, soft: 1, dry: 0.5 },
        ],
      },
    ],
  },
  contract: {
    box: [0, -370, 1440, 420],
    scale: 1,
    layers: [
      {
        id: "lilac",
        seed: 21,
        delay: 0,
        time: 1300,
        pts: [[1540, -340], [1450, -280], [1360, -190], [1280, -100], [1150, -50], [960, -34], [760, -36], [560, -40], [380, -36], [200, -26], [60, -10], [-100, 6]],
        width: [[0, 42], [0.2, 84], [0.42, 62], [0.8, 58], [1, 44]],
        strands: lilacStrands,
      },
      {
        id: "coral",
        seed: 23,
        delay: 140,
        time: 1300,
        pts: [[1540, -270], [1460, -220], [1380, -140], [1290, -70], [1150, -28], [960, -16], [760, -20], [560, -28], [380, -24], [200, -14], [40, 0], [-100, 14]],
        width: [[0, 16], [0.3, 32], [0.7, 28], [1, 16]],
        strands: coralStrands,
      },
    ],
  },
};
