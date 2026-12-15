import { withoutAssistantAddress } from "../shared/miriam-address";

// Callers resolve the recipient first, including any human namesake in a group.
export function generatedDocumentPrompt(text: string, assistantName: string) {
  const draft = text.trim();
  const prompt = withoutAssistantAddress(draft, assistantName);
  const clean = prompt === draft ? draft : prompt.replace(/^;\s*/u, "");
  const english =
    /^(?:please\s+)?(?:create|generate|prepare|write|draft)\s+(?:me\s+)?(?:(?:a|the)\s+)?(?:document|markdown file|text file)\b/iu;
  return english.test(clean) ||
    /^(?:mi\s+)?(?:crea(?:mi)?|genera(?:mi)?|prepara(?:mi)?|scrivi(?:mi)?)\s+(?:(?:un|il|uno)\s+)?(?:documento|file markdown|file di testo)\b/iu.test(
      clean,
    )
    ? clean
    : null;
}
