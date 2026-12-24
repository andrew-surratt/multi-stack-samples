import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { test } from 'node:test';
import { loadLiveTestConfig, runLiveTests } from './test-live.mjs';

const DOCUMENT_ID = '550e8400-e29b-41d4-a716-446655440000';

function sendJson(response, status, value) {
  response.writeHead(status, { 'content-type': 'application/json' });
  response.end(JSON.stringify(value));
}

async function readJson(request) {
  const chunks = [];
  for await (const chunk of request) {
    chunks.push(chunk);
  }
  return JSON.parse(Buffer.concat(chunks).toString());
}

async function startMockApi({
  readinessStatuses = [],
  delayedEventReads = 0,
  paginateEvents = false,
  malformedEvents = false,
  omitDocumentFromList = false,
} = {}) {
  const events = [];
  const documents = new Map();
  const state = { eventGetCount: 0, eventReadDelayCount: 0, deleteCount: 0 };

  const server = createServer((request, response) => {
    (async () => {
      const path = new URL(request.url, 'http://localhost').pathname;

      if (request.method === 'GET' && path === '/events') {
        state.eventGetCount++;
        const cursor = new URL(
          request.url,
          'http://localhost',
        ).searchParams.get('cursor');
        const status = readinessStatuses[state.eventGetCount - 1];
        if (status) {
          return sendJson(response, status, { message: 'not ready yet' });
        }
        if (malformedEvents) {
          response.writeHead(200, { 'content-type': 'application/json' });
          return response.end('{broken');
        }
        if (
          events.length > 0 &&
          state.eventReadDelayCount < delayedEventReads
        ) {
          state.eventReadDelayCount++;
          return sendJson(response, 200, { items: [], nextCursor: null });
        }
        if (paginateEvents && events.length > 0) {
          return cursor === 'continuation'
            ? sendJson(response, 200, { items: events, nextCursor: null })
            : sendJson(response, 200, {
                items: [],
                nextCursor: 'continuation',
              });
        }
        return sendJson(response, 200, { items: events, nextCursor: null });
      }

      if (request.method === 'POST' && path === '/events') {
        const body = await readJson(request);
        const created = body.map((event, index) => ({
          type: 'web_api',
          id: `event-${index + 1}`,
          message: event.message,
        }));
        events.push(...created);
        return sendJson(response, 201, created);
      }

      if (request.method === 'POST' && path === '/documents') {
        const body = await readJson(request);
        const document = { id: DOCUMENT_ID, markdown: body.markdown };
        documents.set(DOCUMENT_ID, document);
        return sendJson(response, 201, document);
      }

      if (request.method === 'GET' && path === '/documents') {
        const listed = [...documents.values()].filter(
          (document) => !omitDocumentFromList || document.id !== DOCUMENT_ID,
        );
        return sendJson(response, 200, listed);
      }

      const documentMatch = path.match(/^\/documents\/([^/]+)$/);
      if (documentMatch) {
        const id = decodeURIComponent(documentMatch[1]);
        const document = documents.get(id);
        if (request.method === 'GET') {
          return document
            ? sendJson(response, 200, document)
            : sendJson(response, 404, { message: 'not found' });
        }
        if (request.method === 'PUT') {
          if (!document) {
            return sendJson(response, 404, { message: 'not found' });
          }
          const body = await readJson(request);
          const updated = { ...document, markdown: body.markdown };
          documents.set(id, updated);
          return sendJson(response, 200, updated);
        }
        if (request.method === 'DELETE') {
          if (!document) {
            return sendJson(response, 404, { message: 'not found' });
          }
          documents.delete(id);
          state.deleteCount++;
          response.writeHead(204);
          return response.end();
        }
      }

      return sendJson(response, 404, { message: 'unknown route' });
    })().catch((error) => {
      sendJson(response, 500, { message: error.message });
    });
  });

  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const address = server.address();
  return {
    apiUrl: `http://127.0.0.1:${address.port}`,
    documents,
    state,
    close: () =>
      new Promise((resolve, reject) => {
        server.close((error) => (error ? reject(error) : resolve()));
      }),
  };
}

test('loads and validates live-test configuration', () => {
  assert.deepEqual(
    loadLiveTestConfig({
      LIVE_TEST_API_URL: 'https://api.example.test/',
      LIVE_TEST_ATTEMPTS: '3',
      LIVE_TEST_DELAY_SECONDS: '0',
    }),
    {
      apiUrl: 'https://api.example.test',
      attempts: 3,
      delaySeconds: 0,
    },
  );
  assert.throws(() => loadLiveTestConfig({}), /LIVE_TEST_API_URL is required/);
  assert.throws(
    () =>
      loadLiveTestConfig({
        LIVE_TEST_API_URL: 'https://api.example.test',
        LIVE_TEST_ATTEMPTS: '0',
      }),
    /LIVE_TEST_ATTEMPTS must be a positive integer/,
  );
});

test('retries event readiness and propagation, then exercises document CRUD', async (t) => {
  const api = await startMockApi({
    readinessStatuses: [503],
    delayedEventReads: 1,
  });
  t.after(() => api.close());

  const result = await runLiveTests({
    apiUrl: api.apiUrl,
    attempts: 3,
    delaySeconds: 0,
    sleep: async () => {},
    log: () => {},
    warn: () => {},
  });

  assert.match(result.eventMarker, /^live-test-/);
  assert.equal(result.documentId, DOCUMENT_ID);
  assert.equal(api.state.eventGetCount, 4);
  assert.equal(api.state.deleteCount, 1);
  assert.equal(api.documents.size, 0);
});

test('follows event cursors to find events on later pages', async (t) => {
  const api = await startMockApi({ paginateEvents: true });
  t.after(() => api.close());

  await runLiveTests({
    apiUrl: api.apiUrl,
    attempts: 1,
    delaySeconds: 0,
    sleep: async () => {},
    log: () => {},
    warn: () => {},
  });

  assert.equal(api.state.eventGetCount, 3);
});

test('fails immediately on malformed event JSON', async (t) => {
  const api = await startMockApi({ malformedEvents: true });
  t.after(() => api.close());

  await assert.rejects(
    runLiveTests({
      apiUrl: api.apiUrl,
      attempts: 3,
      delaySeconds: 0,
      sleep: async () => {},
      log: () => {},
      warn: () => {},
    }),
    /GET \/events\?after=.* returned malformed JSON/,
  );
  assert.equal(api.state.eventGetCount, 1);
});

test('attempts document cleanup when a later assertion fails', async (t) => {
  const api = await startMockApi({ omitDocumentFromList: true });
  t.after(() => api.close());
  const warnings = [];

  await assert.rejects(
    runLiveTests({
      apiUrl: api.apiUrl,
      attempts: 1,
      delaySeconds: 0,
      sleep: async () => {},
      log: () => {},
      warn: (message) => warnings.push(message),
    }),
    /GET \/documents did not return the created document/,
  );
  assert.equal(api.state.deleteCount, 1);
  assert.equal(api.documents.size, 0);
  assert.deepEqual(warnings, []);
});

test('reports exhausted readiness attempts with the last HTTP status', async (t) => {
  const api = await startMockApi({ readinessStatuses: [503, 503] });
  t.after(() => api.close());

  await assert.rejects(
    runLiveTests({
      apiUrl: api.apiUrl,
      attempts: 2,
      delaySeconds: 0,
      sleep: async () => {},
      log: () => {},
      warn: () => {},
    }),
    /did not succeed after 2 attempts: GET \/events\?after=.* returned HTTP 503/,
  );
  assert.equal(api.state.eventGetCount, 2);
});
