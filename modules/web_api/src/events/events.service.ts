import { BadRequestException, Inject, Injectable } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import {
  DynamoDBDocumentClient,
  PutCommand,
  QueryCommand,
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

export interface EventPage {
  items: EventItem[];
  nextCursor: string | null;
}

const EVENT_TYPES = ['web_api', 'sqs_consumer'] as const;
const PAGE_SIZE = 10;

type EventType = (typeof EVENT_TYPES)[number];

interface EventKey {
  type: EventType;
  id: string;
}

interface EventsCursor {
  after: number;
  lastKeys: Partial<Record<EventType, EventKey>>;
}

export function uuidV7LowerBound(timestampMillis: number): string {
  const timestamp = timestampMillis.toString(16).padStart(12, '0');
  return `${timestamp.slice(0, 8)}-${timestamp.slice(8)}-7000-8000-000000000000`;
}

function encodeCursor(cursor: EventsCursor): string {
  return Buffer.from(JSON.stringify(cursor)).toString('base64url');
}

function decodeCursor(cursor: string, after: number): EventsCursor {
  let decoded: unknown;
  try {
    if (!/^[A-Za-z0-9_-]+$/.test(cursor)) {
      throw new Error('Invalid base64url cursor.');
    }
    const json = Buffer.from(cursor, 'base64url').toString('utf8');
    if (Buffer.from(json).toString('base64url') !== cursor) {
      throw new Error('Invalid base64url cursor.');
    }
    decoded = JSON.parse(json);
  } catch {
    throw new BadRequestException('The cursor query parameter is invalid.');
  }

  if (
    typeof decoded !== 'object' ||
    decoded === null ||
    Array.isArray(decoded) ||
    !('after' in decoded) ||
    decoded.after !== after ||
    !('lastKeys' in decoded) ||
    typeof decoded.lastKeys !== 'object' ||
    decoded.lastKeys === null ||
    Array.isArray(decoded.lastKeys)
  ) {
    throw new BadRequestException('The cursor query parameter is invalid.');
  }

  const lastKeys = decoded.lastKeys as Record<string, unknown>;
  for (const [type, key] of Object.entries(lastKeys)) {
    if (
      !EVENT_TYPES.includes(type as EventType) ||
      typeof key !== 'object' ||
      key === null ||
      Array.isArray(key) ||
      !('type' in key) ||
      key.type !== type ||
      !('id' in key) ||
      typeof key.id !== 'string' ||
      key.id.length === 0
    ) {
      throw new BadRequestException('The cursor query parameter is invalid.');
    }
  }

  return decoded as EventsCursor;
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

  async listAfter(
    afterEpochMillis: number,
    cursor?: string,
  ): Promise<EventPage> {
    const decodedCursor =
      cursor !== undefined
        ? decodeCursor(cursor, afterEpochMillis)
        : { after: afterEpochMillis, lastKeys: {} };

    if (afterEpochMillis === 0xffffffffffff) {
      return { items: [], nextCursor: null };
    }

    const tableName =
      this.configService.getOrThrow<string>('EVENTS_TABLE_NAME');
    const pages = await Promise.all(
      EVENT_TYPES.map((type) =>
        this.dynamoDb.send(
          new QueryCommand({
            TableName: tableName,
            KeyConditionExpression: '#type = :type AND #id >= :afterId',
            ExpressionAttributeNames: { '#type': 'type', '#id': 'id' },
            ExpressionAttributeValues: {
              ':type': type,
              ':afterId': uuidV7LowerBound(afterEpochMillis + 1),
            },
            Limit: PAGE_SIZE,
            ScanIndexForward: true,
            ...(decodedCursor.lastKeys[type]
              ? { ExclusiveStartKey: decodedCursor.lastKeys[type] }
              : {}),
          }),
        ),
      ),
    );
    const matchingItems = pages
      .flatMap((page) => (page.Items ?? []) as EventItem[])
      .sort((left, right) =>
        left.id === right.id
          ? left.type.localeCompare(right.type)
          : left.id < right.id
            ? -1
            : 1,
      );
    const items = matchingItems.slice(0, PAGE_SIZE);
    const hasMore =
      matchingItems.length > PAGE_SIZE ||
      pages.some((page) => page.LastEvaluatedKey !== undefined);

    if (!hasMore) {
      return { items, nextCursor: null };
    }

    const lastKeys = { ...decodedCursor.lastKeys };
    for (const item of items) {
      const type = item.type as EventType;
      lastKeys[type] = { type, id: item.id };
    }

    return {
      items,
      nextCursor: encodeCursor({ after: afterEpochMillis, lastKeys }),
    };
  }
}
