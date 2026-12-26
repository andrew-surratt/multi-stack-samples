import { randomUUID } from 'node:crypto';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const REQUEST_TIMEOUT_MS = 10_000;

class HttpStatusError extends Error {
  constructor(method, path, status, expectedStatus, body) {
    super(
      `${method} ${path} returned HTTP ${status}; expected ${expectedStatus}${body ? `: ${body}` : ''}`,
    );
    this.name = 'HttpStatusError';
  }
}

class MalformedResponseError extends Error {
  constructor(method, path, message) {
    super(`${method} ${path} returned malformed JSON: ${message}`);
    this.name = 'MalformedResponseError';
  }
}

function parseInteger(value, name, defaultValue, allowZero) {
  if (value === undefined) {
    return defaultValue;
  }

  const pattern = allowZero ? /^(0|[1-9][0-9]*)$/ : /^[1-9][0-9]*$/;
  if (!pattern.test(value)) {
    const constraint = allowZero ? 'a non-negative' : 'a positive';
    throw new Error(`${name} must be ${constraint} integer`);
  }

  const parsed = Number(value);
  if (!Number.isSafeInteger(parsed)) {
    throw new Error(`${name} must be a safe integer`);
  }
  return parsed;
}

function normalizeApiUrl(value) {
  if (!value) {
    throw new Error('LIVE_TEST_API_URL is required');
  }

  let url;
  try {
    url = new URL(value);
  } catch {
    throw new Error('LIVE_TEST_API_URL must be an absolute HTTP or HTTPS URL');
  }

  if (
    !['http:', 'https:'].includes(url.protocol) ||
    !url.hostname ||
    url.username ||
    url.password ||
    url.search ||
    url.hash
  ) {
    throw new Error(
      'LIVE_TEST_API_URL must be an absolute HTTP or HTTPS base URL',
    );
  }

  return url.toString().replace(/\/+$/, '');
}

export function loadLiveTestConfig(env = process.env) {
  return {
    apiUrl: normalizeApiUrl(env.LIVE_TEST_API_URL),
    attempts: parseInteger(
      env.LIVE_TEST_ATTEMPTS,
      'LIVE_TEST_ATTEMPTS',
      12,
      false,
    ),
    delaySeconds: parseInteger(
      env.LIVE_TEST_DELAY_SECONDS,
      'LIVE_TEST_DELAY_SECONDS',
      5,
      true,
    ),
  };
}

function assertJsonArray(value, method, path) {
  if (!Array.isArray(value)) {
    throw new Error(
      `${method} ${path} returned malformed response: expected a JSON array`,
    );
  }
  return value;
}

function assertEventPage(value, method, path) {
  if (
    value === null ||
    typeof value !== 'object' ||
    Array.isArray(value) ||
    !Array.isArray(value.items) ||
    (value.nextCursor !== null && typeof value.nextCursor !== 'string')
  ) {
    throw new Error(
      `${method} ${path} returned malformed response: expected an event page`,
    );
  }
  return value;
}

function assertDocument(value, method, path) {
  if (
    value === null ||
    typeof value !== 'object' ||
    Array.isArray(value) ||
    typeof value.id !== 'string' ||
    value.id.length === 0
  ) {
    throw new Error(
      `${method} ${path} returned malformed response: expected a document with an ID`,
    );
  }
  return value;
}

