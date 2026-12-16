import { createInterface } from "node:readline/promises";
import { Writable } from "node:stream";
import { connectAccount } from "./local.ts";
import { grantContext } from "./grant.ts";
import { selectedNote } from "./note.ts";

async function start() {
  const [mode, port, target] = process.argv.slice(2);
  if (
    !process.stdin.isTTY ||
    !process.stdout.isTTY ||
    !target ||
    !["share", "note"].includes(mode)
  )
    throw new Error("Missing arguments");
  const stop = new AbortController();
  let masked = false;
  const terminal = createInterface({
    input: process.stdin,
    terminal: true,
    historySize: 0,
    output: new Writable({
      write(chunk, _encoding, done) {
        if (!masked) process.stdout.write(chunk);
        done();
      },
    }),
  });
  terminal.once("SIGINT", () => stop.abort());
  process.once("SIGTERM", () => stop.abort());
  const ask = (question: string) =>
    terminal.question(question, { signal: stop.signal });
  try {
    const text = mode === "note" ? await selectedNote(target) : undefined;
    if (text) {
      // Display even control characters as plain data in the confirmation prompt.
      console.log(
        "Anteprima del testo selezionato",
        JSON.stringify(text).replace(
          /[\u007f-\u009f\u202a-\u202e\u2066-\u2069]/gu,
          "�",
        ),
      );
      console.log(
        "Se hai già collegato tutto il Diario, anche questa nota sarà disponibile a Emme. Altrimenti potrai collegarla singolarmente dal Diario.",
      );
    } else {
      console.log(
        "Per 10 minuti il client locale potrà leggere obiettivo e decisioni in vigore di questo spazio. I dati letti possono raggiungere il provider del client.",
      );
    }
    const email = await ask("Email dell’account locale di prova → ");
    process.stdout.write("Password → ");
    masked = true;
    const password = await ask("");
    masked = false;
    console.log();
    const account = await connectAccount(Number(port), email.trim(), password);
    try {
      if (text) {
        if (
          (await ask(
            "Scrivi SALVA per aggiungere la nota al Diario personale → ",
          )) !== "SALVA"
        )
          return;
        const result = await account.savePrivateNote(text);
        console.log(
          result.linked
            ? "Salvata nel Diario collegato a Emme."
            : "Salvata nel Diario personale.",
        );
        return;
      }
      const current = await account.context(target);
      console.log(
        "Spazio",
        target,
        "· Obiettivo",
        JSON.stringify(current.goal?.content ?? "Assente"),
        "· Decisioni",
        current.decisions.length,
      );
      if (
        (await ask("Scrivi CONDIVIDI per attivare la lettura → ")) !==
        "CONDIVIDI"
      )
        return;
      const grant = await grantContext(() => account.context(target));
      const timer = setTimeout(() => stop.abort(), 600000);
      try {
        console.log("Comando MCP dalla radice di RIMIAM");
        console.log("node --import tsx scripts/mcp/server.ts " + grant.socket);
        await ask("Premi Invio per revocare subito.\n");
      } finally {
        clearTimeout(timer);
        await grant.close();
      }
    } finally {
      await account.close();
    }
  } finally {
    terminal.close();
  }
}

start().catch((e) => {
  if (e?.name === "AbortError") return;
  console.error(
    "Operazione interrotta. Verifica il file, la sessione e l’accesso locale. Se hai confermato una nota, controlla il Diario prima di riprovare.",
  );
  process.exitCode = 1;
});
