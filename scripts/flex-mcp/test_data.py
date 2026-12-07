"""Test production binary readers and read-only SQLite queries on isolated fixtures."""
import pathlib
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]


class DataReaderTests(unittest.TestCase):
    def test_binary_text_pagination_and_read_only_wal_queries(self):
        with tempfile.TemporaryDirectory(prefix='flex-mcp-data-') as temp:
            binary = pathlib.Path(temp) / 'reader'
            subprocess.run([
                'xcrun', 'clang', '-fobjc-arc', '-fblocks', '-Wall', '-Wextra', '-Wno-unused-parameter',
                '-I' + str(ROOT / 'Plugins/FLEX'),
                str(pathlib.Path(__file__).with_name('DataReaderTests.m')),
                str(ROOT / 'Plugins/FLEX/FLEXMCPData.m'),
                '-framework', 'Foundation', '-lsqlite3', '-o', str(binary)
            ], check=True)
            subprocess.run([str(binary), temp], check=True)


if __name__ == '__main__':
    unittest.main()
