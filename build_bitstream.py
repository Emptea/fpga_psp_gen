"""Increment the FPGA version and build a Gowin bitstream in one command."""

import argparse
from pathlib import Path
import shutil
import subprocess
import tempfile
import xml.etree.ElementTree as ET

from bump_bitstream_version import VERSION_SOURCE, increment_version, write_version


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--gw-sh", type=Path, default=shutil.which("gw_sh") or
                        r"C:\Gowin\Gowin_V1.9.9.03_Education_x64\IDE\bin\gw_sh.exe",
                        help="path to Gowin gw_sh")
    args = parser.parse_args()
    if not args.gw_sh.is_file():
        parser.error(f"gw_sh not found: {args.gw_sh}")

    root = Path(__file__).resolve().parent
    project = ET.parse(root / "psp.gprj")
    device = project.find("Device")
    original = VERSION_SOURCE.read_bytes()
    updated, old_version, new_version = increment_version(original)

    output = root / "impl"
    output.mkdir(exist_ok=True)
    build = Path(tempfile.mkdtemp(prefix=f"build-{new_version}-", dir=output))
    staged_source = build / VERSION_SOURCE.name
    staged_source.write_bytes(updated)

    commands = [f"set_device -name {device.attrib['name']} {device.attrib['pn']}"]
    for entry in project.findall("FileList/File[@enable='1']"):
        source = root / entry.attrib["path"]
        if source == VERSION_SOURCE:
            source = staged_source
        commands.append(f"add_file {{{source.as_posix()}}}")
    commands.extend(("set_option -verilog_std sysv2017", "set_option -top_module top",
                     "run all", "exit"))
    (build / "build.tcl").write_text("\n".join(commands) + "\n", encoding="utf-8")

    print(f"Building bitstream {new_version} in {build}", flush=True)
    result = subprocess.run([str(args.gw_sh.resolve()), "build.tcl"], cwd=build)
    bitstream = build / "impl" / "pnr" / "ao_0.fs"
    if result.returncode or not bitstream.is_file():
        raise SystemExit(f"Build failed; source version remains unchanged. Build directory: {build}")
    if VERSION_SOURCE.read_bytes() != original:
        raise SystemExit(f"Source changed during build; version was not saved. Bitstream: {bitstream}")

    write_version(VERSION_SOURCE, updated)
    print(f"{old_version} -> {new_version}\nBitstream: {bitstream}")


if __name__ == "__main__":
    main()
