"""Check remembered listener settings and token lifecycle across fresh processes.

Uses a unique defaults suite and a file-backed keychain fixture; never reads real keys.
"""
import json
import os
import pathlib
import subprocess
import tempfile
import unittest
import uuid

ROOT = pathlib.Path(__file__).resolve().parents[2]


class PreferencesTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory(prefix='flex-mcp-preferences-')
        cls.binary = pathlib.Path(cls.temp.name) / 'preferences'
        subprocess.run([
            'xcrun', 'clang', '-fobjc-arc', '-Wall', '-Wextra', '-Wno-unused-parameter',
            '-I' + str(ROOT / 'Plugins/FLEX'),
            str(pathlib.Path(__file__).with_name('PreferencesProbe.m')),
            str(ROOT / 'Plugins/FLEX/FLEXMCPPreferences.m'),
            '-framework', 'Foundation', '-framework', 'Security', '-o', str(cls.binary)
        ], check=True)

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def setUp(self):
        self.suite = 'local.flex.mcp.tests.' + str(uuid.uuid4())
        self.keychain = pathlib.Path(self.temp.name) / self.suite
        self.env = dict(os.environ, FLEX_MCP_TEST_KEYCHAIN=str(self.keychain))

    def probe(self, action):
        return json.loads(subprocess.check_output([str(self.binary), action, self.suite], env=self.env, text=True))

    def tearDown(self):
        subprocess.run([str(self.binary), 'cleanup', self.suite], env=self.env, check=True)

    def test_address_port_and_token_survive_process_restarts(self):
        first = self.probe('save')
        self.assertTrue(first['saved'])
        self.assertEqual(first['listener'], {'address': '172.20.10.1', 'port': 8788})
        self.assertIsNone(first['error'])
        again = self.probe('read')
        self.assertEqual(again['listener'], first['listener'])
        self.assertEqual(again['token'], first['token'])
        rotated = self.probe('rotate')
        self.assertNotEqual(rotated['token'], first['token'])
        self.assertEqual(self.probe('read')['token'], rotated['token'])

    def test_failed_refresh_keeps_the_saved_token(self):
        original = self.probe('read')['token']
        pathlib.Path(str(self.keychain) + '.denywrite').touch()
        failed = self.probe('rotate')
        self.assertIsNone(failed['token'])
        self.assertIsNotNone(failed['error'])
        self.assertEqual(self.probe('read')['token'], original)

    def test_tool_groups_and_all_off_survive_process_restarts(self):
        self.assertIsNone(self.probe('read')['groups'])
        self.assertTrue(self.probe('groups')['saved'])
        self.assertEqual(self.probe('read')['groups'], ['network', 'files'])
        self.assertTrue(self.probe('groups-off')['saved'])
        self.assertEqual(self.probe('read')['groups'], [])

    def test_storage_failure_does_not_create_an_ephemeral_replacement(self):
        pathlib.Path(str(self.keychain) + '.denywrite').touch()
        failed = self.probe('read')
        self.assertIsNone(failed['token'])
        self.assertIsNotNone(failed['error'])
        self.assertFalse(self.keychain.exists())


if __name__ == '__main__':
    unittest.main()
