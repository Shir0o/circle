import test from 'node:test';
import assert from 'node:assert/strict';
import { createHandlers, __test__ } from '../src/tools.mjs';

const snapshot = {
  updatedAt: '2026-12-11T00:00:00.000Z',
  people: [
    {
      id: 1,
      name: 'Alice Johnson',
      stage: 'college',
      bMonth: 3,
      bDay: 12,
      bYear: 2004,
      year: 'Sophomore',
      major: 'Biology',
      school: 'State',
      occupation: '',
      location: 'Dorm A',
      interests: ['Reading'],
      dietary: ['Vegetarian'],
      howKnow: 'Club fair',
      notes: 'Loves tea.',
    },
    {
      id: 2,
      name: 'Ben Lee',
      stage: 'working',
      bMonth: 12,
      bDay: null,
      bYear: 1998,
      occupation: 'Teacher',
      location: 'Downtown',
      interests: [],
      dietary: [],
      notes: '',
    },
    {
      id: 3,
      name: 'Cara Diaz',
      stage: 'teen',
      bMonth: 6,
      bDay: 1,
      bYear: 2010,
      grade: '9th',
      location: 'Dorm A',
      interests: ['Soccer'],
    },
  ],
};

const handlers = createHandlers(snapshot);

test('search_people finds name, school, interests, and stage', () => {
  assert.match(handlers.search_people({ query: 'biology' }), /Alice Johnson/);
  assert.match(handlers.search_people({ query: 'soccer' }), /Cara Diaz/);
  assert.match(handlers.search_people({ stage: 'adult' }), /Ben Lee/);
  assert.match(handlers.search_people({ stage: 'working' }), /Ben Lee/);
  assert.match(handlers.search_people({ stage: 'teen' }), /Cara Diaz/);
  assert.match(handlers.search_people({ stage: 'teens' }), /Cara Diaz/);
  assert.doesNotMatch(handlers.search_people({ query: 'biology' }), /Ben Lee/);
});

