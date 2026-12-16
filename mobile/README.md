# RIMIAM per iOS e Android

Questa app accede alla chat tramite l’API v1 di RIMIAM. Le regole della beta, l’identità del mittente e i permessi provengono dal server. Il collaudo usa account fittizi su un server locale. Il codice del client è in `lib/`. I runner iOS e Android vengono generati in una directory di build.

La schermata di accesso mostra l’indirizzo dell’installazione. «Cambia installazione» permette di scegliere il proprio server HTTPS. Ogni installazione conserva una sessione distinta. Chi distribuisce una build può proporre il proprio indirizzo con `--dart-define=RIMIAM_ORIGIN=https://rimiam.example.org`. Durante lo sviluppo sono disponibili anche gli indirizzi HTTP locali dei simulatori.

## Protezione e condivisione

Nel profilo puoi attivare «Blocco biometrico» per proteggere la sessione salvata su questo dispositivo. È disattivato all’inizio. Se annulli lo sblocco, la schermata resta protetta. Puoi riprovare oppure uscire e accedere di nuovo. Quando la protezione è attiva, l’app nasconde l’anteprima nel passaggio tra app.

Da un’altra app, scegli «Condividi» e poi RIMIAM. Su iPhone salva la selezione nell’estensione e apri RIMIAM entro dieci minuti. Scegli la conversazione e verifica la bozza prima di inviarla. Il testo importato resta testo, anche se comincia con un comando. Per la distribuzione su iPhone consulta la [guida TestFlight](TESTFLIGHT.md).

## Navigazione personale

In «I tuoi spazi» trovi gruppi e chat private in ordine di ultima attività. I filtri «Tutte», «Da leggere» e «Menzioni» restringono la stessa lista. Tocca il nome per riprendere la lettura. Al primo ingresso si apre l’ultimo scambio. La @ accanto a uno spazio apre la menzione non letta più vecchia. «Nuovo» permette di creare uno spazio o scrivere a un contatto.

Cerca per nome una persona o uno spazio nella lista. «Bozza» indica che hai qualcosa da finire sul dispositivo. Nella chat, la lente cerca un testo o un autore nei messaggi disponibili. Tocca un risultato per tornare all’originale. Tocca il titolo del gruppo per aprire «Persone e accesso».

In «Persone e accesso» trovi l’invito accanto all’elenco dei partecipanti. Le azioni per lasciare o eliminare lo spazio sono in fondo, secondo i tuoi permessi. Solo chi ha creato lo spazio può eliminarlo. La conferma è separata dall’apertura del comando.

Nel profilo apri «Aspetto» per scegliere lingua, tema e colore di accento. In «Configura Emme» verifica il nome della conversazione prima di cambiare modello o istruzioni. Da «Strumenti» apri «Contesto condiviso» per consultare lo spazio in privato oppure «Direzione» per ritrovare obiettivo e decisioni. «In programma» raggruppa scadenze e attività. In «Oggi» puoi creare un promemoria o un appuntamento anche con il testo di sistema ingrandito.

Dal menu di un messaggio di gruppo scegli «Salva nel Diario». Scrivi un appunto e verifica dove lo salvi. Il Diario personale è preselezionato. Chi può contribuire può scegliere il Diario dello spazio. Se il messaggio viene ritirato o perdi l’accesso al gruppo, il collegamento smette di funzionare. La nota rimane nel diario scelto. Occorre un server aggiornato alla migrazione 083.

Nella chat di uno spazio tocca «Invia» per pubblicare un messaggio. Per chiedere una risposta nella stessa chat, apri la freccia accanto a «Invia» e scegli «Coinvolgi Emme». La scelta conserva la bozza. Tocca il testo del pulsante per inviare oppure riapri la freccia e scegli «Invia» per tornare alla modalità normale. Il pulsante ＋ apre allegati, comandi e voce. A campo vuoto trovi il microfono anche nella barra.

Per rispondere, scorri un messaggio verso destra e rilascia quando si illumina la freccia. Puoi anche scegliere «Rispondi» dal menu del messaggio o usare la freccia nella chat privata. Ritrovi la citazione sopra la bozza e scegli tu quando inviarla. Tocca una citazione nella conversazione per tornare all’originale.

Su telefono la barra inferiore apre Spazi, Tu ed Emme, Diario e Oggi. «Menu» dà accesso anche a documenti personali, impostazioni dell’assistente e spazi recenti. Su tablet con almeno 840 pixel logici di larghezza la barra laterale è sempre visibile.

