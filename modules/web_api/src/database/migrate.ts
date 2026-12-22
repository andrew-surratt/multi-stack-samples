import { resolve } from 'node:path';
import { drizzle } from 'drizzle-orm/node-postgres';
import { migrate } from 'drizzle-orm/node-postgres/migrator';
import {
  createIamDatabasePool,
  databaseConnectionConfigFromEnvironment,
} from './database.connection';
import { schema } from './schema';

async function migrateDatabase(): Promise<void> {
  const pool = createIamDatabasePool(databaseConnectionConfigFromEnvironment());

  try {
    await migrate(drizzle(pool, { schema }), {
      migrationsFolder: resolve(process.cwd(), 'drizzle'),
      migrationsSchema: 'public',
    });
    console.log('Drizzle migrations applied successfully');
  } finally {
    await pool.end();
  }
}

void migrateDatabase().catch((error: unknown) => {
  console.error('Drizzle database migration failed', error);
  process.exitCode = 1;
});
