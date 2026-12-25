import { decode } from 'html-entities';
import { FilterXSS } from 'xss';

const safeProtocols = new Set(['http', 'https', 'mailto', 'ftp']);
const inlineLinkPattern = /(!?\[[^\]\n]*\])\(\s*(<[^>\n]*>|[^)]*)\)+/gi;
const referenceLinkPattern = /^ {0,3}\[[^\]\n]+\]:\s*(<[^>\n]*>|[^\n]+)$/gm;
const htmlSanitizer = new FilterXSS({
  whiteList: {},
  stripIgnoreTag: true,
  stripIgnoreTagBody: ['script', 'style', 'textarea', 'option'],
});

function hasUnsafeProtocol(destination: string): boolean {
  let decoded = destination.replace(/^<|>$/g, '');
  for (let attempt = 0; attempt < 3; attempt += 1) {
    const next = decode(decoded);
    if (next === decoded) {
      break;
    }
    decoded = next;
  }

  const normalized = [...decoded]
    .filter((character) => character.charCodeAt(0) > 0x20)
    .join('');
  const protocol = /^([a-z][a-z\d+.-]*):/i.exec(normalized)?.[1];
  return protocol ? !safeProtocols.has(protocol.toLowerCase()) : false;
}

export function sanitizeMarkdown(markdown: string): string {
  const withoutHtml = htmlSanitizer.process(markdown.replace(/\r\n?/g, '\n'));

  return withoutHtml
    .replace(inlineLinkPattern, (link, label: string, destination: string) =>
      hasUnsafeProtocol(destination) ? label : link,
    )
    .replace(referenceLinkPattern, (definition, destination: string) =>
      hasUnsafeProtocol(destination) ? '' : definition,
    );
}
