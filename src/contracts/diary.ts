import { z } from "zod";

const id = z.uuid();
const version = z.number().int().nonnegative();
export const diaryEntrySchema = z.object({
  id,
  authorId: z.string(),
  authorName: z.string(),
  body: z.string(),
  createdAt: z.iso.datetime(),
});
export type DiaryEntry = z.infer<typeof diaryEntrySchema>;
const createNote = z
  .object({
    action: z.literal("create"),
    id,
    body: z.string().trim().min(1).max(2000),
  })
  .strict();
const setLink = z
  .object({
    action: z.literal("link"),
    linked: z.boolean(),
    expectedVersion: version,
  })
  .strict();
export type DiaryInput = z.infer<typeof createNote> | z.infer<typeof setLink>;
const expectedActorId = z.string().min(1);
export const diaryInputSchema = z.discriminatedUnion("action", [
  createNote.extend({ expectedActorId }),
  setLink.extend({ expectedActorId }),
]);
export const diaryReceiptSchema = z.object({
  id,
  linked: z.boolean(),
  version,
});
export const diaryPageSchema = z.object({
  entries: z.array(diaryEntrySchema),
  next: id.nullable(),
  canWrite: z.boolean(),
  linked: z.boolean(),
  version,
});
export type DiaryPage = z.infer<typeof diaryPageSchema>;