export async function runLiveTests({
  apiUrl,
  attempts = 12,
  delaySeconds = 5,
  fetchImpl = fetch,
  sleep = (milliseconds) =>
    new Promise((resolveSleep) => setTimeout(resolveSleep, milliseconds)),
  now = () => Date.now(),
  log = console.log,
  warn = console.warn,
} = {}) {
  const baseUrl = normalizeApiUrl(apiUrl);
  if (!Number.isSafeInteger(attempts) || attempts < 1) {
    throw new Error('LIVE_TEST_ATTEMPTS must be a positive safe integer');
  }
  if (!Number.isSafeInteger(delaySeconds) || delaySeconds < 0) {
    throw new Error(
      'LIVE_TEST_DELAY_SECONDS must be a non-negative safe integer',
    );
  }

  async function request(
    method,
    path,
    { body, expectedStatus, parseJson = true },
  ) {
    const headers =
      body === undefined ? {} : { 'content-type': 'application/json' };
    let response;
    try {
      response = await fetchImpl(new URL(path, `${baseUrl}/`), {
        method,
        headers,
        body: body === undefined ? undefined : JSON.stringify(body),
        signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS),
      });
    } catch (error) {
      throw new Error(`${method} ${path} request failed: ${error.message}`, {
        cause: error,
      });
    }

    const text = await response.text();
    if (response.status !== expectedStatus) {
      const bodySummary = text.trim().slice(0, 300);
      throw new HttpStatusError(
        method,
        path,
        response.status,
        expectedStatus,
        bodySummary,
      );
    }
    if (!parseJson) {
      return text;
    }

    try {
      return JSON.parse(text);
    } catch (error) {
      throw new MalformedResponseError(method, path, error.message);
    }
  }

  async function retryJson(method, path, expectedStatus) {
    let lastError;
    for (let attempt = 1; attempt <= attempts; attempt++) {
      try {
        return await request(method, path, { expectedStatus });
      } catch (error) {
        if (error instanceof MalformedResponseError) {
          throw error;
        }
        lastError = error;
        if (attempt < attempts) {
          await sleep(delaySeconds * 1000);
        }
      }
    }
    throw new Error(
      `${method} ${path} did not succeed after ${attempts} attempts: ${lastError.message}`,
      { cause: lastError },
    );
  }

  async function retryUntilEvent(path, message) {
    let lastError;
    for (let attempt = 1; attempt <= attempts; attempt++) {
      try {
        let cursor;
        const seenCursors = new Set();
        while (true) {
          const pagePath = cursor
            ? `${path}&cursor=${encodeURIComponent(cursor)}`
            : path;
          const page = assertEventPage(
            await request('GET', pagePath, { expectedStatus: 200 }),
            'GET',
            pagePath,
          );
          if (page.items.some((event) => event?.message === message)) {
            return page.items;
          }
          if (!page.nextCursor) {
            break;
          }
          if (seenCursors.has(page.nextCursor)) {
            throw new Error('response repeated an event cursor');
          }
          seenCursors.add(page.nextCursor);
          cursor = page.nextCursor;
        }
        lastError = new Error('response did not include the created event');
      } catch (error) {
        if (error instanceof MalformedResponseError) {
          throw error;
        }
        lastError = error;
      }
      if (attempt < attempts) {
        await sleep(delaySeconds * 1000);
      }
    }
    throw new Error(
      `GET ${path} did not return the created event after ${attempts} attempts: ${lastError.message}`,
      { cause: lastError },
    );
  }

  const eventTimestamp = now();
  const marker = `live-test-${eventTimestamp}-${randomUUID()}`;
  const eventsPath = `/events?after=${eventTimestamp}`;

  const readyPage = assertEventPage(
    await retryJson('GET', eventsPath, 200),
    'GET',
    eventsPath,
  );
  log(`GET /events is ready (${readyPage.items.length} event(s))`);

  const createdEvents = assertJsonArray(
    await request('POST', '/events', {
      body: [{ message: marker }],
      expectedStatus: 201,
    }),
    'POST',
    '/events',
  );
  if (!createdEvents.some((event) => event?.message === marker)) {
    throw new Error(
      'POST /events response did not contain the unique test event',
    );
  }

  await retryUntilEvent(eventsPath, marker);
  log('POST /events → GET /events returned the created event');

  const initialMarkdown = `# ${marker}\nDocument live-test content.`;
  const updatedMarkdown = `# ${marker}-updated\nUpdated live-test content.`;
  let documentId;
  let cleanupNeeded = false;

  try {
    const createdDocument = assertDocument(
      await request('POST', '/documents', {
        body: { markdown: initialMarkdown },
        expectedStatus: 201,
      }),
      'POST',
      '/documents',
    );
    documentId = createdDocument.id;
    cleanupNeeded = true;
    if (createdDocument.markdown !== initialMarkdown) {
      throw new Error(
        'POST /documents did not preserve the unique test content',
      );
    }

    const documents = assertJsonArray(
      await request('GET', '/documents', { expectedStatus: 200 }),
      'GET',
      '/documents',
    );
    const listedDocument = documents.find(
      (document) => document?.id === documentId,
    );
    if (!listedDocument || listedDocument.markdown !== initialMarkdown) {
      throw new Error(
        'GET /documents did not return the created document and content',
      );
    }

    const readDocument = assertDocument(
      await request('GET', `/documents/${encodeURIComponent(documentId)}`, {
        expectedStatus: 200,
      }),
      'GET',
      `/documents/${documentId}`,
    );
    if (
      readDocument.id !== documentId ||
      readDocument.markdown !== initialMarkdown
    ) {
      throw new Error(
        `GET /documents/${documentId} returned unexpected document content`,
      );
    }

    const updatedDocument = assertDocument(
      await request('PUT', `/documents/${encodeURIComponent(documentId)}`, {
        body: { markdown: updatedMarkdown },
        expectedStatus: 200,
      }),
      'PUT',
      `/documents/${documentId}`,
    );
    if (
      updatedDocument.id !== documentId ||
      updatedDocument.markdown !== updatedMarkdown
    ) {
      throw new Error(
        `PUT /documents/${documentId} did not return the updated content`,
      );
    }

    const readUpdatedDocument = assertDocument(
      await request('GET', `/documents/${encodeURIComponent(documentId)}`, {
        expectedStatus: 200,
      }),
      'GET',
      `/documents/${documentId}`,
    );
    if (readUpdatedDocument.markdown !== updatedMarkdown) {
      throw new Error(
        `GET /documents/${documentId} did not return the updated content`,
      );
    }

    await request('DELETE', `/documents/${encodeURIComponent(documentId)}`, {
      expectedStatus: 204,
      parseJson: false,
    });
    cleanupNeeded = false;

    await request('GET', `/documents/${encodeURIComponent(documentId)}`, {
      expectedStatus: 404,
      parseJson: false,
    });
    log(`Document ${documentId} was created, read, updated, and deleted`);
  } catch (error) {
    if (documentId && cleanupNeeded) {
      try {
        await request(
          'DELETE',
          `/documents/${encodeURIComponent(documentId)}`,
          {
            expectedStatus: 204,
            parseJson: false,
          },
        );
        log(`Cleaned up document ${documentId} after a failed assertion`);
      } catch (cleanupError) {
        warn(
          `Could not clean up document ${documentId}: ${cleanupError.message}`,
        );
      }
    }
    throw error;
  }

  return { eventMarker: marker, documentId };
}

async function main() {
  try {
    await runLiveTests(loadLiveTestConfig());
  } catch (error) {
    console.error(`Live API test failed: ${error.message}`);
    process.exitCode = 1;
  }
}

if (
  process.argv[1] &&
  import.meta.url === pathToFileURL(resolve(process.argv[1])).href
) {
  await main();
}
