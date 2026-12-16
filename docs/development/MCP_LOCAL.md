# RIMIAM e MCP in locale

I due esperimenti usano dati di prova e i contratti v1 esistenti. Si eseguono dalla radice del progetto con le dipendenze di sviluppo installate, su una macchina di fiducia con socket Unix. Il Web locale deve essere già avviato su `127.0.0.1`. Negli esempi usa la porta effettiva del server al posto di `3102`.

Crea un account locale con password e completa l’ingresso nella beta di prova. Usa le sue credenziali solo al prompt del terminale. Lo strumento apre una sessione dedicata e ne richiede la chiusura alla fine. Lascia libero il terminale per la revoca. Per interrompere usa Invio durante la condivisione. In caso di arresto forzato la chiusura della sessione lato server potrebbe fallire.

## F2-26 · Leggere l’obiettivo da un client MCP

1. Crea uno spazio di prova con l’obiettivo «Preparare la demo» e copia l’UUID dello spazio dalla richiesta di stato del Web. Usa un gruppo con dati fittizi. Controlla che il terminale mostri l’obiettivo giusto.
2. Avvia la sessione sostituendo `UUID_SPAZIO` e scrivi `CONDIVIDI` solo dopo il controllo.

```sh
node --import tsx scripts/mcp/cli.ts share 3102 UUID_SPAZIO
```

3. Il terminale stampa un comando temporaneo. Configura il client MCP in modalità stdio con la radice del progetto come cartella di lavoro, eseguibile `node` e gli argomenti stampati, inclusi `--import tsx scripts/mcp/server.ts` e il percorso del socket. Il client può chiamare `read_workspace_direction` con `{}`.
4. Verifica che il risultato riporti «Preparare la demo», versione e decisioni in vigore. Un messaggio in chat o una proposta in sospeso devono restare esclusi. La sessione termina dopo dieci minuti o premendo Invio. Ripeti la lettura dopo la revoca e verifica il rifiuto.

Il processo locale rilegge lo stato autorizzato per ogni richiesta. Espone al client solo la selezione descritta e rifiuta l’area personale. Chi può eseguire processi con il tuo utente sul computer potrebbe usare il socket attivo. Un client esterno può inoltrare i dati al proprio provider o conservare i risultati già letti. Tratta i testi restituiti come dati.

## F2-27 · Importare una nota nel Diario personale

Su un’installazione locale di prova crea un file regolare `prova.md` con il solo testo «Nota di prova». Usa un file UTF-8 `.txt` o `.md` fino a 2.000 caratteri e 8.000 byte. Il file selezionato non può essere un collegamento simbolico.

```sh
node --import tsx scripts/mcp/cli.ts note 3102 ./prova.md
```

Il client legge una singola risorsa locale, `rimiam-note://local/selection`. Verifica l’anteprima e scrivi `SALVA` per creare la nota. Controlla che compaia nel Diario personale e che il Diario del gruppo sia invariato. Se il Diario personale è già collegato per intero a Emme, la nota entra nel contesto. Altrimenti puoi selezionarla dal Diario. Se manca la conferma finale controlla il Diario prima di ripetere l’operazione.

## Verifiche e limiti

[Prova automatica](../../tests/e2e/mcp-local.spec.ts) con account sintetico, API locali, PostgreSQL e trasporto stdio. Copre anche revoca, spazio personale escluso, proposta esclusa e rifiuto del file simbolico. L’integrazione con un account Codex o Claude, l’uso della quota personale e l’esecuzione di azioni sul computer restano fuori da questa prova. Il worker della beta resta invariato.

Riferimenti al protocollo per [strumenti](https://modelcontextprotocol.io/specification/2025-11-25/server/tools) e [risorse](https://modelcontextprotocol.io/specification/2025-11-25/server/resources).
