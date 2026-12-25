#!/usr/bin/env python3
"""Generate a fictional SmartArt deck: data model, layout, style, colours and saved drawing, without Office APIs."""
from pathlib import Path
import uuid
import zipfile

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'Tests/SwiftSlidesTests/Fixtures'
A = 'http://schemas.openxmlformats.org/drawingml/2006/main'
R = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships'
D = 'http://schemas.openxmlformats.org/drawingml/2006/diagram'
DSP = 'http://schemas.microsoft.com/office/drawing/2008/diagram'
NS = f'xmlns:dgm="{D}" xmlns:a="{A}" xmlns:r="{R}"'
HEAD = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
LAYOUT, STYLE, COLORS = 'urn:fictional:layout/cards', 'urn:fictional:style/simple', 'urn:fictional:colors/accent1'


def guid(name):
    return '{' + str(uuid.uuid5(uuid.NAMESPACE_URL, 'https://example.com/swiftslides/' + name)).upper() + '}'


def body(tag, text, size=None, extra=''):
    paragraphs = ''.join(f'<a:p>{extra}<a:r><a:rPr lang="ja-JP"{f" sz=\"{size}\" kern=\"1200\"" if size else ""}/><a:t>{t}</a:t></a:r></a:p>' for t in text) or '<a:p><a:endParaRPr lang="ja-JP"/></a:p>'
    return f'<{tag}><a:bodyPr/><a:lstStyle/>{paragraphs}</{tag}>'


# 項目: 名前、文字、親。二つ目のカードは、子の項目を箇条書きで同じ図形に表示する。
NODES = [('receive', '受付', None), ('review', '審査', None), ('credit', '信用', 'review'), ('limit', '上限', 'review'), ('sign', '契約', None), ('blank', '[テキスト]', None)]


def data():
    points = [f'<dgm:pt modelId="{guid("doc")}" type="doc"><dgm:prSet loTypeId="{LAYOUT}" loCatId="list" qsTypeId="{STYLE}" qsCatId="simple" csTypeId="{COLORS}" csCatId="accent1" phldr="0"/><dgm:spPr/>{body("dgm:t", [])}</dgm:pt>']
    links, roots = [], [n for n in NODES if n[2] is None]
    for name, text, parent in NODES:
        placeholder = ' phldrT="[テキスト]" phldr="1"' if name == 'blank' else ' phldrT="[テキスト]"'
        points.append(f'<dgm:pt modelId="{guid(name)}"><dgm:prSet{placeholder}/><dgm:spPr/>{body("dgm:t", [text])}</dgm:pt>')
        for kind in ('parTrans', 'sibTrans'):
            points.append(f'<dgm:pt modelId="{guid(kind + name)}" type="{kind}" cxnId="{guid("link" + name)}"><dgm:prSet/><dgm:spPr/>{body("dgm:t", [])}</dgm:pt>')
        order = [n[0] for n in NODES if n[2] == parent].index(name)
        links.append(f'<dgm:cxn modelId="{guid("link" + name)}" srcId="{guid(parent or "doc")}" destId="{guid(name)}" srcOrd="{order}" destOrd="0" parTransId="{guid("parTrans" + name)}" sibTransId="{guid("sibTrans" + name)}"/>')
    points.append(f'<dgm:pt modelId="{guid("pres")}" type="pres"><dgm:prSet presAssocID="{guid("doc")}" presName="cards" presStyleCnt="0"/><dgm:spPr/></dgm:pt>')
    links.append(f'<dgm:cxn modelId="{guid("presdoc")}" type="presOf" srcId="{guid("doc")}" destId="{guid("pres")}" srcOrd="0" destOrd="0" presId="{LAYOUT}"/>')
    for index, (name, _, _) in enumerate(roots):
        points.append(f'<dgm:pt modelId="{guid("card" + name)}" type="pres"><dgm:prSet presAssocID="{guid(name)}" presName="card" presStyleLbl="node1" presStyleIdx="{index}" presStyleCnt="{len(roots)}"/><dgm:spPr/></dgm:pt>')
        links.append(f'<dgm:cxn modelId="{guid("place" + name)}" type="presParOf" srcId="{guid("pres")}" destId="{guid("card" + name)}" srcOrd="{index}" destOrd="0" presId="{LAYOUT}"/>')
        for order, shown in enumerate([name] + [n[0] for n in NODES if n[2] == name]):
            links.append(f'<dgm:cxn modelId="{guid("show" + shown)}" type="presOf" srcId="{guid(shown)}" destId="{guid("card" + name)}" srcOrd="0" destOrd="{order}" presId="{LAYOUT}"/>')
    return (HEAD + f'<dgm:dataModel {NS}><dgm:ptLst>{"".join(points)}</dgm:ptLst><dgm:cxnLst>{"".join(links)}</dgm:cxnLst><dgm:bg/><dgm:whole/>'
            f'<dgm:extLst><a:ext uri="http://schemas.microsoft.com/office/drawing/2008/diagram"><dsp:dataModelExt xmlns:dsp="{DSP}" relId="rId900" minVer="http://schemas.openxmlformats.org/drawingml/2006/diagram"/></a:ext></dgm:extLst></dgm:dataModel>')


