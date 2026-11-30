// HarpScore Jianpu core: pure layout planning, no MuseScore API.
//
// Loaded by HarpScoreJianpu.qml (`import "jianpu-core.js" as Core`) and by
// tests/test_plugin_core.py through Node. Keep it plain ES2017 with no
// module syntax so both runtimes can evaluate it.
//
// Units: ticks (480 per quarter) for time, staff spaces for offsets.
// Glyph metrics mirror layouts/summer/numbered-glyphs.xml and the validated
// Entertainer prototype; recheck them when the font or spatium changes.

var TICKS_PER_QUARTER = 480;

var FONT_DIGIT = "Avenir Next";
var FONT_MARK = "Arial";

// Ink-left compensation for octave dots under each digit (Avenir Next 12pt,
// Arial bullet 5pt, 1.5 mm spatium). See docs/rules/jianpu.md J08a.
var OCTAVE_DOT_X = {"1": 0.198756, "2": 0.493678, "3": 0.492267, "4": 0.557178,
                    "5": 0.485211, "6": 0.503556, "7": 0.447111};

var LEVEL_BY_TYPE = {"eighth": 1, "16th": 2, "32nd": 3, "64th": 4};

var DEFAULT_PROFILE = {
    id: "fixed-c",
    unpointed: {melody: 72, bass: 48},   // C5 for chromatic, C3 for bass
    chordStrongVelocity: 56,
    anchorX: 0.6
};

// MuseScore tonal pitch class -> letter and alteration.
// tpc 14 = C, 13 = F, 15 = G ... +7 per sharp.
function tpcLetter(tpc) {
    return "FCGDAEB".charAt(((tpc + 1) % 7 + 7) % 7);
}

function tpcAlter(tpc) {
    return Math.floor((tpc + 1) / 7) - 2;
}

function spelledOctave(pitch, tpc) {
    return Math.floor((pitch - tpcAlter(tpc)) / 12) - 1;
}

function degree(letter) {
    return "CDEFGAB".indexOf(letter) + 1;
}

// Beat length used to break underline groups (J04, J18).
function beatTicks(num, den) {
    if (den === 8 && num % 3 === 0 && num > 3) return 3 * TICKS_PER_QUARTER / 2;
    if (den === 8 && num === 3) return 3 * TICKS_PER_QUARTER / 2;
    if (den === 2) return 2 * TICKS_PER_QUARTER;
    if (den === 1) return 4 * TICKS_PER_QUARTER;
    return TICKS_PER_QUARTER;
}

function undottedTicks(ev) {
    var dots = ev.dots || 0, factor = 2 - Math.pow(0.5, dots);
    return Math.round(ev.nominal / factor);
}

function text(tick, kind, value, x, y, size, opts) {
    opts = opts || {};
    return {tick: tick, kind: kind, text: value, x: x, y: y, size: size,
            family: opts.family || FONT_DIGIT, baseline: !!opts.baseline,
            bold: !!opts.bold};
}

