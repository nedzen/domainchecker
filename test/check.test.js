import test from 'node:test';
import assert from 'node:assert/strict';

import {
  normalizeDomain,
  isRegistered,
  extractCreationDate,
} from '../lib/check.js';

test('normalizeDomain', async (t) => {
  await t.test('appends .com for bare name', () => {
    assert.equal(normalizeDomain('example'), 'example.com');
    assert.equal(normalizeDomain('  MyProject  '), 'myproject.com');
  });

  await t.test('keeps full .com domain', () => {
    assert.equal(normalizeDomain('example.com'), 'example.com');
    assert.equal(normalizeDomain('https://EXAMPLE.COM/'), 'example.com');
  });

  await t.test('supports other TLDs', () => {
    assert.equal(normalizeDomain('example.net'), 'example.net');
    assert.equal(normalizeDomain('sub.domain.io'), 'sub.domain.io');
  });

  await t.test('throws on invalid input', () => {
    assert.throws(() => normalizeDomain(''), /Empty domain/);
    assert.throws(() => normalizeDomain('!!!'), /Invalid domain format/);
    assert.throws(() => normalizeDomain('foo bar.com'), /Invalid domain format/);
    assert.throws(() => normalizeDomain('bad_domain!'), /Invalid domain format/);
  });
});

test('isRegistered heuristic', async (t) => {
  await t.test('detects available from "not found"', () => {
    const text = 'Domain not found.\n>>> Last update of WHOIS database: ...';
    assert.equal(isRegistered(text, 'test.com'), false);
  });

  await t.test('detects available from other signals', () => {
    assert.equal(isRegistered('NOT FOUND', 'x.com'), false);
    assert.equal(isRegistered('Status: available', 'x.com'), false);
    assert.equal(isRegistered('The queried object does not exist', 'x.com'), false);
  });

  await t.test('detects registered from common fields', () => {
    const google = `
Domain Name: GOOGLE.COM
Registry Domain ID: 2138514_DOMAIN_COM-VRSN
Registrar WHOIS Server: whois.markmonitor.com
Registrar: MarkMonitor Inc.
Creation Date: 1997-09-15T04:00:00Z
   `;

    assert.equal(isRegistered(google, 'google.com'), true);
  });

  await t.test('detects registered from name servers / status', () => {
    const taken = 'Name Server: NS1.EXAMPLE.COM\nStatus: active';
    assert.equal(isRegistered(taken, 'example.com'), true);
  });

  await t.test('large response without clear signal -> registered (fallback)', () => {
    const longish = 'x'.repeat(200) + '\nSome other whois data without standard keywords';
    assert.equal(isRegistered(longish, 'foo.com'), true);
  });

  await t.test('short ambiguous -> null', () => {
    assert.equal(isRegistered('some random text', 'foo.com'), null);
    assert.equal(isRegistered('', 'foo.com'), null);
  });
});

