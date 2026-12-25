import { BadRequestException, NotFoundException } from '@nestjs/common';
import { DocumentsService } from './documents.service';

describe('DocumentsService', () => {
  const document = {
    id: '550e8400-e29b-41d4-a716-446655440000',
    markdown: '# Stored document',
    createdAt: new Date('2026-01-01T00:00:00.000Z'),
    updatedAt: new Date('2026-01-01T00:00:00.000Z'),
  };
  let database: Record<string, jest.Mock>;
  let documentsService: DocumentsService;

  beforeEach(() => {
    database = {
      select: jest.fn().mockReturnThis(),
      from: jest.fn().mockReturnThis(),
      orderBy: jest.fn().mockResolvedValue([document]),
      where: jest.fn().mockReturnThis(),
      limit: jest.fn().mockResolvedValue([document]),
      insert: jest.fn().mockReturnThis(),
      values: jest.fn().mockReturnThis(),
      returning: jest.fn().mockResolvedValue([document]),
      update: jest.fn().mockReturnThis(),
      set: jest.fn().mockReturnThis(),
      delete: jest.fn().mockReturnThis(),
    };
    documentsService = new DocumentsService(database as never);
  });

  it('creates documents with sanitized Markdown', async () => {
    await expect(
      documentsService.create({
        markdown: '# Notes\n<script>alert(1)</script>',
      }),
    ).resolves.toEqual(document);

    expect(database.values).toHaveBeenCalledWith({ markdown: '# Notes\n' });
  });

  it('lists documents ordered by update time', async () => {
    await expect(documentsService.findAll()).resolves.toEqual([document]);
    expect(database.orderBy).toHaveBeenCalled();
  });

  it('returns a document by ID', async () => {
    await expect(documentsService.findOne(document.id)).resolves.toEqual(
      document,
    );
    expect(database.limit).toHaveBeenCalledWith(1);
  });

  it('throws NotFoundException when reading a missing document', async () => {
    database.limit.mockResolvedValue([]);

    await expect(documentsService.findOne(document.id)).rejects.toBeInstanceOf(
      NotFoundException,
    );
  });

  it('replaces document Markdown and update timestamp', async () => {
    await expect(
      documentsService.update(document.id, { markdown: 'Updated' }),
    ).resolves.toEqual(document);

    const [updatedValues] = database.set.mock.calls[0] as [
      { markdown: string; updatedAt: Date },
    ];
    expect(updatedValues.markdown).toBe('Updated');
    expect(updatedValues.updatedAt).toBeInstanceOf(Date);
  });

  it('deletes an existing document', async () => {
    await expect(documentsService.remove(document.id)).resolves.toBeUndefined();
    expect(database.delete).toHaveBeenCalled();
  });

  it('rejects Markdown that becomes empty after sanitization', async () => {
    await expect(
      documentsService.create({ markdown: '<script>alert(1)</script>' }),
    ).rejects.toBeInstanceOf(BadRequestException);
    expect(database.insert).not.toHaveBeenCalled();
  });
});
