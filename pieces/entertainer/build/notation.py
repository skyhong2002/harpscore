"""Native MuseScore notation for the explicit public-domain Entertainer arrangement.

This supports this arrangement's monophonic lines/chord attacks and explicit durations;
it does not parse arbitrary scores or transcribe audio. The same event list feeds
both editions. All graphic overlays must be rebuilt after musical edits.
"""
from collections import defaultdict
from fractions import Fraction as F
from copy import deepcopy
import xml.etree.ElementTree as E
from arrange import TITLE, HARMONIES, MEASURE_BEATS, SECTION_MARKS, KEY_CHANGES, midi, tpc
from pathlib import Path

VALUES={'whole':F(4),'half':F(2),'quarter':F(1),'eighth':F(1,2),'16th':F(1,4)}

def el(tag,value=None,**attrs):
    n=E.Element(tag,{k:str(v) for k,v in attrs.items()})
    if value is not None:
        # MuseScore's location reader treats a bare integer as ticks/1024,
        # not whole-note units. Keep /1 for integral forward/backward moves.
        if tag=='fractions':
            fraction=F(value)
            n.text=f'{fraction.numerator}/{fraction.denominator}'
        else:n.text=str(value)
    return n

def put(p,tag,value=None,**attrs):
    n=el(tag,value,**attrs);p.append(n);return n

def setv(p,tag,value):
    n=p.find(tag)
    if n is None:n=put(p,tag)
    n.text=str(value);return n

def loc(beats):
    n=el('location');put(n,'fractions',F(beats)/4);put(n,'timeTick',1);return n

def spelling(d):
    for kind,base in VALUES.items():
        for dots in [0,1]:
            if base*(F(3,2) if dots else 1)==d:return kind,dots
    raise ValueError(f'Unsupported study duration: {d}')

def pieces(event):
    t=F(event['onset']);remaining=F(event['duration']);result=[]
    while remaining:
        # Keep a visible beat boundary for syncopated short-note passages.
        limit=min(remaining,2-t%2) if t%2 else remaining
        choices=[(base*(F(3,2) if dot else 1),kind,dot) for kind,base in VALUES.items() for dot in [0,1]]
        length,kind,dots=max(x for x in choices if x[0]<=limit)
        result.append({**event,'t':t,'d':length,'kind':kind,'dots':dots})
        t+=length;remaining-=length
    return result

def prepare_parts(measures):
    rows=[[p for e in es for p in pieces(e)] for es in measures]
    flattened=[(mi,p)for mi,ps in enumerate(rows)for p in ps]
    for i,(mi,p)in enumerate(flattened):
        p['tie_in']=False;p['tie_out']=False
        for key,j in [('prev',i-1),('next',i+1)]:
            if 0<=j<len(flattened):
                mj,q=flattened[j]
                linked=bool(p['pitches'] and p['pitches']==q['pitches'] and p['source_start']==q['source_start'])
                if linked:
                    p['tie_in' if key=='prev' else 'tie_out']=True
                    p['tie_'+key+'_d']=q['d'];p[key+'_measures']=mj-mi
                    p[key+'_fractions']=(q['t']-p['t'])/4;p[key+'_t']=q['t']
    return rows

def dynamic(value):
    n=el('Dynamic');put(n,'subtype',value);put(n,'velocity',0);put(n,'direction','down')
    return n

def tie(note,piece):
    if piece['tie_out']:
        sp=put(note,'Spanner',type='Tie');put(sp,'Tie')
        target=put(put(sp,'next'),'location');put(target,'measures',piece['next_measures']);put(target,'fractions',piece['next_fractions'])
    if piece['tie_in']:
        sp=put(note,'Spanner',type='Tie')
        target=put(put(sp,'prev'),'location');put(target,'measures',piece['prev_measures']);put(target,'fractions',piece['prev_fractions'])

def native(piece,chord=False):
    pitches=piece['pitches'];n=el('Chord' if pitches else 'Rest')
    if piece['dots']:put(n,'dots',piece['dots'])
    put(n,'durationType',piece['kind'])
    if chord and pitches:
        put(n,'StemDirection','up')
    if piece.get('articulation')=='staccato' and not piece['tie_in']:
        art=put(n,'Articulation');put(art,'subtype','articStaccatoAbove')
        put(art,'direction','up')
    if piece['d']<1:
        # Always begin a new beam at half-note beats, including Chord.
        put(n,'BeamMode','begin' if piece['t']%2==0 else 'auto')
    for i,pitch in enumerate(pitches):
        note=put(n,'Note');put(note,'pitch',midi(pitch));put(note,'tpc',tpc(pitch))
        put(note,'veloType','user');put(note,'velocity',piece['velocity'])
        if chord:
            put(note,'head','slash')
            put(note,'fixed',1);put(note,'fixedLine',0);put(note,'visible',int(i==0))
            if len(pitch)==3:
                acc=put(note,'Accidental');put(acc,'subtype','sharp' if '#' in pitch else 'flat');put(acc,'visible',0)
        tie(note,piece)
    return n

