// Place pitch labels in existing white space. Distances are in staff spaces.
// The normal window supplies MuseScore boxes. The batch adapter can also
// supply the printed page as packed 1-bit rows, most useful for sloped beams.
function inkBands(row, left, right, upper, lower) {
    var bands = [], page = row.page;
    if (page) {
        var px = row.px, x0 = Math.floor(left*px), x1 = Math.ceil(right*px);
        var stride = Math.ceil(page.width/8)*2, first = Math.floor(x0/4), last = Math.ceil(x1/4);
        var start = -1, end = Math.ceil(lower*px);
        for (var y = Math.floor(upper*px); y <= end; y++) {
            var occupied = false;
            if (y < end) for (var z=first; z<last; z++) {
                var nibble = parseInt(page.bits.charAt(y*stride+z),16);
                if (z === first) nibble &= 15 >> (x0%4);
                if (z === last-1 && x1%4) nibble &= 15 << (4-x1%4);
                if (nibble) { occupied = true; break; }
            }
            if (occupied && start < 0) start = y;
            if (!occupied && start >= 0) {
                bands.push([start/px, y/px]);
                start = -1;
            }
        }
    } else {
        for (var i=0; i<row.ink.length; i++) {
            var b = row.ink[i];
            if (b.r >= left && b.l <= right && b.t < lower && b.b > upper)
                bands.push([b.t,b.b]);
        }
        bands.sort(function (a,b) {return a[0]-b[0];});
    }
    return bands;
}

// Each chord has one main baseline. Octave dots extend its ink but do not
// bounce the digits up and down within a run.
function metrics(item) {
    var above = Math.max(item.labels[0].mark ? 1.69 : 1.48, 1.42 + 0.46*Math.max(0,item.labels[0].octave));
    var below = 0.06, accidental = false;
    for (var j=0; j<item.labels.length; j++) {
        var l = item.labels[j];
        if (l.mark) accidental = true;
        below += 0.46*Math.max(0,-l.octave);
        if (j) below += 1.65 + 0.46*Math.max(0,l.octave);
    }
    return {above:above, below:below, left:accidental ? 1.1 : 0.46, right:0.46};
}

function candidates(row, item, minX, maxX, tight, previousRight) {
    var result = [], m = metrics(item), stack = item.labels.length>1;
    var upper = Math.max(item.ceiling, item.y-8.2), lower = item.y-0.23;
    var scales = stack ? [0.82,0.73,0.65,0.6] : [1,0.91,0.81,0.73,0.67];
    var shifts = [0, -0.36, 0.36, -0.72, 0.72, -1.1, 1.1, -1.4, 1.4, -1.72, 1.72, -2.06, 2.06, -2.4, 2.4];
    var pad = tight ? 0.105 : 0.25;
    if (tight) {
        scales = [0.79,0.73,0.67,0.62,0.59];
        shifts = [0];
        for (var d=1; d<=30; d++) shifts.push(-d/10,d/10);
        minX -= 0.45;
        maxX += 0.45;
    }
    for (var s=0; s<scales.length; s++) {
        var scale = scales[s];
        if (tight && s===scales.length-1) { lower = item.y-0.15; pad=0.08; }
        for (var k=0; k<shifts.length; k++) {
            var dx = shifts[k], x = item.x + dx;
            // An accidental reaches left of the digit even when dx is zero.
            if (previousRight !== undefined && x-m.left*scale < previousRight) continue;
            if ((dx<0 && x-m.left*scale<minX) || (dx>0 && x+m.right*scale>maxX)) continue;
            var bands = inkBands(row,x-m.left*scale-pad,x+m.right*scale+pad,upper,lower);
            var top = upper;
            for (var i=0; i<=bands.length; i++) {
                var bottom = i<bands.length ? bands[i][0]-pad : lower;
                var a = top+m.above*scale, b = bottom-m.below*scale;
                if (b>=a) {
                    result.push({a:a, b:b, cost:Math.abs(dx)*3.8 + s*1.45, scale:scale, dx:dx});
                }
                if (i<bands.length) top = Math.max(top,bands[i][1]+pad);
            }
            if (result.length && k===0 && s===0 && result[result.length-1].b>item.y-3.7) return result;
        }
        if (result.length && s>0) break;
    }
    return result;
}

