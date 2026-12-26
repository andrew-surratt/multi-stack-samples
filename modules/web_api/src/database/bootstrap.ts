import { Pool } from 'pg';
import {
  databaseConnectionConfigFromEnvironment,
  databaseSslConfig,
} from './database.connection';

function quoteIdentifier(identifier: string): string {
  return `"${identifier.replace(/"/g, '""')}"`;
}

async function bootstrapDatabase(): Promise<void> {
  const config = databaseConnectionConfigFromEnvironment();
  const adminUser = process.env.PGUSER;
  const adminPassword = process.env.PGPASSWORD;
  if (!adminUser || !adminPassword) {
    throw new Error(
      'The database bootstrap task requires the RDS master secret',
    );
  }

  const pool = new Pool({
    host: config.host,
    port: config.port,
    database: config.database,
    user: adminUser,
    password: adminPassword,
    ssl: databaseSslConfig(),
    max: 1,
  });

  const role = quoteIdentifier(config.username);
  const database = quoteIdentifier(config.database);

  try {
    const existingRole = await pool.query(
      'SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = $1',
      [config.username],
    );
    if (existingRole.rowCount === 0) {
      await pool.query(`CREATE ROLE ${role} WITH LOGIN`);
    }

    await pool.query(`ALTER ROLE ${role} WITH LOGIN`);
    await pool.query(`GRANT rds_iam TO ${role}`);
    await pool.query(`GRANT CONNECT ON DATABASE ${database} TO ${role}`);
    await pool.query(`GRANT CREATE ON DATABASE ${database} TO ${role}`);
    await pool.query(`GRANT USAGE, CREATE ON SCHEMA public TO ${role}`);
    console.log(`Configured IAM database role ${config.username}`);
  } finally {
    await pool.end();
  }
}

void bootstrapDatabase().catch((error: unknown) => {
  console.error('Database IAM role bootstrap failed', error);
  process.exitCode = 1;
});
