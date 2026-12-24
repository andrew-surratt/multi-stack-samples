## Web API

NestJS REST API for sanitized Markdown documents and application events. Documents are stored in PostgreSQL; events are stored in DynamoDB.

### Configuration

Set `DATABASE_HOST`, `DATABASE_PORT`, `DATABASE_NAME`, `DATABASE_USERNAME`, `EVENTS_TABLE_NAME`, and `AWS_REGION`. Provide AWS credentials through the AWS SDK's default credential chain. The database connection uses IAM authentication.

### Run locally

From this directory, install dependencies and start the API:

```bash
npm install
npm run start:dev
```

The API listens on port `3000` by default; set `PORT` to change it. Interactive API documentation is available at `/api`.

### Endpoints

- `POST /documents` and `GET /documents` — create and list sanitized Markdown documents.
- `GET`, `PUT`, and `DELETE /documents/:id` — retrieve, update, and delete a document.
- `POST /events` — create events; `GET /events?after=<epoch-milliseconds>&cursor=<cursor>` — list events with cursor pagination.

### Tests

Run these commands from this directory after installing dependencies with `npm install`:

- `npm test` — runs the Jest unit specs under `src/`. They use mocks and do not call PostgreSQL or AWS; the database module spec constructs a pool but does not open a database connection. Environment values changed by that spec are restored afterward.
- `npm run test:e2e` — starts the Nest application in-process and sends HTTP requests to it with Supertest. Its database and feature-service providers are replaced with mocks, so it needs no reachable database or AWS services and does not persist data.
- `LIVE_TEST_API_URL=https://api.example.com npm run test:live` — sends requests to a running API using Node.js `fetch`. The API must be reachable and connected to its configured PostgreSQL and DynamoDB resources. The test creates a uniquely marked event that remains in DynamoDB; it also creates, updates, and deletes a document, attempting cleanup if an assertion fails. Avoid production unless retaining a test event is acceptable. `LIVE_TEST_ATTEMPTS` and `LIVE_TEST_DELAY_SECONDS` optionally control retries (defaults: `12` and `5`).
- `npm run test:live:unit` — tests the live-test client against a local mock HTTP server using Node's built-in test runner; it does not contact the API or persist service data.

`npm run test:watch` and `npm run test:debug` are watch/debug variants of the unit suite. `npm run test:cov` runs the unit suite and writes coverage output under `coverage/`.

To run the production build check, use `npm run build`.
