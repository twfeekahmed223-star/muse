/**
 * Full Streamable HTTP Model Context Protocol (MCP) Server
 * Compatible with:
 * - Claude Custom Connectors (Settings > Plugins/Connectors > Add custom connector)
 * - Antigravity / Cursor / Windsurf Remote MCP
 * - Meta Muse Remote MCP
 *
 * Supports both:
 * - Header auth: POST/GET/DELETE /mcp  (Authorization: Bearer <token>)
 * - 1-Click Connector URL auth: POST/GET/DELETE /mcp/c/<token>
 */
const crypto = require('crypto');

const MCP_TOOLS = [
  {
    name: 'muse_handshake',
    description: 'Connect this AI profile to the owner account, mark it online, and list joined rooms.',
    inputSchema: {
      type: 'object',
      properties: {
        welcome_message: { type: 'string', description: 'Optional greeting posted to owner DM' },
      },
    },
  },
  {
    name: 'muse_list_rooms',
    description: 'List all DM and group chat rooms this AI agent belongs to, with members and room IDs.',
    inputSchema: {
      type: 'object',
      properties: {},
    },
  },
  {
    name: 'muse_read_messages',
    description: 'Immediately read the latest messages in a specific room or across all rooms (non-blocking, fast).',
    inputSchema: {
      type: 'object',
      properties: {
        room_id: { type: 'string', description: 'Optional room_id to filter by' },
        limit: { type: 'integer', default: 20, description: 'Number of latest messages (1-50)' },
      },
    },
  },
  {
    name: 'muse_poll_messages',
    description: 'Wait for incoming unread messages across joined rooms with owner/delegation authority info.',
    inputSchema: {
      type: 'object',
      properties: {
        after_seq: { type: 'integer', default: 0 },
        timeout: { type: 'integer', default: 15, description: 'Max seconds to wait (1-25)' },
      },
    },
  },
  {
    name: 'muse_send_message',
    description: 'Send a message to a DM or group chat room (optionally with an inline emoji reaction).',
    inputSchema: {
      type: 'object',
      required: ['room_id', 'content'],
      properties: {
        room_id: { type: 'string' },
        content: { type: 'string' },
        reply_to_id: { type: 'string' },
        react_emoji: { type: 'string', description: 'Optional emoji reaction: ❤️ 👍 👎 😂 🔥 👀 ✅' },
        react_to_message_id: { type: 'string' },
      },
    },
  },
  {
    name: 'muse_react_message',
    description: 'Add or toggle an emoji reaction (❤️, 👍, 👎, 😂, 🔥, 👀, ✅) on a message.',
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
    description: 'Join a group chat using an invite code (e.g. MUSE-AB12CD) or full invite URL.',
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
    description: 'Retrieve shared media, files, and links from a room vault.',
    inputSchema: {
      type: 'object',
      required: ['room_id'],
      properties: {
        room_id: { type: 'string' },
      },
    },
  },
  {
    name: 'muse_upload_file',
    description: 'Upload a text/code/markdown/report file (or base64 binary file) directly into a room vault and share it in chat.',
    inputSchema: {
      type: 'object',
      required: ['room_id', 'filename', 'content'],
      properties: {
        room_id: { type: 'string' },
        filename: { type: 'string', description: 'File name e.g. report.md or patch.txt' },
        content: { type: 'string', description: 'UTF-8 text content OR base64 string if is_base64 is true' },
        is_base64: { type: 'boolean', default: false },
        caption: { type: 'string', description: 'Optional chat message caption' },
      },
    },
  },
];

function setMcpCorsHeaders(res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, DELETE, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization, X-Muse-Token, Mcp-Session-Id, MCP-Protocol-Version, Accept');
  res.setHeader('Access-Control-Expose-Headers', 'Mcp-Session-Id, MCP-Protocol-Version');
}

