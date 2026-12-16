import argparse
import re
import subprocess
import time
import xml.etree.ElementTree as ET
from pathlib import Path

ADB = r'D:\Androidstudio2\platform-tools\adb.exe'
PACKAGE = 'deckers.thibault.aves.bird.demo.c5'
REMOTE = '/data/local/tmp/scheme-c5-view.xml'


def main():
    p = argparse.ArgumentParser()
    p.add_argument('--serial', required=True)
    p.add_argument('--out', type=Path)
    p.add_argument('--tap')
    p.add_argument('--y', choices=['first', 'last'])
    p.add_argument('--scroll', choices=['down', 'up'])
    p.add_argument('--type')
    p.add_argument('--expect')
    p.add_argument('--crop')
    args = p.parse_args()

    def call(*cmd, binary=False):
        cp = subprocess.run([ADB, '-s', args.serial, *cmd], capture_output=True, timeout=20)
        if cp.returncode:
            raise RuntimeError(cp.stderr.decode('utf-8', 'replace')[:280])
        return cp.stdout if binary else cp.stdout.decode('utf-8', 'replace')

    def dump():
        for _ in range(3):
            try:
                if not call('shell', 'uiautomator', 'dump', REMOTE).strip().endswith(REMOTE):
                    raise RuntimeError('No fresh Android UI hierarchy')
                return ET.fromstring(call('shell', 'cat', REMOTE))
            except (ET.ParseError, RuntimeError):
                time.sleep(.6)
        raise RuntimeError('Could not read the Android UI hierarchy')

    def label(node):
        return node.get('content-desc', '') or node.get('text', '')

    def bounds(node):
        return tuple(map(int, re.findall(r'\d+', node.get('bounds', ''))))

    root = dump()
    all_nodes = [n for n in root.iter('node') if n.get('package') == PACKAGE]
    if not all_nodes:
        raise RuntimeError('The C5 demo app is not visible or the device is locked')
    if args.expect and not any(args.expect in label(n) for n in all_nodes):
        raise RuntimeError('Expected demo text is missing: ' + args.expect)
    if args.out:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_bytes(call('exec-out', 'screencap', '-p', binary=True))
    if args.tap:
        matches = [n for n in all_nodes if args.tap in label(n) and n.get('clickable') == 'true' and n.get('enabled') == 'true']
        if not matches or (len(matches) != 1 and args.y is None):
            raise RuntimeError(f'{len(matches)} enabled controls contain: {args.tap}')
        matches.sort(key=lambda node: (bounds(node)[1], bounds(node)[0]))
        x1, y1, x2, y2 = bounds(matches[-1] if args.y == 'last' else matches[0])
        call('shell', 'input', 'tap', str((x1+x2)//2), str((y1+y2)//2))
    if args.scroll:
        lists = [bounds(n) for n in all_nodes if n.get('scrollable') == 'true']
        if not lists:
            raise RuntimeError('No visible scroll surface')
        x1, y1, x2, y2 = max(lists, key=lambda b: (b[2]-b[0])*(b[3]-b[1]))
        top, bottom = y1+(y2-y1)//4, y2-(y2-y1)//6
        start, end = (bottom, top) if args.scroll == 'down' else (top, bottom)
        call('shell', 'input', 'swipe', str((x1+x2)//2), str(start), str((x1+x2)//2), str(end), '380')
    if args.type:
        if not re.fullmatch(r'[a-zA-Z0-9_-]+', args.type):
            raise RuntimeError('Only dedicated acceptance input is allowed')
        if not any(n.get('focused') == 'true' and n.get('class') == 'android.widget.EditText' for n in all_nodes):
            raise RuntimeError('No focused demo input')
        call('shell', 'input', 'text', args.type)
    for n in all_nodes:
        value = label(n)
        if value and not n.get('password') == 'true':
            print(('tap ' if n.get('clickable') == 'true' else '    ') + n.get('bounds','') + ' ' + value.replace('\n', ' | '))


if __name__ == '__main__':
    main()