def drawing():
    shapes, roots = [], [n for n in NODES if n[2] is None]
    for index, (name, text, _) in enumerate(roots):
        bullets = [n[1] for n in NODES if n[2] == name]
        frame = f'<a:off x="{index * 2100000}" y="300000"/><a:ext cx="1900000" cy="1600000"/>'
        first = '<a:pPr marL="0" lvl="0" indent="0" algn="ctr" defTabSz="889000"><a:lnSpc><a:spcPct val="90000"/></a:lnSpc><a:buNone/></a:pPr>'
        other = '<a:pPr marL="171450" lvl="1" indent="-171450" algn="l" defTabSz="711200"><a:buChar char="•"/></a:pPr>'
        text = body('dsp:txBody', [text], 2000, first).replace('<a:bodyPr/>', '<a:bodyPr spcFirstLastPara="0" vert="horz" wrap="square" lIns="76200" tIns="76200" rIns="76200" bIns="76200" numCol="1" anchor="ctr" anchorCtr="0"><a:noAutofit/></a:bodyPr>')
        text = text.replace('</dsp:txBody>', ''.join(f'<a:p>{other}<a:r><a:rPr lang="ja-JP" sz="1600" kern="1200"/><a:t>{b}</a:t></a:r></a:p>' for b in bullets) + '</dsp:txBody>')
        shapes.append(f'<dsp:sp modelId="{guid("card" + name)}"><dsp:nvSpPr><dsp:cNvPr id="0" name=""/><dsp:cNvSpPr/></dsp:nvSpPr><dsp:spPr><a:xfrm>{frame}</a:xfrm><a:prstGeom prst="roundRect"><a:avLst/></a:prstGeom></dsp:spPr>'
                      '<dsp:style><a:lnRef idx="2"><a:schemeClr val="lt1"/></a:lnRef><a:fillRef idx="1"><a:schemeClr val="accent1"/></a:fillRef><a:effectRef idx="0"><a:schemeClr val="accent1"/></a:effectRef><a:fontRef idx="minor"><a:schemeClr val="lt1"/></a:fontRef></dsp:style>'
                      f'{text}<dsp:txXfrm>{frame}</dsp:txXfrm></dsp:sp>')
    return HEAD + f'<dsp:drawing {NS} xmlns:dsp="{DSP}"><dsp:spTree><dsp:nvGrpSpPr><dsp:cNvPr id="0" name=""/><dsp:cNvGrpSpPr/></dsp:nvGrpSpPr><dsp:grpSpPr/>{"".join(shapes)}</dsp:spTree></dsp:drawing>'


