import {
  Inject,
  Injectable,
  Module,
  OnApplicationShutdown,
} from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { drizzle } from 'drizzle-orm/node-postgres';
import type { NodePgDatabase } from 'drizzle-orm/node-postgres';
import { Pool } from 'pg';
import { createIamDatabasePool } from './database.connection';
import { schema } from './schema';

export const DATABASE_POOL = Symbol('DATABASE_POOL');
export const DRIZZLE_DATABASE = Symbol('DRIZZLE_DATABASE');
export type AppDatabase = NodePgDatabase<typeof schema>;

@Injectable()
class DatabasePoolShutdown implements OnApplicationShutdown {
  constructor(@Inject(DATABASE_POOL) private readonly pool: Pool) {}

  async onApplicationShutdown(): Promise<void> {
    await this.pool.end();
  }
}

@Module({
  providers: [
    {
      provide: DATABASE_POOL,
      inject: [ConfigService],
      useFactory: (configService: ConfigService) => {
        const port = Number(configService.getOrThrow<string>('DATABASE_PORT'));
        if (!Number.isInteger(port) || port < 1 || port > 65535) {
          throw new Error('DATABASE_PORT must be a valid TCP port');
        }

        return createIamDatabasePool({
          host: configService.getOrThrow<string>('DATABASE_HOST'),
          port,
          database: configService.getOrThrow<string>('DATABASE_NAME'),
          username: configService.getOrThrow<string>('DATABASE_USERNAME'),
          region: configService.getOrThrow<string>('AWS_REGION'),
        });
      },
    },
    {
      provide: DRIZZLE_DATABASE,
      inject: [DATABASE_POOL],
      useFactory: (pool: Pool) => drizzle(pool, { schema }),
    },
    DatabasePoolShutdown,
  ],
  exports: [DRIZZLE_DATABASE],
})
export class DatabaseModule {}
