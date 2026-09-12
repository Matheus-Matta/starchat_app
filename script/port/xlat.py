#!/usr/bin/env python3
"""Translate an upstream chatwoot tree into starchats naming.

Rules (derived from the existing `xlat` branch, plus the fork's later
chatwoot -> starchats rename):

  path segment `enterprise`      -> `starchat`
  `captain` anywhere in a path   -> `cosmos`   (case preserving)
  `lib/captain/`                 -> `starchat/lib/cosmos/`
  `spec/lib/captain/`            -> `spec/starchat/lib/cosmos/`
  `chatwoot` anywhere            -> `starchats` (case preserving)
  content `Enterprise::`         -> `Starchat::`

`@chatwoot/*` npm packages, github.com/chatwoot URLs and the chatwoot_* database
names are left alone, matching what the fork kept.
"""
import os, re, sys

BINARY_EXT = {'.png', '.jpg', '.jpeg', '.gif', '.ico', '.woff', '.woff2', '.ttf',
              '.eot', '.pdf', '.zip', '.gz', '.mp3', '.mp4', '.webm', '.webp',
              '.svgz', '.otf', '.jar', '.wasm'}

SPECIAL_PATHS = {
    'app/javascript/dashboard/routes/dashboard/settings/sla/SLAPaywallEnterprise.vue':
        'app/javascript/dashboard/routes/dashboard/settings/sla/SLAPaywallStarchat.vue',
    'app/views/super_admin/settings/_upgrade_button_enterprise.html.erb':
        'app/views/super_admin/settings/_upgrade_button_starchat.html.erb',
    'config/initializers/01_inject_enterprise_edition_module.rb':
        'config/initializers/01_inject_starchat_edition_module.rb',
}

# left untouched by the fork's rename
KEEP = [
    re.compile(r'@chatwoot/'),
    re.compile(r'github\.com/chatwoot'),
    re.compile(r'chatwoot_(?:dev|test|production|prod)\b'),
]

CASES = [('captain', 'cosmos'), ('Captain', 'Cosmos'), ('CAPTAIN', 'COSMOS'),
         ('chatwoot', 'starchats'), ('Chatwoot', 'Starchats'), ('CHATWOOT', 'STARCHATS')]


def rename_words(text):
    for src, dst in CASES:
        text = text.replace(src, dst)
    return text


def xlat_path(p):
    if p in SPECIAL_PATHS:
        p = SPECIAL_PATHS[p]
    elif p.startswith('lib/captain/'):
        p = 'starchat/' + p
    elif p.startswith('spec/lib/captain/'):
        p = 'spec/starchat/lib/captain/' + p[len('spec/lib/captain/'):]
    parts = p.split('/')
    out = []
    for i, seg in enumerate(parts):
        if i < len(parts) - 1:
            if seg == 'enterprise':
                seg = 'starchat'
            elif seg == 'Enterprise':
                seg = 'Starchat'
        out.append(rename_words(seg))
    return '/'.join(out)


def xlat_content(text):
    holes = []

    def stash(m):
        holes.append(m.group(0))
        return '\x00%d\x00' % (len(holes) - 1)

    for pattern in KEEP:
        text = pattern.sub(stash, text)
    text = rename_words(text)
    text = text.replace('Enterprise::', 'Starchat::')
    for i, original in enumerate(holes):
        text = text.replace('\x00%d\x00' % i, original)
    return text


def main(root):
    files = []
    for dirpath, dirnames, filenames in os.walk(root):
        if '.git' in dirnames:
            dirnames.remove('.git')
        for fn in filenames:
            files.append(os.path.relpath(os.path.join(dirpath, fn), root))

    # resolve collisions deterministically: the enterprise/ copy wins, as the
    # existing xlat branch did for spec/enterprise/lib/captain/base_task_service_spec.rb
    targets = {}
    for rel in sorted(files):
        dest = xlat_path(rel)
        if dest in targets:
            keep = rel if rel.startswith(('enterprise/', 'spec/enterprise/')) else targets[dest]
            sys.stderr.write('collision on %s: keeping %s\n' % (dest, keep))
            targets[dest] = keep
        else:
            targets[dest] = rel

    keepers = set(targets.values())
    for rel in files:
        full = os.path.join(root, rel)
        if rel not in keepers:
            os.remove(full)
            continue
        if os.path.splitext(rel)[1].lower() not in BINARY_EXT:
            try:
                with open(full, 'r', encoding='utf-8') as f:
                    data = f.read()
            except (UnicodeDecodeError, IsADirectoryError):
                data = None
            if data is not None:
                new = xlat_content(data)
                if new != data:
                    with open(full, 'w', encoding='utf-8') as f:
                        f.write(new)

    for dest, rel in targets.items():
        if dest == rel:
            continue
        src = os.path.join(root, rel)
        dst = os.path.join(root, dest)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        os.rename(src, dst)

    for dirpath, dirnames, filenames in os.walk(root, topdown=False):
        if '.git' in dirpath.split(os.sep):
            continue
        if not os.listdir(dirpath) and os.path.abspath(dirpath) != os.path.abspath(root):
            os.rmdir(dirpath)


if __name__ == '__main__':
    main(sys.argv[1])
