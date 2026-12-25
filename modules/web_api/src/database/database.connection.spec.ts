import { readFileSync } from 'node:fs';
import { databaseSslConfig } from './database.connection';

describe('databaseSslConfig', () => {
  const originalCaBundlePath = process.env.RDS_CA_BUNDLE_PATH;

  afterEach(() => {
    if (originalCaBundlePath === undefined) {
      delete process.env.RDS_CA_BUNDLE_PATH;
    } else {
      process.env.RDS_CA_BUNDLE_PATH = originalCaBundlePath;
    }
  });

  it('loads the configured CA bundle while requiring certificate verification', () => {
    process.env.RDS_CA_BUNDLE_PATH = __filename;

    const sslConfig = databaseSslConfig();

    expect(sslConfig.ca).toEqual(readFileSync(__filename));
    expect(sslConfig.rejectUnauthorized).toBe(true);
  });
});
