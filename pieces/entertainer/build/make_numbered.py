"""Convert the Entertainer staff editions to numbered editions.

Runs the HarpScore Jianpu plugin in MuseScore through tools/harpscore_jianpu.py
(convert, load check and playback verify), then records the outputs in
piece.json. Needs a local MuseScore Studio 4.7; the result is not
byte-reproducible because MuseScore writes the file.
"""
from pathlib import Path
import argparse,hashlib,json,shutil,subprocess,sys,tempfile,zipfile
PIECE=Path(__file__).resolve().parents[1]
ROOT=PIECE.parents[1]
sys.path.insert(0,str(ROOT/'tools'))
import harpscore_jianpu as tool
FORMS=['Solo_Piano','Duet','Quartet']

def convert(forms=None):
 piece=json.loads((PIECE/'piece.json').read_text());reports={}
 for form in forms or FORMS:
  staff=PIECE/f'scores/HarpScore_{form}.mscz';out=PIECE/f'scores/HarpScore_{form}_Numbered.mscz'
  report=tool.convert(staff,out)
  if report.get('errors') or report.get('verify'):raise SystemExit(f'{form}: {report.get("errors") or report.get("verify")}')
  reports[form]={k:report.get(k) for k in ('version','warnings','lineResidual','seconds')}
  record=next(e for e in piece['editions'] if e['id']==form+'_Numbered')
  record.update(sha256=hashlib.sha256(out.read_bytes()).hexdigest(),
                layout_source='../../plugins/HarpScore',
                converted_from=f'scores/HarpScore_{form}.mscz')
 (PIECE/'piece.json').write_text(json.dumps(piece,ensure_ascii=False,indent=2)+'\n')
 return reports

SVG_PAGES={'Solo_Piano':[1,5,8],'Duet':[1,3,4],'Quartet':[1,5,8]}

def render_previews(forms=None):
 """First-page PNG preview, SVG page previews and gallery images."""
 from PIL import Image
 ms=tool.find_mscore();prev=json.loads((PIECE/'previews/previews.json').read_text());tmp=Path(tempfile.mkdtemp())
 for form in forms or FORMS:
  sid=form+'_Numbered';score=PIECE/f'scores/HarpScore_{sid}.mscz'
  subprocess.run([ms,str(score),'-o',str(tmp/f'{sid}.png'),'-r','200'],capture_output=True)
  subprocess.run([ms,str(score),'-o',str(tmp/f'{sid}.svg')],capture_output=True)
  png=PIECE/'previews'/f'{sid}.png';size=Image.open(png).size
  Image.open(tmp/f'{sid}-1.png').convert('RGB').resize(size,Image.LANCZOS).save(png)
  for old in PIECE.glob(f'previews/HarpScore_{sid}-*.svg'):old.unlink()
  for n in SVG_PAGES[form]:
   if (tmp/f'{sid}-{n}.svg').exists():shutil.copy(tmp/f'{sid}-{n}.svg',PIECE/'previews'/f'HarpScore_{sid}-{n}.svg')
  with zipfile.ZipFile(score) as z:
   main=next(n for n in z.namelist() if n.endswith('.mscx') and '/' not in n)
   xml=z.read(main);style=z.read('score_style.mss')
  prev[sid].update(score_xml_sha256=hashlib.sha256(xml).hexdigest(),style_sha256=hashlib.sha256(style).hexdigest(),
                   source_png_sha256=hashlib.sha256(png.read_bytes()).hexdigest(),
                   renderer='MuseScore Studio 4.7.7 command-line PNG export, page 1 (HarpScore Jianpu plugin output)')
  if form=='Duet':Image.open(tmp/f'{sid}-1.png').convert('RGB').resize((952,1348),Image.LANCZOS).save(PIECE/'images/entertainer-duet-numbered.webp',quality=90)
  if form=='Quartet':Image.open(tmp/f'{sid}-5.png').convert('RGB').resize((1450,2050),Image.LANCZOS).save(PIECE/'images/entertainer-quartet-detail.webp',quality=90)
 (PIECE/'previews/previews.json').write_text(json.dumps(prev,ensure_ascii=False,indent=1)+'\n')
 shutil.rmtree(tmp)

if __name__=='__main__':
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--form',action='append',choices=FORMS)
 a=p.parse_args()
 print(json.dumps(convert(a.form),ensure_ascii=False,indent=1))
 render_previews(a.form)
