import { Inject, Injectable } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import {
  DynamoDBDocumentClient,
  PutCommand,
  ScanCommand,
  ScanCommandInput,
} from '@aws-sdk/lib-dynamodb';
import { v7 as uuidv7 } from 'uuid';

export const DYNAMODB_DOCUMENT_CLIENT = 'DYNAMODB_DOCUMENT_CLIENT';

export interface NewEvent {
  message: string;
}

export interface EventItem {
  type: string;
  id: string;
  message?: string;
}

export function uuidV7LowerBound(timestampMillis: number): string {
  const timestamp = timestampMillis.toString(16).padStart(12, '0');
  return `${timestamp.slice(0, 8)}-${timestamp.slice(8)}-7000-8000-000000000000`;
}

@Injectable()
export class EventsService {
  constructor(
    @Inject(DYNAMODB_DOCUMENT_CLIENT)
    private readonly dynamoDb: DynamoDBDocumentClient,
    private readonly configService: ConfigService,
  ) {}

  async create(events: NewEvent[]): Promise<EventItem[]> {
    const tableName =
      this.configService.getOrThrow<string>('EVENTS_TABLE_NAME');
    const items = events.map((event) => ({
      type: 'web_api',
      id: uuidv7(),
      message: event.message,
    }));

    await Promise.all(
      items.map((item) =>
        this.dynamoDb.send(
          new PutCommand({
            TableName: tableName,
            Item: item,
          }),
        ),
      ),
    );

    return items;
  }

  async listAfter(afterEpochMillis: number): Promise<EventItem[]> {
    if (afterEpochMillis === 0xffffffffffff) {
      return [];
    }

    const tableName =
      this.configService.getOrThrow<string>('EVENTS_TABLE_NAME');
    const items: EventItem[] = [];
    const scanInput: Omit<ScanCommandInput, 'ExclusiveStartKey'> = {
      TableName: tableName,
      FilterExpression: '#id >= :afterId',
      ExpressionAttributeNames: { '#id': 'id' },
      ExpressionAttributeValues: {
        ':afterId': uuidV7LowerBound(afterEpochMillis + 1),
      },
    };
    let exclusiveStartKey: ScanCommandInput['ExclusiveStartKey'];

    do {
      const page = await this.dynamoDb.send(
        new ScanCommand({
          ...scanInput,
          ...(exclusiveStartKey
            ? { ExclusiveStartKey: exclusiveStartKey }
            : {}),
        }),
      );
      items.push(...((page.Items ?? []) as EventItem[]));
      exclusiveStartKey = page.LastEvaluatedKey;
    } while (exclusiveStartKey);

    return items.sort((left, right) =>
      left.id < right.id ? -1 : left.id > right.id ? 1 : 0,
    );
  }
}
