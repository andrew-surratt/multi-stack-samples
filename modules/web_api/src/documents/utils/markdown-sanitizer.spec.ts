import { sanitizeMarkdown } from './markdown-sanitizer';

describe('sanitizeMarkdown', () => {
  it('preserves ordinary Markdown source', () => {
    const markdown = '# Heading\n\n**bold** and [safe](https://example.com)';

    expect(sanitizeMarkdown(markdown)).toBe(markdown);
  });

  it('preserves safe links with parentheses in their destination', () => {
    const markdown = '[safe](https://example.com/path_(guide))';

    expect(sanitizeMarkdown(markdown)).toBe(markdown);
  });

  it('removes raw HTML and executable content', () => {
    expect(
      sanitizeMarkdown(
        '<script>alert(1)</script><img src=x onerror=alert(1)>Hello',
      ),
    ).toBe('Hello');
  });

  it.each([
    '[unsafe](javascript:alert(1))',
    '[unsafe](java\tscript:alert(1))',
    '[unsafe](j&#x61;vascript:alert(1))',
  ])('removes unsafe Markdown links: %s', (markdown) => {
    expect(sanitizeMarkdown(markdown)).toBe('[unsafe]');
  });

  it('removes unsafe reference link definitions', () => {
    expect(
      sanitizeMarkdown('[unsafe][bad]\n\n[bad]: data:text/html,payload'),
    ).toBe('[unsafe][bad]\n\n');
  });
});
