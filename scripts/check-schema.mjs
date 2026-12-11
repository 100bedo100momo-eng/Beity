import { readFile } from 'node:fs/promises'

const schema = await readFile(new URL('../supabase/schema.sql', import.meta.url), 'utf8')
const required = [
  'create table public.ledger_entries',
  'amount_minor bigint',
  'create trigger ledger_no_update',
  'create unique index ledger_one_reversal_per_entry',
  'create or replace function public.server_time',
  'create or replace function public.fnv1a_hash',
  'create or replace function public.ledger_checksum',
  'create or replace function public.create_household',
  'create or replace function public.preview_pairing_code',
  'create or replace function public.request_join',
  'create or replace function public.decide_join',
  'create or replace function public.regenerate_pairing_code',
  'create or replace function public.request_unlink',
  'alter table public.ledger_entries enable row level security',
  "revoke update,delete on public.ledger_entries from authenticated",
  "alter publication supabase_realtime add table public.ledger_entries",
  "'Africa/Cairo'"
]
const missing = required.filter((fragment) => !schema.includes(fragment))
if (missing.length) {
  console.error(`schema security audit failed:\n${missing.map((item) => `- ${item}`).join('\n')}`)
  process.exit(1)
}
if (/grant\s+(?:all|update(?:,delete)?|delete).*public\.ledger_entries\s+to\s+authenticated/i.test(schema)) {
  console.error('schema security audit failed: authenticated must not mutate ledger_entries')
  process.exit(1)
}
const dollarQuotes = (schema.match(/\$\$/g) ?? []).length
if (dollarQuotes % 2 !== 0) {
  console.error('schema security audit failed: unbalanced dollar-quoted function body')
  process.exit(1)
}
console.log(`schema security audit passed (${required.length} invariants)`)
