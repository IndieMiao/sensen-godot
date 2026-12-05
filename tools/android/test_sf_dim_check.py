#!/usr/bin/env python3
"""C-451: sf_dim_check.py on a SurfaceFlinger dump cut down from the vivo S10 at the pier (Android 13, normal screen).

    python3 -m unittest tools/android/test_sf_dim_check.py
"""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import sf_dim_check  # noqa: E402

APP = 'com.gensen.mapfarm.internal/com.godot.game.GodotAppLauncher'
IDENTITY = '[[1.000,0.000,0.000,0.000][0.000,1.000,0.000,0.000][0.000,0.000,1.000,0.000][0.000,0.000,0.000,1.000]]'


def layer(kind, name, uid, alpha='1.000', parent='', visible=0, z=0, buffer='   0x   0:   0,Unknown/None'):
    region = f'  Region VisibleRegion (this=0 count={visible})\n' + ('    [  0,   0, 1080, 2400]\n' if visible else '')
    return (f'+ {kind} ({name}) uid={uid}\n  Region TransparentRegion (this=0 count=0)\n{region}'
            f'  Region SurfaceDamageRegion (this=0 count=0)\n'
            f'      layerStack=   0, z={z:>9}, pos=(0,0), size=(  -1,  -1), crop=[  0,   0,  -1,  -1], '
            f'cornerRadius=0.000000, isOpaque=1, color=(0.000,0.000,0.000,{alpha}), flags=0x00000001, layerId=0\n'
            f'      parent={parent}\n      zOrderRelativeOf=none\n'
            f'      activeBuffer=[{buffer}], tr=[1.00, 0.00][0.00, 1.00] queued-frames=0 metadata={{}}, shadowRadius=0.000, \n')


def output(name, alpha='1.000000', matrix=IDENTITY):
    return (f'* Layer 0xb400007d5beda980 ({name})\n'
            '      isSecure=false geomUsesSourceCrop=true geomLayerTransform (ROT_0) (IDENTITY)\n'
            f'      blend=NONE (1) alpha={alpha} backgroundBlurRadius=0 composition type=DEVICE (2) \n'
            '      color=[0.000000 0.000000 0.000000] \n'
            '      isOpaque=true hasProtectedContent=false dataspace=V0_SRGB (142671872) hdr metadata types=0 '
            f'dimming enabled=true colorTransform={matrix} \n')


def dump(activity_alpha='1.000', dim_alpha='1.000', dim_visible=0, composed_alpha='1.000000', matrix=IDENTITY):
    tree = [
        layer('ContainerLayer', 'Display 0 name="内置屏幕"#3', 1000),
        layer('ContainerLayer', 'DefaultTaskDisplayArea#9', 1000, parent='Display 0 name="内置屏幕"#3'),
        layer('EffectLayer', 'Task=775#28906', 1000, parent='DefaultTaskDisplayArea#9', z=7),
        layer('EffectLayer', 'Dim layer#62', 10032, alpha=dim_alpha, parent='Task=775#28906', visible=dim_visible, z=2147483647),
        layer('ContainerLayer', f'ActivityRecord{{832646 u0 {APP}}} t775 d0}}#28907', 1000, alpha=activity_alpha,
              parent='Task=775#28906'),
        layer('ContainerLayer', f'25ec4b7 {APP}#28910', 1000, parent=f'ActivityRecord{{832646 u0 {APP}}} t775 d0}}#28907'),
        layer('BufferStateLayer', f'{APP}#28911', 10467, parent=f'25ec4b7 {APP}#28910', buffer='1080x2400:2816,RGBA_8888'),
        layer('ContainerLayer', f'Bounds for - {APP}#28913', 10467, parent=f'{APP}#28911'),
        layer('EffectLayer', f'Background for SurfaceView[{APP}]#28916', 10467, parent=f'Bounds for - {APP}#28913',
              visible=1, z=-2147483648),
        layer('ContainerLayer', f'SurfaceView[{APP}]#28914', 10467, parent=f'Bounds for - {APP}#28913', z=-2),
        layer('BufferStateLayer', f'SurfaceView[{APP}](BLAST)#28915', 10467, parent=f'SurfaceView[{APP}]#28914',
              visible=1, buffer='1080x2400:2816,RGBA_8888'),
    ]
    composed = [output(f'Background for SurfaceView[{APP}]#28916'),
                output(f'SurfaceView[{APP}](BLAST)#28915', alpha=composed_alpha, matrix=matrix),
                output(f'{APP}#28911')]
    return 'Display 0 HWC layers:\n' + ''.join(composed) + '\nVisible layers (count = 11)\n' + '\n'.join(tree)


def result(text):
    return sf_dim_check.report(text, 'com.gensen.mapfarm.internal')


class SfDimCheckTest(unittest.TestCase):
    def test_a_normal_pier_has_nothing_dimming_the_app(self):
        lines = result(dump())
        self.assertEqual(lines[-1], 'RESULT nothing dims the app')
        chain = [line for line in lines if line.startswith('CHAIN')]
        self.assertEqual(len(chain), 1)
        self.assertIn('product=1.000', chain[0])
        self.assertIn(f'SurfaceView[{APP}](BLAST)#28915(a=1.000)', chain[0])
        self.assertTrue(chain[0].endswith('Display 0 name="内置屏幕"#3(a=1.000)'))
        self.assertIn('DIM    a=1.000 vis=0 z=2147483647 Dim layer#62 parent=Task=775#28906', lines)
        self.assertIn('CTM    0 of 3 composed layers have a color transform other than identity', lines)

    def test_a_parent_at_seventy_percent_dims_the_whole_picture(self):
        lines = result(dump(activity_alpha='0.700'))
        self.assertTrue(any(line.startswith('CHAIN  product=0.700') for line in lines))
        self.assertTrue(any(line.startswith('ALPHA  a=0.700') and 'ActivityRecord' in line for line in lines))
        self.assertIn(f'SurfaceView[{APP}](BLAST)#28915 drawn at 0.700', lines[-1])

    def test_a_visible_dim_layer_is_a_suspect_and_a_hidden_one_is_not(self):
        self.assertIn('visible Dim layer Dim layer#62 (a=0.300)', result(dump(dim_alpha='0.300', dim_visible=1))[-1])
        self.assertEqual(result(dump(dim_alpha='0.300'))[-1], 'RESULT nothing dims the app')

    def test_a_color_transform_or_composed_alpha_is_a_suspect(self):
        tinted = '[[0.700,0.000,0.000,0.000][0.000,0.700,0.000,0.000][0.000,0.000,0.700,0.000][0.000,0.000,0.000,1.000]]'
        lines = result(dump(matrix=tinted))
        self.assertIn('CTM    1 of 3 composed layers have a color transform other than identity', lines)
        self.assertIn('color transform on', lines[-1])
        self.assertIn(f'SurfaceView[{APP}](BLAST)#28915 composed at alpha 0.700', result(dump(composed_alpha='0.700000'))[-1])

    def test_text_that_is_not_a_dump_says_so(self):
        self.assertIn('no layers found', result('hello')[-1])


if __name__ == '__main__':
    unittest.main()
