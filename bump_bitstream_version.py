"""Increment the FPGA bitstream version before building."""

import re
from pathlib import Path


VERSION_SOURCE = Path(__file__).resolve().parent / "src" / "uart_fsm.v"


def increment_version(data):
    pattern = rb"(VERSION_(?:MAJOR|MINOR) = 8'd)(\d+)(;)"
    matches = list(re.finditer(pattern, data))
    if len(matches) != 2 or [match[1] for match in matches] != [
        b"VERSION_MAJOR = 8'd", b"VERSION_MINOR = 8'd"
    ]:
        raise SystemExit("Cannot find the bitstream version in src/uart_fsm.v")

    major, minor = (int(match[2]) for match in matches)
    if not (0 <= major <= 255 and 0 <= minor <= 255):
        raise SystemExit("Invalid bitstream version: expected two bytes")
    if (major, minor) == (255, 255):
        raise SystemExit("Bitstream version exhausted")
    next_major, next_minor = (major + 1, 0) if minor == 255 else (major, minor + 1)
    values = iter((next_major, next_minor))
    updated = re.sub(pattern, lambda match: match[1] + str(next(values)).encode() + match[3], data)
    return updated, f"{major}.{minor}", f"{next_major}.{next_minor}"


def write_version(source, updated):
    temporary = source.with_suffix(".v.tmp")
    temporary.write_bytes(updated)
    temporary.replace(source)


def main():
    updated, old_version, new_version = increment_version(VERSION_SOURCE.read_bytes())
    write_version(VERSION_SOURCE, updated)
    print(f"{old_version} -> {new_version}")


if __name__ == "__main__":
    main()
