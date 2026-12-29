#!/usr/bin/env python3
"""What an image promises to the people who run it, and what a build drops.

    contract.py config <config.json>     `docker image inspect -f '{{json .Config}}'`
    contract.py files -                  `docker export` of a container, on stdin
    contract.py options <help.txt>       `llama-server --help`
    contract.py compare <published> <new> <removed.tsv>

The first three print one item per line, `kind:value`. Every item is something
a `docker run`, a compose file or a Kubernetes manifest can rely on, so the
rule is one: an item the published image has and the new one has not is a
break, unless tests/contract-removed.tsv lists it with a reason.
scripts/contract-test.sh runs all four. Standard library only; run it as
`python3 -I`.
"""
import json
import posixpath
import re
import sys
import tarfile

# Where the README tells people to mount things.
MOUNT_DIRS = ["/models"]
MOUNT_FILES = ["/run/api-key"]

# Kinds that hold one value: the item that is missing from the new image has
# a counterpart there, and the message can show it.
ONE_VALUE = ("user", "workdir", "entrypoint", "cmd", "healthcheck", "stopsignal", "volumes")


def config_items(config):
    def value(key):
        return json.dumps(config.get(key) or None, sort_keys=True, separators=(",", ":"))

    items = ["user:%s" % (config.get("User") or ""), "workdir:%s" % (config.get("WorkingDir") or "")]
    for kind, key in (("entrypoint", "Entrypoint"), ("cmd", "Cmd"), ("healthcheck", "Healthcheck"),
                      ("stopsignal", "StopSignal"), ("volumes", "Volumes")):
        items.append("%s:%s" % (kind, value(key)))
    items += ["port:%s" % port for port in config.get("ExposedPorts") or {}]
    items += ["env:%s" % var for var in config.get("Env") or []]
    return items


def resolve(entries, path, depth=0):
    """The entry a path leads to, following links inside the image, or None."""
    done = "/"
    parts = [p for p in path.split("/") if p]
    for i, part in enumerate(parts):
        done = posixpath.join(done, part)
        entry = entries.get(done)
        if entry is None:
            return None
        if entry[0] == "link":
            if depth > 40:
                return None
            target = posixpath.normpath(posixpath.join(posixpath.dirname(done), entry[1]))
            rest = "/".join(parts[i + 1:])
            return resolve(entries, posixpath.join(target, rest) if rest else target, depth + 1)
    return entries.get(done)


def mountable(entries, path, kind):
    """Can the engine mount a file or a directory at this path, over nothing?"""
    parts = [p for p in path.split("/") if p]
    done = "/"
    for part in parts[:-1]:
        done = posixpath.join(done, part)
        if done in entries and entries[done][0] != "dir":
            return False
    if path in entries and entries[path][0] != kind:
        return False
    # A mounted directory hides what the image keeps under it.
    return not any(name.startswith(path + "/") for name in entries)


def file_items(stream):
    entries = {}
    with tarfile.open(fileobj=stream, mode="r|*") as tar:
        for member in tar:
            name = posixpath.normpath("/" + member.name)
            if member.isdir():
                entries[name] = ("dir",)
            elif member.issym():
                entries[name] = ("link", member.linkname)
            elif member.islnk():
                entries[name] = entries.get(posixpath.normpath("/" + member.linkname), ("file", member.mode))
            elif member.isreg():
                entries[name] = ("file", member.mode)

    items = set()
    for name, entry in entries.items():
        if entry[0] == "dir":
            continue
        target = resolve(entries, name)
        if target is None or target[0] != "file":
            continue  # a link that leads nowhere is not a file the image ships
        library = re.match(r"(.*\.so)(\.[0-9]+)*$", posixpath.basename(name))
        if library:
            # The version after .so moves with every update; the name does not.
            items.add("library:%s" % posixpath.join(posixpath.dirname(name), library.group(1)))
        elif name.startswith("/app/") and target[1] & 0o111:
            items.add("program:%s" % name)
    items.update("mount:%s" % p for p in MOUNT_DIRS if mountable(entries, p, "dir"))
    items.update("mount:%s" % p for p in MOUNT_FILES if mountable(entries, p, "file"))
    return sorted(items)


def option_items(text):
    """Every option name --help lists, and every variable it reads one from.

    An option llama.cpp keeps in --help only to say "the argument has been
    removed" is refused at start, so it does not count as listed.
    """
    items = set()
    for line in text.splitlines():
        spec = re.match(r"(?:--?[A-Za-z0-9][^\s,]*,\s*)*--?[A-Za-z0-9][^\s,]*", line)
        if spec and "argument has been removed" not in line:
            items.update("option:%s" % name for name in re.split(r",\s*", spec.group(0)))
        for variable in re.findall(r"\(env: ([A-Z][A-Z0-9_]*)\)", line):
            items.add("option-env:%s" % variable)
    return sorted(items)


def read_items(path):
    with open(path, encoding="utf-8") as fh:
        return [line for line in fh.read().splitlines() if line]


def read_removed(path):
    removed, unexplained = set(), []
    with open(path, encoding="utf-8") as fh:
        for line in fh.read().splitlines():
            if not line.strip() or line.startswith("#"):
                continue
            item, _, reason = line.partition("\t")
            if reason.strip():
                removed.add(item)
            else:
                unexplained.append(line)
    return removed, unexplained


def compare(published, new, removed_path):
    old, now = read_items(published), set(read_items(new))
    if not old:
        sys.exit("FAIL: nothing was read from the published image, so nothing was compared")
    removed, unexplained = read_removed(removed_path)
    broken = 0
    for line in unexplained:
        print("FAIL: tests/contract-removed.tsv: no reason after a tab: %r" % line)
        broken += 1
    for item in old:
        if item in now:
            continue
        if item in removed:
            print("listed removal: %s (the release notes have to name it)" % item)
            continue
        kind = item.split(":", 1)[0]
        instead = ""
        if kind in ONE_VALUE:
            instead = " (this build has %s)" % " ".join(
                i.split(":", 1)[1] for i in now if i.split(":", 1)[0] == kind)
        print("FAIL: gone: %s%s" % (item, instead))
        broken += 1
    if broken:
        print("The published image has what is listed above and this build does not. Restore it. If the"
              " removal is meant, add the item, a tab and the reason to tests/contract-removed.tsv, and name"
              " it in CHANGELOG.md and in the release notes.")
        sys.exit(1)
    print("The contract holds: %d items of the published image checked." % len(old))


def main():
    command, args = sys.argv[1], sys.argv[2:]
    if command == "compare":
        compare(*args)
        return
    if command == "config":
        with open(args[0], encoding="utf-8") as fh:
            items = config_items(json.load(fh))
    elif command == "files":
        items = file_items(sys.stdin.buffer)
    elif command == "options":
        with open(args[0], encoding="utf-8") as fh:
            items = option_items(fh.read())
    else:
        sys.exit(__doc__)
    print("\n".join(items))


if __name__ == "__main__":
    main()
