#!/usr/bin/env python3
"""Breaks one changed line at a time and lists the breaks that no spec catches.

Usage: breaks.py <repo> <base ref> <file>...

For a Lua repo whose busted specs are in spec/. It breaks the lines of each file that differ between the base and the
last commit, so commit first. It works in copies in a temporary folder and leaves the repo alone, and runs the specs that
reach the file through what they require. A line it lists as missed needs a spec, unless the break changes nothing anyone
could see. One it lists as timed out is no answer either way: a loop with no end does it, and so does a busy computer.
"""
import collections, concurrent.futures, os, queue, re, subprocess, sys, tempfile, time

SWAPS = [(" == ", " ~= "), (" ~= ", " == "), (" < ", " <= "), (" > ", " >= "), (" <= ", " < "), (" >= ", " > "),
         (" and ", " or "), (" or ", " and "), (" + ", " - "), (" - ", " + "), (" // ", " * "),
         ("true", "false"), ("false", "true"), (" not ", " ")]
# How many spec files run at a time, those nearest to the change first, since most breaks fail there.
BATCH = 6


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
    """The spec files that reach path through what they require, those in the fewest steps first."""
    users = collections.defaultdict(set)
    for folder, _, names in os.walk(root):
        for name in names:
            if name.endswith(".lua"):
                user = os.path.relpath(os.path.join(folder, name), root)
                for module in re.findall(r'(?:require|dofile|loadfile)\("([^"]+)"', open(os.path.join(root, user)).read()):
                    users[module.removesuffix(".lua").replace(".", "/") + ".lua"].add(user)
    order, seen = [path], {path}
    for found in order:
        for user in sorted(users[found] - seen):
            seen.add(user)
            order.append(user)
    return [f for f in order if f.startswith("spec") and f.endswith("_spec.lua")]


def main():
    if len(sys.argv) < 4:
        sys.exit(__doc__)
    repo, base, files = os.path.abspath(sys.argv[1]), sys.argv[2], sys.argv[3:]
    env = dict(os.environ, PATH=os.path.expanduser("~/.luarocks/bin") + ":" + os.environ["PATH"])
    paths = subprocess.run(["luarocks", "--lua-version", "5.4", "path"], capture_output=True, text=True).stdout
    env.update(re.findall(r"export (LUA\w+)='(.*)'", paths))
    workers = max(1, os.cpu_count() - 1)
    with tempfile.TemporaryDirectory(prefix="breaks.") as folder:
        copies = queue.Queue()
        for i in range(workers):
            copy = os.path.join(folder, str(i))
            os.mkdir(copy)
            subprocess.run(f"git -C '{repo}' archive HEAD | tar -x -C '{copy}'", shell=True, check=True)
            copies.put(copy)

        def run(copy, specs, limit):
            """What busted says of specs in copy: passed, failed or timed out."""
            busted = ["busted", "--no-keep-going", "-o", "plainTerminal", *specs]
            try:
                code = subprocess.run(busted, cwd=copy, env=env, capture_output=True, timeout=limit).returncode
            except subprocess.TimeoutExpired:
                return "timed out"
            return "failed" if code else "passed"

        orders = {path: specs_by_distance(copy, path) for path in files}
        # How long each spec file takes with nothing broken.
        seconds = {}

        def unbroken(spec):
            copy, started = copies.get(), time.monotonic()
            try:
                result = run(copy, [spec], 120)
            finally:
                copies.put(copy)
            seconds[spec] = time.monotonic() - started
            return result

        reached = sorted({spec for order in orders.values() for spec in order})
        with concurrent.futures.ThreadPoolExecutor(workers) as pool:
            wrong = [f"{spec} {result}" for spec, result in zip(reached, pool.map(unbroken, reached)) if result != "passed"]
        if wrong:
            sys.exit("before anything is broken: " + ", ".join(wrong))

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
                for i in range(0, len(orders[path]), BATCH):
                    batch = orders[path][i:i + BATCH]
                    result = run(copy, batch, 5 + 4 * sum(seconds[spec] for spec in batch))
                    if result != "passed":
                        return "caught" if result == "failed" else result
                return "missed"
            finally:
                open(target, "w").write(text)
                copies.put(copy)

        jobs, lines = [], {path: open(os.path.join(copy, path)).read().split("\n") for path in files}
        for path in files:
            for number in sorted(changed_lines(repo, base, path)):
                jobs += [(path, number, what, broken) for what, broken in breaks_of(lines[path][number - 1])]
        counts = collections.Counter()
        with concurrent.futures.ThreadPoolExecutor(workers) as pool:
            for (path, number, what, _), result in zip(jobs, pool.map(outcome, jobs)):
                counts[result] += 1
                if result in ("missed", "timed out"):
                    print(f"{result}: {path}:{number}  [{what}]  {lines[path][number - 1].strip()}", flush=True)
        print(f"{counts['caught']} caught, {counts['missed']} missed, {counts['timed out']} timed out")


main()
