import { readFileSync } from 'node:fs';
import { Signer } from '@aws-sdk/rds-signer';
import { Pool } from 'pg';

export interface DatabaseConnectionConfig {
  host: string;
  port: number;
  database: string;
  username: string;
  region: string;
}

export function databaseSslConfig() {
  const caBundlePath = process.env.RDS_CA_BUNDLE_PATH;

  return {
    ...(caBundlePath ? { ca: readFileSync(caBundlePath) } : {}),
    rejectUnauthorized: true,
  };
}

export function createIamDatabasePool(config: DatabaseConnectionConfig): Pool {
  const signer = new Signer({
    region: config.region,
    hostname: config.host,
    port: config.port,
    username: config.username,
  });

  return new Pool({
    host: config.host,
    port: config.port,
    database: config.database,
    user: config.username,
    password: () => signer.getAuthToken(),
    ssl: databaseSslConfig(),
    max: 4,
  });
}

export function databaseConnectionConfigFromEnvironment(
  environment: NodeJS.ProcessEnv = process.env,
): DatabaseConnectionConfig {
  const required = (name: string): string => {
    const value = environment[name];
    if (!value) {
      throw new Error(
        `Missing required database environment variable: ${name}`,
      );
    }
    return value;
  };

  const port = Number(required('DATABASE_PORT'));
  if (!Number.isInteger(port) || port < 1 || port > 65535) {
    throw new Error('DATABASE_PORT must be a valid TCP port');
  }

  return {
    host: required('DATABASE_HOST'),
    port,
    database: required('DATABASE_NAME'),
    username: required('DATABASE_USERNAME'),
    region: required('AWS_REGION'),
  };
}
