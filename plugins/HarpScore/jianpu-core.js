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
var PITCH_LABEL_COLOR = "#010002";  // distinct from the full Jianpu overlay

var FONT_DIGIT = "Avenir Next";
var FONT_MARK = "Arial";

// Ink-left compensation for octave dots under each digit (Avenir Next 12pt,
// Arial bullet 5pt, 1.5 mm spatium). See docs/rules/jianpu.md J08a.
var STACK_DOT_STEP = 0.36;   // 0.48 sp dot spacing at the 0.75 stack scale
var OCTAVE_DOT_X = {"1": 0.198756, "2": 0.493678, "3": 0.492267, "4": 0.557178,
                    "5": 0.485211, "6": 0.503556, "7": 0.447111};

var LEVEL_BY_TYPE = {"eighth": 1, "16th": 2, "32nd": 3, "64th": 4};

var DEFAULT_PROFILE = {
    id: "fixed-c",
    unpointed: {melody: 72, bass: 48},   // C5 for chromatic, C3 for bass
    chordStrongVelocity: 56,
    octaveShorthand: true,               // J20: one digit plus a ⑧ line
    anchorX: 0.6
};

// "C5", "C4-provisional", "72" -> MIDI of the unpointed 1; null if unknown.
function parseUnpointed(value) {
    var v = String(value || "").trim();
    var m = /^C(-?\d)/i.exec(v);
    if (m) return 12 * (parseInt(m[1], 10) + 1);
    if (/^\d+$/.test(v)) return parseInt(v, 10);
    return null;
}

// Profile for one score: the score's own jianpu metaTags win (J01).
function profileFor(meta) {
    var p = {};
    for (var k in DEFAULT_PROFILE) p[k] = DEFAULT_PROFILE[k];
    p.unpointed = {melody: DEFAULT_PROFILE.unpointed.melody, bass: DEFAULT_PROFILE.unpointed.bass};
    var mel = parseUnpointed(meta && meta.chromatic), bass = parseUnpointed(meta && meta.bass);
    if (mel !== null) p.unpointed.melody = mel;
    if (bass !== null) p.unpointed.bass = bass;
    return p;
}

// Where a tied continuation restates its digit instead of a dash: the bar
// start, and the half bar of 4/4 and 2/2, so both halves of the bar stay
// readable (J04, J07a).
function restatesDigit(tick, num, den) {
    var halfBar = (num === 4 && den === 4) || (num === 2 && den === 2);
    return tick === 0 || (halfBar && tick === 2 * TICKS_PER_QUARTER);
}

// How a tied-in event is shown (J06, J07):
//   "digit" restated (bar start, 4/4 half bar, or after a short syncopated
//           note, where the tie arc carries it);
//   "dash"  a full beat or more starting on a beat;
//   "dot"   the remainder of a long note, read as its augmentation dot.
// prevDur is the sounding length of the note it is tied from.
function continuationKind(tick, dur, num, den, prevDur) {
    if (restatesDigit(tick, num, den)) return "digit";
    if (tick % TICKS_PER_QUARTER === 0 && dur >= TICKS_PER_QUARTER) return "dash";
    if (prevDur >= TICKS_PER_QUARTER && dur < TICKS_PER_QUARTER) return "dot";
    return "digit";
}

