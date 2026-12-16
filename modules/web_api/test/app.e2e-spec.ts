import { Test, TestingModule } from '@nestjs/testing';
import { INestApplication } from '@nestjs/common';
import request from 'supertest';
import { App } from 'supertest/types';
import { AppModule } from './../src/app.module';
import { EventsService } from './../src/events.service';
import { setupOpenApi } from './../src/openapi';

describe('AppController (e2e)', () => {
  let app: INestApplication<App>;
  let eventsService: { create: jest.Mock; listAfter: jest.Mock };

  beforeEach(async () => {
    eventsService = {
      create: jest
        .fn()
        .mockResolvedValue([
          { type: 'web_api', id: 'created-id', message: 'hello' },
        ]),
      listAfter: jest
        .fn()
        .mockResolvedValue([
          { type: 'web_api', id: 'found-id', message: 'hello' },
        ]),
    };
    const moduleFixture: TestingModule = await Test.createTestingModule({
      imports: [AppModule],
    })
      .overrideProvider(EventsService)
      .useValue(eventsService)
      .compile();

    app = moduleFixture.createNestApplication();
    setupOpenApi(app);
    await app.init();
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

  it('GET /events?after=... returns matching events', () => {
    return request(app.getHttpServer())
      .get('/events?after=1700000000000')
      .expect(200)
      .expect([{ type: 'web_api', id: 'found-id', message: 'hello' }])
      .then(() => {
        expect(eventsService.listAfter).toHaveBeenCalledWith(1700000000000);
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

  it('serves OpenAPI documentation for the events endpoints', () => {
    return request(app.getHttpServer())
      .get('/api-json')
      .expect(200)
      .expect((response) => {
        expect(response.body.info.title).toBe('Events API');
        expect(response.body.paths['/events'].post).toBeDefined();
        expect(response.body.paths['/events'].get.parameters).toEqual(
          expect.arrayContaining([
            expect.objectContaining({
              name: 'after',
              in: 'query',
              required: true,
            }),
          ]),
        );
      });
  });
});
