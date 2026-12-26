import {
  DynamoDBDocumentClient,
  PutCommand,
  QueryCommand,
} from '@aws-sdk/lib-dynamodb';
import { BadRequestException } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { version } from 'uuid';
import { EventsService, uuidV7LowerBound } from './events.service';

describe('EventsService', () => {
  let send: jest.Mock<Promise<unknown>, [PutCommand | QueryCommand]>;
  let eventsService: EventsService;

  beforeEach(() => {
    send = jest.fn<Promise<unknown>, [PutCommand | QueryCommand]>();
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
    const commands = send.mock.calls.map(([command]) => command);
    expect(commands).toEqual([expect.any(PutCommand), expect.any(PutCommand)]);
    const putCommands = commands.map((command) => command as PutCommand);
    expect(putCommands.map(({ input }) => input.Item)).toEqual(result);
    expect(putCommands[0].input.TableName).toBe('events');
  });

  it('queries at most ten events in chronological order and returns a cursor', async () => {
    const webApiEvents = [1001, 1003, 1005, 1007, 1009, 1011].map((time) => ({
      type: 'web_api',
      id: uuidV7LowerBound(time),
    }));
    const sqsEvents = [1002, 1004, 1006, 1008, 1010].map((time) => ({
      type: 'sqs_consumer',
      id: uuidV7LowerBound(time),
    }));
    send
      .mockResolvedValueOnce({ Items: webApiEvents })
      .mockResolvedValueOnce({ Items: sqsEvents })
      .mockResolvedValueOnce({ Items: [webApiEvents[5]] })
      .mockResolvedValueOnce({ Items: [] });

    const firstPage = await eventsService.listAfter(1000);

    expect(firstPage.items).toHaveLength(10);
    expect(firstPage.items.map((item) => item.id)).toEqual(
      [...webApiEvents, ...sqsEvents]
        .sort((left, right) => left.id.localeCompare(right.id))
        .slice(0, 10)
        .map((item) => item.id),
    );
    expect(firstPage.nextCursor).toEqual(expect.any(String));
    expect(send).toHaveBeenCalledTimes(2);

    for (const [index, type] of ['web_api', 'sqs_consumer'].entries()) {
      const query = send.mock.calls[index][0] as QueryCommand;
      expect(query).toBeInstanceOf(QueryCommand);
      expect(query.input.TableName).toBe('events');
      expect(query.input.KeyConditionExpression).toBe(
        '#type = :type AND #id >= :afterId',
      );
      expect(query.input.ExpressionAttributeValues).toEqual({
        ':type': type,
        ':afterId': uuidV7LowerBound(1001),
      });
      expect(query.input.Limit).toBe(10);
      expect(query.input.ScanIndexForward).toBe(true);
    }

    const secondPage = await eventsService.listAfter(
      1000,
      firstPage.nextCursor,
    );

    expect(secondPage.items).toEqual([webApiEvents[5]]);
    expect(secondPage.nextCursor).toBeNull();
    expect(send).toHaveBeenCalledTimes(4);
    const queryCommands = send.mock.calls.map(
      ([command]) => command as QueryCommand,
    );
    expect(queryCommands[2].input.ExclusiveStartKey).toEqual({
      type: 'web_api',
      id: webApiEvents[4].id,
    });
    expect(queryCommands[3].input.ExclusiveStartKey).toEqual({
      type: 'sqs_consumer',
      id: sqsEvents[4].id,
    });
  });

  it('returns no items when after is the largest UUIDv7 timestamp', async () => {
    await expect(eventsService.listAfter(0xffffffffffff)).resolves.toEqual({
      items: [],
      nextCursor: null,
    });
    expect(send).not.toHaveBeenCalled();
  });

  it('rejects a cursor created for a different timestamp', async () => {
    const cursor = Buffer.from(
      JSON.stringify({ after: 1001, lastKeys: {} }),
    ).toString('base64url');

    await expect(eventsService.listAfter(1000, cursor)).rejects.toThrow(
      BadRequestException,
    );
    expect(send).not.toHaveBeenCalled();
  });
});
