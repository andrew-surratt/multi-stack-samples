import { Transform } from 'class-transformer';
import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';
import { IsInt, IsOptional, IsString, Max, Min } from 'class-validator';

export class ListEventsQueryDto {
  @ApiProperty({
    description:
      'Return events with an ID timestamp after this epoch in milliseconds.',
    example: 1700000000000,
    maximum: 0xffffffffffff,
    minimum: 0,
    type: Number,
  })
  @Transform(({ value }) =>
    typeof value === 'string' && /^\d+$/.test(value)
      ? Number(value)
      : Number.NaN,
  )
  @IsInt()
  @Min(0)
  @Max(0xffffffffffff)
  after!: number;

  @ApiPropertyOptional({
    description: 'Opaque continuation cursor returned by the previous page.',
  })
  @IsOptional()
  @IsString()
  cursor?: string;
}