function isOctavePair(notes) {
    return notes.length === 2 && Math.abs(notes[0].pitch - notes[1].pitch) === 12;
}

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
//   measure: {len, num, den, weakestVelocity, accentMode (chord parts), events: [{tick, dur, nominal, type, dots, rest,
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

    events.forEach(function (ev, ei) {
        var t = ev.tick, d = ev.dur;
        var nominal = ev.nominal || d, ratio = d / nominal;
        var level = LEVEL_BY_TYPE[ev.type] || 0;
        var pitched = !ev.rest && ev.notes && ev.notes.length > 0;
        var voices;
        ev.octavePair = false;
        if (pitched && !chord) {
            voices = ev.notes.slice().sort(function (a, b) { return a.pitch - b.pitch; });
            // J20: an octave dyad is the lower digit plus a ⑧ range line.
            if (profile.octaveShorthand && isOctavePair(voices)) {
                voices = voices.slice(0, 1);
                ev.octavePair = true;
            }
        } else {
            voices = [null];
        }
        // J16: two pitches stack at 0.75 around the single-note centre;
        // three or more (a chord on one harmonica) use 0.6 and a tighter
        // step so the stack stays within the staff's own space.
        var nv = voices.length, stacked = nv > 1, scale = !stacked ? 1 : nv === 2 ? 0.75 : 0.6;
        var step = nv > 2 ? 1.55 : 2.3, low = (nv - 1) * step / 2;
        var prevDur = ei > 0 ? events[ei - 1].dur : 0;
        ev.stacked = stacked;
        ev.stackBottom = stacked ? low : 0;

        // J16/J08b: octave dots that fall between stacked digits (the upper
        // digit's low dots, the lower digit's high dots) need room; open
        // the stack by one dot step for each dot beyond the first.
        var lift = [0];
        if (stacked && pitched && !chord) {
            var unp = Math.floor((role === "bass" ? profile.unpointed.bass : profile.unpointed.melody) / 12) - 1;
            var octs = voices.map(function (n) { return spelledOctave(n.pitch, n.tpc) - unp; });
            for (var sv = 1; sv < voices.length; sv++) {
                var between = Math.max(0, -octs[sv]) + Math.max(0, octs[sv - 1]);
                lift.push(lift[sv - 1] + Math.max(0, between - 1) * STACK_DOT_STEP);
            }
        }

        voices.forEach(function (note, vi) {
            // Stacked digits straddle the single-note centre (J16).
            var y = stacked ? low - step * vi - lift[vi] : 0;
            var glyph = "0", octv = 0;
            if (pitched) {
                if (chord) {
                    // J09: X only for an existing strong attack: velocity at the
                    // profile threshold, or an accent when no velocity is set.
                    // X marks a stronger attack than the part's ordinary one:
                    // at the threshold and above the weakest attack, so a part
                    // played at one uniform velocity stays all x.
                    // When the part marks accents, those are the strong attacks
                    // and velocity is only playback shaping.
                    var vel = ev.velocity, weakest = measure.weakestVelocity;
                    var strong = !measure.accentMode && vel !== null && vel !== undefined
                                 && vel >= profile.chordStrongVelocity
                                 && (weakest === undefined || weakest === null || vel > weakest);
                    glyph = strong || ev.accent ? "X" : "x";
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
                    var cont = tiedIn ? continuationKind(t, d, measure.num, measure.den, prevDur) : "digit";
                    if (cont === "dash") {
                        glyph = "\u2013";
                        octv = 0;
                    } else if (cont === "dot") {
                        glyph = "\u00B7";
                        octv = 0;
                    } else {
                        var key = letter + oct, old = accidentals[key] || 0;
                        // A restated tied note keeps its pitch from the tie:
                        // no accidental is written again (standard practice).
                        if (alter !== old && !tiedIn) {
                            var mark = alter > 0 ? "♯" : alter < 0 ? "♭" : "♮";
                            if (Math.abs(alter) > 1) mark = alter > 0 ? "𝄪" : "𝄫";
                            items.push(text(t, "accidental", mark, -0.05, y - 1.25 * scale, 7 * scale, {family: FONT_MARK}));
                        }
                        accidentals[key] = alter;
                    }
                }
            }
            var isDash = glyph === "\u2013", isDot = glyph === "\u00B7";
            if (isDot) {
                // The tied remainder reads as the dot of a dotted value; it
                // takes no underline of its own.
                ev.continuationDot = true;
                items.push(text(t, "durationDot", glyph, ax, y + 0.4 * scale, 11.5 * scale, {family: FONT_MARK, bold: true}));
                return;
            }
            items.push(text(t, isDash ? "dash" : chord && pitched ? "rhythm" : pitched ? "digit" : "rest", glyph,
                            ax, y + (isDash ? 0.741 * scale : chord ? 1 : 0),
                            (isDash ? 13 : 12) * scale, {baseline: chord || isDash}));
            for (var j = 0; j < Math.abs(octv); j++) {
                var dy = octv > 0 ? (-1.3 - j * 0.48) : (1.6 + level * 0.4 + j * 0.48);
                var dotY = y + dy * scale;
                if (stacked && octv < 0 && vi > 0) {
                    // Upper digit's low dots: centred in the gap above the
                    // next digit down, not pushed down by the underlines.
                    dotY = y + step / 2 + 0.13 + j * STACK_DOT_STEP;
                } else if (stacked && octv > 0 && vi < voices.length - 1) {
                    // Lower digit's high dots: in the same gap, going up.
                    dotY = y - step / 2 + 0.13 - j * STACK_DOT_STEP;
                } else if (stacked && octv < 0 && level) {
                    // Bottom digit's low dots: below the stack's lowest
                    // underline with the single-note clearance (J08b).
                    dotY = low + 1.2 + (level - 1) * 0.4 + 0.68 + j * STACK_DOT_STEP;
                }
                items.push(text(t, "octaveDot", "•", ax + (OCTAVE_DOT_X[glyph] || 0.5) * scale,
                                dotY, 5 * scale, {family: FONT_MARK}));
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

    // Grace notes: small digits at the upper left of their main digit (J01a).
    events.forEach(function (ev) {
        var graces = ev.graces || [];
        graces.forEach(function (g, gi) {
            var note = g.notes.slice().sort(function (a, b) { return a.pitch - b.pitch; })[0];
            if (!note) return;
            var letter = tpcLetter(note.tpc), alter = tpcAlter(note.tpc);
            var base = role === "bass" ? profile.unpointed.bass : profile.unpointed.melody;
            var octv = spelledOctave(note.pitch, note.tpc) - (Math.floor(base / 12) - 1);
            var gx = ax - 0.75 * (graces.length - gi), gy = -1.35, digit = String(degree(letter));
            if (alter !== 0) items.push(text(ev.tick, "graceAccidental", alter > 0 ? "\u266F" : "\u266D", gx - 0.45, gy - 0.55, 5, {family: FONT_MARK}));
            items.push(text(ev.tick, "grace", digit, gx, gy, 7));
            for (var j = 0; j < Math.abs(octv); j++)
                items.push(text(ev.tick, "graceOctaveDot", "\u2022", gx + 0.25, gy + (octv > 0 ? -0.8 - j * 0.3 : 0.75 + j * 0.3), 3.5, {family: FONT_MARK}));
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
                if (ev.continuationDot) return;   // a dot, not a note: skip
                if ((LEVEL_BY_TYPE[ev.type] || 0) >= lv) run.push(ev);
                else if (run.length) { runs.push(run); run = []; }
            });
            if (run.length) runs.push(run);
            runs.forEach(function (r) {
                var a = r[0].tick, e = r.length > 1 ? r[r.length - 1].tick : a + 1;
                // Under a stack the line sits below its lowest digit.
                var bottom = chord ? 0 : Math.max.apply(null, r.map(function (ev) { return ev.stackBottom || 0; }));
                lines.push({start: a, end: e, level: lv, y: (bottom ? bottom + 1.2 : 1.32) + (lv - 1) * 0.4});
            });
        }
    }
    return {items: items, lines: lines, warnings: warnings};
}

// Several voices on one numbered staff ("numbered means all numbered"):
//   same rhythm in every voice -> one event list with all pitches, shown as
//                                 stacked digits (J16) or ⑧ (J20);
//   different rhythms          -> two rows: voice 1 above, the other voices
//                                 below, each with its own lines (J16 sizes).
// measure.voices: [events of voice 1, events of voice 2, ...].
function sameRhythm(a, b) {
    if (a.length !== b.length) return false;
    for (var i = 0; i < a.length; i++)
        if (a[i].tick !== b[i].tick || a[i].dur !== b[i].dur || a[i].rest !== b[i].rest) return false;
    return true;
}

function mergeVoices(voices) {
    var base = voices[0].map(function (ev) {
        var copy = {};
        for (var k in ev) copy[k] = ev[k];
        copy.notes = ev.notes.slice();
        return copy;
    });
    for (var v = 1; v < voices.length; v++)
        voices[v].forEach(function (ev, i) {
            base[i].notes = base[i].notes.concat(ev.notes);
            base[i].tieIn = base[i].tieIn || ev.tieIn;
            base[i].accent = base[i].accent || ev.accent;
            if (ev.velocity !== null && ev.velocity !== undefined)
                base[i].velocity = Math.max(base[i].velocity || 0, ev.velocity);
        });
    return base;
}

function shiftPlan(plan, dy, scale, ax) {
    plan.items.forEach(function (it) {
        it.x = ax + (it.x - ax) * scale;
        it.y = dy + it.y * scale;
        it.size = it.size * scale;
    });
    plan.lines.forEach(function (l) { l.y = dy + l.y * scale; });
    return plan;
}

function planStaffMeasure(measure, role, profile) {
    profile = profile || DEFAULT_PROFILE;
    var voices = (measure.voices || [measure.events]).filter(function (v) {
        return v.some(function (ev) { return !ev.rest; });
    });
    if (role === "chord" || voices.length <= 1) {
        var single = planMeasure(measure, role, profile);
        single.events = measure.events;
        return single;
    }
    var same = voices.every(function (v) { return sameRhythm(voices[0], v); });
    var copy = function (events) {
        var m = {};
        for (var k in measure) m[k] = measure[k];
        m.events = events;
        return m;
    };
    if (same) {
        var mergedEvents = mergeVoices(voices);
        var merged = planMeasure(copy(mergedEvents), role, profile);
        merged.mode = "merged";
        merged.events = mergedEvents;
        return merged;
    }
    var lower = voices.slice(1).every(function (v) { return sameRhythm(voices[1], v); })
              ? mergeVoices(voices.slice(1)) : voices[1];
    var top = shiftPlan(planMeasure(copy(voices[0]), role, profile), -1.15, 0.75, profile.anchorX);
    var bottom = shiftPlan(planMeasure(copy(lower), role, profile), 1.45, 0.75, profile.anchorX);
    var warnings = top.warnings.concat(bottom.warnings);
    if (voices.length > 2 && lower === voices[1]) warnings.push("voices 3-4 differ from voice 2; only voices 1-2 are numbered");
    return {items: top.items.concat(bottom.items), lines: top.lines.concat(bottom.lines),
            warnings: warnings, mode: "rows", events: voices[0]};
}

// Role from a MuseScore instrument id and the part's names; null means
// "leave as staff notation". Names decide first: HarpScore and earlier
// arrangements use chord/bass harmonica names on concertina, harmonica or
// melodica sounds, and chromatic parts appear as C H. 1, Chromatic H. I,
// Chromonica II, CHR. 3, 1st., Part I, H. 2 ...
function roleForPart(id, names) {
    id = String(id || "");
    var label = (names || []).join(" ");
    if (/glass/i.test(id) || /glass/i.test(label)) return null;
    if (/\bchord/i.test(label) || /chordet|chord-harmonica/.test(id)) return "chord";
    if (/^bass-harmonica/.test(id) || /\bDB\s*H\.|\bD\.?\s*Bass\b|double\s*bass|\bbass\b/i.test(label)) return "bass";
    if (/harmonica|melodica/.test(id)) return "melody";
    if (/harmonica|chromatic|chromonica|\bCHR\.|\bC H\.|\bH\.\s*(\d+|[IVX]+)\b|\b\d+(st|nd|rd|th)\b|\bpart\s+([IVX]+|\d+)\b|tremolo/i.test(label)) return "melody";
    return null;
}

// Chord symbol text for the numbered chord part: real accidental glyphs and
// a degree sign for diminished sevenths, as in the validated layouts.
function chordSymbolText(text) {
    var t = String(text || "").replace(/<[^>]*>/g, "").trim();
    if (!t) return "";
    return t.replace(/(^|\/)([A-G])[ \u00a0]*([#b♯♭])[ \u00a0]*/g, "$1$2$3")
            .replace(/dim7/g, "\u00B07")
            .replace(/([A-G])#/g, "$1\u266F").replace(/([A-G])b/g, "$1\u266D")
            .replace(/#(\d)/g, "\u266F$1").replace(/b(\d)/g, "\u266D$1");
}

function chordSymbolMarkup(label) {
    // MuseScore ships FreeSans. Its accidentals have narrower side
    // bearings than Avenir Next's fallback, so they sit against the root.
    var escaped = label.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    if (!/[♯♭]/.test(label)) return escaped;
    var letters = '<font face="Avenir Next"/>';
    return letters + escaped.replace(/[♯♭]+/g, '<font face="FreeSans"/>$&' + letters);
}

function timeSigLabel(num, den) {
    return num + "/" + den;
}

// J13. On short scores without a full reference page, reserve one fifth
// of the usable page for the title. Never push music up into a tall title.
function quintetOpeningTop(current, reference, top, bottom) {
    var target = reference > 0 ? reference : top + (bottom - top) / 5;
    return isFinite(target) ? Math.max(current, target) : current;
}

// Signed changes to the intervals between starts. Positive widens the
// opening page, negative widens the reference, never reducing clearance.
function quintetIntervals(opening, reference) {
    return opening.slice(1).map(function (y, i) {
        return reference[i + 1] - reference[i] - (y - opening[i]);
    });
}

// A spacer sets a minimum. Justification can leave the rendered interval
// unchanged for several trials. Keep that fitting bound even on a plateau.
// measure returns the signed remaining distance, or null on a page spill.
function fitSystemGap(base, minimum, gap, delta, measure) {
    var low = delta > 0 ? base : minimum;
    var high = delta > 0 ? Math.max(base, gap) + delta : base;
    var trial = delta > 0 ? high : Math.max(low, base + delta);
    var best = base, error = Math.abs(delta);
    for (var n = 0; n < 15 && high - low > 0.001; n++) {
        var remaining = measure(trial);
        if (remaining !== null && Math.abs(remaining) < error) {
            error = Math.abs(remaining);
            best = trial;
            if (error < 0.005) break;
        }
        if (remaining === null || remaining < 0) high = trial;
        else low = trial;
        // Correct a known offset directly once, then bisect even if
        // multiple smaller trials all have the same rendered height.
        var next = remaining === null ? high : trial + remaining;
        trial = n === 0 && next > low && next < high ? next : (low + high) / 2;
    }
    return best;
}

// J12a. Reflow a run of explicitly grouped systems in one meter. Count
// shared columns once. A dense system gives up one bar, and a lighter
// system takes at most one. Commit only a complete redistribution.
function reflowEighths(rows) {
    var counts = rows.map(function (r) { return r.count; });
    function tight(r) {
        return r.count > 4 && r.eighths * 4 >= 3 * r.count && r.width < 3 * r.columns;
    }
    for (var i = 0; i < rows.length; i++) {
        if (!tight(rows[i])) continue;
        var end = i;
        while (end < rows.length && tight(rows[end])) end++;
        var needed = end - i, receivers = [];
        // Keep transfers local. Allow at least 5.6 spaces per column
        // after adding a regular bar to a predominantly quarter-note row.
        for (var j = end; j < rows.length && j < end + 3 && !tight(rows[j]); j++) {
            var row = rows[j];
            if (row.width >= 5.6 * (row.columns + row.beats)) receivers.push(j);
        }
        if (receivers.length >= needed) {
            receivers.sort(function (a, b) {
                return rows[a].columns / rows[a].width - rows[b].columns / rows[b].width;
            });
            // There are at most three candidates. Try subsets in density
            // order, checking even the rows that only pass bars along.
            for (var mask = 1; mask < (1 << receivers.length); mask++) {
                var chosen = receivers.filter(function (_, n) { return mask & (1 << n); });
                if (chosen.length !== needed) continue;
                var plan = counts.slice(), bars = [];
                for (var k = 0; k < needed; k++) {
                    plan[i + k]--;
                    plan[chosen[k]]++;
                }
                var last = Math.max.apply(null, chosen);
                for (j = i; j <= last; j++) bars = bars.concat(rows[j].bars);
                // Budget 5.6 per beat or 3 per dense column in each slice.
                var offset = 0, fits = true;
                for (j = i; j <= last; j++) {
                    var width = 0;
                    for (k = 0; k < plan[j]; k++)
                        width += Math.max(5.6 * rows[j].beats, 3 * bars[offset++].columns);
                    if (j >= end && width > rows[j].width) fits = false;
                }
                if (fits) { counts = plan; break; }
            }
        }
        i = end - 1;
    }
    return counts;
}

// A bar's share follows its printed columns. The ratio corrects the
// renderer’s existing width while leaving its rhythmic spacing in place.
function measureStretchPlan(bars, printLayout) {
    if (bars.length < 2 || bars.some(function (bar) { return !(bar.width > 0 && bar.ink > 0 && bar.stretch > 0); }))
        return bars.map(function (bar) { return bar.stretch; });
    var width = 0, ink = 0;
    bars.forEach(function (bar) { width += bar.width; ink += bar.ink; });
    var ratios = bars.map(function (bar) {
        return Math.max(bar.ink, width * bar.ink / ink) / bar.width;
    });
    if (!ratios.some(function (ratio) { return ratio < 0.92; }) ||
            !ratios.some(function (ratio) { return ratio > 1.08; }))
        return bars.map(function (bar) { return bar.stretch; });
    return bars.map(function (bar, index) {
        var ratio = ratios[index];
        if (!printLayout && Math.abs(ratio - 1) < 0.08) return bar.stretch;
        // MuseScore applies stretch only to the flexible portion of a bar.
        // Compensate for fixed margins when the print preset has locked wraps.
        if (printLayout) ratio = Math.pow(ratio, 1.55);
        return Math.max(0.1, Math.min(10, bar.stretch * Math.max(0.55, Math.min(1.8, ratio))));
    });
}

// Rendered row ends are zero-based indices, user-facing systems start at 1.
// Moving one boundary leaves the following system's end (and all others) intact.
function layoutRows(ends, moves, pageSizes) {
    var rows = ends.slice();
    moves.forEach(function (move) {
        var i = move[0] - 1, delta = move[1];
        if (i < 0 || i + 1 >= rows.length || Math.abs(delta) !== 1)
            throw new Error("move needs two adjacent systems and a change of +1 or -1");
        var next = rows[i] + delta;
        if (next <= (i ? rows[i - 1] : -1) || next >= rows[i + 1])
            throw new Error("move would leave an empty system");
        rows[i] = next;
    });
    var pages = [];
    if (pageSizes.length) {
        if (pageSizes.some(function (n) { return !(n > 0 && n === Math.floor(n)); }))
            throw new Error("systems per page must be positive integers");
        for (var n = 0, p = 0; n < rows.length; p++) {
            n += pageSizes[Math.min(p, pageSizes.length - 1)];
            if (n < rows.length) pages.push(n);
        }
    }
    return {ends: rows, pages: pages};
}

// J02a. Work in rendered staff spaces. The diagonal of 4 and the rounded
// shoulder of 6 leave an open upper-left corner on Avenir Next digits.
function accidentalShift(mark, digit, label) {
    var height = digit.b - digit.t;
    if (!(height > 0 && mark.r > mark.l) || mark.b <= digit.t) return 0;
    var corner = (label === "4" || label === "6" ? 0.21 :
                  label === "7" ? 0 : label === "2" ? 0.075 : 0.05) * height;
    return Math.max(0, mark.r + 0.12 * height - digit.l - corner);
}

// J10. A dynamic belongs to its musical onset. Only a symbol at that
// onset can pull it sideways. Otherwise borrow the row's height, not
// another beat's horizontal position. All coordinates are in page sp.
function chordDynamicSlot(box, tick, names, bar, ink, peers) {
    var w = box.r - box.l, h = box.b - box.t;
    var match = names.filter(function (n) { return n.tick === tick; });
    if (!(w > 0 && h > 0 && bar.r - bar.l > w + 0.6) || !names.length || match.length > 1) return null;
    var name = match.length ? match[0] : names.reduce(function (a, b) {
        return Math.abs(a.tick - tick) <= Math.abs(b.tick - tick) ? a : b;
    });
    var y = (name.t + name.b - h) / 2;
    function clear(b, x) {
        return b.r <= x - 0.2 || b.l >= x + w + 0.2 || b.b <= y - 0.1 || b.t >= y + h + 0.1;
    }
    // Reserve other dynamics too, including those not yet laid out.
    // An empty slot on the far side of a later dynamic is unusable.
    function free(x) {
        return x >= bar.l + 0.3 && x + w <= bar.r - 0.3 &&
            ink.every(function (b) { return clear(b, x); }) &&
            peers.every(function (b) {
                if (b.tick < tick && b.l >= x + w) return false;
                if (b.tick > tick && b.r <= x) return false;
                return clear(b, x);
            });
    }
    var slots = match.length ? [name.l - 0.8 - w, name.r + 0.8] : [box.l];
    for (var i = 0; i < slots.length; i++) {
        var x = slots[i];
        if (free(x)) return {l: x, r: x + w, t: y, b: y + h};
    }
    return null;
}

// J32b. Trim the drawing from either end without changing the musical range.
function hairpinTrim(box, start, end, gap) {
    var left = start ? Math.max(0, start.r + gap - box.l) : 0;
    var right = end ? Math.max(0, box.r + gap - end.l) : 0;
    if (left + right + 1 > box.r - box.l) return null;
    return {left: left, right: right};
}

function barlineShift(left, right) {
    if (!isFinite(left + right) || left + right < 0.8) return 0;
    return Math.max(-2.5, Math.min(2.5, (right - left) / 2));
}

// J03b. Use one grid for all parts. Reject incomplete beats, subdivisions
// and native mixed notation before changing any segment.
function quarterGrid(ticks, length, denominator) {
    if (denominator !== 4 || ticks.length < 2 || length !== ticks.length * 480) return false;
    return ticks.every(function (tick, i) { return tick === i * 480; });
}

// An ornament or subdivision in the last beat should not affect the
// distances between earlier beats. Count the onset of that last beat too.
function regularRun(ticks, length) {
    var beat = TICKS_PER_QUARTER, last = length - beat;
    if (last < 2 * beat || !ticks.length || ticks[0] !== 0) return null;
    var step = ticks[1];
    if (step !== beat && step !== beat / 2) return null;
    var end = last / step;
    for (var i = 1; i <= end; i++) if (ticks[i] !== i * step) return null;
    if (ticks[end + 1] === last + step && ticks.length === end + 2) end++;
    if (end === ticks.length - 1 && (step === beat || ticks[end] + step !== length)) return null;
    return {count: end + 1, eighths: step === beat / 2};
}

// Reuse a wide initial margin on dense eighths. Leave a small extra
// separation between underline groups. For quarters, use the local beat
// distance where available. Dampen the feedback as the other bars reflow.
function runCorrection(gaps, run, beat) {
    var count = run.count - 1;
    var span = gaps.slice(1, count + 1).reduce(function (a, b) { return a + b; }, 0);
    var spare = run.eighths ? Math.min(Math.max(0, gaps[0] - 2.55),
                                        Math.max(0, 2.65 * count - span)) : 0;
    var groupGap = run.eighths ? 0.24 : 0;
    var step = (span + spare - groupGap * Math.floor(count / 2)) / count;
    if (!run.eighths && beat > 0) step = beat;
    return gaps.slice(0, -1).map(function (gap, i) {
        if (i === 0) return -spare;
        if (i > count) {
            if (run.eighths || !beat) return 0;
            var subdivisions = gaps.length - 1 - count;
            return 0.5 * Math.max(0, beat * 1.5 / subdivisions - gap);
        }
        return (step + (i % 2 === 0 ? groupGap : 0) - gap) * (run.eighths ? 1 : 0.45);
    });
}

// Measured feedback for MuseScore's duration-dependent spacing. Each leading
// space changes the interval before its column. Stretch controls the tail.
function quarterCorrection(gaps, width, stretch, uniformRow) {
    var beat = width / (gaps.length - 1), last = gaps[gaps.length - 1];
    if (gaps.length < 3 || !(beat > 0 && isFinite(beat) && stretch > 0) ||
            gaps.some(function (gap) { return !isFinite(gap) || gap <= 0; })) return null;
    // A long trailing space must never force the first digit onto the barline.
    var first = uniformRow ? Math.max(beat * 0.3, Math.min(beat * 0.7, beat - last)) : beat / 2;
    var leading = gaps.slice(0, -1).map(function (gap, i) {
        return ((i ? beat : first) - gap) * 0.94;
    });
    return {leading: leading, stretch: uniformRow ? 1 :
        Math.min(2.2, Math.max(0.41, stretch + 0.48 * (beat / 2 - last) / beat))};
}

// Pitch cues above a *visible* staff. Rhythm, including continuations, belongs
// entirely to the native score. A tied note need not suppress its new neighbour.
function pitchLabels(notes, role, profile, accidentals) {
    if (role !== "melody" && role !== "bass") return [];
    var base = Math.floor(profile.unpointed[role] / 12) - 1;
    var labels = notes.filter(function (n) { return !n.tieIn && n.visible !== false; })
        .sort(function (a, b) { return b.pitch - a.pitch; })
        .map(function (n) {
            var letter = tpcLetter(n.tpc), oct = spelledOctave(n.pitch, n.tpc);
            var key = letter + oct, alter = tpcAlter(n.tpc);
            var mark = alter === (accidentals[key] || 0) ? "" :
                       ({"-2": "𝄫", "-1": "♭", "0": "♮", "1": "♯", "2": "𝄪"})[alter];
            accidentals[key] = alter;
            return {digit: String(degree(letter)), mark: mark, octave: oct - base};
        });
    if (labels.length === 2 && labels[0].digit === labels[1].digit &&
            labels[0].octave === labels[1].octave + 1 && isOctavePair(notes)) {
        labels[1].doubleOctave = true;
        labels[1].mark = labels[1].mark || labels[0].mark;
        return [labels[1]];
    }
    return labels;
}