PARTS = {
    'data1': ('diagramData', data()),
    'layout1': ('diagramLayout', HEAD + f'''<dgm:layoutDef {NS} uniqueId="{LAYOUT}"><dgm:title val="架空のカード"/><dgm:desc val=""/><dgm:catLst><dgm:cat type="list" pri="1000"/></dgm:catLst>
<dgm:layoutNode name="cards"><dgm:varLst><dgm:dir/><dgm:resizeHandles val="exact"/></dgm:varLst><dgm:alg type="lin"/><dgm:shape r:blip=""><dgm:adjLst/></dgm:shape><dgm:presOf/>
<dgm:constrLst><dgm:constr type="w" for="ch" forName="card" refType="w"/><dgm:constr type="h" for="ch" forName="card" refType="h" fact="0.8"/><dgm:constr type="primFontSz" for="ch" forName="card" op="equ" val="20"/></dgm:constrLst><dgm:ruleLst/>
<dgm:forEach name="eachCard" axis="ch" ptType="node"><dgm:layoutNode name="card"><dgm:varLst><dgm:bulletEnabled val="1"/></dgm:varLst><dgm:alg type="tx"/><dgm:shape type="roundRect" r:blip=""><dgm:adjLst/></dgm:shape><dgm:presOf axis="desOrSelf" ptType="node"/>
<dgm:constrLst/><dgm:ruleLst><dgm:rule type="primFontSz" val="5" fact="NaN" max="NaN"/></dgm:ruleLst></dgm:layoutNode></dgm:forEach></dgm:layoutNode></dgm:layoutDef>'''),
    'quickStyle1': ('diagramStyle', HEAD + f'''<dgm:styleDef {NS} uniqueId="{STYLE}"><dgm:title val=""/><dgm:desc val=""/><dgm:catLst><dgm:cat type="simple" pri="1000"/></dgm:catLst><dgm:scene3d><a:camera prst="orthographicFront"/><a:lightRig rig="threePt" dir="t"/></dgm:scene3d>
<dgm:styleLbl name="node1"><dgm:scene3d><a:camera prst="orthographicFront"/><a:lightRig rig="threePt" dir="t"/></dgm:scene3d><dgm:sp3d/><dgm:txPr/><dgm:style><a:lnRef idx="2"><a:scrgbClr r="0" g="0" b="0"/></a:lnRef><a:fillRef idx="1"><a:scrgbClr r="0" g="0" b="0"/></a:fillRef><a:effectRef idx="0"><a:scrgbClr r="0" g="0" b="0"/></a:effectRef><a:fontRef idx="minor"><a:schemeClr val="lt1"/></a:fontRef></dgm:style></dgm:styleLbl></dgm:styleDef>'''),
    'colors1': ('diagramColors', HEAD + f'''<dgm:colorsDef {NS} uniqueId="{COLORS}"><dgm:title val=""/><dgm:desc val=""/><dgm:catLst><dgm:cat type="accent1" pri="1000"/></dgm:catLst><dgm:styleLbl name="node1"><dgm:fillClrLst meth="repeat"><a:schemeClr val="accent1"/></dgm:fillClrLst><dgm:linClrLst meth="repeat"><a:schemeClr val="lt1"/></dgm:linClrLst><dgm:effectClrLst/><dgm:txLinClrLst/><dgm:txFillClrLst/><dgm:txEffectClrLst/></dgm:styleLbl></dgm:colorsDef>'''),
}


def main():
    with zipfile.ZipFile(OUT / 'python-pptx.pptx') as package:
        parts = {n: package.read(n) for n in package.namelist()}
    slide, rels = 'ppt/slides/slide1.xml', 'ppt/slides/_rels/slide1.xml.rels'
    relations, overrides = '', ''
    keys = {'data1': ('dm', 'rId901'), 'layout1': ('lo', 'rId902'), 'quickStyle1': ('qs', 'rId903'), 'colors1': ('cs', 'rId904')}
    for name, (kind, xml) in PARTS.items():
        parts[f'ppt/diagrams/{name}.xml'] = xml.encode()
        relations += f'<Relationship Id="{keys[name][1]}" Type="{R}/{"diagramQuickStyle" if kind == "diagramStyle" else kind}" Target="../diagrams/{name}.xml"/>'
        overrides += f'<Override PartName="/ppt/diagrams/{name}.xml" ContentType="application/vnd.openxmlformats-officedocument.drawingml.{kind}+xml"/>'
    # 表示用の図形への関連は、PowerPointと同じくスライドのパーツに置く。
    parts['ppt/diagrams/drawing1.xml'] = drawing().encode()
    relations += '<Relationship Id="rId900" Type="http://schemas.microsoft.com/office/2007/relationships/diagramDrawing" Target="../diagrams/drawing1.xml"/>'
    overrides += '<Override PartName="/ppt/diagrams/drawing1.xml" ContentType="application/vnd.ms-office.drawingml.diagramDrawing+xml"/>'
    ids = ' '.join(f'r:{key}="{rid}"' for key, rid in keys.values())
    frame = (f'<p:graphicFrame xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:a="{A}"><p:nvGraphicFramePr><p:cNvPr id="950" name="架空の図解"/><p:cNvGraphicFramePr/><p:nvPr/></p:nvGraphicFramePr>'
             f'<p:xfrm><a:off x="1500000" y="4300000"/><a:ext cx="8200000" cy="2200000"/></p:xfrm><a:graphic><a:graphicData uri="{D}"><dgm:relIds xmlns:dgm="{D}" xmlns:r="{R}" {ids}/></a:graphicData></a:graphic></p:graphicFrame>')
    parts[slide] = parts[slide].replace(b'</p:spTree>', frame.encode() + b'</p:spTree>')
    parts[rels] = parts[rels].replace(b'</Relationships>', relations.encode() + b'</Relationships>')
    parts['[Content_Types].xml'] = parts['[Content_Types].xml'].replace(b'</Types>', overrides.encode() + b'</Types>')
    with zipfile.ZipFile(OUT / 'smartart.pptx', 'w', zipfile.ZIP_DEFLATED) as package:
        for name, content in parts.items():
            info = zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            package.writestr(info, content)


if __name__ == '__main__':
    main()