test('extractCreationDate', async (t) => {
  await t.test('extracts from standard Creation Date (com)', () => {
    const google = `
Domain Name: GOOGLE.COM
Registrar: MarkMonitor Inc.
Creation Date: 1997-09-15T04:00:00Z
Updated Date: 2024-08-02T02:17:33+0000
`;
    assert.equal(extractCreationDate(google), '1997-09-15T04:00:00Z');
  });

  await t.test('extracts from .net WHOIS format', () => {
    const netText = 'Domain Name: EXAMPLE.NET\nCreation Date: 1999-03-15T05:00:00Z\nRegistry Expiry Date: 2027-03-15T04:00:00Z';
    assert.equal(extractCreationDate(netText), '1999-03-15T05:00:00Z');
  });

  await t.test('extracts from .org WHOIS format', () => {
    const orgText = 'Domain Name: google.org\nUpdated Date: 2025-09-23T10:18:47Z\nCreation Date: 1998-10-21T04:00:00Z\nRegistry Expiry Date: 2026-10-20T04:00:00Z';
    assert.equal(extractCreationDate(orgText), '1998-10-21T04:00:00Z');
  });

  await t.test('extracts alternative "Created On" and "Registered On"', () => {
    assert.equal(extractCreationDate('Created On: 2005-01-01'), '2005-01-01');
    assert.equal(extractCreationDate('Registered On: 2010-06-15 12:00:00'), '2010-06-15 12:00:00');
  });

  await t.test('skips TLD registry created: 1985 dates', () => {
    const withTld = `
# whois.verisign-grs.com
created:      1985-01-01
changed:      2026-03-10
# domain part
Domain Name: TEST.COM
Creation Date: 2020-05-10T00:00:00Z
`;
    assert.equal(extractCreationDate(withTld), '2020-05-10T00:00:00Z');
  });

  await t.test('returns null when no date present', () => {
    assert.equal(extractCreationDate('Domain not found.'), null);
    assert.equal(extractCreationDate(''), null);
    assert.equal(extractCreationDate(null), null);
  });

  await t.test('handles date with extra notes', () => {
    const noisy = 'Creation Date: 2001-02-03T04:05:06Z (updated by registrar)';
    assert.equal(extractCreationDate(noisy), '2001-02-03T04:05:06Z');
  });
});

test('isRegistered edge cases', async (t) => {
  await t.test('registered domain with both available and registered signals -> available (available checked first)', () => {
    // Available signals are checked first; if "not found" appears anywhere, it returns false
    const mixed = 'No match for domain "test.com".\nDomain Name: test.com\nCreation Date: 2020-01-01';
    assert.equal(isRegistered(mixed, 'test.com'), false);
  });

  await t.test('registered domain with only registered signals -> true', () => {
    const reg = 'Domain Name: TEST.COM\nRegistry Domain ID: D123456\nRegistrar: Example Inc\nCreation Date: 2020-01-01T00:00:00Z\nName Server: NS1.EXAMPLE.COM';
    assert.equal(isRegistered(reg, 'test.com'), true);
  });

  await t.test('empty WHOIS -> null', () => {
    assert.equal(isRegistered('', 'test.com'), null);
    assert.equal(isRegistered(null, 'test.com'), null);
    assert.equal(isRegistered(undefined, 'test.com'), null);
  });

  await t.test('WHOIS with "is free" signal -> available', () => {
    assert.equal(isRegistered('This domain is free for registration', 'free-domain.com'), false);
  });

  await t.test('WHOIS with "domain not registered" -> available', () => {
    assert.equal(isRegistered('The domain has not been registered', 'newdomain.com'), false);
  });

  await t.test('WHOIS with registry expiry date -> registered', () => {
    const withExpiry = 'Domain Name: EXPIRED.COM\nRegistry Expiry Date: 2025-12-31T00:00:00Z';
    assert.equal(isRegistered(withExpiry, 'expired.com'), true);
  });

  await t.test('WHOIS with dnssec signal -> registered', () => {
    const withDnssec = 'Domain Name: SECURE.COM\nDNSSEC: signedDelegation';
    assert.equal(isRegistered(withDnssec, 'secure.com'), true);
  });

  await t.test('short response with no signals -> null (not falsely classified)', () => {
    assert.equal(isRegistered('ok', 'test.com'), null);
    assert.equal(isRegistered('blah', 'test.com'), null);
  });
});

test('normalizeDomain edge cases', async (t) => {
  await t.test('strips trailing slashes and paths', () => {
    assert.equal(normalizeDomain('example.com/path/to/page'), 'example.com');
    assert.equal(normalizeDomain('example.com///'), 'example.com');
  });

  await t.test('handles subdomains correctly', () => {
    assert.equal(normalizeDomain('www.example.com'), 'www.example.com');
    assert.equal(normalizeDomain('mail.sub.example.com'), 'mail.sub.example.com');
  });

  await t.test('throws on non-string input', () => {
    assert.throws(() => normalizeDomain(null), /Domain must be a string/);
    assert.throws(() => normalizeDomain(123), /Domain must be a string/);
    assert.throws(() => normalizeDomain({}), /Domain must be a string/);
  });

  await t.test('throws on domains with spaces', () => {
    assert.throws(() => normalizeDomain('hello world.com'), /Invalid domain format/);
  });

  await t.test('throws on domains starting/ending with hyphen', () => {
    assert.throws(() => normalizeDomain('-example.com'), /Invalid domain format/);
    assert.throws(() => normalizeDomain('example-.com'), /Invalid domain format/);
  });
});