function placePitchRow(row, group) {
    var i, j;
    for (i=0; i<group.length; i++) {
        var e=group[i];
        e.minX = i ? (group[i-1].x+e.x)/2+0.07 : e.x-3.5;
        e.maxX = i+1<group.length ? (group[i+1].x+e.x)/2-0.07 : e.x+3.5;
        e.slots = candidates(row,e,e.minX,e.maxX,false);
        if (!e.slots.length) e.slots = candidates(row,e,e.minX,e.maxX,true);
        e.preferred = e.y-1.23;
        if (e.slots.length) e.preferred = Math.min(e.preferred,Math.max.apply(null,e.slots.map(function(q){return q.b;})));
    }
    for (i=0; i<group.length; i++) {
        var item=group[i], target=item.preferred;
        for (j=Math.max(0,i-4); j<=Math.min(group.length-1,i+4); j++)
            if (group[j].bar===item.bar && Math.abs(group[j].x-item.x)<24)
                target = Math.min(target,group[j].preferred);
        var best = Infinity;
        var left = metrics(item).left;
        var prev = i ? group[i-1] : null;
        var edge = prev ? prev.x+prev.shift+0.46*prev.scale+0.08 : -Infinity;
        if (left>0.46 && item.x-left<edge) {
            var clear = candidates(row,item,item.minX,item.maxX,false,edge);
            if (!clear.length) clear = candidates(row,item,item.minX,item.maxX,true,edge);
            if (clear.length) item.slots = clear;
        }
        // If a beam cuts one number off from the run, try the smaller
        // clearances above the beam before dropping it below the beam.
        if (item.slots.length && item.slots.every(function(q){return q.a>target+2.4;})) {
            var aligned = candidates(row,item,item.minX,item.maxX,true,edge).filter(function(q){
                return q.a<=target+0.7 && q.b>=target-0.7 && Math.abs(q.dx)<=0.6;
            });
            if (aligned.length) item.slots = aligned;
        }
        for (var slot of item.slots) {
            var baseline = Math.max(slot.a,Math.min(slot.b,target));
            var cost = slot.cost+Math.abs(baseline-target)+0.55*Math.max(0,item.y-baseline-2.4);
            if (cost < best) {
                best=cost;
                item.baseline=baseline-item.y;
                item.scale=slot.scale;
                item.shift=slot.dx;
            }
        }
        if (!item.slots.length) {
            item.scale=item.labels.length>1 ? 0.65 : 0.73;
            item.baseline=-1.45;
            item.shift=0;
            item.tight=true;
        }
        delete item.slots;
    }
}

// For parts with space reserved between the music and the directions, use
// one uninterrupted baseline per system. Look across rests and between
// attacks as well, so even the gaps in an ottava line keep their clearance.
function placePitchLine(row, group, size) {
    var scale = size/9, above = 0, below = 0, pad = 0.38;
    var left = Infinity, right = -Infinity, top = group[0].y;
    var edges = group.map(metrics);
    for (var i=0; i<group.length; i++) {
        var m=edges[i], e=group[i];
        above = Math.max(above,m.above*scale);
        below = Math.max(below,m.below*scale);
        left = Math.min(left,e.x-m.left*scale);
        right = Math.max(right,e.x+m.right*scale);
    }
    var upper = Math.max(group[0].ceiling,top-12), lower = top-0.45;
    var bands = inkBands(row,left-pad,right+pad,upper,lower);
    var start=upper, baseline=null;
    for (var j=0; j<=bands.length; j++) {
        var end=j<bands.length ? bands[j][0] : lower;
        var y=Math.min(top-1.55,end-below-pad);
        if (y-above >= start+pad) baseline=y;
        if (j<bands.length) start=Math.max(start,bands[j][1]);
    }
    if (baseline===null) return false;
    for (var i=0; i<group.length; i++) {
        var e=group[i];
        e.baseline=baseline-e.y;
        e.scale=scale;
        e.shift=0;
        if (i) {
            var prev=group[i-1], width=edges[i-1].right+edges[i].left;
            var room=e.x-prev.x-0.10;
            if (room<width*scale) {
                var requiredScale=room/width;
                var fit=Math.max(0.8,requiredScale);
                prev.scale=Math.min(prev.scale,fit);
                e.scale=fit;
                if (requiredScale<0.8) e.tight=true;
            }
        }
    }
    return true;
}

