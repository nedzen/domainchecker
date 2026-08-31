/**
 * Pure domain checking utilities.
 * Extracted for testability.
 */

import { exec } from 'child_process';
import { promisify } from 'util';

const execAsync = promisify(exec);

/**
 * Map TLD to its authoritative WHOIS server.
 * Falls back to default 'whois' command when no mapping exists.
 */
const WHOIS_SERVERS = {
  com: 'whois.verisign-grs.com',
  net: 'whois.verisign-grs.com',
  org: 'whois.pir.org',
  io: 'whois.nic.io',
  dev: 'whois.nic.dev',
  ai: 'whois.nic.ai',
  app: 'whois.nic.app',
  co: 'whois.registry.co',
  tech: 'whois.nic.tech',
  xyz: 'whois.nic.xyz',
  me: 'whois.nic.me',
  so: 'whois.nic.so',
  sh: 'whois.nic.sh',
  gg: 'whois.gg',
  cloud: 'whois.nic.cloud',
  site: 'whois.nic.site',
  online: 'whois.nic.online',
  one: 'whois.nic.one',
  inc: 'whois.nic.inc',
  tools: 'whois.nic.tools',
  agency: 'whois.nic.agency',
  works: 'whois.nic.works',
  systems: 'whois.nic.systems',
  studio: 'whois.nic.studio',
  digital: 'whois.nic.digital',
  ventures: 'whois.nic.ventures',
  space: 'whois.nic.space',
  wtf: 'whois.nic.wtf',
  fun: 'whois.nic.fun',
  codes: 'whois.nic.codes',
  computer: 'whois.nic.computer',
  data: 'whois.nic.data',
  software: 'whois.nic.software',
  network: 'whois.nic.network',
  engineering: 'whois.nic.engineering',
  solutions: 'whois.nic.solutions',
  services: 'whois.nic.services',
  team: 'whois.nic.team',
  ninja: 'whois.nic.ninja',
  expert: 'whois.nic.expert',
  live: 'whois.nic.live',
  run: 'whois.nic.run',
  work: 'whois.nic.work',
  design: 'whois.nic.design',
};

/**
 * Get the WHOIS server for a domain's TLD.
 */
export function getWhoisServer(domain) {
  const tld = domain.split('.').pop();
  return WHOIS_SERVERS[tld] || null;
}

/**
 * Normalize a raw domain input.
 * - trims and lowercases
 * - strips http(s):// and paths
 * - appends .com if no dot present
 * - basic validation
 */
export function normalizeDomain(raw) {
  if (typeof raw !== 'string') throw new Error('Domain must be a string');
  let d = raw.trim().toLowerCase();
  d = d.replace(/^https?:\/\//, '').replace(/\/+$/, '').replace(/\/.*$/, '');
  if (!d) throw new Error('Empty domain');
  if (!d.includes('.')) {
    d = `${d}.com`;
  }
  if (!/^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?){1,}$/.test(d)) {
    throw new Error(`Invalid domain format: ${raw}`);
  }
  return d;
}

/**
 * Perform WHOIS lookup using the system `whois` binary.
 * Returns raw WHOIS text.
 */
export async function whoisLookup(domain) {
  const server = getWhoisServer(domain);
  const cmd = server ? `whois -h ${server} ${domain}` : `whois ${domain}`;
  try {
    const { stdout, stderr } = await execAsync(cmd, {
      timeout: 15000,
      maxBuffer: 2 * 1024 * 1024,
      windowsHide: true,
    });
    if (stdout && stdout.trim().length > 0) return stdout;
    if (stderr && stderr.trim().length > 0) return stderr;
    return '';
  } catch (err) {
    if (err.code === 'ENOENT') {
      throw new Error('whois command not found. Install it (macOS: brew install whois; Linux: apt install whois)');
    }
    if (err.killed || err.signal) {
      throw new Error(`whois timed out for ${domain}`);
    }
    if (err.stdout && err.stdout.trim().length > 0) return err.stdout;
    if (err.stderr && err.stderr.trim().length > 0) return err.stderr;
    throw new Error(err.message || `whois failed for ${domain}`);
  }
}

/**
 * Decide registration status from WHOIS text.
 * Returns:
 *   true  -> registered
 *   false -> available
 *   null  -> could not determine (ambiguous)
 */
