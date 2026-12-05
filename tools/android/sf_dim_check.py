#!/usr/bin/env python3
"""C-451: list what in a `dumpsys SurfaceFlinger` could dim the whole app picture (C-450: the frame times 0.70).

    python3 tools/android/sf_dim_check.py [--package PACKAGE] sf.txt

Prints, one finding per line:
  ALPHA  a layer whose own alpha (the 4th value of its color) is below 1, with its visible region count and parent;
  DIM    every Dim layer (system dim under dialogs), visible or not;
  CHAIN  for each of the app's visible layers with a buffer: the layer and its parents with their own alphas, and
         the product of them all (what the picture is multiplied by);
  OUTPUT the app's composed layers: composed alpha and whether the color transform is the identity;
  CTM    the number of composed layers whose color transform is not the identity (vivo's colour effects show here);
  RESULT `nothing dims the app` or the list of suspects (a visible Dim layer, an app chain below 1, a composed alpha
         below 1, a non-identity color transform).
Read-only; based on the script attached to C-450 (attachment-4477).
"""
import argparse
import re
import sys

IDENTITY = [[1.0, 0.0, 0.0, 0.0], [0.0, 1.0, 0.0, 0.0], [0.0, 0.0, 1.0, 0.0], [0.0, 0.0, 0.0, 1.0]]
NUMBER = r'-?\d+(?:\.\d+)?'


def layers(text):
    """`+ XLayer (name) uid=` blocks: the layer tree with own color, parent, visible region and z."""
    found = {}
    for block in re.split(r'\n(?=\+ \w*Layer \()', text):
        head = re.match(r'\+ (\w*Layer) \((.*)\) uid=', block)
        if not head:
            continue
        color = re.search(rf'color=\(({NUMBER}),({NUMBER}),({NUMBER}),({NUMBER})\)', block)
        parent = re.search(r'\n\s+parent=(.*)', block)
        visible = re.search(r'Region VisibleRegion \(this=\w+ count=(\d+)\)', block)
        z = re.search(r' z=\s*(-?\d+)', block)
        buffer = re.search(r'activeBuffer=\[\s*(\d+)x\s*(\d+)', block)
        found[head.group(2)] = {
            'kind': head.group(1),
            'alpha': float(color.group(4)) if color else 1.0,
            'parent': parent.group(1).strip() if parent else None,
            'visible': int(visible.group(1)) if visible else 0,
            'z': z.group(1) if z else '?',
            'buffer': bool(buffer and int(buffer.group(1)) > 0),
        }
    return found


def outputs(text):
    """`* Layer 0x… (name)` blocks: what was composed, with its alpha and color transform."""
    found = []
    for block in re.split(r'\n(?=\* Layer 0x)', text):
        head = re.match(r'\* Layer 0x\w+ \((.*)\)\s*\n', block)
        if not head:
            continue
        alpha = re.search(rf'\balpha=({NUMBER})', block)
        matrix = re.search(r'colorTransform=\[((?:\[[^\]]*\])+)\]', block)
        rows = [[float(v) for v in row.split(',')] for row in re.findall(r'\[([^\]]*)\]', matrix.group(1))] if matrix else None
        identity = rows is None or all(abs(a - b) < 1e-3 for ra, rb in zip(rows, IDENTITY) for a, b in zip(ra, rb))
        found.append({'name': head.group(1), 'alpha': float(alpha.group(1)) if alpha else 1.0,
                      'identity': identity, 'matrix': rows})
    return found


def chain(tree, name):
    names, product = [], 1.0
    seen = set()
    while name in tree and name not in seen:
        seen.add(name)
        layer = tree[name]
        names.append(f"{name}(a={layer['alpha']:.3f})")
        product *= max(0.0, min(1.0, layer['alpha']))
        name = layer['parent']
    return names, product


def report(text, package):
    tree, composed = layers(text), outputs(text)
    lines, suspects = [], []
    for name, layer in tree.items():
        dim = 'Dim layer' in name
        if layer['alpha'] < 0.999 or dim:
            tag = 'DIM   ' if dim else 'ALPHA '
            lines.append(f"{tag} a={layer['alpha']:.3f} vis={layer['visible']} z={layer['z']} {name} parent={layer['parent']}")
            if dim and layer['visible'] > 0 and layer['alpha'] > 0.001:
                suspects.append(f'visible Dim layer {name} (a={layer["alpha"]:.3f})')
    for name, layer in tree.items():
        if package in name and layer['buffer'] and layer['visible'] > 0 and not name.startswith('Background for'):
            names, product = chain(tree, name)
            lines.append(f"CHAIN  product={product:.3f} " + ' <- '.join(names))
            if product < 0.999:
                suspects.append(f'{name} drawn at {product:.3f}')
    for layer in composed:
        if package in layer['name']:
            lines.append(f"OUTPUT alpha={layer['alpha']:.3f} colorTransform={'identity' if layer['identity'] else layer['matrix']} {layer['name']}")
            if layer['alpha'] < 0.999 and not layer['name'].startswith('Background for'):
                suspects.append(f"{layer['name']} composed at alpha {layer['alpha']:.3f}")
    tinted = [layer for layer in composed if not layer['identity']]
    lines.append(f'CTM    {len(tinted)} of {len(composed)} composed layers have a color transform other than identity')
    for layer in tinted:
        suspects.append(f"color transform on {layer['name']}: {layer['matrix']}")
    if not tree and not composed:
        suspects.append('no layers found: is this a dumpsys SurfaceFlinger output?')
    lines.append('RESULT ' + ('nothing dims the app' if not suspects else 'suspects: ' + '; '.join(suspects)))
    return lines


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    parser.add_argument('--package', default='com.gensen.mapfarm.internal')
    parser.add_argument('dump')
    args = parser.parse_args(argv)
    with open(args.dump, encoding='utf-8', errors='replace') as handle:
        text = handle.read()
    print('\n'.join(report(text, args.package)))


if __name__ == '__main__':
    sys.exit(main())
