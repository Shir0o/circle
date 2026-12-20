// Tool catalogue and markdown formatting for the read-only Circle MCP.
// The Worker loads one published snapshot from KV; these helpers are pure so
// the same functions can be tested without Cloudflare.

const STAGE_LABELS = {
  child: 'Kids',
  teen: 'Teens',
  college: 'College',
  working: 'Adult',
};

// Circle stores the Adult stage as 'working', so 'adult' maps onto it.
const STAGE_ALIASES = { kids: 'child', teens: 'teen', child: 'child', teen: 'teen', adult: 'working' };

const MONTHS = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

const DAY_MS = 86_400_000;

const stageLabel = (stage) => STAGE_LABELS[stage] ?? String(stage ?? '');

const text = (person, key) => String(person?.[key] ?? '').trim();

const fullName = (person) => text(person, 'name') || 'Unnamed person';

function birthdayLabel(person) {
  const month = Number(person.bMonth);
  if (!Number.isInteger(month) || month < 1 || month > 12) return null;
  const day = Number(person.bDay);
  const year = Number(person.bYear);
  const monthName = MONTHS[month - 1];
  if (!Number.isInteger(day) || day < 1 || day > 31) {
    return year ? `${monthName} ${year}` : monthName;
  }
  return year ? `${monthName} ${day}, ${year}` : `${monthName} ${day}`;
}

function daysUntilBirthday(person, now = new Date()) {
  const month = Number(person.bMonth);
  const day = Number(person.bDay);
  if (!Number.isInteger(month) || month < 1 || month > 12 || !Number.isInteger(day) || day < 1 || day > 31) return null;
  const today = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate()));
  let next = nextBirthday(today.getUTCFullYear(), month, day);
  if (next < today) next = nextBirthday(today.getUTCFullYear() + 1, month, day);
  return Math.round((next - today) / DAY_MS);
}

function nextBirthday(year, month, day) {
  if (month === 2 && day === 29 && !isLeap(year)) return new Date(Date.UTC(year, 1, 28));
  return new Date(Date.UTC(year, month - 1, day));
}

const isLeap = (year) => (year % 4 === 0 && year % 100 !== 0) || year % 400 === 0;

function ageOf(person, now = new Date()) {
  const year = Number(person.bYear);
  const month = Number(person.bMonth);
  if (!Number.isInteger(year) || !Number.isInteger(month)) return null;
  const day = Number(person.bDay);
  let age = now.getUTCFullYear() - year;
  if (day) {
    if (now.getUTCMonth() + 1 < month || (now.getUTCMonth() + 1 === month && now.getUTCDate() < day)) age--;
  } else if (now.getUTCMonth() + 1 < month) {
    age--;
  }
  return age;
}

// Age-only people store an estimated birth year (no month); like the app,
// their age is the calendar-year difference.
function ageOnlyLabel(person, now = new Date()) {
  if (person.bYear == null || person.bMonth != null) return null;
  const year = Number(person.bYear);
  if (!Number.isInteger(year)) return null;
  const age = now.getUTCFullYear() - year;
  return person.ageEstimated === true
    ? `Age: ~${age} (estimate, born about ${year})`
    : `Age: ${age} (born about ${year})`;
}

function turnsAge(person, now = new Date()) {
  const year = Number(person.bYear);
  const month = Number(person.bMonth);
  if (!Number.isInteger(year) || !Number.isInteger(month)) return null;
  const day = Number(person.bDay) || 1;
  const turned = now.getUTCMonth() + 1 > month || (now.getUTCMonth() + 1 === month && now.getUTCDate() >= day)
    ? now.getUTCFullYear()
    : now.getUTCFullYear() + 1;
  return turned - year;
}

function searchable(person) {
  return [
    fullName(person),
    person.year,
    person.major,
    person.school,
    person.grade,
    person.occupation,
    person.location,
    person.howKnow,
    person.notes,
    ...(Array.isArray(person.interests) ? person.interests : []),
    ...(Array.isArray(person.dietary) ? person.dietary : []),
    stageLabel(person.stage),
  ]
    .map((value) => String(value ?? '').toLowerCase())
    .join(' ');
}