test('extractCreationDate edge cases', async (t) => {
  await t.test('handles WHOIS with no creation date fields', () => {
    const noDate = 'Domain Name: TEST.COM\nRegistrar: Example Inc\nStatus: active';
    assert.equal(extractCreationDate(noDate), null);
  });

  await t.test('handles creation date with timezone offset', () => {
    const withTz = 'Creation Date: 2020-05-10T12:00:00+05:00';
    assert.equal(extractCreationDate(withTz), '2020-05-10T12:00:00+05:00');
  });

  await t.test('prefers Creation Date over Registry Creation Date', () => {
    const both = 'Registry Creation Date: 2010-01-01\nCreation Date: 2020-06-15T00:00:00Z';
    assert.equal(extractCreationDate(both), '2020-06-15T00:00:00Z');
  });
});

test('isRegistered supports .net and .org', async (t) => {
  await t.test('detects registered .net from creation', () => {
    const net = 'Domain Name: FOO.NET\nCreation Date: 2000-01-01';
    assert.equal(isRegistered(net, 'foo.net'), true);
  });

  await t.test('detects available .org', () => {
    assert.equal(isRegistered('Domain not found.\n>>> Last update of WHOIS database', 'bar.org'), false);
  });

  await t.test('detects available .net from no match', () => {
    const availNet = 'No match for domain "RANDOM.NET".\n>>> Last update';
    assert.equal(isRegistered(availNet, 'random.net'), false);
  });
});

test('getWhoisServer', async (t) => {
  const { getWhoisServer } = await import('../lib/check.js');

  await t.test('returns correct server for mapped TLDs', () => {
    assert.equal(getWhoisServer('example.com'), 'whois.verisign-grs.com');
    assert.equal(getWhoisServer('example.net'), 'whois.verisign-grs.com');
    assert.equal(getWhoisServer('example.org'), 'whois.pir.org');
    assert.equal(getWhoisServer('example.io'), 'whois.nic.io');
    assert.equal(getWhoisServer('example.dev'), 'whois.nic.dev');
    assert.equal(getWhoisServer('example.ai'), 'whois.nic.ai');
    assert.equal(getWhoisServer('example.tech'), 'whois.nic.tech');
    assert.equal(getWhoisServer('example.xyz'), 'whois.nic.xyz');
    assert.equal(getWhoisServer('example.me'), 'whois.nic.me');
    assert.equal(getWhoisServer('example.space'), 'whois.nic.space');
    assert.equal(getWhoisServer('example.online'), 'whois.nic.online');
  });

  await t.test('returns null for unmapped TLDs', () => {
    assert.equal(getWhoisServer('example.unknown'), null);
    assert.equal(getWhoisServer('example.foo'), null);
  });
});

test('isRegistered edge cases for TLD quirks', async (t) => {
  await t.test('detects "no data found" as available', () => {
    const text = 'No Data Found\nURL of the ICANN Whois Inaccuracy Complaint Form: https://www.icann.org/wicf/';
    assert.equal(isRegistered(text, 'test.one'), false);
  });

  await t.test('detects "not available for registration" as registered', () => {
    const text = 'Domain Name: test.space\n\n>>> This name is not available for registration:\n\n>>> Domains in the list are kept aside due to potential value';
    assert.equal(isRegistered(text, 'test.space'), true);
  });

  await t.test('prioritizes "not available" over "available for registration"', () => {
    const text = '>>> This name is not available for registration';
    assert.equal(isRegistered(text, 'test.example'), true);
  });
});