def harmony(name):
    # Same native Harmony structure used in Summer; MuseScore can avoid
    # collisions between chord symbols and the native dynamics.
    h=el('Harmony');put(h,'play',0);info=put(h,'harmonyInfo')
    if name=='N.C.':put(info,'name','N.C.')
    else:
        import re
        root,suffix=re.fullmatch(r'([A-G][#b]?)(.*)',name).groups()
        if suffix:put(info,'name',suffix)
        put(info,'root',tpc(root+'4'))
    put(h,'placement','below')
    return h

def fill_score(root,data):
    """Staff edition only; the numbered edition comes from the HarpScore
    Jianpu plugin (build/make_numbered.py)."""
    score=root.find('Score')
    for key in ['showInvisible','showUnprintable','showFrames']:setv(score,key,0)
    for si,(staff,part)in enumerate(zip(score.findall('Staff'),data['parts'])):
        role=part['role'];chord=role=='chord';current_dynamic=None;prepared=prepare_parts(part['measures'])
        extra=[prepare_parts(rows)for rows in part.get('additional_voices',[])]
        header=staff.find('Measure/voice');headers=[deepcopy(n)for n in header if n.tag in ['Clef','KeySig','TimeSig','Tempo']]
        for old in list(staff.findall('Measure')):staff.remove(old)
        for mi,(events,all_parts,length)in enumerate(zip(part['measures'],prepared,MEASURE_BEATS)):
            measure=put(staff,'Measure');v=put(measure,'voice')
            if mi==0:
                for n in deepcopy(headers):
                    if n.tag=='KeySig':setv(n,'concertKey',0)
                    if n.tag=='TimeSig':setv(n,'sigN',2);setv(n,'sigD',2)
                    if n.tag=='Tempo':
                        setv(n,'tempo',2.4);setv(n,'followText',0);tx=n.find('text');tx.clear();put(tx,'sym','metNoteHalfUp').tail=' = 72'
                    v.append(n)
            if mi in KEY_CHANGES and mi!=0:
                key=put(v,'KeySig');put(key,'concertKey',KEY_CHANGES[mi])
            ann=defaultdict(list)
            if si==0 and mi in SECTION_MARKS:
                mark=el('RehearsalMark');put(mark,'text',SECTION_MARKS[mi]);put(mark,'autoplace',0);put(mark,'offset',x=0,y=-4.5);ann[F(0)].append(mark)
            if data.get('chord_label_policy')=='first_sounding_attack':
                for e in events:
                    if not e['pitches']:continue
                    value='mf'if role in ['h1','h2']and e['velocity']>=70 else 'mp'
                    if value!=current_dynamic:
                        ann[F(e['onset'])].append(dynamic(value));current_dynamic=value
            elif mi==0 or mi in SECTION_MARKS:
                ann[F(0)].append(dynamic(('f'if mi==0 else 'mf')if role=='h1'else 'mp'))
            if role in ['chord','piano']:
                changes=HARMONIES[mi]
                for ci,(beat,name)in enumerate(changes):
                    at=F(beat)
                    if data.get('chord_label_policy')=='first_sounding_attack':
                        if name=='N.C.':continue
                        end=F(changes[ci+1][0])if ci+1<len(changes)else length
                        attacks=[F(e['onset'])for e in events if e['pitches']and not e['tie_in']and at<=F(e['onset'])<end]
                        if not attacks:continue
                        at=min(attacks)
                    ann[at].append(harmony(name))
            last=F(0)
            for t,items in sorted(ann.items()):
                if t!=last:v.append(loc(t-last))
                v.extend(items);last=t
            if last:v.append(loc(-last))
            for p in all_parts:
                n=native(p,chord)
                if extra:
                    if n.tag=='Chord':put(n,'StemDirection','up')
                    elif all(not e['pitches']for e in events):put(n,'visible',0)
                v.append(n)
            for rows in extra:
                ps=rows[mi]
                if not any(p['pitches']for p in ps):continue
                second=put(measure,'voice')
                for p in ps:
                    n=native(p)
                    if n.tag=='Chord':put(n,'StemDirection','down')
                    second.append(n)
            if mi==len(MEASURE_BEATS)-1:put(put(v,'BarLine'),'subtype','end')

