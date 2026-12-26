#!/usr/bin/env python3
"""Breaks one changed line at a time and lists the breaks that no spec catches.

Usage: breaks.py <repo> <base ref> <file>...

For a Lua repo whose busted specs are in spec/. It breaks the lines of each file that differ between the base and the
last commit, so commit first. It works in copies in a temporary folder and leaves the repo alone. A line it lists needs
a spec, unless the break changes nothing anyone could see. 60 breaks take about a minute.
"""
import collections, concurrent.futures, os, queue, re, subprocess, sys, tempfile

SWAPS = [(" == ", " ~= "), (" ~= ", " == "), (" < ", " <= "), (" > ", " >= "), (" <= ", " < "), (" >= ", " > "),
         (" and ", " or "), (" or ", " and "), (" + ", " - "), (" - ", " + "), (" // ", " * "),
         ("true", "false"), ("false", "true"), (" not ", " ")]
# How many of the spec files nearest to a change run first, since most breaks fail there.
NEAREST = 6


def git(repo, *args):
    return subprocess.run(["git", "-C", repo, *args], capture_output=True, text=True, check=True).stdout


def changed_lines(repo, base, path):
    lines = set()
    for start, count in re.findall(r"^@@ -\S+ \+(\d+)(?:,(\d+))? @@", git(repo, "diff", "-U0", base, "HEAD", "--", path), re.M):
        lines |= set(range(int(start), int(start) + int(count or 1)))
    return lines


def breaks_of(line):
    """The ways to break line, each as what it does and the line it leaves."""
    code = line.split("--")[0].rstrip()
    text, indent = code.strip(), re.match(r"\s*", line)[0]
    whole = text.count("(") == text.count(")") and not text.endswith(("{", "(", ",", "function()"))
    if not text or "require(" in text:
        return
    if text == "return" or whole and re.match(r"[\w.\[\]:]+(\(.*\)|(, [\w.\[\]]+)* = .+)$", text):
        yield "gone", indent
    elif whole and re.match(r"return .+", text) and "function" not in text:
        yield "returns nil", indent + "return nil"
    for old, new in SWAPS:
        at = code.find(old)
        if at >= 0 and '"' not in code[max(0, at - 1):at + len(old) + 1]:
            yield f"{old.strip()} to {new.strip() or 'nothing'}", code[:at] + new + code[at + len(old):]


def specs_by_distance(root, path):
    """Every spec file, those that reach path through the fewest requires first."""
    users = collections.defaultdict(set)
    for folder, _, names in os.walk(root):
        for name in names:
            if name.endswith(".lua"):
                user = os.path.relpath(os.path.join(folder, name), root)
                for module in re.findall(r'require\("([^"]+)"\)', open(os.path.join(root, user)).read()):
                    users[module.replace(".", "/") + ".lua"].add(user)
    order, seen = [path], {path}
    for found in order:
        for user in sorted(users[found] - seen):
            seen.add(user)
            order.append(user)
    specs = sorted(os.path.join("spec", n) for n in os.listdir(os.path.join(root, "spec")) if n.endswith("_spec.lua"))
    near = [f for f in order if f in specs]
    return near + [s for s in specs if s not in seen]


def main():
    if len(sys.argv) < 4:
        sys.exit(__doc__)
    repo, base, files = os.path.abspath(sys.argv[1]), sys.argv[2], sys.argv[3:]
    env = dict(os.environ, PATH=os.path.expanduser("~/.luarocks/bin") + ":" + os.environ["PATH"])
    paths = subprocess.run(["luarocks", "--lua-version", "5.4", "path"], capture_output=True, text=True).stdout
    env.update(re.findall(r"export (LUA\w+)='(.*)'", paths))
    workers = max(1, os.cpu_count() // 2)
    with tempfile.TemporaryDirectory(prefix="breaks.") as folder:
        copies = queue.Queue()
        for i in range(workers):
            copy = os.path.join(folder, str(i))
            os.mkdir(copy)
            subprocess.run(f"git -C '{repo}' archive HEAD | tar -x -C '{copy}'", shell=True, check=True)
            copies.put(copy)

        def passes(copy, specs):
            run = ["timeout", "120", "busted", "--no-keep-going", "-o", "plainTerminal", *specs]
            return subprocess.run(run, cwd=copy, env=env, capture_output=True).returncode == 0

        orders = {path: specs_by_distance(copy, path) for path in files}

        def share_passes(i):
            copy = copies.get()
            try:
                return passes(copy, orders[files[0]][i::workers])
            finally:
                copies.put(copy)

        with concurrent.futures.ThreadPoolExecutor(workers) as pool:
            if not all(pool.map(share_passes, range(workers))):
                sys.exit("the specs fail before anything is broken")

        def outcome(job):
            path, number, what, broken = job
            copy = copies.get()
            target = os.path.join(copy, path)
            text = open(target).read()
            lines = text.split("\n")
            lines[number - 1] = broken
            open(target, "w").write("\n".join(lines))
            try:
                if subprocess.run(["luac5.4", "-p", target], capture_output=True).returncode:
                    return "not Lua"
                specs = orders[path]
                return "missed" if passes(copy, specs[:NEAREST]) and passes(copy, specs[NEAREST:]) else "caught"
            finally:
                open(target, "w").write(text)
                copies.put(copy)

        jobs = []
        for path in files:
            source = open(os.path.join(copy, path)).read().split("\n")
            for number in sorted(changed_lines(repo, base, path)):
                jobs += [(path, number, what, broken) for what, broken in breaks_of(source[number - 1])]
        with concurrent.futures.ThreadPoolExecutor(workers) as pool:
            results = list(pool.map(outcome, jobs))
        tried = [(job, result) for job, result in zip(jobs, results) if result != "not Lua"]
        missed = [job for job, result in tried if result == "missed"]
        print(f"{len(tried)} breaks, {len(tried) - len(missed)} caught, {len(missed)} not:")
        for path, number, what, _ in missed:
            print(f"{path}:{number}  [{what}]  {open(os.path.join(copy, path)).read().split(chr(10))[number - 1].strip()}")


main()
