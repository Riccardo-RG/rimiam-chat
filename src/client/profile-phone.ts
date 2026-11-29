// Calling codes from Google's libphonenumber v9.0.17. See docs/legal/PHONE_DATA.md.
import countries from "../shared/phone-countries.json";

export const phoneCountries = countries;
const byIso = new Map(countries.map((c) => [c.iso, c]));
const byDial = new Map<string, typeof countries>();
for (const c of countries)
  byDial.set(c.dial, [...(byDial.get(c.dial) ?? []), c]);

export type PhoneDraft = { country: string; number: string };
export const phoneEditCharacters = /^\+?[\d ()/.-]*$/;

function internationalDigits(value: string) {
  const compact = value.replace(/[ ()./-]/g, "");
  if (compact.startsWith("+")) return compact.slice(1);
  if (compact.startsWith("00")) return compact.slice(2);
  return null;
}

export function readPhone(value: string, country = "IT"): PhoneDraft {
  const international = internationalDigits(value);
  if (international === null || !/^[1-9]\d{5,14}$/.test(international))
    return { country, number: value };
  for (const length of [1, 2, 3]) {
    const matches = byDial.get(international.slice(0, length));
    if (!matches) continue;
    const selected =
      matches.find((c) => c.iso === country) ??
      matches.find((c) => c.iso === "IT") ??
      (matches.length === 1 ? matches[0] : undefined);
    if (selected)
      return { country: selected.iso, number: international.slice(length) };
    break;
  }
  return { country: "", number: "+" + international };
}

export function phoneToSave({
  country,
  number,
}: PhoneDraft): string | null | undefined {
  if (!number.trim()) return null;
  if (!phoneEditCharacters.test(number)) return undefined;
  const full =
    number.trimStart().startsWith("+") || !country
      ? internationalDigits(number)
      : null;
  const dial = byIso.get(country)?.dial;
  if (full !== null && dial && !full.startsWith(dial)) return undefined;
  const national = number.replace(/\D/g, "");
  const digits = full ?? (dial && national ? dial + national : "");
  if (!/^[1-9]\d{5,14}$/.test(digits)) return undefined;
  return "+" + digits;
}
