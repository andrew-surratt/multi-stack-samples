import {
  DynamoDBDocumentClient,
  PutCommand,
  ScanCommand,
} from '@aws-sdk/lib-dynamodb';
import { ConfigService } from '@nestjs/config';
import { version } from 'uuid';
import { EventsService } from './events.service';

describe('EventsService', () => {
  let send: jest.Mock;
  let eventsService: EventsService;

  beforeEach(() => {
    send = jest.fn();
    eventsService = new EventsService(
      { send } as unknown as DynamoDBDocumentClient,
      new ConfigService({ EVENTS_TABLE_NAME: 'events' }),
    );
  });

  it('writes each message as a web_api item with a UUIDv7 id', async () => {
    send.mockResolvedValue({});

    const result = await eventsService.create([
      { message: 'first' },
      { message: 'second' },
    ]);

    expect(result).toHaveLength(2);
    expect(result.map((item) => item.message)).toEqual(['first', 'second']);
    for (const item of result) {
      expect(item.type).toBe('web_api');
      expect(version(item.id)).toBe(7);
    }
    expect(send.mock.calls.map(([command]) => command)).toEqual([
      expect.any(PutCommand),
      expect.any(PutCommand),
    ]);
    expect(send.mock.calls.map(([command]) => command.input.Item)).toEqual(
      result,
    );
    expect(send.mock.calls[0][0].input.TableName).toBe('events');
  });

  it('scans every page for items strictly after the requested millisecond', async () => {
    send
      .mockResolvedValueOnce({
        Items: [
          { type: 'web_api', id: '00000000-03e9-7000-8000-000000000000' },
        ],
        LastEvaluatedKey: {
          type: 'sqs_consumer',
          id: '00000000-03e9-7000-8000-000000000001',
        },
      })
      .mockResolvedValueOnce({
        Items: [
          { type: 'sqs_consumer', id: '00000000-03ea-7000-8000-000000000000' },
        ],
      });

    const result = await eventsService.listAfter(1000);

    expect(result.map((item) => item.type)).toEqual([
      'web_api',
      'sqs_consumer',
    ]);
    expect(send).toHaveBeenCalledTimes(2);
    const firstScan = send.mock.calls[0][0] as ScanCommand;
    expect(firstScan.input.TableName).toBe('events');
    expect(firstScan.input.FilterExpression).toBe('#id >= :afterId');
    expect(firstScan.input.ExpressionAttributeValues?.[':afterId']).toBe(
      '00000000-03e9-7000-8000-000000000000',
    );
    const secondScan = send.mock.calls[1][0] as ScanCommand;
    expect(secondScan.input.ExclusiveStartKey).toEqual({
      type: 'sqs_consumer',
      id: '00000000-03e9-7000-8000-000000000001',
    });
  });

  it('returns no items when after is the largest UUIDv7 timestamp', async () => {
    await expect(eventsService.listAfter(0xffffffffffff)).resolves.toEqual([]);
    expect(send).not.toHaveBeenCalled();
  });
});
