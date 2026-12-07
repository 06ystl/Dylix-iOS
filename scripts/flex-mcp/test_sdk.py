"""Optional interoperability check using the official Python MCP client.

Run: uv run --with 'mcp>=1.12,<2' python scripts/flex-mcp/test_sdk.py
"""
import asyncio
import json

import httpx
from mcp import ClientSession
from mcp.client.streamable_http import streamable_http_client
from test_mcp import MCPTests


async def main():
    MCPTests.setUpClass()
    fixture = MCPTests()
    try:
        with fixture.server(control=True, data_read=True, methods=True) as config:
            async with httpx.AsyncClient(headers={'Authorization': 'Bearer ' + config['token']}) as http:
                async with streamable_http_client(config['url'], http_client=http) as (read, write, _):
                    async with ClientSession(read, write) as session:
                        initialized = await session.initialize()
                        assert initialized.serverInfo.name == 'FLEX MCP'
                        tools = await session.list_tools()
                        assert len(tools.tools) == 43
                        current = await session.call_tool('flex_current', {})
                        assert not current.isError
                        assert json.loads(current.content[0].text)['operation'] == 'current'
                        image = await session.call_tool('flex_capture_screen', {})
                        assert image.content[0].type == 'image'
                        gesture = await session.call_tool('flex_gesture', {'kind': 'tap', 'x': 10, 'y': 20})
                        assert not gesture.isError
                        for name, args in [
                            ('flex_class_header', {'name': 'UIView', 'line_count': 100}),
                            ('flex_network_detail', {'id': 'request'}),
                            ('flex_open_tool', {'tool_id': 'extension.headers'}),
                            ('flex_set_view', {'id': 'view', 'alpha': .5}),
                            ('flex_invoke_method', {'class_name': 'NSDate', 'selector': 'date', 'arguments': []}),
                            ('flex_network_detail', {'id': 'request', 'body_encoding': 'base64', 'response_offset': 1}),
                            ('flex_sqlite_query', {'path': 'Documents/jsb.sqlite', 'sql': 'SELECT value FROM storage WHERE key=?', 'parameters': ['key']}),
                        ]:
                            assert not (await session.call_tool(name, args)).isError
                        large = await session.call_tool('flex_sandbox_read', {'path': 'large.txt', 'limit': 524288})
                        assert len(json.loads(large.content[0].text)['text']) == 400000
                        fixture.manual(config, 'groups:network,files')
                        selected = await session.list_tools()
                        assert len(selected.tools) == 8
                        assert {t.name for t in selected.tools} == {'flex_capabilities', 'flex_network_list', 'flex_network_detail', 'flex_set_network_recording', 'flex_undo', 'flex_sandbox_list', 'flex_sandbox_read', 'flex_sqlite_query'}
                        fixture.manual(config, 'groups:scripts')
                        script_tools = await session.list_tools()
                        assert {t.name for t in script_tools.tools} == {'flex_capabilities', 'flex_cocos_status', 'flex_cocos_eval'}
                        evaluated = await session.call_tool('flex_cocos_eval', {'script': 'JSON.stringify(cc.activity)'})
                        assert not evaluated.isError
                        print('Official MCP SDK: legacy tools, group filters and opt-in Cocos calls passed')
    finally:
        MCPTests.tearDownClass()


if __name__ == '__main__':
    asyncio.run(main())
