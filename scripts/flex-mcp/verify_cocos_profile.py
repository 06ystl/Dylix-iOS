"""Verify the pinned native ABI profile against the supplied IPA or Mach-O file."""
import argparse
import json
import pathlib
import plistlib
import struct
import uuid
import zipfile


def verify(path):
    if zipfile.is_zipfile(path):
        with zipfile.ZipFile(path) as archive:
            info_name = next(n for n in archive.namelist() if n.startswith('Payload/') and n.endswith('.app/Info.plist') and n.count('/') == 2)
            info = plistlib.loads(archive.read(info_name))
            binary = archive.read(info_name.rsplit('/', 1)[0] + '/' + info['CFBundleExecutable'])
    else:
        binary = pathlib.Path(path).read_bytes()
    assert struct.unpack_from('<II', binary) == (0xfeedfacf, 0x100000c), 'Profile requires thin arm64 Mach-O'
    offset = 32
    image_uuid = None
    segments = []
    for _ in range(struct.unpack_from('<I', binary, 16)[0]):
        command, size = struct.unpack_from('<II', binary, offset)
        if command == 0x1b: image_uuid = str(uuid.UUID(bytes=binary[offset + 8:offset + 24]))
        if command == 0x19:
            vm, vm_size, file_offset, file_size = struct.unpack_from('<QQQQ', binary, offset + 24)
            segments.append((vm, vm_size, file_offset, file_size))
        offset += size
    assert image_uuid == '20a3842b-5f40-395e-8de6-87bfefe70a11', 'Unsupported executable UUID'
    base = 0x100000000

    def words(rva, count):
        address = base + rva
        for vm, _, file_offset, file_size in segments:
            if vm <= address and address + count * 4 <= vm + file_size:
                return struct.unpack_from('<' + 'I' * count, binary, file_offset + address - vm)
        raise AssertionError('Instruction range is not file-backed')

    assert words(0x21ffd8, 4) == (0xd10443ff, 0xa90c6ffc, 0xa90d5ff8, 0xa90e57f6)
    assert words(0x198748, 4) == (0xa9bd57f6, 0xa9014ff4, 0xa9027bfd, 0x910083fd)
    assert words(0x21ffd0, 2) == (0x3946b000, 0xd65f03c0)  # isValid: byte at +0x1ac
    assert words(0x220008, 1) == (0xf940c018,)  # engine thread at +0x180
    assert words(0x21d6f8, 2) == (0x90006654, 0xf9469a93)  # instance slot at +0xee5d30
    assert any(vm <= base + 0xee5d30 < vm + size for vm, size, _, _ in segments)
    return {'uuid': image_uuid, 'engine': 'Creator 2.4.13 / V8 8.0.426.16', 'eval_rva': '0x21ffd8', 'instance_rva': '0xee5d30', 'frame_rva': '0x198748', 'thread_offset': '0x180', 'valid_offset': '0x1ac', 'instruction_profile': 'passed'}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('path')
    args = parser.parse_args()
    print(json.dumps(verify(args.path), indent=2))