function summaryLine(person) {
  const details = [
    stageLabel(person.stage),
    text(person, 'occupation') || text(person, 'grade') || text(person, 'year'),
    birthdayLabel(person),
  ].filter(Boolean);
  return `- ${fullName(person)} (id ${person.id})${details.length ? ` — ${details.join(' · ')}` : ''}`;
}

function snapshotHeader(snapshot, total) {
  const updated = snapshot?.updatedAt ? `Snapshot published ${snapshot.updatedAt}.` : 'No snapshot has been published yet.';
  return `${updated} ${total} ${total === 1 ? 'person' : 'people'}.`;
}

export const TOOLS = [
  {
    name: 'search_people',
    description:
      'Search the Circle people directory by name, school, major, occupation, location, interests, dietary needs, or notes. Use this first to find someone.',
    inputSchema: {
      type: 'object',
      properties: {
        query: { type: 'string', description: 'Words to search for; empty lists everyone.' },
        stage: {
          type: 'string',
          enum: ['child', 'teen', 'college', 'adult'],
          description: 'Optional life stage: child (Kids), teen (Teens), college, or adult.',
        },
        limit: { type: 'integer', minimum: 1, maximum: 50, default: 10 },
      },
    },
  },
  {
    name: 'get_person',
    description: 'Read one person by id, or by a name that uniquely matches.',
    inputSchema: {
      type: 'object',
      properties: {
        id: { type: 'integer', description: 'Circle person id.' },
        name: { type: 'string', description: 'Full or partial name when no id is known.' },
      },
    },
  },
  {
    name: 'upcoming_birthdays',
    description: 'People whose birthday falls in the next N days, nearest first. Day-less birthdays are listed separately.',
    inputSchema: {
      type: 'object',
      properties: {
        days: { type: 'integer', minimum: 1, maximum: 365, default: 30 },
      },
    },
  },
  {
    name: 'circle_overview',
    description: 'A count of the circle by life stage, birthdays this month, and the top locations.',
    inputSchema: { type: 'object', properties: {} },
  },
];

const ADD_PERSON_PROPERTIES = {
  name: { type: 'string', description: 'Required full name.' },
  stage: { type: 'string', enum: ['child', 'teen', 'college', 'adult'], default: 'college' },
  bMonth: { type: 'integer', minimum: 1, maximum: 12 },
  bDay: { type: 'integer', minimum: 1, maximum: 31 },
  bYear: { type: 'integer', minimum: 1900, maximum: 2100 },
  ageEstimated: { type: 'boolean', description: 'True when an age-only birth year (bYear with no bMonth) is a guess, not a stated age. Circle shows the age as an estimate.' },
  year: { type: 'string' },
  major: { type: 'string' },
  school: { type: 'string' },
  grade: { type: 'string' },
  occupation: { type: 'string' },
  location: { type: 'string' },
  interests: { type: 'array', items: { type: 'string' } },
  dietary: { type: 'array', items: { type: 'string' } },
  howKnow: { type: 'string' },
  notes: { type: 'string' },
};

