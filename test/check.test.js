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
