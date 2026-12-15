import { expect, it } from "vitest";
import { generatedDocumentPrompt } from "../src/client/document-request";

it("recognizes explicit English and Italian document requests after recipient resolution", () => {
  for (const [prefix, request] of [
    ["Hello @Luce, ", "please prepare a document about costs"],
    ["Luce: ", "Write me a markdown file"],
    ["@Miriam ", "create a text file"],
    ["Ciao @Emme, ", "preparami un documento di prova"],
    ["", "genera un file di testo"],
  ]) {
    expect(generatedDocumentPrompt(prefix + request, "Luce")).toBe(request);
  }
  for (const phrase of [
    "Anna, crea un documento",
    "Should I write a document?",
    "Explain the document",
    "write a documentary",
    "Emme leggi il documento",
  ]) {
    expect(generatedDocumentPrompt(phrase, "Luce")).toBeNull();
  }
});
