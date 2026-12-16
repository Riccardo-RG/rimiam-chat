# RIMIAM su TestFlight

## Controllo locale senza firma

Il comando crea i due target iOS di RIMIAM e verifica i file generati. Richiede Flutter 3.50.1 e macOS con Xcode. L’attuale dipendenza `device_info_plus` richiede un SDK iPhoneOS almeno 26.1. La configurazione aggiuntiva per il simulatore 26.0 è riservata al simulatore.

Da `mobile/`, usa l’identificativo della tua installazione al posto di `org.example.rimiam`. Lo script lavora in una directory nuova. I comandi non firmano o pubblicano l’app.

```sh
flutter pub get --enforce-lockfile
APP_ID=org.example.rimiam
HOST="$(mktemp -d)/rimiam"
dart run tool/prepare_host.dart --app-id="$APP_ID" --output="$HOST"
dart run tool/check_testflight.dart "$HOST" "$APP_ID"
```

Il controllo verifica l’SDK attivo, gli identificativi Release, la corrispondenza delle versioni Flutter tra app ed estensione, il gruppo di app, le motivazioni dei permessi e l’ambiente APNs quando è configurato. La prova locale su Xcode 26.0.1 segnala correttamente il blocco dell’SDK iPhoneOS 26.0.

## Distribuzione da autorizzare separatamente

1. Nel team Apple Developer registra gli identificativi del target `Runner` (`$APP_ID`) e del target `RimiamShare` (`$APP_ID.share`). Associa entrambi allo stesso [App Group Apple](https://developer.apple.com/help/account/identifiers/register-an-app-group/) denominato `group.$APP_ID.share`. Configura App Store Connect per l’app principale.
2. Se la beta offre notifiche abilita la relativa capability Apple e imposta `RIMIAM_IOS_APNS_ENVIRONMENT=production` prima di rigenerare l’host. Per le password associate al sito segui la [configurazione del dominio](README.md#password-al-secondo-accesso). Verifica a parte la configurazione dei servizi esterni.
3. Controlla in Xcode entrambi i target, il team e i profili di distribuzione. Dalla directory generata esegui `flutter pub get --enforce-lockfile`. Usa un numero di build nuovo, l’URL HTTPS dell’installazione tramite `--dart-define=RIMIAM_ORIGIN=…` e la [procedura Flutter per archivio e distribuzione](https://docs.flutter.dev/deployment/ios). Verifica dati per la revisione, privacy ed eventuali dichiarazioni sulla crittografia prima dell’upload.
4. Dopo l’elaborazione, assegna la build al gruppo di test in [TestFlight](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/). La verifica dei file locali non convalida la firma, l’accesso ad App Store Connect o la consegna.

## Collaudo sul telefono

Usa un account sintetico verificato con uno spazio di prova sulla stessa installazione della build. Dopo il primo accesso la biometria è disattivata. In **Il mio profilo** attiva **Blocco biometrico** e conferma con il sistema. Il dispositivo verifica le credenziali biometriche registrate. La preferenza resta con la sessione salvata sul singolo dispositivo. La biometria protegge la riapertura dell’interfaccia, mentre il server continua a verificare la sessione.

- Apri **Strumenti dello spazio**, passa a un’altra app e torna. Il selettore delle app deve nascondere la conversazione. Annulla la verifica. La chat resta protetta. Tocca **Sblocca** e completa la verifica. Ritrovi il menu.
- Termina e riapri RIMIAM. Dopo la verifica della sessione con il server, la Home resta protetta fino allo sblocco. Senza biometria disponibile scegli **Esci e accedi di nuovo**. Serve rete per completare la revoca. Dalla schermata di accesso puoi recuperare la password. Un nuovo accesso richiede di riattivare l’opzione.
- Condividi un testo di prova da un’altra app, poi sblocca RIMIAM. Verifica che il solo sblocco non pubblichi il contenuto. Ripeti dopo l’uscita e controlla che la bozza precedente non passi all’altro account.

## Controllo di compatibilità Android

Con lo stesso host generato, dopo `flutter pub get --enforce-lockfile` nella directory dell’host, esegui da `mobile/` con il JDK per Android configurato.

```sh
"$HOST/android/gradlew" -p "$HOST/android" --init-script "$PWD/tool/verify_builtin_kotlin.gradle" help
```

Per `app` e `flutter_webrtc` sono attesi `builtIn=true externalPlugin=false legacyAlias=false compileTask=true`. Flutter 3.50.1 può comunque segnalare l’applicazione del plugin Kotlin esterno perché cerca la dichiarazione nello script Gradle di WebRTC 1.6.3, compreso il ramo che si esegue soltanto quando il Kotlin integrato è disattivato. Ripeti il controllo alla prossima modifica di Flutter, LiveKit o WebRTC. [Migrazione a Kotlin integrato](https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin).
