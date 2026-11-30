const assert = require('node:assert/strict');

const appOrigin = 'https://jisoo0222.github.io';
const service = 'https://auth-ddokdok.example.invalid';
const secret = 'test-only-api-key';

function makeRequest(query, { method = 'POST', origin = appOrigin, authorized = true } = {}) {
  const headers = { Origin: origin };
  if (authorized) headers.Authorization = 'Bearer test-user';
  return new Request(service + '/functions/v1/dictionary-search', {
    method,
    headers,
    body: method === 'POST' ? JSON.stringify({ query }) : undefined,
  });
}

async function main() {
  const { handleDictionaryRequest } = await import('../supabase/functions/dictionary-search/index.ts');
  const env = (name) => ({
    SUPABASE_URL: service,
    SUPABASE_ANON_KEY: 'public-test-key',
    URIMALSAEM_API_KEY: secret,
  })[name];
  const calls = [];
  let authenticated = true;
  let upstreamResult = { channel: { item: [
    { word: '나무', sense: {
      target_code: 368281, pos: '명사', definition: '뜻풀이 하나',
    } },
    { word: '관용 표현', sense: [
      { target_code: 490250, definition: '뜻풀이 둘' },
      { target_code: 490251 },
    ] },
  ] } };
  const send = async (target, options) => {
    const url = new URL(target);
    if (url.origin === service) {
      assert.equal(url.pathname, '/auth/v1/user');
      assert.equal(options.headers.authorization, 'Bearer test-user');
      return new Response(null, { status: authenticated ? 200 : 401 });
    }
    calls.push(url);
    assert.equal(url.origin, 'https://opendict.korean.go.kr');
    assert.equal(url.pathname, '/api/search');
    assert.equal(url.searchParams.get('req_type'), 'json');
    assert.equal(url.searchParams.get('part'), 'word');
    assert.equal(url.searchParams.get('key'), secret);
    assert.equal(new Headers(options.headers).get('Authorization'), null);
    return Response.json(upstreamResult);
  };
  const handle = (request, readEnv = env) => handleDictionaryRequest(request, readEnv, send);

  const preflight = await handle(makeRequest('', { method: 'OPTIONS', authorized: false }));
  assert.equal(preflight.status, 204);
  assert.equal(preflight.headers.get('Access-Control-Allow-Origin'), appOrigin);
  assert.equal((await handle(makeRequest('나무', { origin: 'https://other.example' }))).status, 403);
  assert.equal((await handle(makeRequest('나무', { authorized: false }))).status, 401);
  authenticated = false;
  assert.equal((await handle(makeRequest('나무'))).status, 401);
  authenticated = true;
  assert.equal((await handle(makeRequest('a@example.invalid'))).status, 400);
  assert.equal((await handle(makeRequest('나무'), name => name === 'URIMALSAEM_API_KEY' ? undefined : env(name))).status, 503);
  assert.equal(calls.length, 0);

  const response = await handle(makeRequest('  나무  '));
  assert.equal(response.status, 200);
  assert.equal(calls[0].searchParams.get('q'), '나무');
  const result = await response.text();
  assert.ok(!result.includes(secret));
  assert.deepEqual(JSON.parse(result), { entries: [{
    word: '나무', part: '명사', origin: '', definitions: ['뜻풀이 하나'],
    link: 'https://opendict.korean.go.kr/dictionary/view?sense_no=368281',
  }, {
    word: '관용 표현', part: '', origin: '', definitions: ['뜻풀이 둘'],
    link: 'https://opendict.korean.go.kr/dictionary/view?sense_no=490250',
  }] });

  upstreamResult = { channel: { total: 0 } };
  assert.deepEqual(await (await handle(makeRequest('나무'))).json(), { entries: [] });
  upstreamResult = { error: { error_code: 20 } };
  assert.equal((await handle(makeRequest('나무'))).status, 502);
  console.log('PASS dictionary authentication, input, results, errors, and CORS');
}

main().catch(error => { console.error(error); process.exitCode = 1; });