// Bare instrument names and prefixed player directions use the same lane.
// Italics alone are ambiguous: tempo and character text may use them too.
function isPitchCue(text) {
    if (/^(?:one|two)(?:$|\s*[,·])|^(?:lead|reply|solo)\s*·\s*\S/i.test(text)) return true;
    return /^(?:harps?|piano|voice|strings|violins?|violas?|cellos?|harpsichord)$/i.test(text) ||
           /^(?:flutes?|piccolos?|oboes?|clarinets?|bassoons?|horns?|trumpets?|trombones?|tubas?|recorders?|tin whistle)$/i.test(text) ||
           /^(?:(?:alto |tenor |soprano |baritone )?sax(?:ophone)?|marimba|vibraphone|(?:e\. |electric )?(?:guitar|bass)|percussion|erhu|taiko)$/i.test(text);
}

// Work on the final engraved boxes. In particular, the left edge of an
// attack can be a sharp, and its highest ink can be an octave dot.
function fitPlayerCues(ink, left) {
    var changes = [], moved = [], digits = ink.filter(function (b) { return b.pitch; });
    function shift(b, dx, dy) {
        if (Math.abs(dx)<0.001 && Math.abs(dy)<0.001) return;
        changes.push({box:b, dx:dx, dy:dy});
        b.l+=dx; b.r+=dx; b.t+=dy; b.b+=dy;
    }
    function overlaps(a,b,pad) {
        return a.l < b.r+pad && a.r > b.l-pad && a.t < b.b+pad && a.b > b.t-pad;
    }
    for (var cue of ink) {
        if (!cue.cue) continue;
        var attack = digits.filter(function (b) { return b.staff===cue.staff && b.tick===cue.tick; });
        var main = attack.filter(function (b) { return /^[1-7]$/.test(b.pitch); });
        if (!main.length) continue;
        var edge = Math.min.apply(null,attack.map(function (b) { return b.l; }));
        var first = main.reduce(function (a,b) { return a.t < b.t ? a : b; });
        var height=cue.b-cue.t, width=cue.r-cue.l;
        var gap = Math.max(0.65,(first.b-first.t)*0.45);
        var right=edge-gap, top=(first.t+first.b-height)/2;
        var slot={l:right-width, r:right, t:top, b:top+height};
        // A cue must be closer to its own attack than to the previous one.
        if (slot.l < left || ink.some(function (b) {
            return b!==cue && overlaps(slot,b,b.pitch && b.tick<cue.tick ? gap+0.15 : 0.32);
        })) continue;
        // A section may start with rests. Its heading can precede the cue
        // by one or more bars, but only up to the first printed attack.
        var firstAttack=!digits.some(function (b) { return b.staff===cue.staff && b.tick<cue.tick; });
        moved.push({staff:cue.staff, y:cue.t, bar:cue.bar, firstAttack:firstAttack});
        shift(cue,slot.l-cue.l,slot.t-cue.t);
    }

    // Bring a section's aligned heading, tempo and expression down together
    // when a whole line of directions has become vacant. Never move a single
    // item independently or change the text's horizontal attachment.
    for (var old of moved) {
        var heads=ink.filter(function (b) {
            return b.heading && b.staff===old.staff && b.b<old.y &&
                   (b.bar===old.bar || (old.firstAttack && b.bar<old.bar));
        });
        if (!heads.length) continue;
        var bottom=Math.max.apply(null,heads.map(function (b) { return b.b; }));
        var line=heads.filter(function (b) { return b.b>bottom-0.9; });
        if (line.length<2) continue;
        var room=Infinity;
        for (var h of line) for (var other of ink) {
            if (line.indexOf(other)>=0 || other.b<=h.t || other.l>=h.r+0.45 || other.r<=h.l-0.45) continue;
            room=Math.min(room,other.t-h.b-0.85);
        }
        if (room>0.15 && isFinite(room)) for (var h of line) shift(h,0,room);
    }
    return changes;
}

// Compare the two systems at the same horizontal position. A low dynamic
// can sit beside a heading, but must never be squeezed into it.
function reclaimedSpace(previous, current, changes) {
    var room=Infinity, saving=0;
    for (var c of changes) saving=Math.max(saving,c.dy);
    for (var a of current) for (var b of previous) {
        if (a.r+0.7 < b.l || b.r+0.7 < a.l) continue;
        room=Math.min(room,a.t-b.b-1.25);
    }
    return Math.max(0,Math.min(room,saving));
}
