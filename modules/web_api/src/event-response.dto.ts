import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';

export class EventResponseDto {
  @ApiProperty({ example: 'web_api' })
  type!: string;

  @ApiProperty({
    description: 'UUIDv7 event identifier.',
    example: '018bcfe5-6800-7000-8000-000000000000',
  })
  id!: string;

  @ApiPropertyOptional({ example: 'A new event message' })
  message?: string;
}
