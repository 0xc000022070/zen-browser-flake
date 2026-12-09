"""Replace the executable of each supported command in a validated desktop file."""

import configparser
import re
import sys
from os import X_OK, access
from pathlib import Path

MAIN = "Desktop Entry"
ACTION_PREFIX = "Desktop Action "
EXEC = re.compile(r"^([ \t]*Exec[ \t]*=[ \t]*)([^ \t\r\n]+)")


def rewrite(text, browser, launcher):
    # Parse the group structure separately so the output retains the original
    # formatting, localized keys and Exec suffixes, including field codes.
    entry = configparser.ConfigParser(
        delimiters=("=",), interpolation=None, default_section=""
    )
    entry.optionxform = str
    entry.read_string(text)

    if entry[MAIN].getboolean("DBusActivatable", fallback=False):
        raise ValueError("DBusActivatable entries can bypass Exec")
    if browser == launcher:
        raise ValueError("the launcher must be distinct from the browser executable")
    for executable in (browser, launcher):
        if not re.fullmatch(r"/[a-zA-Z0-9_./+-]+", str(executable)):
            raise ValueError(
                "executable path requires unsupported desktop-entry quoting"
            )
        if not executable.is_file() or not access(executable, X_OK):
            raise ValueError(f"missing executable {executable}")

    actions = entry[MAIN].get("Actions", "").rstrip(";").split(";")
    groups = [MAIN, *(ACTION_PREFIX + action for action in actions if action)]
    if len(groups) != len(set(groups)):
        raise ValueError("duplicate desktop action IDs")
    if {group for group in entry if group.startswith(ACTION_PREFIX)} != set(groups[1:]):
        raise ValueError("desktop action groups must match Actions")
    if {group for group in entry.sections() if "Exec" in entry[group]} != set(groups):
        raise ValueError("expected one Exec in the main entry and each declared action")

    rewritten = []
    seen = set()
    group = None
    for line in text.splitlines(keepends=True):
        if line.strip().startswith("[") and line.strip().endswith("]"):
            group = line.strip()[1:-1]
        match = EXEC.match(line)
        if match:
            if group not in groups or group in seen:
                raise ValueError(f"unexpected Exec in [{group}]")
            if match[2] not in (browser.name, str(browser)):
                raise ValueError(f"unexpected Exec executable in [{group}]: {match[2]}")
            line = f"{match[1]}{launcher}{line[match.end() :]}"
            seen.add(group)
        rewritten.append(line)
    if seen != set(groups):
        raise ValueError("could not locate all desktop Exec lines")
    return "".join(rewritten)


def main():
    source, browser, launcher, output = map(Path, sys.argv[1:])
    try:
        text = source.read_bytes().decode("utf-8")
        output.write_bytes(rewrite(text, browser, launcher).encode("utf-8"))
    except (configparser.Error, KeyError, ValueError) as error:
        sys.exit(f"programs.zen-browser.desktopEntry.launcher: {source.name}: {error}")


if __name__ == "__main__":
    main()
