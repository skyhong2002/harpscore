"""Convert the Entertainer staff editions to numbered editions.

Runs the HarpScore Jianpu plugin in MuseScore through tools/harpscore_jianpu.py
(convert, load check and playback verify), then records the outputs in
piece.json. Needs a local MuseScore Studio 4.7; the result is not
byte-reproducible because MuseScore writes the file.
"""
from pathlib import Path
import argparse,hashlib,json,sys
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

if __name__=='__main__':
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--form',action='append',choices=FORMS)
 print(json.dumps(convert(p.parse_args().form),ensure_ascii=False,indent=1))