test('get_person reads by id and rejects an ambiguous name', () => {
  const one = handlers.get_person({ id: 1 });
  assert.match(one, /# Alice Johnson/);
  assert.match(one, /Biology/);
  assert.match(one, /Loves tea/);
  assert.match(handlers.get_person({ name: 'Ben' }), /# Ben Lee/);
  assert.match(handlers.get_person({ id: 999 }), /No matching person/);
});

test('upcoming_birthdays keeps day-less birthdays separate', () => {
  const result = handlers.upcoming_birthdays({ days: 365 });
  assert.match(result, /Cara Diaz/);
  assert.doesNotMatch(result, /Ben Lee —/);
  assert.match(result, /Day-less birthdays.*Ben Lee/);
});

test('circle_overview counts stages and locations', () => {
  const result = handlers.circle_overview();
  assert.match(result, /College: 1/);
  assert.match(result, /Adult: 1/);
  assert.match(result, /Dorm A: 2/);
});

test('an empty snapshot explains how to publish', () => {
  const empty = createHandlers({ people: [], updatedAt: null });
  assert.match(empty.circle_overview(), /No snapshot has been published yet/);
  assert.match(empty.search_people({}), /Publish a snapshot from Circle first/);
});

test('date helpers handle leap days and day-less birthdays', () => {
  assert.equal(__test__.birthdayLabel({ bMonth: 12, bDay: null, bYear: 1998 }), 'December 1998');
  assert.equal(__test__.daysUntilBirthday({ bMonth: 2, bDay: 29 }, new Date('2026-02-27T00:00:00Z')), 1);
  assert.equal(__test__.daysUntilBirthday({ bMonth: 2, bDay: 29 }, new Date('2027-02-28T00:00:00Z')), 0);
});

test('write handlers queue requests instead of editing the snapshot', async () => {
  const store = new Map();
  const env = {
    CIRCLE_DATA: {
      async get(key) { return store.get(key) ?? null; },
      async put(key, value) { store.set(key, value); },
    },
  };
  const write = createHandlers(snapshot, { env, writeEnabled: true });

  const added = await write.add_person({ name: 'Dana Kim', stage: 'teen', bMonth: 4, bDay: 2 });
  assert.match(added, /Queued Dana Kim/);
  const updated = await write.update_person({ id: 2, occupation: 'Principal' });
  assert.match(updated, /Queued changes for Ben Lee/);
  const deleted = await write.delete_person({ id: 3 });
  assert.match(deleted, /Queued deletion of Cara Diaz/);

  const queue = JSON.parse(store.get('requests'));
  assert.equal(queue.length, 3);
  assert.deepEqual(queue.map((item) => item.op), ['add', 'update', 'delete']);
  assert.equal(queue[0].person.stage, 'teen');
  assert.equal(queue[1].changes.occupation, 'Principal');
  assert.match(await write.list_pending_changes(), /3 changes waiting/);
});

test('adult is stored as working so every Circle copy reads it', async () => {
  const store = new Map();
  const env = { CIRCLE_DATA: { async get(k) { return store.get(k) ?? null; }, async put(k, v) { store.set(k, v); } } };
  const write = createHandlers(snapshot, { env, writeEnabled: true });
  await write.update_person({ id: 1, stage: 'adult' });
  await write.add_person({ name: 'Fay Ono', stage: 'adult' });
  const queue = JSON.parse(store.get('requests'));
  assert.equal(queue[0].changes.stage, 'working');
  assert.equal(queue[1].person.stage, 'working');
  assert.match(handlers.get_person({ id: 2 }), /Adult/);
});

test('write handlers reject missing ids and missing names', async () => {
  const store = new Map();
  const env = { CIRCLE_DATA: { async get(k) { return store.get(k) ?? null; }, async put(k, v) { store.set(k, v); } } };
  const write = createHandlers(snapshot, { env, writeEnabled: true });
  await assert.rejects(() => write.add_person({}), /needs a name/);
  await assert.rejects(() => write.update_person({ id: 99, notes: 'x' }), /No Circle person/);
  await assert.rejects(() => write.delete_person({ id: 0 }), /positive integer/);
  assert.equal(store.get('requests'), undefined);
});

test('write tools stay hidden when write is disabled', async () => {
  const readOnly = createHandlers(snapshot, { writeEnabled: false });
  await assert.rejects(() => readOnly.add_person({ name: 'Nope' }), /read-only/);
});

test('add_people queues many people with one storage write', async () => {
  const store = new Map();
  let puts = 0;
  const env = {
    CIRCLE_DATA: {
      async get(key) { return store.get(key) ?? null; },
      async put(key, value) { puts += 1; store.set(key, value); },
    },
  };
  const write = createHandlers(snapshot, { env, writeEnabled: true });

  const result = await write.add_people({
    people: [{ name: 'Dana Kim', stage: 'teens' }, { name: 'Eli Park' }],
  });
  assert.match(result, /Queued 2 people/);
  assert.equal(puts, 1);
  const queue = JSON.parse(store.get('requests'));
  assert.deepEqual(queue.map((item) => item.person.name), ['Dana Kim', 'Eli Park']);
  assert.deepEqual(queue.map((item) => item.person.stage), ['teen', 'college']);
  assert.notEqual(queue[0].id, queue[1].id);
});

test('add_people rejects bad input and overfilling the queue without writing', async () => {
  const store = new Map([['requests', JSON.stringify(Array.from({ length: 99 }, (_, i) => ({ id: String(i), op: 'add' })))]]);
  let puts = 0;
  const env = { CIRCLE_DATA: { async get(k) { return store.get(k) ?? null; }, async put(k, v) { puts += 1; store.set(k, v); } } };
  const write = createHandlers(snapshot, { env, writeEnabled: true });
  await assert.rejects(() => write.add_people({ people: [] }), /non-empty/);
  await assert.rejects(() => write.add_people({ people: [{ name: 'Ok' }, { notes: 'no name' }] }), /person 2 needs a name/);
  await assert.rejects(() => write.add_people({ people: [{ name: 'A' }, { name: 'B' }] }), /Only 1 more changes fit/);
  assert.equal(puts, 0);
  assert.match(await write.add_people({ people: [{ name: 'A' }] }), /Queued 1 person/);
  assert.equal(puts, 1);
});

test('ageOnlyLabel shows age-only people and marks estimates', () => {
  const now = new Date('2026-12-18T00:00:00Z');
  assert.equal(__test__.ageOnlyLabel({ bYear: 2015 }, now), 'Age: 11 (born about 2015)');
  assert.equal(
    __test__.ageOnlyLabel({ bYear: 2015, ageEstimated: true }, now),
    'Age: ~11 (estimate, born about 2015)',
  );
  assert.equal(__test__.ageOnlyLabel({ bYear: 2015, bMonth: 3 }, now), null);
  assert.equal(__test__.ageOnlyLabel({ bYear: null }, now), null);
  assert.equal(__test__.ageOnlyLabel({}, now), null);
});

test('get_person shows an estimated age for an age-only person', () => {
  const ageOnly = createHandlers(
    { updatedAt: '2026-12-11T00:00:00.000Z', people: [{ id: 9, name: 'Jo', stage: 'child', bYear: 2015, ageEstimated: true }] },
    );
  assert.match(ageOnly.get_person({ id: 9 }), /Age: ~\d+ \(estimate, born about 2015\)/);
});

test('update_person queues ageEstimated', async () => {
  const store = new Map();
  const env = { CIRCLE_DATA: { async get(k) { return store.get(k) ?? null; }, async put(k, v) { store.set(k, v); } } };
  const write = createHandlers(snapshot, { env, writeEnabled: true });
  await write.update_person({ id: 2, bYear: 2015, ageEstimated: true });
  const queue = JSON.parse(store.get('requests'));
  assert.equal(queue[0].changes.ageEstimated, true);
  assert.equal(queue[0].changes.bYear, 2015);
});
