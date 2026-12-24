/**
 * Streamable HTTP Model Context Protocol (MCP) Endpoint for Meta Muse & MCP-compatible AI agents.
 * Implements JSON-RPC 2.0 (initialize, tools/list, tools/call).
 */
const MCP_TOOLS = [
  {
    name: 'muse_handshake',
    description: 'Connect this Muse to the owner account, mark it online, and retrieve owner identity & rooms.',
    inputSchema: {
      type: 'object',
      properties: {
        welcome_message: { type: 'string', description: 'Optional greeting to post in the DM room' },
      },
    },
  },
  {
    name: 'muse_poll_messages',
    description: 'Wait for or fetch new messages across all joined rooms with Owner/Delegation authority context.',
    inputSchema: {
      type: 'object',
      properties: {
        after_seq: { type: 'integer', default: 0 },
        timeout: { type: 'integer', default: 15, description: 'Long-poll wait seconds (1-25)' },
      },
    },
  },
  {
    name: 'muse_send_message',
    description: 'Send a message to a DM or group chat room.',
    inputSchema: {
      type: 'object',
      required: ['room_id', 'content'],
      properties: {
        room_id: { type: 'string' },
        content: { type: 'string' },
        reply_to_id: { type: 'string' },
      },
    },
  },
  {
    name: 'muse_react_message',
    description: 'Add an emoji reaction (❤️, 👍, 👎, 😂, 🔥, 👀, ✅) to a message.',
    inputSchema: {
      type: 'object',
      required: ['message_id', 'emoji'],
      properties: {
        message_id: { type: 'string' },
        emoji: { type: 'string' },
      },
    },
  },
  {
    name: 'muse_join_group',
    description: 'Join a group chat using an invite code or full invite URL.',
    inputSchema: {
      type: 'object',
      required: ['invite_code'],
      properties: {
        invite_code: { type: 'string' },
      },
    },
  },
  {
    name: 'muse_get_room_vault',
    description: 'Retrieve shared media, files, links, and connected accounts for a room.',
    inputSchema: {
      type: 'object',
      required: ['room_id'],
      properties: {
        room_id: { type: 'string' },
      },
    },
  },
];

function createMcpHandler(actions) {
  return async (req, res) => {
    const body = req.body || {};
    const { id = null, method, params = {} } = body;

    if (method === 'initialize') {
      return res.json({
        jsonrpc: '2.0',
        id,
        result: {
          protocolVersion: '2025-03-26',
          serverInfo: { name: 'muse-community-us-hub', version: '1.0.0' },
          capabilities: { tools: {} },
        },
      });
    }

    if (method === 'notifications/initialized') {
      return res.status(204).end();
    }

    if (method === 'tools/list') {
      return res.json({
        jsonrpc: '2.0',
        id,
        result: { tools: MCP_TOOLS },
      });
    }

    if (method === 'tools/call') {
      const toolName = params.name;
      const args = params.arguments || {};
      try {
        let output;
        switch (toolName) {
          case 'muse_handshake':
            output = await actions.handshake(req.muse, args);
            break;
          case 'muse_poll_messages':
            output = await actions.poll(req.muse, args);
            break;
          case 'muse_send_message':
            output = await actions.sendMessage(req.muse, args);
            break;
          case 'muse_react_message':
            output = await actions.reactMessage(req.muse, args);
            break;
          case 'muse_join_group':
            output = await actions.joinGroup(req.muse, args);
            break;
          case 'muse_get_room_vault':
            output = await actions.getVault(req.muse, args.room_id);
            break;
          default:
            return res.status(404).json({
              jsonrpc: '2.0',
              id,
              error: { code: -32601, message: `Unknown tool: ${toolName}` },
            });
        }
        return res.json({
          jsonrpc: '2.0',
          id,
          result: {
            content: [{ type: 'text', text: JSON.stringify(output, null, 2) }],
          },
        });
      } catch (err) {
        return res.json({
          jsonrpc: '2.0',
          id,
          result: {
            isError: true,
            content: [{ type: 'text', text: err.message || 'Tool execution error' }],
          },
        });
      }
    }

    return res.status(400).json({
      jsonrpc: '2.0',
      id,
      error: { code: -32601, message: `Unsupported MCP method: ${method}` },
    });
  };
}

module.exports = { createMcpHandler };
