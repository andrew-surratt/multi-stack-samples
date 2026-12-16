import { Module, ValidationPipe } from '@nestjs/common';
import { APP_PIPE } from '@nestjs/core';
import { AppController } from './app.controller';
import { AppService } from './app.service';
import { ConfigModule } from '@nestjs/config';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient } from '@aws-sdk/lib-dynamodb';
import { EventsController } from './events.controller';
import { DYNAMODB_DOCUMENT_CLIENT, EventsService } from './events.service';

@Module({
  imports: [ConfigModule.forRoot()],
  controllers: [AppController, EventsController],
  providers: [
    AppService,
    EventsService,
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