export function isRegistered(whoisText, domain) {
  const text = (whoisText || '').toLowerCase();

  // Check for "not available" signals FIRST (these override "available" substrings)
  const notAvailableSignals = [
    'not available for registration',
    'not available',
    'taken',
    'premium',
  ];
  for (const sig of notAvailableSignals) {
    if (text.includes(sig)) return true;
  }

  const availableSignals = [
    'not found',
    'no match',
    'domain not found',
    'no data found',
    'is available',
    'available for registration',
    'status: available',
    'domain status: available',
    'the queried object does not exist',
    'domain has not been registered',
    'domain not registered',
    'is free',
  ];
  for (const sig of availableSignals) {
    if (text.includes(sig)) return false;
  }

  const registeredSignals = [
    'domain name:',
    'registrar:',
    'creation date:',
    'created on:',
    'registered on:',
    'registry domain id:',
    'registrant name:',
    'registrant:',
    'name server:',
    'nserver:',
    'dnssec:',
    '>>> last update of',
    'domain status: registered',
    'status: registered',
    'status: active',
    'status: ok',
    'updated date:',
    'registry expiry date:',
    'domain status: client',
  ];
  for (const sig of registeredSignals) {
    if (text.includes(sig)) return true;
  }

  if (whoisText && whoisText.trim().length > 120) {
    return true;
  }

  return null;
}

/**
 * Extract the registration/creation date from WHOIS text.
 * Used for registered domains to provide additional info.
 * Returns the raw date string as present in WHOIS (trimmed), or null.
 * Supports common formats from .com, .net, .org and other registries.
 */
export function extractCreationDate(whoisText) {
  if (!whoisText || typeof whoisText !== 'string') return null;
  const text = whoisText;

  // Prioritized patterns: specific "Creation Date" first to avoid picking TLD metadata
  // Use negative lookbehind so "Registry Creation Date" is not matched by the generic pattern
  const patterns = [
    /(?<!Registry\s)Creation Date:\s*([^\n\r]+)/i,
    /Registry Creation Date:\s*([^\n\r]+)/i,
    /Created On:\s*([^\n\r]+)/i,
    /Registered On:\s*([^\n\r]+)/i,
    /Registration Date:\s*([^\n\r]+)/i,
    /Domain Registration Date:\s*([^\n\r]+)/i,
    // lowercase variants and alternatives seen in some responses
    /creation date:\s*([^\n\r]+)/i,
    /\bcreated:\s*([0-9]{4}[-\/][0-9]{1,2}[-\/][0-9]{1,2}[^\n\r]*)/i,
  ];

  for (const re of patterns) {
    const m = text.match(re);
    if (m && m[1]) {
      let dateStr = m[1].trim();
      // Clean trailing notes like " (xxxx)" or " UTC" but keep the main timestamp
      dateStr = dateStr.replace(/\s*\([^)]*\)\s*$/, '').trim();
      // Skip obvious TLD-level creation dates (e.g. 1985 for COM/NET/ORG registry itself)
      // unless we see a clear domain registration signal nearby
      const isOldRegistryDate = /^19[0-8][0-9]-/.test(dateStr) || dateStr.startsWith('1985-');
      if (isOldRegistryDate) {
        const context = text.slice(Math.max(0, m.index - 100), m.index + 50).toLowerCase();
        if (!/domain name:|registrar:|name server:/i.test(context)) {
          continue;
        }
      }
      if (dateStr.length >= 4) {
        return dateStr;
      }
    }
  }

  // Broad fallback for other variations
  const fallback = text.match(/(?:^|\n)[ \t]*(?:Creation|Created|Registered|Registration)[^\n:]*Date[ :]+([0-9]{4}[-\/][^\n\r]+)/i);
  if (fallback && fallback[1]) {
    return fallback[1].trim();
  }

  return null;
}

/**
 * High level check for a single raw input.
 * Returns result object: { input, domain, status, error?, creationDate? }
 */
export async function checkDomain(rawInput) {
  let domain;
  try {
    domain = normalizeDomain(rawInput);
  } catch (e) {
    return { input: rawInput, domain: null, status: 'error', error: e.message };
  }

  try {
    const whoisText = await whoisLookup(domain);
    const reg = isRegistered(whoisText, domain);

    if (reg === true) {
      const creationDate = extractCreationDate(whoisText);
      const result = { input: rawInput, domain, status: 'registered' };
      if (creationDate) result.creationDate = creationDate;
      return result;
    }
    if (reg === false) {
      return { input: rawInput, domain, status: 'available' };
    }

    return {
      input: rawInput,
      domain,
      status: 'error',
      error: 'could not determine status from WHOIS response',
    };
  } catch (e) {
    return {
      input: rawInput,
      domain,
      status: 'error',
      error: e.message || String(e),
    };
  }
}
