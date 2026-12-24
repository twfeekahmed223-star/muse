/**
 * Railway US Server Region & Database Status Reporter
 * Clean, zero-proxy server status for Railway US deployment.
 */
const { IS_POSTGRES } = require('./db');

let cachedGeo = null;
let cachedAt = 0;

async function detectPublicGeo() {
  const now = Date.now();
  if (cachedGeo && now - cachedAt < 10 * 60 * 1000) {
    return cachedGeo;
  }
  try {
    const controller = new AbortController();
    const t = setTimeout(() => controller.abort(), 3500);
    const resp = await fetch('https://ipapi.co/json/', {
      signal: controller.signal,
      headers: { 'User-Agent': 'MuseCommunity-Railway-Status/1.0' },
    });
    clearTimeout(t);
    if (resp.ok) {
      const data = await resp.json();
      cachedGeo = {
        ip: data.ip || 'unknown',
        country_code: data.country_code || 'UNKNOWN',
        country_name: data.country_name || 'Unknown',
        city: data.city || '',
        region: data.region || '',
      };
      cachedAt = now;
      return cachedGeo;
    }
  } catch {}
  return {
    ip: 'local',
    country_code: 'LOCAL',
    country_name: 'Local Development',
    city: 'Localhost',
    region: '',
  };
}

async function getServerRegionStatus() {
  const geo = await detectPublicGeo();
  const railwayRegion = process.env.RAILWAY_REPLICA_REGION || '';
  const railwayDomain = process.env.RAILWAY_PUBLIC_DOMAIN || '';
  const isRailway = Boolean(process.env.RAILWAY_ENVIRONMENT || railwayRegion || railwayDomain);

  const isUsHost =
    geo.country_code === 'US' ||
    railwayRegion.toLowerCase().includes('us');

  return {
    server_time: new Date().toISOString(),
    is_us_server: isUsHost,
    is_railway: isRailway,
    cloud_provider: isRailway ? `Railway (${railwayRegion || 'US'})` : 'Local Development',
    database_engine: IS_POSTGRES ? 'PostgreSQL (Railway)' : 'SQLite (Local)',
    region_label:
      process.env.SERVER_REGION_LABEL ||
      (isUsHost ? `USA (${geo.city || railwayRegion || 'US-East'})` : `${geo.country_name} (Local Dev)`),
    public_ip: geo.ip,
    country_code: geo.country_code,
    country_name: geo.country_name,
    city: geo.city,
    recommendation_ar: isUsHost
      ? 'السيرفر يعمل مباشرة على Railway من داخل أمريكا 🇺🇸 — كل اتصالات ميوز أمريكية 100% بدون الحاجة لأي بروكسي أو VPN'
      : 'السيرفر يعمل محلياً للتجربة — بمجرد رفعه على Railway (US-East) مع PostgreSQL سيصبح IP أمريكي 100% تلقائياً',
  };
}

module.exports = {
  getServerRegionStatus,
};
