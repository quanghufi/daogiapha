import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const projectRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const eventsPagePath = path.join(projectRoot, 'src', 'app', '(main)', 'events', 'page.tsx');
const eventsPageSource = await readFile(eventsPagePath, 'utf8');

test('events calendar does not read the current date during the SSR render', () => {
  assert.doesNotMatch(
    eventsPageSource,
    /useState\(new Date\(\)/,
    'the initial calendar state must not depend on the server build date',
  );
  assert.match(
    eventsPageSource,
    /calendarMonth === null/,
    'the calendar must have an explicit pre-hydration state',
  );
});
