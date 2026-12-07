"""Send a PSP command over UART and print the TX and RX frames in hex."""

import argparse
import binascii
import sys


def byte_value(text):
    try:
        value = int(text, 16 if text.lower().startswith("0x") else 10)
    except ValueError as exc:
        raise argparse.ArgumentTypeError("expected a decimal or 0x-prefixed byte") from exc
    if not 0 <= value <= 255:
        raise argparse.ArgumentTypeError("value must be in the range 0..255")
    return value


def frame(*fields):
    payload = bytes(fields)
    return payload + binascii.crc_hqx(payload, 0xFFFF).to_bytes(2, "big")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", default="COM18", help="serial port (default: COM18)")
    parser.add_argument("--generator", type=byte_value, choices=(0, 1), default=0,
                        help="generator index (default: 0)")
    commands = parser.add_subparsers(dest="action", required=True)
    commands.add_parser("on", help="enable PSP")
    commands.add_parser("off", help="disable PSP")
    commands.add_parser("width", help="set shared bit duration for both generators").add_argument(
        "ticks", type=byte_value
    )
    commands.add_parser("delay", help="set delay from SYNC in ticks").add_argument(
        "ticks", type=byte_value
    )
    args = parser.parse_args()

    try:
        import serial
    except ImportError:
        print("Install pySerial: python -m pip install pyserial", file=sys.stderr)
        return 1

    if args.action in ("on", "off"):
        command, argument = 0x01, int(args.action == "on")
    else:
        command, argument = (0x02 if args.action == "width" else 0x03), args.ticks

    request = frame(0xAA, command, args.generator, argument)
    try:
        with serial.Serial(args.port, 115200, timeout=1, write_timeout=1) as port:
            port.reset_input_buffer()
            print(f"TX: {request.hex(' ').upper()}", flush=True)
            port.write(request)
            response = port.read(5)
    except serial.SerialException as exc:
        print(f"UART error: {exc}", file=sys.stderr)
        return 1

    received = response.hex(" ").upper() if response else "<timeout>"
    print(f"RX: {received}")
    expected = frame(0xBB, command, 0x00)
    if response != expected:
        print(f"Expected: {expected.hex(' ').upper()}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