export const WRITE_TOOLS = [
  {
    name: 'add_person',
    description:
      'Queue a new person for Circle. The change appears in Circle Settings → AI apps (MCP) → Apply AI changes; it is not applied until the person taps Apply.',
    inputSchema: {
      type: 'object',
      properties: ADD_PERSON_PROPERTIES,
      required: ['name'],
    },
  },
  {
    name: 'add_people',
    description:
      'Queue up to 100 new people for Circle in one call (one storage write, so prefer it over add_person for imports). Each person takes the same fields as add_person. Apply in Circle Settings → AI apps (MCP).',
    inputSchema: {
      type: 'object',
      properties: {
        people: {
          type: 'array',
          minItems: 1,
          maxItems: 100,
          items: { type: 'object', properties: ADD_PERSON_PROPERTIES, required: ['name'] },
        },
      },
      required: ['people'],
    },
  },
  {
    name: 'update_person',
    description:
      'Queue field changes for an existing Circle person by id. Only the listed fields change. Apply in Circle Settings → AI apps (MCP).',
    inputSchema: {
      type: 'object',
      properties: {
        id: { type: 'integer', description: 'Circle person id from search_people.' },
        name: { type: 'string' },
        stage: { type: 'string', enum: ['child', 'teen', 'college', 'adult'] },
        bMonth: { type: ['integer', 'null'], minimum: 1, maximum: 12 },
        bDay: { type: ['integer', 'null'], minimum: 1, maximum: 31 },
        bYear: { type: ['integer', 'null'], minimum: 1900, maximum: 2100 },
        ageEstimated: { type: 'boolean', description: 'True when an age-only birth year (bYear with no bMonth) is a guess, not a stated age. Circle shows the age as an estimate.' },
        year: { type: 'string' },
        major: { type: 'string' },
        school: { type: 'string' },
        grade: { type: 'string' },
        occupation: { type: 'string' },
        location: { type: 'string' },
        interests: { type: 'array', items: { type: 'string' } },
        dietary: { type: 'array', items: { type: 'string' } },
        howKnow: { type: 'string' },
        notes: { type: 'string' },
      },
      required: ['id'],
    },
  },
  {
    name: 'delete_person',
    description:
      'Queue deletion of an existing Circle person by id. Apply in Circle Settings → AI apps (MCP).',
    inputSchema: {
      type: 'object',
      properties: { id: { type: 'integer' } },
      required: ['id'],
    },
  },
  {
    name: 'list_pending_changes',
    description: 'List changes queued by MCP tools and waiting for Circle to apply them.',
    inputSchema: { type: 'object', properties: {} },
  },
];

