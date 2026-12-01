import { z } from "zod";

export const accountGuideSchema = z.object({
  actorId: z.string().min(1),
  dismissed: z.boolean(),
});
export const dismissAccountGuideSchema = z
  .object({ expectedActorId: z.string().min(1) })
  .strict();
