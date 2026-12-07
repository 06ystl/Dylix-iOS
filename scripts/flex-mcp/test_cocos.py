"""Test the production frame queue/string bridge with an isolated JSB/engine fixture.

The shipped bridge uses the host's V8. The fixture VM uses system JavaScriptCore.
"""
import pathlib
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]


class CocosBridgeTests(unittest.TestCase):
    def test_existing_context_frame_queue_strings_and_errors(self):
        with tempfile.TemporaryDirectory(prefix='flex-mcp-cocos-') as temp:
            binary = pathlib.Path(temp) / 'cocos'
            subprocess.run([
                'xcrun', 'clang', '-fobjc-arc', '-fblocks', '-DFLEX_MCP_COCOS_TESTING=1',
                '-Wall', '-Wextra', '-Wno-unused-parameter', '-I' + str(ROOT / 'Plugins/FLEX'),
                str(pathlib.Path(__file__).with_name('CocosBridgeTests.m')),
                str(ROOT / 'Plugins/FLEX/FLEXMCPCocosBridge.m'),
                '-framework', 'Foundation', '-framework', 'JavaScriptCore', '-o', str(binary)
            ], check=True)
            subprocess.run([str(binary)], check=True, timeout=15)


if __name__ == '__main__':
    unittest.main()