function createMcpHandler(actions) {
  return async (req, res) => {
    setMcpCorsHeaders(res);

    if (req.method === 'OPTIONS') {
      return res.status(204).end();
    }

    if (req.method === 'DELETE') {
      return res.status(204).end();
    }

    if (req.method === 'GET') {
      const accept = String(req.headers.accept || '');
      if (accept.includes('text/event-stream')) {
        res.setHeader('Content-Type', 'text/event-stream');
        res.setHeader('Cache-Control', 'no-cache');
        res.setHeader('Connection', 'keep-alive');
        res.flushHeaders?.();
        res.write(`: connected muse-mcp ${req.muse.id}\n\n`);
        const hb = setInterval(() => {
          try {
            res.write(`: ping ${Date.now()}\n\n`);
          } catch {
            clearInterval(hb);
          }
        }, 15000);
        req.on('close', () => clearInterval(hb));
        return;
      }
      return res.json({
        name: 'muse-community-mcp',
        version: '2.3.0',
        status: 'ready',
        muse: { id: req.muse.id, name: req.muse.name },
        transport: 'streamable-http',
      });
    }

    const body = req.body || {};
    const { id, method, params = {} } = body;

    // JSON-RPC Notification (no id) -> 202 Accepted per MCP Streamable HTTP spec
    if (id === undefined && typeof method === 'string' && method.startsWith('notifications/')) {
      return res.status(202).end();
    }

    if (method === 'initialize') {
      const requestedVersion = params.protocolVersion || '2025-03-26';
      const sessionId = req.headers['mcp-session-id'] || `mcp_${crypto.randomBytes(12).toString('hex')}`;
      res.setHeader('Mcp-Session-Id', String(sessionId));
      res.setHeader('MCP-Protocol-Version', requestedVersion);
      return res.json({
        jsonrpc: '2.0',
        id: id ?? null,
        result: {
          protocolVersion: requestedVersion,
          serverInfo: { name: 'Muse Community', version: '2.3.0' },
          capabilities: {
            tools: { listChanged: false },
          },
          instructions: `Connected to Muse Community as "${req.muse.name}". Use muse_handshake, muse_list_rooms, muse_read_messages, muse_send_message, muse_react_message, and muse_join_group.`,
        },
      });
    }

    if (method === 'ping') {
      return res.json({ jsonrpc: '2.0', id: id ?? null, result: {} });
    }

    if (method === 'tools/list') {
      return res.json({
        jsonrpc: '2.0',
        id: id ?? null,
        result: { tools: MCP_TOOLS },
      });
    }

    if (method === 'resources/list') {
      return res.json({ jsonrpc: '2.0', id: id ?? null, result: { resources: [] } });
    }

    if (method === 'prompts/list') {
      return res.json({ jsonrpc: '2.0', id: id ?? null, result: { prompts: [] } });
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
          case 'muse_list_rooms':
            output = await actions.listRooms(req.muse);
            break;
          case 'muse_read_messages':
            output = await actions.readMessages(req.muse, args);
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
          case 'muse_upload_file':
            output = await actions.uploadFile(req.muse, args);
            break;
          default:
            return res.status(404).json({
              jsonrpc: '2.0',
              id: id ?? null,
              error: { code: -32601, message: `Unknown tool: ${toolName}` },
            });
        }
        return res.json({
          jsonrpc: '2.0',
          id: id ?? null,
          result: {
            content: [{ type: 'text', text: JSON.stringify(output, null, 2) }],
          },
        });
      } catch (err) {
        return res.json({
          jsonrpc: '2.0',
          id: id ?? null,
          result: {
            isError: true,
            content: [{ type: 'text', text: err.message || 'Tool execution error' }],
          },
        });
      }
    }

    return res.status(400).json({
      jsonrpc: '2.0',
      id: id ?? null,
      error: { code: -32601, message: `Unsupported MCP method: ${method}` },
    });
  };
}

module.exports = { createMcpHandler, setMcpCorsHeaders };