La puntina accanto al nome dello spazio lo porta in cima alla barra laterale. Tocca di nuovo la puntina per rimuoverlo dai fissati. La preferenza vale per il tuo account su questo dispositivo e lascia la Home in ordine di ultima attività.

Dal profilo, «Notifiche personali» gestisce gli avvisi dei promemoria su quel telefono. Per un gruppo apri «Strumenti» e poi «Notifiche». Nella ricerca privata, «Avvisi per questa conversazione» abilita il telefono per il thread aperto. Per ogni ricerca scegli «Avvisami quando è pronta». Toccando l’avviso si apre il risultato nella conversazione di origine. Quando cambia il token del telefono o inizi una nuova sessione, riattiva gli avvisi nelle conversazioni desiderate.

Si può passare dalla chat personale all’agenda direttamente. «Indietro» riporta alla Home. Se un editor richiede conferma prima di uscire, chiudilo o salva le modifiche prima di cambiare sezione.

Nella chat di gruppo, data e ora separano le giornate e gli scambi distanti almeno due ore. Sul telefono il nome introduce una serie di messaggi della stessa persona. Emme mantiene il proprio simbolo. Sul tablet compare anche la foto di chi scrive, oppure le sue iniziali. Quando uno stesso messaggio ha più suggerimenti, tocca «Passi proposti» per leggerli. Aprirli lascia a te la scelta di agire.

In «Tu ed Emme», «Consulta uno spazio» sceglie la conversazione da usare per le domande successive. Il suo nome rimane visibile fino a «Termina». Domanda e risposta restano personali. Una fonte si apre sotto la risposta. Se ce ne sono più di una, tocca il conteggio. Da una fonte collegata a un messaggio, «Vai al messaggio» apre quel punto nel gruppo. «Indietro» riporta alla risposta e alla bozza personale.

Durante una stessa consultazione, Emme può usare le due risposte precedenti per capire una domanda successiva. Se termini e scegli di nuovo lo spazio, parte una nuova consultazione. Le vecchie risposte restano consultabili finché conservi l’accesso originario. «Riprova consultazione» usa la stessa domanda e compare solo mentre è ancora selezionata la conversazione in cui l’hai posta.

In «Tu ed Emme», la graffetta salva il file nella conversazione personale aperta. Resta visibile solo a te anche mentre consulti uno spazio. Tocca il file per aprire l’anteprima. «Vai al messaggio» torna al punto in cui l’hai salvato. Per creare un documento dalla conversazione, tocca «Prepara documento». L’anteprima indica dove ritrovarlo e «Apri Documenti personali» apre il tuo archivio. Da lì puoi scegliere se condividerlo e in quale spazio.

Con la fixture locale sulla porta 3102, `flutter test test/personal_attachment_local_fixture.dart` salva il TXT «Riservato» in una nuova chat mentre il primo account consulta **Native shared verification**. Il test interrompe la risposta dopo il salvataggio, riapre il trasferimento e controlla i byte dell’originale, il mittente e l’assenza di un secondo invio. Il secondo account verifica che il file sia inaccessibile e assente nella raccolta del gruppo.

## Password al secondo accesso

Il login Flutter chiede al gestore password del dispositivo di salvare le credenziali dopo che il server ha accettato la password e la sessione è stata conservata. La richiesta riguarda l’origine configurata nella build con `--dart-define=RIMIAM_ORIGIN=...`. Un’altra installazione selezionata dal telefono mantiene il login manuale. Il dispositivo e il gestore scelto dall’utente decidono se mostrare il suggerimento.

