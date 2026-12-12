import { NestFactory } from '@nestjs/core';
import { AppModule } from './app.module';
import {ConsoleLogger} from "@nestjs/common";

async function bootstrap() {
  const portDefault = 3000;
  const port = (process.env.PORT ? parseInt(process.env.PORT, 10) : portDefault) || portDefault;

  console.log(`Starting application on port '${port}'`);

  const app = await NestFactory.create(AppModule, {
                                                    logger: new ConsoleLogger({
                                                      prefix: 'web-api-nest',
                                                      timestamp: true,
                                                      logLevels: ['log', 'fatal', 'error', 'warn', 'debug', 'verbose']
                                                    }),
                                                  });
  await app.listen(port);
}
bootstrap();
