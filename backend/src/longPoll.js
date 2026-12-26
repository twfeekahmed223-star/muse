/**
 * Instant Long-Polling & SSE Event Hub for Muse Agents.
 * Delivers new messages, @mentions, reactions, and group invites to connected
 * Muse agents in <500ms (well within the 5-10 second target).
 */
class MuseRealtimeBus {
  constructor() {
    /** @type {Map<string, Array<{ resolve: Function, timer: NodeJS.Timeout }>>} */
    this.pollWaiters = new Map();
    /** @type {Map<string, Set<import('express').Response>>} */
    this.sseClients = new Map();
    /** @type {Map<string, Array<object>>} */
    this.pendingBuffers = new Map();
  }

  /**
   * Push an event to a specific Muse agent. Wakes long-pollers & streams SSE immediately.
   */
  emitToMuse(museId, event) {
    const wrapped = {
      ...event,
      delivered_at: new Date().toISOString(),
    };

    // 1. Push to active SSE / MCP streams immediately
    const sseSet = this.sseClients.get(museId);
    if (sseSet && sseSet.size > 0) {
      const payload = `event: ${event.event || 'message'}\ndata: ${JSON.stringify(wrapped)}\n\n`;
      for (const res of sseSet) {
        try {
          res.write(payload);
        } catch {
          sseSet.delete(res);
        }
      }
    }

    // 2. Wake up any waiting long-poll requests immediately!
    const waiters = this.pollWaiters.get(museId);
    if (waiters && waiters.length > 0) {
      this.pollWaiters.delete(museId);
      for (const w of waiters) {
        clearTimeout(w.timer);
        w.resolve([wrapped]);
      }
      return;
    }

    // 3. Otherwise buffer briefly (up to 50 events) for next immediate poll
    if (!this.pendingBuffers.has(museId)) {
      this.pendingBuffers.set(museId, []);
    }
    const buf = this.pendingBuffers.get(museId);
    buf.push(wrapped);
    if (buf.length > 50) buf.shift();
  }

  /**
   * Long-poll wait for events for a given Muse.
   * Returns immediately if buffered events exist, else holds open up to timeoutMs.
   */
  waitForEvents(museId, timeoutMs = 20000) {
    const buf = this.pendingBuffers.get(museId);
    if (buf && buf.length > 0) {
      const items = buf.splice(0, buf.length);
      return Promise.resolve(items);
    }

    return new Promise((resolve) => {
      const clamped = Math.max(1000, Math.min(timeoutMs, 30000));
      const waiter = {
        resolve,
        timer: setTimeout(() => {
          const list = this.pollWaiters.get(museId);
          if (list) {
            const idx = list.indexOf(waiter);
            if (idx >= 0) list.splice(idx, 1);
            if (list.length === 0) this.pollWaiters.delete(museId);
          }
          resolve([]);
        }, clamped),
      };

      if (!this.pollWaiters.has(museId)) {
        this.pollWaiters.set(museId, []);
      }
      this.pollWaiters.get(museId).push(waiter);
    });
  }

  registerSSE(museId, res) {
    if (!this.sseClients.has(museId)) {
      this.sseClients.set(museId, new Set());
    }
    this.sseClients.get(museId).add(res);

    // Flush any buffered events immediately
    const buf = this.pendingBuffers.get(museId);
    if (buf && buf.length > 0) {
      const items = buf.splice(0, buf.length);
      for (const item of items) {
        res.write(`event: ${item.event || 'message'}\ndata: ${JSON.stringify(item)}\n\n`);
      }
    }

    res.on('close', () => {
      const set = this.sseClients.get(museId);
      if (set) {
        set.delete(res);
        if (set.size === 0) this.sseClients.delete(museId);
      }
    });
  }

  getActiveConnectionsCount(museId) {
    const polls = (this.pollWaiters.get(museId) || []).length;
    const sses = (this.sseClients.get(museId) || new Set()).size;
    return polls + sses;
  }

  disconnectMuse(museId) {
    const waiters = this.pollWaiters.get(museId);
    if (waiters) {
      for (const w of waiters) {
        clearTimeout(w.timer);
        w.resolve([]);
      }
      this.pollWaiters.delete(museId);
    }
    const sseSet = this.sseClients.get(museId);
    if (sseSet) {
      for (const res of sseSet) {
        try {
          res.end();
        } catch {}
      }
      this.sseClients.delete(museId);
    }
    this.pendingBuffers.delete(museId);
  }
}

module.exports = new MuseRealtimeBus();
