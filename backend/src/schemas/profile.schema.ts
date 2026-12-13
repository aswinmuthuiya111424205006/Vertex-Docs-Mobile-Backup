import { z } from "zod";

const phoneSchema = z
  .union([
    z
      .string()
      .trim()
      .regex(/^\+?[0-9\-\s()]{7,20}$/, "Phone number must be 7-20 digits or formatting characters"),
    z.literal(""),
    z.null(),
  ])
  .optional();

export const updateProfileSchema = z.object({
  fullName: z.string().trim().max(100).optional(),
  phoneNumber: phoneSchema,
  avatarUrl: z.string().optional().nullable(),
  preferences: z.record(z.string(), z.any()).optional().nullable(),
});

export type UpdateProfileInput = z.infer<typeof updateProfileSchema>;
