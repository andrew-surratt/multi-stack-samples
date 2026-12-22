import { ApiProperty } from '@nestjs/swagger';
import { IsString, MaxLength, MinLength } from 'class-validator';

export class CreateDocumentDto {
  @ApiProperty({
    description: 'Markdown source. Raw HTML is removed before it is stored.',
    example: '# Project notes\n\nA **markdown** document.',
    maxLength: 100000,
  })
  @IsString()
  @MinLength(1)
  @MaxLength(100000)
  markdown!: string;
}

export class DocumentResponseDto {
  @ApiProperty({ format: 'uuid' })
  id!: string;

  @ApiProperty({ description: 'Sanitized Markdown source.' })
  markdown!: string;

  @ApiProperty({ type: String, format: 'date-time' })
  createdAt!: Date;

  @ApiProperty({ type: String, format: 'date-time' })
  updatedAt!: Date;
}
