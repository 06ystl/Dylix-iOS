"""Exercise the native production MCP transport without an iOS app or real data."""
import contextlib
import http.client
import json
import pathlib
import re
import socket
import subprocess
import tempfile
import time
import unittest
from urllib.parse import urlsplit

ROOT = pathlib.Path(__file__).resolve().parents[2]
PLUGIN = ROOT / 'Plugins/FLEX'
REMOTE = ROOT / 'DylixAI/ObjC/Remote'


def tool_name(operation):
    return operation if operation.startswith('flex_') else 'flex_' + operation


class MCPTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory(prefix='flex-mcp-tests-')
        cls.binary = pathlib.Path(cls.temp.name) / 'server'
        subprocess.run([
            'xcrun', 'clang', '-fobjc-arc', '-fblocks', '-Wall', '-Wextra',
            '-Wno-unused-parameter', '-Wno-deprecated-declarations',
            '-I' + str(PLUGIN), '-I' + str(REMOTE),
            str(pathlib.Path(__file__).with_name('NativeServer.m')),
            str(PLUGIN / 'FLEXMCPServer.m'), str(REMOTE / 'DXRemoteHTTP.m'),
            '-framework', 'Foundation', '-framework', 'Network', '-framework', 'Security',
            '-o', str(cls.binary)
        ], check=True)

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    @contextlib.contextmanager
    def server(self, control=False, data_read=False):
        with socket.socket() as sock:
            sock.bind(('127.0.0.1', 0))
            port = sock.getsockname()[1]
        mode = ('control,' if control else '') + ('data' if data_read else 'read')
        process = subprocess.Popen([str(self.binary), str(port), mode], stdout=subprocess.PIPE, text=True)
        try:
            config = json.loads(process.stdout.readline())
            for _ in range(50):
                try:
                    with socket.create_connection(('127.0.0.1', port), timeout=.1):
                        break
                except OSError:
                    time.sleep(.02)
            yield config
        finally:
            process.terminate()
            process.wait(timeout=5)
            process.stdout.close()

    def request(self, config, body=None, method='POST', headers=None, raw=None):
        url = urlsplit(config['url'])
        connection = http.client.HTTPConnection(url.hostname, url.port, timeout=5)
        fields = {'Authorization': 'Bearer ' + config['token'], 'Content-Type': 'application/json',
                  'Accept': 'application/json, text/event-stream', 'MCP-Protocol-Version': '2025-06-18'}
        fields.update(headers or {})
        try:
            connection.request(method, url.path, body=raw if raw is not None else json.dumps(body).encode() if body is not None else None, headers=fields)
            response = connection.getresponse()
            data = response.read()
            return response.status, json.loads(data) if data else None, dict(response.getheaders())
        finally:
            connection.close()

    def rpc(self, config, method, params=None):
        status, body, _ = self.request(config, {'jsonrpc': '2.0', 'id': 7, 'method': method, 'params': params or {}})
        self.assertEqual(status, 200)
        self.assertEqual(body['id'], 7)
        return body

    def test_initialize_discover_call_and_screenshot(self):
        with self.server() as config:
            initialized = self.rpc(config, 'initialize', {'protocolVersion': '2025-06-18', 'capabilities': {}, 'clientInfo': {'name': 'test', 'version': '1'}})
            self.assertEqual(initialized['result']['protocolVersion'], '2025-06-18')
            status, body, _ = self.request(config, {'jsonrpc': '2.0', 'method': 'notifications/initialized'})
            self.assertEqual((status, body), (202, None))
            tools = self.rpc(config, 'tools/list')['result']['tools']
            names = {t['name'] for t in tools}
            self.assertEqual(len(names), 40)
            runtime = (PLUGIN / 'FLEXDylixRuntime.m').read_text()
            operations = set(re.findall(r'operation isEqual:@"([^"]+)"', runtime))
            self.assertTrue({tool_name(operation) for operation in operations}.issubset(names))
            self.assertTrue(all(t['inputSchema']['additionalProperties'] is False for t in tools))
            result = self.rpc(config, 'tools/call', {'name': 'flex_current'})['result']
            self.assertEqual(json.loads(result['content'][0]['text'])['operation'], 'current')
            result = self.rpc(config, 'tools/call', {'name': 'flex_capture_screen'})['result']
            self.assertEqual(result['content'][0], {'type': 'image', 'data': 'aW1hZ2U=', 'mimeType': 'image/jpeg'})
            self.assertNotIn('imageBase64', json.loads(result['content'][1]['text']))

    def test_auth_origin_and_transport(self):
        with self.server() as config:
            self.assertEqual(self.request(config, headers={'Authorization': 'Bearer wrong'})[0], 401)
            self.assertEqual(self.request(config, headers={'Origin': 'https://untrusted.example'})[0], 403)
            status, _, headers = self.request(config, method='GET')
            self.assertEqual(status, 405)
            self.assertEqual(headers['Allow'], 'POST')
            self.assertEqual(self.request(config, {}, headers={'MCP-Protocol-Version': 'wrong'})[0], 400)
            self.assertEqual(self.request(config, {}, headers={'Content-Type': 'text/plain'})[0], 415)

    def test_invalid_rpc_and_parameters(self):
        with self.server() as config:
            self.assertEqual(self.request(config, raw=b'{bad')[1]['error']['code'], -32700)
            for body in [[], None, {'jsonrpc': '2.0', 'id': True, 'method': 'ping'}]:
                self.assertEqual(self.request(config, raw=json.dumps(body).encode())[1]['error']['code'], -32600)
            self.assertEqual(self.rpc(config, 'unknown')['error']['code'], -32601)
            for params in [
                {'name': 'no_such_tool'},
                {'name': 'flex_gesture', 'arguments': {'kind': 'tap', 'x': 10}},
                {'name': 'flex_hit_test', 'arguments': {'x': True, 'y': 2}},
                {'name': 'flex_screen_elements', 'arguments': {'offset': 1.5}},
                {'name': 'flex_current', 'arguments': {'unexpected': 1}},
                {'name': 'flex_sandbox_read', 'arguments': {'path': 'log.txt', 'tail': 1}},
                {'name': 'flex_select_row', 'arguments': {'id': 'row', 'section': 0}},
                {'name': 'flex_set_network_recording', 'arguments': {'enabled': 'true'}},
                {'name': 'flex_capture_screen', 'arguments': {'surface': 'other'}},
            ]:
                self.assertEqual(self.rpc(config, 'tools/call', params)['error']['code'], -32602)

    def test_control_permission_and_runtime_errors(self):
        with self.server() as config:
            result = self.rpc(config, 'tools/call', {'name': 'flex_input_text', 'arguments': {'id': 'field', 'text': 'hello'}})['result']
            self.assertTrue(result['isError'])
            result = self.rpc(config, 'tools/call', {'name': 'flex_hit_test', 'arguments': {'x': 1, 'y': 2}})['result']
            self.assertTrue(result['isError'])
            self.assertIn('fixture', result['content'][0]['text'])
        with self.server(control=True) as config:
            # Unicode text remains valid beyond the old transport's 8 KiB limit.
            args = {'id': 'field', 'text': '汉' * 4096}
            result = self.rpc(config, 'tools/call', {'name': 'flex_input_text', 'arguments': args})['result']
            self.assertFalse(result['isError'])
            self.assertEqual(json.loads(result['content'][0]['text'])['arguments'], args)

    def test_new_tools_forward_native_arguments(self):
        cases = {
            'tool_catalog': {}, 'object_info': {'id': 'view'}, 'select_object': {'id': 'view'},
            'class_search': {'query': 'UIView'}, 'class_info': {'name': 'UIView'},
            'class_header': {'name': 'UIView', 'start_line': 1, 'line_count': 80},
            'runtime_images': {'query': 'UIKit'}, 'network_list': {}, 'network_detail': {'id': 'request'},
            'set_network_recording': {'enabled': True}, 'cookies_list': {},
            'sandbox_list': {'path': 'Documents'},
            'sandbox_read': {'path': 'Documents/log.txt', 'offset': 0, 'limit': 131072},
            'defaults_keys': {}, 'defaults_get': {'key': 'fixture'}, 'keychain_list': {},
            'set_view': {'id': 'view', 'hidden': False, 'alpha': .4}, 'undo': {},
            'explorer_status': {}, 'show_explorer': {}, 'hide_explorer': {},
            'open_tool': {'tool_id': 'extension.headers'}, 'navigate_back': {}, 'dismiss_tool': {},
            'flex_ui_state': {}, 'select_row': {'id': 'row', 'section': 0, 'row': 1},
            'set_search': {'query': 'UIView'}, 'flex_scroll': {'id': 'scroll', 'direction': 'down', 'pages': 1},
        }
        with self.server(control=True, data_read=True) as config:
            for operation, arguments in cases.items():
                with self.subTest(operation=operation):
                    result = self.rpc(config, 'tools/call', {'name': tool_name(operation), 'arguments': arguments})['result']
                    self.assertFalse(result['isError'])
                    self.assertEqual(json.loads(result['content'][0]['text']), {'operation': operation, 'arguments': arguments})

    def test_app_data_permission_and_large_file_result(self):
        cases = {'network_detail': {'id': 'request'}, 'sandbox_read': {'path': 'log.txt'},
                 'defaults_get': {'key': 'fixture'}, 'keychain_list': {}}
        with self.server(control=True) as config:
            caps = self.rpc(config, 'tools/call', {'name': 'flex_capabilities'})['result']
            self.assertFalse(json.loads(caps['content'][0]['text'])['appDataReadEnabled'])
            for operation, arguments in cases.items():
                result = self.rpc(config, 'tools/call', {'name': 'flex_' + operation, 'arguments': arguments})['result']
                self.assertTrue(result['isError'])
                self.assertIn('允许读取应用数据', result['content'][0]['text'])
        with self.server(data_read=True) as config:
            for operation, arguments in cases.items():
                self.assertFalse(self.rpc(config, 'tools/call', {'name': 'flex_' + operation, 'arguments': arguments})['result']['isError'])
            self.assertTrue(self.rpc(config, 'tools/call', {'name': 'flex_set_view', 'arguments': {'id': 'view', 'hidden': True}})['result']['isError'])
            result = self.rpc(config, 'tools/call', {'name': 'flex_sandbox_read', 'arguments': {'path': 'large.txt', 'limit': 524288}})['result']
            self.assertEqual(len(json.loads(result['content'][0]['text'])['text']), 400000)


if __name__ == '__main__':
    unittest.main()