export function createHandlers(snapshot, { env, writeEnabled = false } = {}) {
  const people = Array.isArray(snapshot?.people) ? snapshot.people : [];
  const now = new Date();
  const byId = new Map(people.map((person) => [Number(person.id), person]));

  return {
    search_people: (args = {}) => {
      const query = String(args.query ?? '').trim().toLowerCase();
      const stage = args.stage ? (STAGE_ALIASES[String(args.stage)] ?? String(args.stage)) : null;
      const limit = Math.min(50, Math.max(1, Number(args.limit) || 10));
      const matches = people
        .filter((person) => (!stage || person.stage === stage) && (!query || searchable(person).includes(query)))
        .sort((a, b) => fullName(a).localeCompare(fullName(b)))
        .slice(0, limit);
      if (!people.length) return `${snapshotHeader(snapshot, 0)}\n\nPublish a snapshot from Circle first.`;
      if (!matches.length) return `${snapshotHeader(snapshot, people.length)}\n\nNo one matched those filters.`;
      return `${snapshotHeader(snapshot, people.length)}\n\n${matches.map(summaryLine).join('\n')}`;
    },

    get_person: (args = {}) => {
      if (!people.length) return `${snapshotHeader(snapshot, 0)}\n\nPublish a snapshot from Circle first.`;
      let person = null;
      if (args.id !== undefined && args.id !== null) person = byId.get(Number(args.id)) ?? null;
      if (!person && args.name) {
        const needle = String(args.name).trim().toLowerCase();
        const exact = people.filter((candidate) => fullName(candidate).toLowerCase() === needle);
        const partial = exact.length ? exact : people.filter((candidate) => fullName(candidate).toLowerCase().includes(needle));
        if (partial.length === 1) person = partial[0];
        if (partial.length > 1) {
          return `More than one person matched “${args.name}”. Give an id:\n\n${partial.map(summaryLine).join('\n')}`;
        }
      }
      if (!person) return 'No matching person. Try search_people first.';
      const birthday = birthdayLabel(person);
      const age = ageOf(person, now);
      const lines = [
        `# ${fullName(person)}`,
        `id ${person.id} · ${stageLabel(person.stage)}`,
        birthday ? `Birthday: ${birthday}${age !== null ? ` (age ${age})` : ''}` : 'Birthday: not recorded',
        !birthday && ageOnlyLabel(person, now),
        text(person, 'year') && `Year: ${text(person, 'year')}`,
        text(person, 'major') && `Major: ${text(person, 'major')}`,
        text(person, 'school') && `School: ${text(person, 'school')}`,
        text(person, 'grade') && `Grade: ${text(person, 'grade')}`,
        text(person, 'occupation') && `Occupation: ${text(person, 'occupation')}`,
        text(person, 'location') && `Location: ${text(person, 'location')}`,
        Array.isArray(person.interests) && person.interests.length && `Interests: ${person.interests.join(', ')}`,
        Array.isArray(person.dietary) && person.dietary.length && `Dietary: ${person.dietary.join(', ')}`,
        text(person, 'howKnow') && `How we know them: ${text(person, 'howKnow')}`,
        text(person, 'notes') && `\nNotes:\n${text(person, 'notes')}`,
      ].filter(Boolean);
      return `${lines.join('\n')}\n\n${snapshotHeader(snapshot, people.length)}`;
    },

    upcoming_birthdays: (args = {}) => {
      if (!people.length) return `${snapshotHeader(snapshot, 0)}\n\nPublish a snapshot from Circle first.`;
      const days = Math.min(365, Math.max(1, Number(args.days) || 30));
      const dated = [];
      const dayless = [];
      for (const person of people) {
        if (person.bMonth == null) continue;
        const daysAway = daysUntilBirthday(person, now);
        if (daysAway === null) {
          dayless.push(person);
        } else if (daysAway <= days) {
          dated.push({ person, daysAway });
        }
      }
      dated.sort((a, b) => a.daysAway - b.daysAway || fullName(a.person).localeCompare(fullName(b.person)));
      const section = dated.length
        ? dated.map(({ person, daysAway }) => {
            const turns = turnsAge(person, now);
            const when = daysAway === 0 ? 'today' : daysAway === 1 ? 'tomorrow' : `in ${daysAway} days`;
            return `- ${fullName(person)} — ${when}${turns !== null ? `, turns ${turns}` : ''} (${birthdayLabel(person)})`;
          }).join('\n')
        : 'No day-bearing birthdays in that window.';
      const extra = dayless.length
        ? `\n\nDay-less birthdays (month known, day not): ${dayless.map(fullName).join(', ')}.`
        : '';
      return `${snapshotHeader(snapshot, people.length)}\n\nBirthdays in the next ${days} days:\n${section}${extra}`;
    },

    circle_overview: () => {
      if (!people.length) return `${snapshotHeader(snapshot, 0)}\n\nPublish a snapshot from Circle first.`;
      const byStage = {};
      const locations = new Map();
      let birthdaysThisMonth = 0;
      for (const person of people) {
        const stage = stageLabel(person.stage);
        byStage[stage] = (byStage[stage] ?? 0) + 1;
        const location = text(person, 'location');
        if (location) locations.set(location, (locations.get(location) ?? 0) + 1);
        if (Number(person.bMonth) === now.getUTCMonth() + 1) birthdaysThisMonth++;
      }
      const stages = Object.entries(byStage)
        .sort((a, b) => b[1] - a[1])
        .map(([stage, count]) => `- ${stage}: ${count}`)
        .join('\n');
      const top = [...locations.entries()]
        .sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]))
        .slice(0, 5)
        .map(([location, count]) => `- ${location}: ${count}`)
        .join('\n');
      return [
        snapshotHeader(snapshot, people.length),
        '',
        'By life stage:',
        stages,
        '',
        `Birthdays this month: ${birthdaysThisMonth}`,
        '',
        top ? `Top locations:\n${top}` : 'No locations recorded.',

      ].join('\n');
    },

    // ---- queued writes -------------------------------------------------
    // MCP never edits Circle directly. It appends a request; the app applies
    // it after the person taps Apply, then republishes the snapshot.
    add_person: async (args = {}) => {
      assertWrite(writeEnabled);
      const person = personFields(args);
      if (!person.name) throw new Error('add_person needs a name.');
      person.stage = normalizeStage(person.stage ?? 'college');
      return enqueue(env, { op: 'add', person }, `Queued ${person.name} for Circle.`);
    },

    add_people: async (args = {}) => {
      assertWrite(writeEnabled);
      const list = Array.isArray(args.people) ? args.people : [];
      if (!list.length) throw new Error('add_people needs a non-empty people list.');
      if (list.length > 100) throw new Error('add_people takes at most 100 people per call.');
      const requests = list.map((entry, index) => {
        const person = personFields(entry ?? {});
        if (!person.name) throw new Error(`add_people: person ${index + 1} needs a name.`);
        person.stage = normalizeStage(person.stage ?? 'college');
        return { op: 'add', person };
      });
      const count = `${requests.length} ${requests.length === 1 ? 'person' : 'people'}`;
      return enqueue(env, requests, `Queued ${count} for Circle.`);
    },

    update_person: async (args = {}) => {
      assertWrite(writeEnabled);
      const id = requireId(args.id);
      const changes = personFields(args);
      delete changes.id;
      if (!Object.keys(changes).length) throw new Error('update_person needs at least one field to change.');
      if (changes.name !== undefined && !String(changes.name).trim()) throw new Error('Name cannot be empty.');
      if (changes.stage !== undefined) changes.stage = normalizeStage(changes.stage);
      const person = people.find((candidate) => Number(candidate.id) === id);
      if (!person) throw new Error(`No Circle person with id ${id}.`);
      return enqueue(env, { op: 'update', personId: id, changes }, `Queued changes for ${fullName(person)}.`);
    },

    delete_person: async (args = {}) => {
      assertWrite(writeEnabled);
      const id = requireId(args.id);
      const person = people.find((candidate) => Number(candidate.id) === id);
      if (!person) throw new Error(`No Circle person with id ${id}.`);
      return enqueue(env, { op: 'delete', personId: id }, `Queued deletion of ${fullName(person)}.`);
    },

    list_pending_changes: async () => {
      assertWrite(writeEnabled);
      const requests = await readRequests(env);
      if (!requests.length) return 'No MCP changes are waiting for Circle.';
      return `${requests.length} change${requests.length === 1 ? '' : 's'} waiting for Circle:\n\n${requests.map(describeRequest).join('\n')}`;
    },
  };
}

