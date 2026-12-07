"""Execute the production JSON/ABI adapter against real Objective-C fixture methods."""
import pathlib
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]


class InvocationTests(unittest.TestCase):
    def test_class_instance_arguments_returns_and_errors(self):
        with tempfile.TemporaryDirectory(prefix='flex-mcp-invocation-') as temp:
            binary = pathlib.Path(temp) / 'invocation'
            subprocess.run([
                'xcrun', 'clang', '-fobjc-arc', '-fblocks', '-Wall', '-Wextra', '-Wno-unused-parameter',
                '-I' + str(ROOT / 'Plugins/FLEX'),
                str(pathlib.Path(__file__).with_name('MethodInvokerTests.m')),
                str(ROOT / 'Plugins/FLEX/FLEXMCPMethodInvoker.m'),
                '-framework', 'Foundation', '-o', str(binary)
            ], check=True)
            subprocess.run([str(binary)], check=True)


if __name__ == '__main__':
    unittest.main()
