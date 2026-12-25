import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient } from '@aws-sdk/lib-dynamodb';
import { Module } from '@nestjs/common';
import { EventsController } from './events.controller';
import { DYNAMODB_DOCUMENT_CLIENT, EventsService } from './events.service';

@Module({
  controllers: [EventsController],
  providers: [
    EventsService,
    {
      provide: DYNAMODB_DOCUMENT_CLIENT,
      useFactory: () => DynamoDBDocumentClient.from(new DynamoDBClient({})),
    },
  ],
  exports: [EventsService],
})
export class EventsModule {}
