// Purpose: quick self-check for the home-page filter rules in lwc/gatherlyFilterRules/gatherlyFilterRules.js (what each filter means:
//   dates, price, day, time, seats, type, name, city). It imports that file directly, so the rules must stay plain JavaScript with no Lightning imports.
// When to run: after any change to gatherlyFilterRules.js, and before deploying filter changes.
// What it changes: nothing. It needs only Node.js (no packages, no org, no network). It stops with an error on the first failed
//   assertion and prints "filter rules ok" when everything passes.
//   node scripts/check-filter-rules.mjs
import assert from 'node:assert/strict';
import { addDays, addMonths, applyFilters, defaultFilter, isActive, opLabel, valueLabel } from '../force-app/main/default/lwc/gatherlyFilterRules/gatherlyFilterRules.js';

// Fixed "today" so the results do not depend on the day this is run.
const now = new Date('2026-12-07T06:00:00Z'); // Monday 7 Dec 2026, 11:30 India time
// Builds a sample event; any field can be overridden through extra.
const at = (iso, extra = {}) => ({ name: 'E', eventType: 'AI', city: 'Ahmedabad', venueName: 'Hall', ticketPrice: 299, isFull: false, startsAt: iso, ...extra });
// Four sample events: one this week, one this weekend, one far away (full, with VIP requests) and one already past.
const events = [
    at('2026-12-09T13:00:00Z', { name: 'Wed evening AI' }), // Wed 9 Dec, 18:30 IST
    at('2026-12-12T04:30:00Z', { name: 'Sat morning dinner', eventType: 'Dinner', city: 'Surat', ticketPrice: 0 }), // Sat 12 Dec, 10:00 IST
    at('2027-01-20T10:00:00Z', { name: 'Far workshop', eventType: 'Workshop', isFull: true, specialRequests: true }),
    at('2026-12-01T10:00:00Z', { name: 'Past one' })
];
// Names of the events that pass all the filters, in list order.
const names = (filters) => applyFilters(events, filters, now).map((e) => e.name);
// Builds a filter object of the same shape the filter component creates: { id, field, op, value }.
const f = (field, op, value) => ({ ...defaultFilter(field), op, value });

// lazy dates
assert.deepEqual(names([f('date', 'soon', { n: 7, unit: 'days' })]), ['Wed evening AI', 'Sat morning dinner']);
assert.deepEqual(names([f('date', 'soon', { n: 2, unit: 'months' })]), ['Wed evening AI', 'Sat morning dinner', 'Far workshop']);
// exact dates
assert.deepEqual(names([f('date', 'on', { from: '2026-12-12' })]), ['Sat morning dinner']);
assert.deepEqual(names([f('date', 'between', { from: '2026-12-31', to: '2026-12-08' })]), ['Wed evening AI', 'Sat morning dinner']); // order does not matter
assert.deepEqual(names([f('date', 'after', { from: '2026-12-31' })]), ['Far workshop']);
// the rest
assert.deepEqual(names([f('price', 'free', 0)]), ['Sat morning dinner']);
assert.deepEqual(names([f('day', 'any', ['Sat', 'Sun'])]), ['Sat morning dinner']);
assert.deepEqual(names([f('time', 'any', ['evening'])]), ['Wed evening AI']);
assert.deepEqual(names([f('seats', 'any', ['vip'])]), ['Far workshop']);
assert.deepEqual(names([f('type', 'not', ['AI'])]), ['Sat morning dinner', 'Far workshop']);
assert.deepEqual(names([f('name', 'has', 'dinner')]), ['Sat morning dinner']);
assert.deepEqual(names([f('city', 'any', ['Surat']), f('price', 'upto', 100)]), ['Sat morning dinner']); // filters combine with AND
// an unfinished filter shows everything
assert.equal(isActive(defaultFilter('type')), false);
assert.equal(names([defaultFilter('type')]).length, 4);
// month maths and chip words
assert.equal(addMonths('2026-01-31', 1), '2026-02-28');
assert.equal(addDays('2026-12-31', 1), '2027-01-01');
assert.equal(opLabel(f('type', 'any', ['AI', 'Dinner'])), 'is any of');
assert.equal(valueLabel(f('date', 'soon', { n: 1, unit: 'months' })), '1 month');
console.log('filter rules ok');
