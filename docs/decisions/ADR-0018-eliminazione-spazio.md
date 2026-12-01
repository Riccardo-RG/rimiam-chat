# ADR-0018 · Eliminazione esplicita di uno spazio di gruppo

**Approvata da Riccardo il 1 dicembre 2026.**

Il creatore di uno spazio di gruppo può eliminarlo per tutti mentre ne è ancora membro. Tutti i partecipanti, compreso il creatore, possono scegliere di uscire individualmente. Uscire lascia lo spazio a disposizione dei membri rimasti, anche quando chi esce è il creatore. La regola riguarda esclusivamente l’eliminazione esplicita di uno spazio di gruppo. I poteri di invito, rimozione e gestione degli accessi seguono gli accordi di ADR-0006–0008.

Prima di eliminare, entrambi i client mostrano il nome dello spazio e spiegano chi perderà accesso. Il server verifica sessione, idoneità, identità del creatore e partecipazione attiva. In una transazione registra l’atto, termina le partecipazioni e le deleghe e revoca gli inviti pendenti. Il gruppo scompare dagli elenchi e perde accesso anche dai vecchi link. Il creatore può verificare la ricevuta della propria operazione dopo la perdita di accesso.

La rimozione è logica. Messaggi originali, documenti, diario, provenienza e storici restano conservati nel database. L’archivio personale e le chat private tra contatti seguono il loro ciclo di vita. Questa versione non offre un comando di ripristino nell’interfaccia.
