import {
  Body,
  Controller,
  Delete,
  Get,
  HttpCode,
  HttpStatus,
  Param,
  ParseUUIDPipe,
  Post,
  Put,
} from '@nestjs/common';
import {
  ApiBadRequestResponse,
  ApiCreatedResponse,
  ApiNoContentResponse,
  ApiNotFoundResponse,
  ApiOkResponse,
  ApiOperation,
  ApiTags,
} from '@nestjs/swagger';
import { CreateDocumentDto, DocumentResponseDto } from './dto/documents.dto';
import { DocumentsService } from './documents.service';

@ApiTags('documents')
@Controller('documents')
export class DocumentsController {
  constructor(private readonly documentsService: DocumentsService) {}

  @Post()
  @ApiOperation({ summary: 'Create a sanitized Markdown document.' })
  @ApiCreatedResponse({ type: DocumentResponseDto })
  @ApiBadRequestResponse({ description: 'The document body is invalid.' })
  create(@Body() input: CreateDocumentDto) {
    return this.documentsService.create(input);
  }

  @Get()
  @ApiOperation({ summary: 'List documents.' })
  @ApiOkResponse({ type: DocumentResponseDto, isArray: true })
  findAll() {
    return this.documentsService.findAll();
  }

  @Get(':id')
  @ApiOperation({ summary: 'Get a document by ID.' })
  @ApiOkResponse({ type: DocumentResponseDto })
  @ApiBadRequestResponse({ description: 'The document ID is not a UUID.' })
  @ApiNotFoundResponse({ description: 'The document does not exist.' })
  findOne(@Param('id', new ParseUUIDPipe()) id: string) {
    return this.documentsService.findOne(id);
  }

  @Put(':id')
  @ApiOperation({ summary: 'Replace a document’s Markdown content.' })
  @ApiOkResponse({ type: DocumentResponseDto })
  @ApiBadRequestResponse({ description: 'The request body or ID is invalid.' })
  @ApiNotFoundResponse({ description: 'The document does not exist.' })
  update(
    @Param('id', new ParseUUIDPipe()) id: string,
    @Body() input: CreateDocumentDto,
  ) {
    return this.documentsService.update(id, input);
  }

  @Delete(':id')
  @HttpCode(HttpStatus.NO_CONTENT)
  @ApiOperation({ summary: 'Delete a document.' })
  @ApiNoContentResponse({ description: 'The document was deleted.' })
  @ApiBadRequestResponse({ description: 'The document ID is not a UUID.' })
  @ApiNotFoundResponse({ description: 'The document does not exist.' })
  remove(@Param('id', new ParseUUIDPipe()) id: string) {
    return this.documentsService.remove(id);
  }
}
