"""Export the loopback-only Agent Host, independent of Android releases."""
import hashlib
import json
from pathlib import Path
import shutil
import sys

root = Path(__file__).resolve().parents[1] / 'runtime/agent-host'
dest = Path(sys.argv[1]).resolve()
dest.mkdir(mode=0o700)
for path in ['LICENSE', 'bin/private-host.js', 'lib/private-server.js', 'lib/ws.js',
             'lib/instance.js', 'lib/diagnostic-log.js', 'lib/web-hive.js', 'lib/web-hive-link.js',
             'lib/web-hive-plugin.js', 'lib/hive', 'lib/agents', 'lib/vendor/agent-backends']:
    source = root / path
    target = dest / path
    target.parent.mkdir(parents=True, exist_ok=True)
    if source.is_dir():
        shutil.copytree(source, target, ignore=shutil.ignore_patterns(
            'agent-install.js', 'package-install.js', 'claude-sdk.js', 'node_modules', '*.map'))
    else:
        shutil.copyfile(source, target)

# The shared hub also supports upstream installers. The standalone distribution
# cannot load those installers or a global SDK even if a future caller asks.
(dest / 'lib/agents/agent-install.js').write_text("""export const installationOf = () => undefined;
export function installAgent() { throw new Error('installation disabled'); }
""")
(dest / 'lib/agents/claude-sdk.js').write_text("""export const bundledClaude = () => undefined;
export const claudeSdkInstalledVersion = () => undefined;
export function useInstalledClaudeSdk() { throw new Error('SDK disabled'); }
""")
manifest = json.loads((root / 'package.json').read_text())
manifest.update(name='pocket-agents-host', version='0.1.0-private.1',
                bin={'pocket-agents-host': 'bin/private-host.js'}, private=True)
manifest.pop('repository', None)
(dest / 'package.json').write_text(json.dumps(manifest, indent=2) + '\n')
digest = hashlib.sha256()
for path in sorted(dest.rglob('*')):
    if not path.is_file() or path.name == 'LICENSE':
        continue
    data = path.read_bytes()
    digest.update(f'{path.relative_to(dest).as_posix()}\0{len(data)}\0'.encode())
    digest.update(data)
print(digest.hexdigest()[:16])
