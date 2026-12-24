import {
  Body,
  Controller,
  Get,
  ParseArrayPipe,
  Post,
  Query,
} from '@nestjs/common';
import {
  ApiBadRequestResponse,
  ApiBody,
  ApiCreatedResponse,
  ApiOkResponse,
  ApiOperation,
  ApiQuery,
  ApiTags,
} from '@nestjs/swagger';
import { CreateEventDto } from './dto/create-event.dto';
import { EventsPageResponseDto } from './dto/events-page-response.dto';
import { EventResponseDto } from './dto/event-response.dto';
import { ListEventsQueryDto } from './dto/list-events-query.dto';
import { EventsService } from './events.service';

@ApiTags('events')
@Controller('events')
export class EventsController {
  constructor(private readonly eventsService: EventsService) {}

  @Post()
  @ApiOperation({ summary: 'Create events.' })
  @ApiBody({ type: CreateEventDto, isArray: true })
  @ApiCreatedResponse({ type: EventResponseDto, isArray: true })
  @ApiBadRequestResponse({ description: 'The request body is invalid.' })
  createEvents(
    @Body(new ParseArrayPipe({ items: CreateEventDto, whitelist: true }))
    events: CreateEventDto[],
  ) {
    return this.eventsService.create(events);
  }

  @Get()
  @ApiOperation({
    summary: 'List up to ten events after an epoch-millisecond timestamp.',
  })
  @ApiQuery({
    name: 'after',
    description: 'Epoch timestamp in milliseconds.',
    example: 1700000000000,
    required: true,
    type: Number,
  })
  @ApiQuery({
    name: 'cursor',
    description: 'Opaque continuation cursor returned by the previous page.',
    required: false,
    type: String,
  })
  @ApiOkResponse({ type: EventsPageResponseDto })
  @ApiBadRequestResponse({
    description: 'The after or cursor query parameter is invalid.',
  })
  listEvents(@Query() query: ListEventsQueryDto) {
    return this.eventsService.listAfter(query.after, query.cursor);
  }
}
