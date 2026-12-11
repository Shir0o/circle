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
  assert.match(result, /Working: 1/);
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
