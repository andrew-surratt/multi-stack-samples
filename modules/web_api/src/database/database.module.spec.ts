import { ConfigModule } from '@nestjs/config';
import { Test, TestingModule } from '@nestjs/testing';
import {
  DATABASE_POOL,
  DRIZZLE_DATABASE,
  DatabaseModule,
} from './database.module';
import { Pool } from 'pg';

describe('DatabaseModule', () => {
  let module: TestingModule;
  const environment = {
    AWS_REGION: process.env.AWS_REGION,
    DATABASE_HOST: process.env.DATABASE_HOST,
    DATABASE_PORT: process.env.DATABASE_PORT,
    DATABASE_NAME: process.env.DATABASE_NAME,
    DATABASE_USERNAME: process.env.DATABASE_USERNAME,
  };

  beforeAll(async () => {
    process.env.AWS_REGION = 'us-east-1';
    process.env.DATABASE_HOST = 'db.example.com';
    process.env.DATABASE_PORT = '5432';
    process.env.DATABASE_NAME = 'application';
    process.env.DATABASE_USERNAME = 'web_api';

    module = await Test.createTestingModule({
      imports: [ConfigModule.forRoot({ isGlobal: true }), DatabaseModule],
    }).compile();
  });

  afterAll(async () => {
    await module.close();
    Object.entries(environment).forEach(([name, value]) => {
      if (value === undefined) {
        delete process.env[name];
      } else {
        process.env[name] = value;
      }
    });
  });

  it('creates a Drizzle client and IAM-authenticated PostgreSQL pool', () => {
    expect(module.get(DRIZZLE_DATABASE)).toBeDefined();
    expect(module.get(DATABASE_POOL)).toBeInstanceOf(Pool);
  });
});
