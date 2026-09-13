#!/usr/bin/env python3
"""Three-way merge for locale JSON: upstream's new keys come in, this fork's own
edits and deletions win on every divergence.

    script/port/json3way.py <base-rev> <ours-rev> <theirs-rev> <path>
"""
import json, subprocess, sys, collections

MISSING = object()


def load(rev, path):
    out = subprocess.run(['git', 'show', f'{rev}:{path}'], capture_output=True, text=True)
    if out.returncode != 0:
        return {}
    return json.loads(out.stdout, object_pairs_hook=collections.OrderedDict)


def merge(base, ours, theirs):
    result = collections.OrderedDict()
    keys = list(theirs.keys()) + [k for k in ours if k not in theirs]
    for k in keys:
        b = base.get(k, MISSING)
        o = ours.get(k, MISSING)
        t = theirs.get(k, MISSING)
        if o is MISSING and t is MISSING:
            continue
        if o is MISSING:
            # deleted here; keep it deleted unless upstream turned it into something new
            if b is not MISSING and b == t:
                continue
            result[k] = t
            continue
        if t is MISSING:
            result[k] = o
            continue
        if o == t or b == o:
            result[k] = t
            continue
        if b == t:
            result[k] = o
            continue
        if isinstance(o, dict) and isinstance(t, dict):
            result[k] = merge(b if isinstance(b, dict) else {}, o, t)
        else:
            result[k] = o
    return result


if __name__ == '__main__':
    base_rev, ours_rev, theirs_rev, path = sys.argv[1:5]
    merged = merge(load(base_rev, path), load(ours_rev, path), load(theirs_rev, path))
    with open(path, 'w', encoding='utf-8') as f:
        json.dump(merged, f, ensure_ascii=False, indent=2)
        f.write('\n')
