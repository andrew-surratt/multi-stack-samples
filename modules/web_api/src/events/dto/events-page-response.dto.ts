import { ApiProperty } from '@nestjs/swagger';
import { EventResponseDto } from './event-response.dto';

export class EventsPageResponseDto {
  @ApiProperty({ type: [EventResponseDto] })
  items!: EventResponseDto[];

  @ApiProperty({
    description:
      'Opaque cursor for the next page, or null when there are no more events.',
    nullable: true,
  })
  nextCursor!: string | null;
}
