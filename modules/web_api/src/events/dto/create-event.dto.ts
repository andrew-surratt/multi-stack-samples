import { ApiProperty } from '@nestjs/swagger';
import { IsString } from 'class-validator';

export class CreateEventDto {
  @ApiProperty({ example: 'A new event message' })
  @IsString()
  message!: string;
}
