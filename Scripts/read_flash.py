"""Read a board's flash into a file:  python read_flash.py PORT BAUD OUTPUT [ADDRESS SIZE]

This does what `esptool read-flash 0 ALL` does, but survives a stall that esptool runs into on the built-in USB
of chips such as the ESP32-S3: a block whose size on the wire is a multiple of the 64-byte USB packet never
arrives, and both sides wait. The stub waits for an acknowledgement after each block, so this script
acknowledges a stuck block early. The next block then pushes the stuck bytes out.

With --firmware instead of an address, only what says which app the board runs is read: the partition table,
the OTA choice and the start of each app. The output file has those parts at their places and nothing else.

Blank areas are not transferred: the chip sums each 64 KB piece itself, and a blank piece is known from its sum.
Everything that is transferred is checked against an MD5 sum from the chip.
"""
import hashlib
import signal
import struct
import sys

from esptool.cmds import _set_flash_parameters, attach_flash, detect_chip, detect_flash_size, reset_chip, run_stub

BLOCK = 4096
PIECE = 16 * BLOCK


class Frames:
    """SLIP frames from the serial port. `next()` returns None when nothing has arrived for a moment."""

    def __init__(self, port):
        self.port = port
        self.buffer = bytearray()

    def next(self):
        while True:
            start = self.buffer.find(0xC0)
            end = self.buffer.find(0xC0, start + 1) if start >= 0 else -1
            if end == start + 1 and start >= 0:
                del self.buffer[:end]  # the second marker starts the frame
                continue
            if end > start >= 0:
                frame = bytes(self.buffer[start + 1:end])
                del self.buffer[:end + 1]
                return frame.replace(b"\xdb\xdc", b"\xc0").replace(b"\xdb\xdd", b"\xdb")
            chunk = self.port.read(self.port.in_waiting or 1)
            if not chunk:
                return None
            self.buffer += chunk


def read(esp, address, size):
    port = esp._port
    request = struct.pack("<IIII", address, size, BLOCK, 64)
    esp.command(esp.ESP_CMDS["READ_FLASH"], request, wait_response=False)
    port.timeout = 0.25
    frames = Frames(port)

    response = frames.next() or frames.next()
    if not response or response[0] != 1 or response[8:10] != b"\x00\x00":
        raise RuntimeError("The board refused to read its flash.")

    data = bytearray()
    acknowledged = 0
    idle = 0

    def acknowledge(count):
        nonlocal acknowledged
        if count > acknowledged:
            esp.write(struct.pack("<I", count))
            acknowledged = count
            return True
        return False

    while len(data) < size:
        frame = frames.next()
        if frame is None:
            idle += 1
            # Stuck? Acknowledge the block that should have arrived by now.
            if not acknowledge(min(size, len(data) + BLOCK)) and idle > 20:
                raise RuntimeError(f"The board stopped sending at {address + len(data):#x}.")
            continue
        idle = 0
        if len(frame) != min(BLOCK, size - len(data)):
            raise RuntimeError(f"Damaged data at {address + len(data):#x}.")
        data += frame
        acknowledge(len(data))

    digest = None
    for _ in range(20):
        digest = frames.next()
        if digest is not None:
            break
    if digest != hashlib.md5(data).digest():
        raise RuntimeError("The data does not match the board's checksum.")
    return data


def read_all(esp, address, size):
    data = bytearray()
    while len(data) < size:
        start = address + len(data)
        length = min(PIECE, size - len(data))
        blank = b"\xff" * length
        if esp.flash_md5sum(start, length) == hashlib.md5(blank).hexdigest():
            data += blank
        else:
            data += read(esp, start, length)
        print(f"Reading from {start:#010x} {100 * len(data) / size:.1f}% {len(data)}/{size} bytes", flush=True)
    return data


def read_firmware_parts(esp, file):
    def part(address, size):
        data = read_all(esp, address, size)
        file.seek(address)
        file.write(data)
        return data

    table = part(0x8000, 0x1000)
    for start in range(0, len(table), 32):
        magic, kind, subtype, offset = struct.unpack_from("<2sBBI", table, start)
        if magic != b"\xaa\x50":
            break
        if kind == 0:  # an app
            part(offset, 0x1000)
        elif kind == 1 and subtype == 0:  # otadata
            part(offset, 0x2000)


def main():
    # Cancelling must still restart the board.
    signal.signal(signal.SIGTERM, lambda *_: sys.exit("Cancelled."))
    name, baud, output = sys.argv[1], int(sys.argv[2]), sys.argv[3]
    esp = detect_chip(name)
    # ESPY shows these; esptool's command line prints the same two lines.
    print(f"Chip type:          {esp.get_chip_description()}")
    print(f"Features:           {', '.join(esp.get_chip_features())}")
    print(f"MAC:                {':'.join(f'{byte:02x}' for byte in esp.read_mac())}")
    esp = run_stub(esp)
    if baud > 115200:
        esp.change_baud(baud)
    attach_flash(esp)
    try:
        flash_size = detect_flash_size(esp)
        if flash_size:
            print(f"Detected flash size: {flash_size}")
        if sys.argv[4:] == ["--firmware"]:
            _set_flash_parameters(esp)
            with open(output, "wb") as file:
                read_firmware_parts(esp, file)
            return
        if len(sys.argv) > 4:
            address, size = int(sys.argv[4], 0), int(sys.argv[5], 0)
        else:
            text = flash_size
            if not text:
                raise RuntimeError("Could not tell how large the flash is.")
            address, size = 0, int(text[:-2]) * (1 << 20 if text.endswith("MB") else 1 << 10)
        _set_flash_parameters(esp)

        data = read_all(esp, address, size)
        with open(output, "wb") as file:
            file.write(data)
        print(f"Read {len(data)} bytes, checksum verified.")
    finally:
        reset_chip(esp, "hard-reset")


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        sys.exit(f"A fatal error occurred: {error}")
