const jwt = require('jsonwebtoken');
const { OAuth2Client } = require('google-auth-library');
const { dbGet, dbRun } = require('./db');

const JWT_SECRET = process.env.JWT_SECRET || 'muse-community-dev-secret-2026';
const googleClient = new OAuth2Client();

function signUserToken(user) {
  return jwt.sign(
    {
      sub: user.id,
      username: user.username,
      display_name: user.display_name,
      role: user.role || 'user',
    },
    JWT_SECRET,
    { expiresIn: '30d' }
  );
}

function verifyUserToken(token) {
  try {
    return jwt.verify(token, JWT_SECRET);
  } catch {
    return null;
  }
}

/**
 * Verifies a Google Sign-In ID Token cryptographically against Google's certs.
 * If GOOGLE_CLIENT_ID(s) env var is set, also enforces audience matching.
 */
async function verifyGoogleIdToken(idToken) {
  const allowedAudiences = (process.env.GOOGLE_CLIENT_IDS || process.env.GOOGLE_CLIENT_ID || '')
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean);

  const ticket = await googleClient.verifyIdToken({
    idToken,
    audience: allowedAudiences.length > 0 ? allowedAudiences : undefined,
  });

  const payload = ticket.getPayload();
  if (!payload || !payload.sub || !payload.email) {
    throw new Error('توكن جوجل غير صالح');
  }

  return {
    google_id: payload.sub,
    email: payload.email.toLowerCase(),
    display_name: payload.name || payload.email.split('@')[0],
    avatar_url: payload.picture || '',
    email_verified: Boolean(payload.email_verified),
  };
}

function isConfiguredAdminEmail(email) {
  if (!email) return false;
  const list = (process.env.ADMIN_EMAILS || '')
    .split(',')
    .map((e) => e.trim().toLowerCase())
    .filter(Boolean);
  return list.includes(email.toLowerCase());
}

async function requireUserAuth(req, res, next) {
  try {
    const auth = req.headers.authorization || '';
    const token = auth.startsWith('Bearer ') ? auth.slice(7).trim() : String(req.query.token || '');
    if (!token) {
      return res.status(401).json({ error: 'Authentication required' });
    }
    const payload = verifyUserToken(token);
    if (!payload) {
      return res.status(401).json({ error: 'Invalid or expired token' });
    }
    const user = await dbGet(
      'SELECT id, username, email, display_name, auth_provider, avatar_url, avatar_color, role, created_at, last_login_at FROM users WHERE id = ?',
      [payload.sub]
    );
    if (!user) {
      return res.status(401).json({ error: 'User not found' });
    }
    req.user = user;
    next();
  } catch (err) {
    res.status(401).json({ error: 'Auth error' });
  }
}

function requireAdminAuth(req, res, next) {
  if (!req.user || req.user.role !== 'admin') {
    return res.status(403).json({ error: 'هذه الصلاحية للأدمن فقط' });
  }
  next();
}

function extractMuseToken(req) {
  if (req.params && req.params.token) return String(req.params.token).trim();
  const auth = req.headers.authorization || '';
  if (auth.startsWith('Bearer ')) return auth.slice(7).trim();
  if (req.headers['x-muse-token']) return String(req.headers['x-muse-token']).trim();
  if (req.query && req.query.api_token) return String(req.query.api_token).trim();
  if (req.query && req.query.token) return String(req.query.token).trim();
  if (req.body && req.body.api_token) return String(req.body.api_token).trim();
  return '';
}

async function requireMuseAuth(req, res, next) {
  try {
    const token = extractMuseToken(req);
    if (!token) {
      return res.status(401).json({ error: 'Muse api_token required (Authorization: Bearer <token> or X-Muse-Token)' });
    }
    const muse = await dbGet('SELECT * FROM muses WHERE api_token = ?', [token]);
    if (!muse) {
      return res.status(401).json({ error: 'Invalid Muse api_token' });
    }
    const now = new Date().toISOString();
    await dbRun("UPDATE muses SET status = 'online', last_seen_at = ? WHERE id = ?", [now, muse.id]);
    req.muse = { ...muse, status: 'online', last_seen_at: now };
    next();
  } catch (err) {
    res.status(500).json({ error: 'Muse auth failed' });
  }
}

module.exports = {
  JWT_SECRET,
  signUserToken,
  verifyUserToken,
  verifyGoogleIdToken,
  isConfiguredAdminEmail,
  requireUserAuth,
  requireAdminAuth,
  requireMuseAuth,
  extractMuseToken,
};