const PERSON_FIELDS = [
  'name', 'stage', 'bMonth', 'bDay', 'bYear', 'ageEstimated', 'year', 'major', 'school',
  'grade', 'occupation', 'location', 'interests', 'dietary', 'howKnow', 'notes',
];

const STAGES = new Set(['child', 'teen', 'college', 'working']);

function assertWrite(enabled) {
  if (!enabled) throw new Error('Circle MCP is read-only. Enable write in the Worker settings.');
}

function requireId(value) {
  const id = Number(value);
  if (!Number.isInteger(id) || id <= 0) throw new Error('A positive integer person id is required.');
  return id;
}

function normalizeStage(value) {
  const stage = STAGE_ALIASES[String(value)] ?? String(value);
  if (!STAGES.has(stage)) throw new Error(`Unknown stage: ${value}`);
  return stage;
}

function personFields(args) {
  const result = {};
  for (const field of PERSON_FIELDS) {
    if (args[field] !== undefined) result[field] = args[field];
  }
  return result;
}

async function readRequests(env) {
  if (!env?.CIRCLE_DATA) return [];
  const raw = await env.CIRCLE_DATA.get('requests');
  if (!raw) return [];
  try {
    const parsed = JSON.parse(raw);
    return Array.isArray(parsed) ? parsed : [];
  } catch {
    return [];
  }
}

// Accepts one request or a list, and always writes the queue once.
async function enqueue(env, request, success) {
  if (!env?.CIRCLE_DATA) throw new Error('MCP storage is not configured.');
  const incoming = Array.isArray(request) ? request : [request];
  const requests = await readRequests(env);
  if (requests.length >= 100) throw new Error('There are already 100 changes waiting for Circle.');
  if (requests.length + incoming.length > 100) {
    throw new Error(`Only ${100 - requests.length} more changes fit; ${requests.length} are already waiting for Circle.`);
  }
  const at = new Date().toISOString();
  for (const item of incoming) requests.push({ id: crypto.randomUUID(), at, ...item });
  await env.CIRCLE_DATA.put('requests', JSON.stringify(requests));
  return `${success} It is waiting in Circle → Settings → AI apps (MCP); tap “Apply AI changes” there.`;
}

function describeRequest(request) {
  if (request.op === 'add') return `- add ${request.person?.name ?? 'person'}`;
  if (request.op === 'update') return `- update person ${request.personId}: ${Object.keys(request.changes ?? {}).join(', ')}`;
  if (request.op === 'delete') return `- delete person ${request.personId}`;
  return `- ${request.op}`;
}

export const __test__ = { birthdayLabel, daysUntilBirthday, ageOf, ageOnlyLabel, turnsAge, searchable };
