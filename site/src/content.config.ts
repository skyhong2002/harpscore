import { defineCollection } from 'astro:content';
import { glob } from 'astro/loaders';
import { z } from 'astro/zod';

const handbookSchema = z.object({
  title: z.string(),
  order: z.number().default(99),
  summary: z.string().optional(),
});

const docs = defineCollection({
  loader: glob({ pattern: '**/*.md', base: '../docs' }),
  schema: handbookSchema,
});

const docsEn = defineCollection({
  loader: glob({ pattern: '**/*.md', base: './src/content/docs-en' }),
  schema: handbookSchema,
});

// Each piece folder carries its own README next to piece.json.
const pieces = defineCollection({
  loader: glob({
    pattern: '*/README.md',
    base: '../pieces',
    generateId: ({ entry }) => entry.split('/')[0],
  }),
});

export const collections = { docs, docsEn, pieces };
