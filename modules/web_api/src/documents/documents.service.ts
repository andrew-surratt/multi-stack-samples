import {
  BadRequestException,
  Inject,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { desc, eq } from 'drizzle-orm';
import { DRIZZLE_DATABASE } from '../database/database.module';
import type { AppDatabase } from '../database/database.module';
import { documents } from '../database/schema';
import { CreateDocumentDto } from './dto/documents.dto';
import { sanitizeMarkdown } from './utils/markdown-sanitizer';

@Injectable()
export class DocumentsService {
  constructor(
    @Inject(DRIZZLE_DATABASE) private readonly database: AppDatabase,
  ) {}

  async create(input: CreateDocumentDto) {
    const markdown = this.sanitize(input.markdown);
    const [document] = await this.database
      .insert(documents)
      .values({ markdown })
      .returning();
    return document;
  }

  async findAll() {
    return this.database
      .select()
      .from(documents)
      .orderBy(desc(documents.updatedAt));
  }

  async findOne(id: string) {
    const [document] = await this.database
      .select()
      .from(documents)
      .where(eq(documents.id, id))
      .limit(1);
    if (!document) {
      throw new NotFoundException(`Document ${id} was not found`);
    }
    return document;
  }

  async update(id: string, input: CreateDocumentDto) {
    const markdown = this.sanitize(input.markdown);
    const [document] = await this.database
      .update(documents)
      .set({ markdown, updatedAt: new Date() })
      .where(eq(documents.id, id))
      .returning();
    if (!document) {
      throw new NotFoundException(`Document ${id} was not found`);
    }
    return document;
  }

  async remove(id: string): Promise<void> {
    const [document] = await this.database
      .delete(documents)
      .where(eq(documents.id, id))
      .returning({ id: documents.id });
    if (!document) {
      throw new NotFoundException(`Document ${id} was not found`);
    }
  }

  private sanitize(markdown: string): string {
    const sanitized = sanitizeMarkdown(markdown);
    if (sanitized.trim().length === 0) {
      throw new BadRequestException(
        'Markdown content is empty after sanitization',
      );
    }
    return sanitized;
  }
}