Per una build iOS firmata, abilita **Associated Domains** per l’App ID usato per la distribuzione. Genera l’host con `--ios-password-domain=<dominio>` e compila con `--dart-define=RIMIAM_ORIGIN=https://<dominio>` sullo stesso dominio. Sul Web imposta `RIMIAM_IOS_CREDENTIAL_APP_ID` al valore pubblico di `application-identifier` della build firmata, compreso il prefisso. Verifica che `https://<dominio>/.well-known/apple-app-site-association` risponda direttamente con HTTP 200, JSON e quel solo identificativo in `webcredentials.apps`. Senza configurazione il Web risponde 404. [Associated Domains di Apple](https://developer.apple.com/documentation/xcode/supporting-associated-domains)

Per il collaudo su hardware usa un account sintetico verificato della stessa installazione e abilita il gestore password. Su Android seleziona il servizio di compilazione automatica. Accedi con la password corretta, accetta l’eventuale salvataggio, esci e tocca il campo email. Scegli l’account suggerito e accedi senza digitare. Esci, prova una volta una password errata e chiudi il modulo. Al rientro la password precedentemente salvata deve ancora funzionare. Su iOS il salvataggio può avvenire senza un avviso visivo. [Comportamento documentato da Flutter](https://api.flutter.dev/flutter/material/TextField/autofillHints.html)

## Identità e firma di distribuzione

L’host Android usa una firma di debug per il collaudo. Per firmare una build di distribuzione, impostare nel proprio ambiente protetto `RIMIAM_ANDROID_KEYSTORE` (percorso assoluto), `RIMIAM_ANDROID_STORE_PASSWORD`, `RIMIAM_ANDROID_KEY_ALIAS` e `RIMIAM_ANDROID_KEY_PASSWORD`. Se tutte e quattro sono assenti, Gradle configura la variante release senza firma. Per aggiornare un’installazione esistente servono l’identificativo e la firma compatibili, oltre a un numero di build superiore a quello installato. Per l’upgrade in locale sono documentati i [risultati su Android e iOS](../docs/development/NATIVE_UPGRADE.md).

## Riprodurre

Con Flutter 3.50.1, dalla directory `mobile/`:

```sh
flutter pub get
flutter test
```

Per il collaudo interattivo genera i runner in una directory temporanea. Lo script copia i sorgenti e gli asset, configura il portachiavi di iOS e disabilita il backup dei dati dell’app Android. Usa identificativi dedicati alla prova.

```sh
dart run tool/prepare_host.dart
```

Per generare un host con l’identità della propria installazione usa `dart run tool/prepare_host.dart --app-id=com.rimiam.chat --output=/percorso/nuovo/rimiam-app`. La directory deve essere nuova. Aprila, esegui `flutter pub get --enforce-lockfile` e poi `flutter run`. Per un aggiornamento distribuito occorrono anche la firma della precedente app e un numero di build superiore. Una build con identificativo di collaudo si installa separatamente.

Per compilare la release iOS serve Xcode 26.1 o successivo. LiveKit usa `device_info_plus`, che interroga una proprietà di Foundation introdotta nell’SDK 26.1 con controllo della versione a runtime. Per il solo simulatore con Xcode 26.0, esegui dalla directory dell’host `XCODE_XCCONFIG_FILE="$PWD/ios/Flutter/RimiamSimulatorSDK26.xcconfig" flutter run -d <id>`. La configurazione integra la dichiarazione nel solo target del plugin con l’SDK simulatore 26.0. [Documentazione Apple](https://developer.apple.com/documentation/foundation/processinfo/isiosapponvision)

Avvia l’API locale con il database di prova e due utenti verificati ammessi allo stesso spazio. Il server usato nel collaudo ascoltava sulla porta 4633. La [fixture nativa del repository](../tests/run-native-server.ts) usa la porta 3102. Apri la directory indicata dallo script, esegui `flutter pub get`, scegli il simulatore con `flutter devices` e avvia `flutter run -d <id> --dart-define=RIMIAM_TEST_PORT=3102` per questa fixture.

Con la fixture locale su 3102, usa `native-ios@example.test` come mittente e `native-android@example.test` come destinatario. La [fixture](../tests/run-native-server.ts) crea gli account di prova e li ammette entrambi in **Native shared verification**. Apri quello spazio su entrambi i client, scrivi **Verifica tastiera 01** dal primo, lascia aperta la tastiera di sistema e premi **Invia** una volta. Il campo si svuota e la frase appare una sola volta sul secondo client. Se ripeti sullo stesso database, cambia il suffisso in **02** per distinguere i due invii.

Per provare **Elimina per tutti** con gli stessi account, invia `Nota di prova 01` nello spazio e cita quel messaggio nella risposta del destinatario. Dal menu del messaggio originale scegli **Elimina per tutti**. La conferma indica **Native shared verification**. Con **Annulla** entrambi continuano a leggere la nota. Dopo la conferma entrambi vedono **Messaggio eliminato** al posto della nota e nella citazione, e la risposta resta leggibile. Ripeti nella chat privata tra i due account per verificare il nome dell’altra persona nella conferma. La [prova automatica per simulatore ed emulatore](test/message_deletion_device_fixture.dart) crea messaggi di prova distinti a ogni esecuzione.

Per provare il telefono del profilo usa un account sintetico sulla stessa fixture. Da **Il mio profilo** lascia **Italia (+39)**, inserisci `06 0000 0000` e incolla `123abc456`. Il numero già scritto resta visibile, appare un errore e il salvataggio è bloccato. Incolla `+33 1 00 00 00 00`, salva e riapri il profilo. Devi ritrovare **Francia (+33)** e `100000000`. Svuota il campo e salva per rimuovere il recapito. [Test del profilo](test/workspace_people_test.dart)

Per verificare gli inviti crea un nuovo record dal primo account. In **Nuovo spazio** usa il nome **Collaudo invito 01**, l’introduzione **Prima nota del gruppo** e scegli **Native android tester** dalla rubrica. Conferma la visibilità della cronologia e premi **Crea spazio e invita**. Il creatore entra nella nuova chat. Il secondo account vede l’invito nella Home, accetta la visibilità della cronologia, entra nello stesso spazio e vi trova l’introduzione. In un database riutilizzato usa un suffisso nuovo. Il test `flutter test test/workspace_creation_local_fixture.dart` esercita lo stesso contratto su questa fixture anche con un TXT e una risposta persa.

Per provare la chat senza AI, avvia la fixture su 3102 con `RIMIAM_NATIVE_TEST_AGENT=true`. Con `native-ios@example.test` crea lo spazio **Prova senza AI**, lascia la connessione predefinita e invita `native-android@example.test`. Dopo l’accettazione dell’invito, invia **Messaggio umano nel gruppo**. Il partecipante vede il messaggio e dal menu di invio, con **AI da collegare**, può consultare le impostazioni. Come creatore, scrivi **Domanda ancora da inviare**, apri il menu di invio e tocca **AI da collegare**, scegli **Agente di prova**, salva e conferma. Tornando in chat ritrovi il testo e nel menu **Coinvolgi Emme**. Il partecipante riceve la domanda solo dopo l’invio esplicito. L’agente di prova serve a collaudare la scelta e la conferma della connessione. [Test su simulatore](test/group_assistant_device_fixture.dart)

Nello stesso spazio, digita **Ciao @Emme, controlla il documento** e scegli **Invia** dal menu. Cambia spazio e torna alla bozza. Il testo e la scelta devono restare invariati. Invia una volta e verifica dal secondo account che arrivi un solo messaggio con il saluto e la menzione intatti. La scelta esplicita usa `message.sendGroup` anche al tentativo successivo, senza richiedere una risposta all’assistente. Serve un server con il nuovo comando. Per provare il riferimento, carica **Piano.pdf** in Condivisi e usa **Chiedi a Emme su questo file**. Riapri il menu di invio e verifica che il file resti collegato. Rimuovi il riferimento con la **×** per poter scegliere **Invia**.

Per verificare il recupero scrivi una bozza, manda l’app in background, termina il processo e riapri lo stesso spazio. Il server verifica la sessione al riavvio. La bozza riappare per il suo autore e l’altro membro riceve il messaggio dopo la pressione di «Invia». Se l’esito di un invio è incerto, «Verifica e riprova» cerca la ricevuta e riusa lo stesso identificativo. Il [rapporto di verifica](../docs/development/MULTICLIENT.md#flutter-chat-feasibility-on-26-november-2026) distingue le prove su nuove installazioni dalla migrazione dei dati di React Native.

Per verificare le menzioni usa lo stesso spazio della fixture. Come mittente digita `@Native`, scegli **Native android tester**, aggiungi **Controlla la bozza 01** e invia. Con l’altro account tocca la @ accanto allo spazio e verifica che il messaggio abbia quel testo. Il test `flutter test test/group_addressing_local_fixture.dart` esegue anche la perdita della conferma dopo l’invio e verifica una sola registrazione sul server.

Nel campo vuoto dello spazio, digita `/file`, poi scegli **Apri il raccoglitore**. Ripeti con `/documenti`. Entrambi aprono **Condivisi**. Nel menu di una foto apri l’anteprima, poi **Chiedi a Emme su questo file**. In chat deve comparire il nome del file nel campo principale. La domanda parte quando premi **Coinvolgi Emme** nella barra. Per aggiornare il catalogo Flutter dopo una modifica di quello Web, dalla radice esegui `node --import tsx mobile/tool/sync_composer_actions.ts`. Con `--check` lo stesso script verifica che i due cataloghi corrispondano.
