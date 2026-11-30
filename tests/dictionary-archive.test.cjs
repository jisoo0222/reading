const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { gzipSync } = require('node:zlib');

const source = fs.readFileSync(path.join(__dirname, '../Reading_app.html'), 'utf8');
const start = source.indexOf('var URIMALSAEM_PUBLIC=');
const end = source.indexOf('function dictionaryLink(', start);
assert.ok(start >= 0 && end > start);

async function main() {
  const dir = process.argv[2];
  const requests = [];
  let fixture;
  const app = vm.createContext({
    TextEncoder, DataView, Blob, Response, DecompressionStream, AbortSignal,
    SB_CONFIG: { url: 'https://storage.example.invalid' }, SB_SESSION: null,
    sbRequest() { throw Error('Expected lookup without an account'); },
    async fetch(url, { headers }) {
      const [, archive] = url.match(/20260602-([0-7])\.dat$/);
      const [, first, last] = headers.Range.match(/^bytes=(\d+)-(\d+)$/).map(Number);
      const content = dir ? fs.readFileSync(path.join(dir, '20260602-' + archive + '.dat')) : fixture;
      requests.push({ first, last });
      return new Response(content.subarray(first, last + 1), { status: 206 });
    },
  });
  vm.runInContext(source.slice(start, end), app);

  if (!dir) {
    const hash = app.urimalsaemHash('질그릇');
    const localGroup = (hash >>> 3) & 255;
    const data = gzipSync(JSON.stringify([['질그릇', '질-그릇', '명사', '검증용 뜻풀이', 123]]));
    fixture = Buffer.alloc(2048 + data.length);
    fixture.writeUInt32LE(2048, localGroup * 8);
    fixture.writeUInt32LE(data.length, localGroup * 8 + 4);
    data.copy(fixture, 2048);
  }

  const result = await app.lookupWord('질그릇');
  assert.ok(result.entries.some(entry => entry.definitions[0] && entry.part === '명사'));
  assert.deepEqual(requests[0], { first: 0, last: 2047 });
  assert.ok(requests[1].first >= 2048);
  const second = await app.lookupWord('질-그릇');
  assert.deepEqual(result, second);
  assert.equal(requests.length, 3, 'the archive index is fetched once');
  console.log('PASS Urimalsaem definitions without an account and range index reuse');
}

main().catch(error => { console.error(error.message); process.exitCode = 1; });
