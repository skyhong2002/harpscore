"""Entertainer duet's verified November 2026 display revision.

These engraving offsets belong to this piece and renderer trial. Native notes,
tie chains and musical timestamps are left intact; this is not a general
numbered-notation converter.
"""
from collections import defaultdict
from fractions import Fraction as F
from notation import el, put, loc, octave_pair


def apply_numbered_revision(root, music):
    staves = root.findall('Score/Staff')
    for staff, part in zip(staves, music['parts']):
        chains = {}
        for mi, bar in enumerate(part['measures']):
            for event in bar:
                if octave_pair(event['pitches']):
                    chains.setdefault(event['source_start'], []).append(
                        (mi, F(event['onset']), F(event['duration'])))
        additions = defaultdict(list)
        for chain in chains.values():
            am, at, _ = chain[0]
            bm, bt, bd = chain[-1]
            bt += bd
            start = el('Spanner', type='TextLine')
            line = put(start, 'TextLine')
            for tag, value in [('placement', 'above'), ('lineStyle', 'dashed'),
                               ('lineWidth', .11), ('beginText', '⑧'), ('continueText', '⑧'),
                               ('beginFontFace', 'Avenir Next'), ('continueFontFace', 'Avenir Next'),
                               ('beginFontSize', 10), ('continueFontSize', 10),
                               ('beginHookType', 1), ('endHookType', 1),
                               ('beginHookHeight', .6), ('endHookHeight', .6), ('autoplace', 0)]:
                put(line, tag, value)
            put(line, 'offset', x=0, y=-4.3)
            # The generated segment needs its own offset: setting only the
            # parent left the dashed guide intersecting the native tie.
            segment = put(line, 'Segment')
            put(segment, 'subtype', 0)
            put(segment, 'offset', x=0, y=-4.3)
            put(segment, 'off2', x=0, y=0)
            put(segment, 'autoplace', 0)
            target = put(put(start, 'next'), 'location')
            put(target, 'measures', bm-am)
            put(target, 'fractions', (bt-at)/4)
            end = el('Spanner', type='TextLine')
            previous = put(put(end, 'prev'), 'location')
            put(previous, 'measures', am-bm)
            put(previous, 'fractions', (at-bt)/4)
            additions[am].append((at, start))
            additions[bm].append((bt, end))
        for mi, items in additions.items():
            voice = staff.findall('Measure')[mi].find('voice')
            at = F(4)
            for tick, node in sorted(items, key=lambda item: item[0]):
                if tick != at:
                    voice.append(loc(tick-at))
                voice.append(node)
                at = tick
            if at != 4:
                voice.append(loc(4-at))

    # Separately checked in the actual renderer: opening tempo above the meter;
    # bar 68 H1's mf clear of H2's octave-range end hook, at the original beat.
    staves[0].find('Measure/voice/Tempo/offset').set('y', '-4.8')
    dynamic = staves[0].findall('Measure')[67].find('voice/Dynamic')
    assert dynamic is not None and dynamic.findtext('subtype') == 'mf'
    dynamic.find('offset').set('x', '1')
    # D's rehearsal box touched the preceding system's mf descender.
    # Keep the mark at bar 121 and move its box horizontally into clear space.
    rehearsal = staves[0].findall('Measure')[120].find('voice/RehearsalMark')
    assert rehearsal is not None and rehearsal.findtext('text') == 'D'
    rehearsal.find('offset').set('x', '3')
