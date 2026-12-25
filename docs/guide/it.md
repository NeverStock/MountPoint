# MountPoint 1.3.0 — Guida utente

[Deutsch](de.md) / [English](../guide.md) / [Español](es.md) / [Français](fr.md) / **Italiano** / [Polski](pl.md) / [Português](pt.md) / [Türkçe](tr.md) / [Русский](ru.md) / [Українська](uk.md) / [Հայերեն](hy.md) / [हिन्दी](hi.md) / [简体中文](zh-Hans.md) / [繁體中文](zh-Hant.md) / [日本語](ja.md) / [한국어](ko.md)

MountPoint apre un volume alla volta. Inizia con un disco affidabile e fai una copia di sicurezza dei file importanti.

## Installazione

Servono un Mac con chip Apple e macOS 26 o successivo, [Homebrew](https://brew.sh/) e gli strumenti da riga di comando Apple. Lascia liberi alcuni GB ed esegui questi comandi in Terminale.

```sh
brew tap NeverStock/mountpoint
brew install NeverStock/mountpoint/mountpoint
brew test NeverStock/mountpoint/mountpoint
mountpoint-setup install
```

Completa l’installazione con l’account che userà MountPoint. Esegui `mountpoint-setup path` e salva entrambi i pacchetti fuori da Homebrew. Per la rimozione serve il pacchetto della stessa compilazione.

> Homebrew crea i pacchetti sul Mac. I pacchetti sono privi di firma Developer ID e di autenticazione notarile Apple.

## Primo avvio

1. Apri MountPoint da Applicazioni. Per ripetere la configurazione, fai clic sull’icona nella barra dei menu e scegli **Configura MountPoint**.
2. Attiva fuse-t in Elementi login ed estensioni → Estensioni del file system e ripeti la verifica.
3. Se si apre FUSE-T, attendi che si avvii. Se richiesto, seleziona solo la cartella `s` in `6DY7Z4SVDZ.org.fuset.fskit-srv`. Se manca, mantieni nome e posizione proposti e fai clic su **Crea**.
4. Scegli **Chiedi ogni volta** per confermare ogni sessione o **Attiva servizio** per evitare di inserire ogni volta la password. Per usare il servizio, consenti a MountPoint di funzionare in background in **Elementi login** e fai clic su **Verifica di nuovo**.

> macOS può trattare il volume NTFS locale come volume di rete. L’autorizzazione vale anche per gli altri volumi di rete.

## Lavorare nel Finder

Collega il disco e seleziona il volume. Per NTFS, chiudi i file del disco, fai clic su **Abilita scrittura** e conferma. Prima di salvare attendi che compaia **Lettura e scrittura**. Fai clic su **Mostra nel Finder** o premi ⇧⌘C nel Finder.

Se vedi già **Lettura e scrittura**, apri il volume in Posizioni nel Finder. Copia i file o salvali da un’altra app. Di norma macOS apre NTFS in sola lettura.

**ext2 / ext3 / ext4 / Btrfs / XFS / ZFS**

Inizia con **Sola lettura**. La scrittura è sperimentale. Usa una sola partizione dati. Btrfs richiede un solo dispositivo e ZFS un pool integro, non cifrato, con un solo file system. LUKS, LVM e gli array non sono supportati.

## Connessione automatica

Al primo avvio la modalità è manuale. Per la connessione automatica servono l’app aperta e il servizio disponibile. Il solo servizio non abilita la scrittura.

Usa queste impostazioni per attivare la scrittura automatica su un solo volume affidabile. Se imposti **Lettura e scrittura** come regola generale, varrà anche per i nuovi dischi.

1. **Alla connessione** → **Manuale**
2. **Per questo volume** → **Lettura e scrittura** → **Salva**

**Eccezioni**

Questi volumi hanno impostazioni proprie. Scegli “Usa impostazioni di default” per rimuovere un’eccezione. Le modifiche valgono dalla prossima connessione.

Quando chiudi la finestra, MountPoint rimane nella barra dei menu. Scegli **Avvio di MountPoint** → **All’accesso** per l’avvio in background e **Lingua** → **Come in macOS** per usare la lingua di sistema.

## Espulsione sicura

Chiudi i file. Fai clic su ⏏ nel Finder o su **Espelli** in MountPoint. Attendi il messaggio **Puoi scollegare l’unità**. Se il volume ricompare in sola lettura, espellilo di nuovo. Se altre partizioni sono attive, espelli l’intero dispositivo in Utility Disco.

## Aggiornamenti

Quando è in esecuzione, MountPoint cerca ogni giorno versioni stabili su GitHub. Imposta **Cerca aggiornamenti ogni giorno** nella barra dei menu. Fai clic sulla versione in basso a sinistra o scegli **Cerca aggiornamenti…**. Una freccia blu indica un aggiornamento. **Più tardi** nasconde l’avviso automatico per quella versione.

Se un disco era in uso, espellilo e ripeti la verifica. Le nuove connessioni sono sospese durante la compilazione. Se annulli prima di **Continua**, l’app e il servizio restano attivi.

> Se Homebrew propone ancora la versione precedente, riprova più tardi. Conserva il pacchetto di rimozione attuale prima di aggiornare.

Espelli i dischi e scegli **Aggiorna con Homebrew**. Dopo la compilazione, **Continua** annulla la registrazione del servizio e chiude l’app. Completa l’installazione, riapri MountPoint e verifica i permessi. Se manca Homebrew o la somma di controllo, scegli **Vedi su GitHub** per l’installazione manuale.

Per aggiornare da Terminale, scegli prima **Prepara l’aggiornamento** nella barra dei menu. Completa l’installazione e riapri MountPoint.

```sh
brew update
brew upgrade NeverStock/mountpoint/mountpoint
mountpoint-setup install
```

## Risoluzione dei problemi

- Se macOS blocca il servizio, verifica l’accesso completo al disco solo per `local.mountpoint.sdaccess`. L’app non richiede questo ampio permesso. Per una singola sessione usa **Richiedi accesso**, se disponibile.
- Il servizio non ha risposto a entrambi i driver. Controlla l’account di installazione e le attività in background. Dopo un aggiornamento può essere necessario registrare di nuovo il servizio.
- Impossibile montare il volume. Verifica che fuse-t sia attivo nelle estensioni del file system in Impostazioni di Sistema.
- Unità protetta da scrittura. Controlla l’interruttore Lock.
- Unità occupata. Chiudi i file aperti sull’unità e riprova.
- Verifica NTFS non riuscita. Se Windows era in ibernazione, arrestalo del tutto. Controlla l’unità in Windows ed espellila in sicurezza.
- Unità scollegata prima della conferma di scrittura. Controlla i file recenti quando la ricolleghi.

## Disinstallare MountPoint

Espelli i dischi e scegli **Prepara la rimozione** nella barra dei menu. Esegui `mountpoint-setup remove` o apri il pacchetto di rimozione corrispondente. Termina la disinstallazione prima di eseguire il comando Homebrew qui sotto. Le impostazioni e i componenti condivisi di FUSE-T rimangono sul Mac.

```sh
brew uninstall NeverStock/mountpoint/mountpoint
```

[MountPoint](../../README.md) / [GitHub](https://github.com/NeverStock/MountPoint/releases/latest) / [Homebrew](https://github.com/NeverStock/homebrew-mountpoint) / [BUILD.md](../../BUILD.md) / [SECURITY.md](../../SECURITY.md) / [Linux / ZFS](../../src/Linux/README.md)
