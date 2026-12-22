import { Module, ValidationPipe } from '@nestjs/common';
import { APP_PIPE } from '@nestjs/core';
import { AppController } from './app.controller';
import { AppService } from './app.service';
import { ConfigModule } from '@nestjs/config';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient } from '@aws-sdk/lib-dynamodb';
import { EventsController } from './events.controller';
import { DYNAMODB_DOCUMENT_CLIENT, EventsService } from './events.service';
import { DatabaseModule } from './database/database.module';
import { DocumentsController } from './documents.controller';
import { DocumentsService } from './documents.service';

@Module({
  imports: [ConfigModule.forRoot({ isGlobal: true }), DatabaseModule],
  controllers: [AppController, EventsController, DocumentsController],
  providers: [
    AppService,
    EventsService,
    DocumentsService,
    {
      provide: DYNAMODB_DOCUMENT_CLIENT,
      useFactory: () => DynamoDBDocumentClient.from(new DynamoDBClient({})),
    },
    {
      provide: APP_PIPE,
      useFactory: () =>
        new ValidationPipe({ transform: true, whitelist: true }),
    },
  ],
})
export class AppModule {}
