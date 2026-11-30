# Diario con la tastiera aperta in Safari

Safari di sistema su simulatore iPhone 13 Pro, iOS 18.2, in verticale a 390 × 844 punti. Il collaudo ha usato la Web app locale, PostgreSQL e un account sintetico. XCTest ha digitato le note e premuto i comandi sullo schermo con la tastiera italiana aperta.

| Diario personale prima | Diario personale dopo |
| --- | --- |
| ![La barra di Safari copre i comandi sotto il testo](personale-prima.webp) | ![Salva nota e Annulla visibili sopra il campo mentre la tastiera è aperta](personale-dopo.webp) |

Prima della correzione, il tap su «Salva nota» nel diario personale lasciava aperta la bozza. Ora «Salva nota» e «Annulla» occupano la riga sopra il campo durante la scrittura su touch. Entrambi i pulsanti misuravano almeno 44 punti in altezza nei due diari. [Schermata del diario dello spazio](spazio-dopo.webp)

| Azione verificata | Risultato |
| --- | --- |
| Scrivere «Campioni di smalto pronti.» nel diario dello spazio e premere «Salva nota» con la tastiera aperta | La bozza si chiude. Riaprendo lo spazio si ritrova una sola nota. |
| Aprire il diario personale e salvare «Telefonare al laboratorio.» | Il diario personale inizialmente è vuoto. Alla riapertura contiene solo la nota personale. |
| Scrivere «Bozza da scartare.» e premere «Annulla» | Il modulo si chiude. Dopo la riapertura la bozza è assente da entrambi i diari. |

La lettura finale delle due raccolte tramite API ha confermato una sola nota per ciascun ambito. In Chromium con touch emulato, a 320 px e testo al 200%, i pulsanti vanno a capo e lasciano spazio all’etichetta. Il tap su «Annulla» riporta il focus ad «Aggiungi nota». Il collaudo su un iPhone fisico resta aperto. [Regressioni Web del Diario](../../../../tests/e2e/diary.spec.ts)