// Plan one staff's overlay for one measure.
//   measure: {len, num, den, events: [{tick, dur, nominal, type, dots, rest,
//             notes: [{pitch (sounding MIDI), tpc (concert spelling),
//             tieIn}], tieIn, tieOut, velocity}]}
//   dur is the sounding length; nominal is the written value (with dots,
//   before any tuplet ratio). Symbols follow the written value and are
//   placed at sounding time (J07, J23).
//   role: "melody" | "chord" | "bass"
// Returns {items: [...text items...], lines: [{start, end, y, level}],
//          warnings: [...]}.
function planMeasure(measure, role, profile) {
    profile = profile || DEFAULT_PROFILE;
    var ax = profile.anchorX;
    var chord = role === "chord";
    var items = [], lines = [], warnings = [];
    var accidentals = {};
    var events = measure.events.slice().sort(function (a, b) { return a.tick - b.tick; });

    events.forEach(function (ev) {
        var t = ev.tick, d = ev.dur;
        var nominal = ev.nominal || d, ratio = d / nominal;
        var level = LEVEL_BY_TYPE[ev.type] || 0;
        var pitched = !ev.rest && ev.notes && ev.notes.length > 0;
        var voices;
        if (pitched && !chord) {
            voices = ev.notes.slice().sort(function (a, b) { return a.pitch - b.pitch; });
        } else {
            voices = [null];
        }
        var stacked = voices.length > 1, scale = stacked ? 0.75 : 1;
        ev.stacked = stacked;

        voices.forEach(function (note, vi) {
            // Stacked digits straddle the single-note centre (J16).
            var y = stacked ? 1.15 - 2.3 * vi : 0;
            var glyph = "0", octv = 0;
            if (pitched) {
                if (chord) {
                    var vel = ev.velocity;
                    glyph = (vel === null || vel === undefined || vel >= profile.chordStrongVelocity) ? "X" : "x";
                } else {
                    var letter = tpcLetter(note.tpc), alter = tpcAlter(note.tpc);
                    var oct = spelledOctave(note.pitch, note.tpc);
                    var base = role === "bass" ? profile.unpointed.bass : profile.unpointed.melody;
                    glyph = String(degree(letter));
                    octv = oct - (Math.floor(base / 12) - 1);
                    // A bar's first event always shows its digit, even when tied in.
                    // Ties are per note: in a stack one pitch may continue while
                    // another attacks.
                    var tiedIn = note.tieIn !== undefined ? note.tieIn : ev.tieIn;
                    var continuation = tiedIn && t !== 0 && t % TICKS_PER_QUARTER === 0 && d >= TICKS_PER_QUARTER;
                    if (continuation) {
                        glyph = "–";
                        octv = 0;
                    } else {
                        var key = letter + oct, old = accidentals[key] || 0;
                        if (alter !== old) {
                            var mark = alter > 0 ? "♯" : alter < 0 ? "♭" : "♮";
                            if (Math.abs(alter) > 1) mark = alter > 0 ? "𝄪" : "𝄫";
                            items.push(text(t, "accidental", mark, -0.05, y - 1.25 * scale, 7 * scale, {family: FONT_MARK}));
                        }
                        accidentals[key] = alter;
                    }
                }
            }
            var isDash = glyph === "–";
            items.push(text(t, isDash ? "dash" : chord && pitched ? "rhythm" : pitched ? "digit" : "rest", glyph,
                            ax, y + (isDash ? 0.741 * scale : chord ? 1 : 0),
                            (isDash ? 13 : 12) * scale, {baseline: chord || isDash}));
            for (var j = 0; j < Math.abs(octv); j++) {
                var dy = octv > 0 ? (-1.3 - j * 0.48) : (1.6 + level * 0.4 + j * 0.48);
                items.push(text(t, "octaveDot", "•", ax + (OCTAVE_DOT_X[glyph] || 0.5) * scale,
                                y + dy * scale, 5 * scale, {family: FONT_MARK}));
            }
            if (Math.abs(octv) > 3) warnings.push("octave " + octv + " at tick " + t);
            // Duration display from the written value (J06, J07): one dash per
            // quarter for half notes and longer, a dot for any remaining half
            // beat; shorter dotted values get one dot per augmentation dot at
            // the undotted end. Positions scale by the tuplet ratio.
            var at = function (written) { return t + Math.round(written * ratio); };
            if (nominal >= 2 * TICKS_PER_QUARTER) {
                var quarters = Math.floor(nominal / TICKS_PER_QUARTER);
                for (var q = 1; q < quarters; q++) {
                    items.push(text(at(q * TICKS_PER_QUARTER), pitched ? "dash" : "rest", pitched ? "\u2013" : "0",
                                    ax, y + (pitched ? 0.741 * scale : chord ? 1 : 0),
                                    (pitched ? 13 : 12) * scale, {baseline: pitched || chord}));
                }
                var rest = nominal - quarters * TICKS_PER_QUARTER;
                if (rest > 0) {
                    items.push(text(at(quarters * TICKS_PER_QUARTER), "durationDot", "\u00B7", ax, y + 0.4 * scale,
                                    11.5 * scale, {family: FONT_MARK, bold: true}));
                    if (rest !== TICKS_PER_QUARTER / 2) warnings.push("remaining " + rest + " ticks after dashes shown as one dot at tick " + t);
                }
            } else if (ev.dots) {
                var undotted = undottedTicks(ev), offset = undotted;
                for (var k = 0; k < ev.dots; k++) {
                    items.push(text(at(offset), "durationDot", "\u00B7", ax, y + 0.4 * scale,
                                    11.5 * scale, {family: FONT_MARK, bold: true}));
                    offset += undotted / Math.pow(2, k + 1);
                }
            }
        });
    });

    // Underlines: independent runs inside each beat (J04, J05, J18).
    var beat = beatTicks(measure.num, measure.den);
    for (var b = 0; b < measure.len; b += beat) {
        var group = events.filter(function (ev) { return ev.tick >= b && ev.tick < b + beat; });
        if (group.length === 4 && group[0].rest && group.every(function (ev) { return ev.type === "eighth" && !ev.tuplet; })) {
            group = group.slice(1);
        }
        for (var lv = 1; lv <= 4; lv++) {
            var runs = [], run = [];
            group.forEach(function (ev) {
                if ((LEVEL_BY_TYPE[ev.type] || 0) >= lv) run.push(ev);
                else if (run.length) { runs.push(run); run = []; }
            });
            if (run.length) runs.push(run);
            runs.forEach(function (r) {
                var a = r[0].tick, e = r.length > 1 ? r[r.length - 1].tick : a + 1;
                var stackedRun = !chord && r.some(function (ev) { return ev.stacked; });
                lines.push({start: a, end: e, level: lv, y: (stackedRun ? 2.35 : 1.32) + (lv - 1) * 0.4});
            });
        }
    }
    return {items: items, lines: lines, warnings: warnings};
}

// Role from a MuseScore instrument id and the part's names; null means
// "leave as staff notation". HarpScore layouts carry the chord harmonica
// as a concertina-sound part named "Chord ...", so names win for chord.
function roleForPart(id, names) {
    id = String(id || "");
    var label = (names || []).join(" ");
    if (/\bchord/i.test(label) || /chordet|chord-harmonica/.test(id)) return "chord";
    if (/^bass-harmonica/.test(id) || /\b(DB H\.|bass harmonica)/i.test(label)) return "bass";
    if (/harmonica/.test(id) && !/glass/.test(id)) return "melody";
    // "C H. 1" is HarpScore's chromatic name; "Chord H." was matched above.
    if (/harmonica|\bH\. ?\d|\bC H\./i.test(label) && !/glass/i.test(label)) return "melody";
    return null;
}

// Chord symbol text for the numbered chord part: real accidental glyphs and
// a degree sign for diminished sevenths, as in the validated layouts.
function chordSymbolText(text) {
    var t = String(text || "").replace(/<[^>]*>/g, "").trim();
    if (!t) return "";
    return t.replace(/dim7/g, "\u00B07")
            .replace(/([A-G])#/g, "$1\u266F").replace(/([A-G])b/g, "$1\u266D")
            .replace(/#(\d)/g, "\u266F$1").replace(/b(\d)/g, "\u266D$1");
}

function timeSigLabel(num, den) {
    return num + "/" + den;
}
