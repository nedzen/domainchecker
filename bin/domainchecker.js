#!/usr/bin/env node

/**
 * domainchecker - Simple CLI to check .com (and other) domain registration via WHOIS.
 * Supports: single domain or JSON array string input.
 */

import { Command } from 'commander';
import { checkDomain } from '../lib/check.js';

const program = new Command();

async function main() {
  program
    .name('domainchecker')
    .description('Check domain registration status via WHOIS.\n\n' +
      'Input can be a single domain (e.g. example.com or just "example")\n' +
      'or a JSON array string: \'["example.com", "test.com"]\'')
    .argument('<input>', 'domain or JSON array of domains')
    .option('-j, --json', 'Output results as JSON')
    .action(async (input, options) => {
      let rawDomains = [];

      const trimmed = input.trim();

      if (trimmed.startsWith('[')) {
        try {
          const parsed = JSON.parse(trimmed);
          if (!Array.isArray(parsed)) {
            throw new Error('JSON input must be an array');
          }
          rawDomains = parsed;
        } catch (e) {
          console.error(`Error: Failed to parse JSON array input: ${e.message}`);
          process.exit(1);
        }
      } else {
        rawDomains = [trimmed];
      }

      if (rawDomains.length === 0) {
        console.error('Error: No domains provided');
        process.exit(1);
      }

      const results = [];
      for (const raw of rawDomains) {
        // Small delay to be nice to WHOIS servers (simple, no fancy queue)
        if (results.length > 0) {
          await new Promise(r => setTimeout(r, 250));
        }
        const res = await checkDomain(raw);
        results.push(res);
      }

      if (options.json) {
        console.log(JSON.stringify(results, null, 2));
        return;
      }

      // Human readable output
      for (const r of results) {
        const label = r.domain || r.input;
        if (r.status === 'registered') {
          const dateInfo = r.creationDate ? ` (created: ${r.creationDate})` : '';
          console.log(`${label} -> ${r.status}${dateInfo}`);
        } else if (r.status === 'available') {
          console.log(`${label} -> ${r.status}`);
        } else {
          console.log(`${label} -> error: ${r.error}`);
        }
      }

      // Exit non-zero if any errors
      const hadError = results.some(r => r.status === 'error');
      if (hadError) {
        process.exitCode = 1;
      }
    });

  await program.parseAsync(process.argv);
}

main().catch((err) => {
  console.error('Unexpected error:', err.message || err);
  process.exit(1);
});
