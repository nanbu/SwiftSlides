#!/usr/bin/env python3
"""Type-check the declarations and examples in docs/authoring-api.md.

The document omits function bodies. This script adds stub bodies, compiles every
block marked `// 宣言` or `// 例` as one module on top of the built SlideCore, and
fails on any compiler error. Types redeclared in the document shadow SlideCore's.
Run `swift build` first.
"""
import argparse, re, subprocess, sys, tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
STUB = ' { fatalError() }'

def blocks(text):
    found = re.findall(r'```swift\n// (宣言|例)\n(.*?)```', text, re.S)
    declarations = [body for kind, body in found if kind == '宣言']
    examples = [body for kind, body in found if kind == '例']
    unmarked = len(re.findall(r'```swift\n', text)) - len(found)
    return declarations, examples, unmarked

def add_bodies(source):
    out, pending = [], ''
    for line in source.split('\n'):
        line = pending + ('\n' + line if pending else line)
        pending = ''
        code = re.sub(r'//.*', '', line)
        if re.search(r'\b(func\s|init[?(<])', code):
            if code.count('(') > code.count(')'):
                pending = line
                continue
            if not code.rstrip().endswith('}') or re.search(r'=\s*\{[^}]*\}\)\s*(throws)?\s*(->.*)?$', code.rstrip()):
                line = line.rstrip() + STUB
        elif not re.search(r'\bcase\b', code):
            line = line.replace('{ get set }', '{ get { fatalError() } set { fatalError() } }').replace('{ get }', '{ fatalError() }')
        out.append(line)
    if pending:
        raise SystemExit('unbalanced signature: ' + pending)
    return '\n'.join(out)

def compile_source(source, modules, sdk):
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder) / 'AuthoringAPI.swift'
        path.write_text(source, encoding='utf-8')
        # Use the compiler that built the modules. `xcrun swiftc` can pick Xcode's older one.
        return subprocess.run(['swiftc', '-sdk', sdk, '-typecheck', '-swift-version', '6', '-parse-as-library',
            '-package-name', 'SwiftSlides', '-module-name', 'AuthoringAPI', '-target', 'arm64-apple-macosx14.0',
            '-I', str(modules), '-I', str(ROOT / 'Sources/CSlideZlib'), '-I', str(ROOT / 'Sources/CSlideZlib/include'), str(path)], capture_output=True, text=True)

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--emit', help='write the generated Swift source here')
    args = parser.parse_args()
    declarations, examples, unmarked = blocks((ROOT / 'docs/authoring-api.md').read_text(encoding='utf-8'))
    if not declarations or not examples or unmarked:
        print('blocks: %d declarations, %d examples, %d unmarked' % (len(declarations), len(examples), unmarked), file=sys.stderr)
        return 1
    header = 'import Foundation\nimport SlideCore\n\n'
    source = header + '\n'.join(add_bodies(b) for b in declarations) + '\n' + '\n'.join(examples)
    if args.emit:
        Path(args.emit).write_text(source, encoding='utf-8')
    modules = subprocess.run(['swift', 'build', '--show-bin-path'], cwd=ROOT, capture_output=True, text=True, check=True).stdout.strip()
    sdk = subprocess.run(['xcrun', '--sdk', 'macosx', '--show-sdk-path'], capture_output=True, text=True, check=True).stdout.strip()
    result = compile_source(source, modules, sdk)
    if result.returncode:
        print(result.stdout + result.stderr, file=sys.stderr)
        return 1
    # Negative control: an example that calls a missing API must fail.
    broken = compile_source(source + '\nfunc negativeControl(_ s: inout Slide) { s.addNothing() }\n', modules, sdk)
    if broken.returncode == 0 or 'addNothing' not in broken.stderr:
        print('negative control was not detected', file=sys.stderr)
        return 1
    print('Authoring API design: %d declaration blocks and %d examples type-check; negative control passed' % (len(declarations), len(examples)))
    return 0

if __name__ == '__main__':
    sys.exit(main())
