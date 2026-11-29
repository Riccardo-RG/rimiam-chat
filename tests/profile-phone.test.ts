import { expect, it } from "vitest";
import {
  readPhone,
  phoneEditCharacters,
  phoneToSave,
} from "../src/client/profile-phone";
import { changeOwnProfileSchema } from "../src/contracts/participant-profile";

it("defaults to Italy, preserves a geographic zero and leaves the phone optional", () => {
  expect(readPhone("")).toEqual({ country: "IT", number: "" });
  expect(phoneToSave(readPhone(""))).toBeNull();
  expect(phoneToSave(readPhone("06 0000 0001"))).toBe("+390600000001");
});

it.each([
  ["+39 06 0000 0001", "FR", "IT", "+390600000001"],
  ["0039 06 0000 0001", "FR", "IT", "+390600000001"],
  ["+39 06 6980 0000", "VA", "VA", "+390669800000"],
  ["+41 22 000 0000", "IT", "CH", "+41220000000"],
  ["+1 212 555 0123", "US", "US", "+12125550123"],
  ["+1 212 555 0123", "IT", "", "+12125550123"],
  ["+800 12345678", "IT", "", "+80012345678"],
])(
  "reopens and composes %s from %s without duplicating a calling code",
  (raw, selected, iso, canonical) => {
    const draft = readPhone(raw, selected);
    expect(draft.country).toBe(iso);
    const phone = phoneToSave(draft);
    expect(phone).toBe(canonical);
    expect(
      changeOwnProfileSchema.safeParse({
        expectedActorId: "example",
        expectedVersion: 0,
        phone,
      }).success,
    ).toBe(true);
  },
);

it("rejects a mixed paste as a whole and does not save incomplete numbers", () => {
  for (const text of ["a", "123abc456", "39+123"]) {
    expect(phoneEditCharacters.test(text)).toBe(false);
    expect(phoneToSave({ country: "IT", number: text })).toBeUndefined();
  }
  expect(
    phoneToSave({ country: "FR", number: "+80012345678" }),
  ).toBeUndefined();
  for (const number of ["12", "0".repeat(15), "+000000"]) {
    expect(phoneToSave({ country: "IT", number })).toBeUndefined();
  }
});
