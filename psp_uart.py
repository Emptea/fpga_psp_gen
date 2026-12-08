"""Send a PSP command over UART and print the TX and RX frames in hex."""

import argparse
import binascii
from pathlib import Path
import sys


def unsigned_value(text, maximum):
    try:
        value = int(text, 16 if text.lower().startswith("0x") else 10)
    except ValueError as exc:
        raise argparse.ArgumentTypeError("expected a decimal or 0x-prefixed integer") from exc
    if not 0 <= value <= maximum:
        raise argparse.ArgumentTypeError(f"value must be in the range 0..{maximum}")
    return value


def byte_value(text):
    return unsigned_value(text, 255)


def word_value(text):
    return unsigned_value(text, 65535)


def frame(*fields):
    payload = bytes(fields)
    return payload + binascii.crc_hqx(payload, 0xFFFF).to_bytes(2, "big")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", default="COM18", help="serial port (default: COM18)")
    parser.add_argument("--generator", type=byte_value, choices=(0, 1), default=0,
                        help="generator index (default: 0)")
    commands = parser.add_subparsers(dest="action", required=True)
    commands.add_parser("version", help="read the FPGA bitstream version")
    commands.add_parser("on", help="enable PSP")
    commands.add_parser("off", help="disable PSP")
    commands.add_parser("width", help="set shared bit duration for both generators").add_argument(
        "ticks", type=byte_value
    )
    commands.add_parser("delay", help="set delay from SYNC in ticks").add_argument(
        "ticks", type=byte_value
    )
    commands.add_parser("sync-delay", help="set delayed SYNC output in ticks").add_argument(
        "ticks", type=byte_value
    )
    commands.add_parser("sync-width", help="set delayed SYNC pulse width in ticks").add_argument(
        "ticks", type=byte_value
    )
    commands.add_parser("length", help="set shared PSP length (127, 255, 511, 1023, 2047, 4095)").add_argument(
        "bits", type=word_value
    )
    commands.add_parser("upload", help="upload 512 bytes from a HEX .txt or binary file").add_argument(
        "file", type=Path
    )
    args = parser.parse_args()

    try:
        import serial
    except ImportError:
        print("Install pySerial: python -m pip install pyserial", file=sys.stderr)
        return 1

    if args.action == "version":
        command, argument = 0x00, b""
    elif args.action == "upload":
        command = 0x05
        try:
            if args.file.suffix.lower() == ".txt":
                argument = bytes.fromhex(args.file.read_text(encoding="utf-8-sig"))
            else:
                argument = args.file.read_bytes()
        except OSError as exc:
            parser.error(str(exc))
        except ValueError:
            parser.error("the text file must contain HEX byte pairs; spaces and newlines are optional")
        if len(argument) != 512:
            parser.error("upload requires exactly 512 bytes")
    elif args.action == "length":
        command = 0x04
        argument = args.bits.to_bytes(2, "big")
    elif args.action in ("on", "off"):
        command, argument = 0x01, int(args.action == "on")
    elif args.action == "sync-delay":
        command, argument = 0x06, args.ticks
    elif args.action == "sync-width":
        command, argument = 0x07, args.ticks
    else:
        command, argument = (0x02 if args.action == "width" else 0x03), args.ticks

    if args.action not in ("version", "length", "upload"):
        argument = bytes((argument,))
    request = frame(0xAA, command, args.generator, *argument)
    try:
        with serial.Serial(args.port, 115200, timeout=1, write_timeout=1) as port:
            port.reset_input_buffer()
            print(f"TX: {request.hex(' ').upper()}", flush=True)
            port.write(request)
            response = port.read(6 if command == 0x00 else 5)
    except serial.SerialException as exc:
        print(f"UART error: {exc}", file=sys.stderr)
        return 1

    received = response.hex(" ").upper() if response else "<timeout>"
    print(f"RX: {received}")
    if command == 0x00:
        if len(response) != 6 or response != frame(0xBB, command, *response[2:4]):
            print("Invalid FPGA version response", file=sys.stderr)
            return 1
        print(f"{response[2]}.{response[3]}")
        return 0
    if command == 0x04 and response == frame(0xBB, command, 0x01):
        print("FPGA rejected the PSP length", file=sys.stderr)
        return 1
    expected = frame(0xBB, command, 0x00)
    if response != expected:
        print(f"Expected: {expected.hex(' ').upper()}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
