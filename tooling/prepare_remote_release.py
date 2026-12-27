"""Export the Android-only Pocket Agents distribution without upstream mascot artwork.

Run in a clean destination outside this repository. Requires Pillow.
"""
import json
import math
from pathlib import Path
import shutil
import subprocess
import sys
from PIL import Image, ImageDraw

root = Path(__file__).resolve().parents[1]
dest = Path(sys.argv[1]).resolve()
if dest == root or root in dest.parents:
    raise ValueError("Choose a new directory outside the repo")
dest.mkdir(mode=0o700)
app = dest / 'app'
res = app / 'android/app/src/main/res'
tracked = subprocess.check_output(['git', 'ls-files', '-z'], cwd=root).decode().split('\0')
files = set(tracked) | {'app/lib/state/remote_build.dart'}
for name in sorted(files):
    if not name or not name.startswith(('app/android/', 'app/lib/', 'app/shaders/', 'app/assets/',
        'packages/', 'app/pubspec.', 'app/l10n.yaml', 'LICENSE', 'ASSETS.md', 'THIRD_PARTY_NOTICES.md')):
        continue
    if any(t in name for t in ('/test/', '/androidTest/', '/assets/brand/', '/assets/pets/', '/assets/star/',
        '/ui/whale_island/', '/stargazer_plaque.dart', '/stargazer_verify_state.dart',
        '/whale_island_server.dart', '/whale_island_preview_cache.dart', '/assets/whale_island/', '/assets/fonts/WhaleIsland',
        '/assets/companion/', '/assets/tavern/', '/assets/whale/', '/assets/skills/companion-adapt/',
        '/brand_glyph.g.dart', '/drawable-nodpi/companion_widget_', '/mipmap-')):
        continue
    src = root / name
    if not src.is_file():
        continue
    if src.is_symlink() or name.endswith(('.jks', '.keystore', '.p12', 'key.properties', 'local.properties', '.apk')):
        raise ValueError(name)
    out = dest / name
    out.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(src, out)

def edit(name, old, new):
    file = app / name
    content = file.read_text()
    if old not in content:
        raise ValueError(name)
    file.write_text(content.replace(old, new))

edit('pubspec.yaml', '  # Files only: what the app installs on a computer to run agents there.\n'
     '  dsh_agent_host:\n    path: ../runtime/agent-host\n', '')
edit('android/app/build.gradle.kts', 'DSH Go 远程', 'Pocket Agents')
edit('lib/state/app_info.dart', "name = 'DSH Go'", "name = 'Pocket Agents'")
edit('lib/state/app_info.dart', "wordmark = 'DSH'", "wordmark = 'Pocket'")
edit('lib/pets/pet_prefs.dart', "['deepy-whale', 'pink-fish']", '<String>[]')
edit('lib/pets/pet_prefs.dart', "defaultPetId = 'deepy-whale'", "defaultPetId = noPetId")
edit('pubspec.yaml', '    - path: assets/brand/menu_bar.png\n      platforms: [macos]\n', '')
for asset in ('pets/deepy-whale', 'pets/pink-fish', 'star'):
    edit('pubspec.yaml', f'    - assets/{asset}/\n', '')

# Terminal prompt and cursor, in the existing 108-unit layout.
for page in ['shell/brand_mark', 'settings/appearance/app_icon_picker', 'launch/whale_painter']:
    edit('lib/ui/'+page+'.dart', 'brand_glyph.g.dart', 'terminal_glyph.dart')
(app/'lib/ui/shell/terminal_glyph.dart').write_text("""import 'dart:ui';

abstract final class BrandGlyph {
  static const box = Rect.fromLTRB(27, 32, 81, 76);
  static const aspect = 54 / 44;
  static const centroid = Offset(54, 54);
  static const tileBox = Rect.fromLTWH(0, 0, 108, 108);
  static final tile = Path()..addRRect(RRect.fromRectAndRadius(tileBox, const Radius.circular(25)));
  static final body = Path()..moveTo(27,32)..lineTo(38,32)..lineTo(60,54)..lineTo(38,76)..lineTo(27,76)..lineTo(49,54)..close();
  static final bubble = Path()..addRect(const Rect.fromLTRB(54,68,81,76));
  static final fin = Path();
  static final belly = Path();
  static Shader solid(int value) => Gradient.linear(Offset.zero,const Offset(108,108),[Color(value),Color(value)]);
  static final tileFill = solid(0xff11483f);
  static final tailDark = solid(0xffa0efd2), tailLight = solid(0xff176755);
  static final bubbleDark = solid(0xffffd17a), bubbleLight = solid(0xff9c5900);
  static final finDark = tailDark, finLight = tailLight, bellyDark = tailDark, bellyLight = tailLight;
}
""")
p=app/'lib/ui/launch/whale_painter.dart'
s=p.read_text()
p.write_text(s[:s.index('    final t = WhaleMotion.total')] + '''    canvas.save();
    canvas.translate(cover.left, cover.top);
    canvas.scale(cover.width / 108);
    canvas.drawPath(BrandGlyph.tile, Paint()..shader = BrandGlyph.tileFill);
    canvas.drawPath(BrandGlyph.body, Paint()..shader = BrandGlyph.tailDark);
    canvas.drawPath(BrandGlyph.bubble, Paint()..shader = BrandGlyph.bubbleDark);
    canvas.restore();
  }

  @override
''' + s[s.index('  bool shouldRepaint(WhalePainter'):])

