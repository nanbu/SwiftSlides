#!/usr/bin/env python3
"""Cross-check public support rows, named regression tests and module structure; includes negative controls."""
import argparse, json, re, sys
from pathlib import Path

def rendered(rows):
 return '| 機能 | 読み取り | 保存/生成 | 境界 |\n|---|---|---|---|\n'+'\n'.join('| '+' | '.join(row[k] for k in ['feature','read','write','boundary'])+' |' for row in rows)
def audit(rows,readme,tests,manifest):
 errors=[]
 if not rows: errors.append('empty support evaluation set')
 if len({r['feature'] for r in rows})!=len(rows): errors.append('duplicate feature')
 match=re.search(r'<!-- contract:start -->\n(.*?)\n<!-- contract:end -->',readme,re.S)
 if not match or match.group(1)!=rendered(rows): errors.append('support table differs from canonical ledger')
 for row in rows:
  if not re.search(r'func\s+'+re.escape(row['test'])+r'\s*\(',tests): errors.append('missing regression test: '+row['test'])
 for module in ['SlideCore','SlidePPTX','SlideODP','SlideKeynote','SlideLegacy','SlideDecrypt','SwiftSlides']:
  if '.library(name: "'+module+'"' not in manifest: errors.append('missing public product: '+module)
 return errors

def version_errors(info,readme,changelog):
 found={}
 m=re.search(r'version\s*=\s*"([^"]+)"',info); found['SwiftSlidesInfo.version']=m.group(1) if m else None
 m=re.search(r'^\*\*(\d+\.\d+\.\d+[^*]*)\*\*(.*)',readme,re.M); found['README status line']=m.group(1) if m else None
 # A version still in development has no tag to install, so its README points at the main branch instead.
 untagged=m is not None and m.group(2).startswith(' — 開発中')
 m=re.search(r'\.package\(url:\s*"[^"]*SwiftSlides[^"]*",\s*(from|branch):\s*"([^"]+)"\)',readme)
 if m and m.group(1)=='branch':
  if not untagged or m.group(2)!='main': return ['README .package branch: is only for a version in development, and only main']
 else: found['README .package from:']=m.group(2) if m else None
 m=re.search(r'^## \[([^\]]+)\]',changelog,re.M); found['CHANGELOG top entry']=m.group(1) if m else None
 missing=[k for k,v in found.items() if v is None]
 if missing: return ['version not found: '+', '.join(missing)]
 if len(set(found.values()))!=1: return ['version mismatch: '+', '.join('%s=%s'%kv for kv in found.items())]
 return []

def self_test():
 row={'feature':'Feature','read':'対応','write':'対応','boundary':'API','test':'testOne'}
 table='<!-- contract:start -->\n'+rendered([row])+'\n<!-- contract:end -->'
 manifest=' '.join('.library(name: "'+m+'"' for m in ['SlideCore','SlidePPTX','SlideODP','SlideKeynote','SlideLegacy','SlideDecrypt','SwiftSlides'])
 if audit([row],table,'func testOne()',manifest): raise RuntimeError('valid contract rejected')
 for arguments,expected in [(([],table,'func testOne()',manifest),'empty'),(([row],table.replace('API','changed'),'func testOne()',manifest),'table'),(([row],table,'',manifest),'test'),(([row],table,'func testOne()',''),'product'),(([row,row],table,'func testOne()',manifest),'duplicate')]:
  if not any(expected in e for e in audit(*arguments)): raise RuntimeError('negative control missed: '+expected)
 info='public static let version = "1.2.3"';readme='**1.2.3** — status\n.package(url: "https://example.com/SwiftSlides.git", from: "1.2.3")';log='# Changelog\n\n## [1.2.3] — date\n\n## [1.2.2]'
 branch=readme.replace('from: "1.2.3"','branch: "main"')
 for valid in [readme,branch.replace('status','開発中。')]:
  if version_errors(info,valid,log): raise RuntimeError('matching versions rejected')
 for arguments,expected in [((info.replace('1.2.3','1.2.4'),readme,log),'mismatch'),((info,readme.replace('**1.2.3**','**1.3.0**'),log),'mismatch'),((info,readme.replace('from: "1.2.3"','from: "1.2.0"'),log),'mismatch'),((info,readme,log.replace('[1.2.3]','[1.2.4]',1)),'mismatch'),((info,'',log),'not found'),((info,branch,log),'in development'),((info,branch.replace('status','開発中。').replace('"main"','"wip"'),log),'only main')]:
  if not any(expected in e for e in version_errors(*arguments)): raise RuntimeError('version negative control missed: '+expected)
 print('Contract negative controls: 12 passed')
def main():
 p=argparse.ArgumentParser();p.add_argument('--self-test',action='store_true');args=p.parse_args();self_test()
 if args.self_test:return 0
 root=Path(__file__).resolve().parents[1]; rows=json.loads((root/'docs/support.json').read_text(encoding='utf-8-sig'))
 tests='\n'.join(p.read_text() for p in (root/'Tests').rglob('*.swift'))
 errors=audit(rows,(root/'README.md').read_text(encoding='utf-8-sig'),tests,(root/'Package.swift').read_text())
 if (root/'docs/cookbook.md').read_bytes()!=(root/'Sources/SwiftSlides/SwiftSlides.docc/Cookbook.md').read_bytes(): errors.append('cookbook source and DocC differ')
 errors+=version_errors((root/'Sources/SlideCore/SwiftSlidesInfo.swift').read_text(encoding='utf-8'),(root/'README.md').read_text(encoding='utf-8-sig'),(root/'CHANGELOG.md').read_text(encoding='utf-8-sig'))
 if errors:print('\n'.join(errors),file=sys.stderr);return 1
 print('Support ledger: %d rows and regression tests passed'%len(rows));return 0
if __name__=='__main__':sys.exit(main())
