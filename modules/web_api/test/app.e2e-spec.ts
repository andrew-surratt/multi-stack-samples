import { Test, TestingModule } from '@nestjs/testing';
import { INestApplication } from '@nestjs/common';
import request from 'supertest';
import { App } from 'supertest/types';
import { AppModule } from './../src/app.module';
import { EventsService } from './../src/events/events.service';
import {
  DATABASE_POOL,
  DRIZZLE_DATABASE,
} from './../src/database/database.module';
import { DocumentsService } from './../src/documents/documents.service';
import { setupOpenApi } from './../src/openapi';

interface OpenApiResponseBody {
  info: { title: string };
  paths: {
    '/events': { post: unknown; get: { parameters: unknown[] } };
    '/documents': { post: unknown };
    '/documents/{id}': { delete: unknown };
  };
}

describe('AppController (e2e)', () => {
  let app: INestApplication<App>;
  let eventsService: { create: jest.Mock; listAfter: jest.Mock };
  let documentsService: {
    create: jest.Mock;
    findAll: jest.Mock;
    findOne: jest.Mock;
    update: jest.Mock;
    remove: jest.Mock;
  };
  const document = {
    id: '550e8400-e29b-41d4-a716-446655440000',
    markdown: '# Stored document',
    createdAt: '2026-01-01T00:00:00.000Z',
    updatedAt: '2026-01-01T00:00:00.000Z',
  };

  beforeEach(async () => {
    eventsService = {
      create: jest
        .fn()
        .mockResolvedValue([
          { type: 'web_api', id: 'created-id', message: 'hello' },
        ]),
      listAfter: jest.fn().mockResolvedValue({
        items: [{ type: 'web_api', id: 'found-id', message: 'hello' }],
        nextCursor: null,
      }),
    };
    documentsService = {
      create: jest.fn().mockResolvedValue(document),
      findAll: jest.fn().mockResolvedValue([document]),
      findOne: jest.fn().mockResolvedValue(document),
      update: jest.fn().mockResolvedValue(document),
      remove: jest.fn().mockResolvedValue(undefined),
    };
    const moduleFixture: TestingModule = await Test.createTestingModule({
      imports: [AppModule],
    })
      .overrideProvider(EventsService)
      .useValue(eventsService)
      .overrideProvider(DocumentsService)
      .useValue(documentsService)
      .overrideProvider(DATABASE_POOL)
      .useValue({ end: jest.fn() })
      .overrideProvider(DRIZZLE_DATABASE)
      .useValue({})
      .compile();

    app = moduleFixture.createNestApplication();
    setupOpenApi(app);
    await app.init();
  });

  afterEach(async () => {
    await app.close();
  });

  it('/ (GET)', () => {
    return request(app.getHttpServer())
      .get('/')
      .expect(200)
      .expect('Hello World!');
  });

  it('POST /events validates and creates an array of message events', () => {
    return request(app.getHttpServer())
      .post('/events')
      .send([{ message: 'hello' }])
      .expect(201)
      .expect([{ type: 'web_api', id: 'created-id', message: 'hello' }])
      .then(() => {
        expect(eventsService.create).toHaveBeenCalledWith([
          { message: 'hello' },
        ]);
      });
  });

  it('POST /events rejects malformed request bodies', () => {
    return request(app.getHttpServer())
      .post('/events')
      .send([{ message: 42 }])
      .expect(400);
  });

  it('POST /events validates DTOs and removes unknown properties', () => {
    return request(app.getHttpServer())
      .post('/events')
      .send([{ message: 'hello', unexpected: 'discarded' }])
      .expect(201)
      .then(() => {
        expect(eventsService.create).toHaveBeenCalledWith([
          { message: 'hello' },
        ]);
      });
  });

  it('GET /events?after=... returns a page of matching events', () => {
    return request(app.getHttpServer())
      .get('/events?after=1700000000000')
      .expect(200)
      .expect({
        items: [{ type: 'web_api', id: 'found-id', message: 'hello' }],
        nextCursor: null,
      })
      .then(() => {
        expect(eventsService.listAfter).toHaveBeenCalledWith(
          1700000000000,
          undefined,
        );
      });
  });

  it('GET /events passes the continuation cursor to the service', () => {
    return request(app.getHttpServer())
      .get('/events?after=1700000000000&cursor=next-page')
      .expect(200)
      .then(() => {
        expect(eventsService.listAfter).toHaveBeenCalledWith(
          1700000000000,
          'next-page',
        );
      });
  });

  it('GET /events requires a valid epoch millisecond timestamp', () => {
    return request(app.getHttpServer()).get('/events').expect(400);
  });

  it.each(['-1', '1.5', 'not-a-timestamp', '281474976710656'])(
    'GET /events rejects invalid after value %s',
    (after) =>
      request(app.getHttpServer()).get(`/events?after=${after}`).expect(400),
  );

  it('POST /documents creates a Markdown document', () => {
    return request(app.getHttpServer())
      .post('/documents')
      .send({ markdown: '# New document' })
      .expect(201)
      .expect(document)
      .then(() => {
        expect(documentsService.create).toHaveBeenCalledWith({
          markdown: '# New document',
        });
      });
  });

  it('POST /documents rejects invalid content and strips unknown properties', async () => {
    await request(app.getHttpServer())
      .post('/documents')
      .send({ markdown: 42 })
      .expect(400);

    await request(app.getHttpServer())
      .post('/documents')
      .send({ markdown: 'hello', unexpected: true })
      .expect(201);

    expect(documentsService.create).toHaveBeenLastCalledWith({
      markdown: 'hello',
    });
  });

  it('GET /documents lists documents', () => {
    return request(app.getHttpServer())
      .get('/documents')
      .expect(200)
      .expect([document]);
  });

  it('GET /documents/:id returns a document', () => {
    return request(app.getHttpServer())
      .get(`/documents/${document.id}`)
      .expect(200)
      .expect(document);
  });

  it('GET /documents/:id rejects invalid UUIDs', () => {
    return request(app.getHttpServer())
      .get('/documents/not-a-uuid')
      .expect(400);
  });

  it('PUT /documents/:id replaces Markdown content', () => {
    return request(app.getHttpServer())
      .put(`/documents/${document.id}`)
      .send({ markdown: 'Updated' })
      .expect(200)
      .expect(document)
      .then(() => {
        expect(documentsService.update).toHaveBeenCalledWith(document.id, {
          markdown: 'Updated',
        });
      });
  });

  it('DELETE /documents/:id deletes a document', () => {
    return request(app.getHttpServer())
      .delete(`/documents/${document.id}`)
      .expect(204)
      .then(() => {
        expect(documentsService.remove).toHaveBeenCalledWith(document.id);
      });
  });

  it('serves OpenAPI documentation for the events endpoints', () => {
    return request(app.getHttpServer())
      .get('/api-json')
      .expect(200)
      .expect((response) => {
        const body = response.body as OpenApiResponseBody;
        expect(body.info.title).toBe('Events and Documents API');
        expect(body.paths['/events'].post).toBeDefined();
        expect(body.paths['/documents'].post).toBeDefined();
        expect(body.paths['/documents/{id}'].delete).toBeDefined();
        expect(body.paths['/events'].get.parameters).toEqual(
          expect.arrayContaining([
            expect.objectContaining({
              name: 'after',
              in: 'query',
              required: true,
            }),
            expect.objectContaining({
              name: 'cursor',
              in: 'query',
              required: false,
            }),
          ]),
        );
      });
  });
});