def symbol(size, bg, scale=1, alpha=255):
    image = Image.new('RGBA',(size,size),bg)
    draw=ImageDraw.Draw(image)
    def pt(x,y): return (round(size*(.5+(x-54)/108*scale)),round(size*(.5+(y-54)/108*scale)))
    draw.polygon([pt(*p) for p in [(27,32),(38,32),(60,54),(38,76),(27,76),(49,54)]],fill='#A0EFD2')
    draw.rectangle([pt(54,68),pt(81,76)],fill=(255,209,122,alpha))
    return image

icons=res/'mipmap-nodpi'
icons.mkdir()
for suffix,bg in [('', '#11483F'),('_night','#15283f'),('_ink','#242424'),('_frost','#1b5974')]:
    for style in ('','_round','_foreground'):
        symbol(216,bg,1.1).save(icons/('ic_launcher'+suffix+style+'.png'))
for name in ('ic_stat_dsh','ic_launcher_monochrome'):
    (res/'drawable'/(name+'.xml')).write_text('''<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="24dp" android:height="24dp" android:viewportWidth="64" android:viewportHeight="64">
    <path android:fillColor="#FFFFFFFF" android:pathData="M5,10H16L38,32L16,54H5L27,32Z M32,46H59V54H32Z"/>
</vector>''')
(res/"drawable-nodpi").mkdir(exist_ok=True)
for name in ('idle','happy','sleeping'):
    symbol(96,None).save(res/'drawable-nodpi'/f'companion_widget_{name}.png') if (res/'drawable-nodpi').is_dir() else None
folder=app/'assets/whale'
folder.mkdir()
levels=[]
for level,frames in enumerate([1,24,24,24],1):
    sheet=Image.new('RGBA',(720,384))
    for i in range(frames):
        sheet.paste(symbol(96,None,1.55,round(160+95*math.cos(2*math.pi*i/frames))), (i%6*120+12,i//6*96))
    sheet.save(folder/f'cursor_{level}.png')
    levels.append(dict(level=level,image=f'cursor_{level}.png',frames=frames,frameMs=[0,30,20,15][level-1]))
(folder/'whale.json').write_text(json.dumps(dict(frameWidth=120,frameHeight=96,columns=6,levels=levels)))

# Filter the generated guide only in the distribution, keeping upstream sync reproducible.
guide = app / 'assets/skills/dsh-go-guide'
manifest = guide / 'manifest.json'
index = json.loads(manifest.read_text())
for section in ('files', 'harmony'):
    for name, path in list(index[section].items()):
        page = guide / name
        if path.endswith('19-companion.md'):
            del index[section][name]
            page.unlink()
            continue
        lines = []
        about = False
        for line in page.read_text().splitlines(keepends=True):
            if path.endswith('10-settings.md') and 'dshgo://open/about)' in line:
                about = True
                lines.append(line)
                lines.append('  - 查看版本、构建号和开源许可。请通过商店更新。\n' if path.startswith('zh/')
                             else '  - View the version, build number and licenses. Update through the store.\n')
                continue
            if about and line.startswith('  '):
                continue
            about = False
            if path.endswith('01-chat.md'):
                line = line.replace('与项目 GitHub Star 计数', '').replace(', and live GitHub Star count', '')
            if '鲸屿' in line or 'Whale Island' in line:
                if path == 'SKILL.md':
                    line = line.replace('「门廊怎么串门结契」「鲸屿 3D 小屋怎么领」', '').replace(
                        'companion room, porch visits, 3D Whale Island, ', '')
                elif path.endswith('06-pets.md'):
                    line = line.replace('（已认领鲸屿者带编号印记）', '').replace(
                        ' (with a Whale Island number badge if claimed)', '')
                    if '19-companion.md' in line:
                        line = line.split('想找 Live2D')[0].split(' For the Live2D')[0] + '\n'
                elif path.endswith('09-appearance.md'):
                    line = line.split('；伙伴小屋')[0].split('; for Companion room')[0] + '\n'
                elif line.startswith('## '):
                    line = '## 顶部卡片\n' if '鲸屿' in line else '## Top card\n'
                elif '精简模式' in line or 'Put away what' in line:
                    line = ('可以收起**桌宠**和**社区**。\n' if '鲸屿' in line
                            else 'You can hide **Pet** and **Community**.\n')
                else:
                    continue
                if '鲸屿' in line or 'Whale Island' in line:
                    raise ValueError(f'Unexpected island reference in {path}')
            lines.append(line)
        page.write_text(''.join(lines))
manifest.write_text(json.dumps(index, ensure_ascii=False, indent=2) + '\n')
