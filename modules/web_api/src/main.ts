import { NestFactory } from '@nestjs/core';
import { ConsoleLogger } from '@nestjs/common';
import { AppModule } from './app.module';
import { setupOpenApi } from './openapi';

async function bootstrap() {
  const portDefault = 3000;
  const port =
    (process.env.PORT ? parseInt(process.env.PORT, 10) : portDefault) ||
    portDefault;

  console.log(`Starting application on port '${port}'`);

  const app = await NestFactory.create(AppModule, {
    logger: new ConsoleLogger({
      prefix: 'web-api-nest',
      timestamp: true,
      logLevels: ['log', 'fatal', 'error', 'warn', 'debug', 'verbose'],
    }),
  });
  app.enableShutdownHooks();
  setupOpenApi(app);
  await app.listen(port);
}
bootstrap();
