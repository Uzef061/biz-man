const dns = require('node:dns');
const net = require('node:net');
const { getEnv } = require('./env');

const DEFAULT_GOOGLE_DNS_SERVERS = ['8.8.8.8', '8.8.4.4'];

/**
 * Configures Node.js c-ares DNS servers when explicitly enabled via
 * `DNS_SERVERS` or `USE_GOOGLE_DNS=true`.
 * Must be called before importing Mongoose or calling `mongoose.connect()` so
 * `mongodb+srv://` SRV lookups use the configured resolvers (fixes Windows
 * `querySrv EBADRESP` issues).
 */
function configureDnsServers({ dnsServers, useGoogleDns } = {}) {
  const env =
    dnsServers === undefined || useGoogleDns === undefined ? getEnv() : null;
  const rawList = dnsServers !== undefined ? dnsServers : env.dnsServers;
  const enableGoogle =
    useGoogleDns !== undefined ? useGoogleDns : env.useGoogleDns;

  let servers = Array.isArray(rawList)
    ? rawList.map((s) => String(s).trim()).filter(Boolean)
    : [];

  if (servers.length === 0 && enableGoogle) {
    servers = [...DEFAULT_GOOGLE_DNS_SERVERS];
  }

  if (servers.length === 0) {
    return { applied: false, servers: [] };
  }

  for (const addr of servers) {
    if (net.isIP(addr) === 0) {
      throw new Error(`Invalid DNS server IP address: "${addr}"`);
    }
  }

  dns.setServers(servers);
  return { applied: true, servers };
}

/**
 * Verifies SRV DNS resolution via `dns.promises.resolveSrv()` for
 * `mongodb+srv://` URIs before attempting a Mongoose connection.
 * Never logs or includes the raw URI or credentials in errors.
 */
async function verifySrvResolution(mongoUri) {
  const uri = typeof mongoUri === 'string' ? mongoUri.trim() : '';
  if (!uri.toLowerCase().startsWith('mongodb+srv://')) {
    return { checked: false, reason: 'not-srv' };
  }

  let hostname;
  try {
    hostname = new URL(uri).hostname;
  } catch {
    throw new Error('Invalid MongoDB SRV URI format.');
  }

  if (!hostname) {
    throw new Error('MongoDB SRV URI is missing a hostname.');
  }

  const recordName = `_mongodb._tcp.${hostname}`;
  const records = await dns.promises.resolveSrv(recordName);
  if (!Array.isArray(records) || records.length === 0) {
    throw new Error(`SRV lookup returned no records for ${recordName}`);
  }

  return {
    checked: true,
    recordName,
    recordCount: records.length,
  };
}

module.exports = {
  configureDnsServers,
  verifySrvResolution,
  DEFAULT_GOOGLE_DNS_SERVERS,
};
