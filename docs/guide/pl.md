# MountPoint 1.3.0 — Podręcznik użytkownika

[Deutsch](de.md) / [English](../guide.md) / [Español](es.md) / [Français](fr.md) / [Italiano](it.md) / **Polski** / [Português](pt.md) / [Türkçe](tr.md) / [Русский](ru.md) / [Українська](uk.md) / [Հայերեն](hy.md) / [हिन्दी](hi.md) / [简体中文](zh-Hans.md) / [繁體中文](zh-Hant.md) / [日本語](ja.md) / [한국어](ko.md)

MountPoint otwiera jeden wolumin naraz. Zacznij od zaufanego dysku i utwórz kopię zapasową ważnych plików.

## Instalacja

Potrzebny jest Mac z układem Apple i systemem macOS 26 lub nowszym, [Homebrew](https://brew.sh/) i narzędzia wiersza poleceń Apple. Zwolnij kilka GB miejsca i wykonaj polecenia w Terminalu.

```sh
brew tap NeverStock/mountpoint
brew install NeverStock/mountpoint/mountpoint
brew test NeverStock/mountpoint/mountpoint
mountpoint-setup install
```

Dokończ instalację na koncie, na którym będziesz używać MountPoint. Uruchom `mountpoint-setup path` i zachowaj oba pakiety poza Homebrew. Do usunięcia aplikacji potrzebny jest pakiet z tej samej kompilacji.

> Homebrew tworzy pakiety na Macu. Nie mają podpisu Developer ID ani poświadczenia notarialnego Apple.

## Pierwsze uruchomienie

1. Otwórz MountPoint w folderze Aplikacje. Aby powtórzyć konfigurację, kliknij ikonę na pasku menu i wybierz **Konfiguracja MountPoint**.
2. Włącz fuse-t w sekcji Rzeczy otwierane podczas logowania i rozszerzenia → Rozszerzenia systemu plików i sprawdź ponownie.
3. Jeśli otworzy się FUSE-T, poczekaj na zakończenie uruchamiania. Wybierz tylko folder `s` w `6DY7Z4SVDZ.org.fuset.fskit-srv`. Jeśli go nie ma, zachowaj nazwę i położenie i kliknij **Utwórz**.
4. Wybierz **Pytaj za każdym razem**, aby zatwierdzać każdą sesję, lub **Włącz usługę**, aby nie wpisywać hasła za każdym razem. Jeśli używasz usługi, w sekcji **Rzeczy otwierane podczas logowania** zezwól MountPoint na działanie w tle i kliknij **Sprawdź ponownie**.

> macOS może uznać lokalny wolumin NTFS za sieciowy. Zgoda obejmuje również inne woluminy sieciowe.

## Praca w Finderze

Podłącz dysk i wybierz wolumin. W przypadku NTFS zamknij pliki na dysku, kliknij **Włącz zapis** i potwierdź. Przed zapisem poczekaj na stan **Odczyt i zapis**. Kliknij **Pokaż w Finderze** lub naciśnij ⇧⌘C w Finderze.

Jeśli widzisz już **Odczyt i zapis**, otwórz wolumin w sekcji Miejsca w Finderze. Kopiuj pliki lub zapisuj je z innej aplikacji. macOS zwykle otwiera NTFS tylko do odczytu.

**ext2 / ext3 / ext4 / Btrfs / XFS / ZFS**

Zacznij od trybu **Tylko odczyt**. Zapis jest eksperymentalny. Użyj jednej partycji danych. Btrfs wymaga jednego urządzenia, a ZFS sprawnej, nieszyfrowanej puli z jednym systemem plików. LUKS, LVM i macierze nie są obsługiwane.

## Automatyczne podłączanie

Początkowo obowiązuje tryb ręczny. Automatyczne podłączanie wymaga uruchomionej aplikacji i dostępnej usługi. Sama usługa nie włącza zapisu.

Poniższe ustawienia włączają zapis automatycznie tylko dla jednego zaufanego woluminu. Domyślna opcja **Odczyt i zapis** obejmuje też nowe dyski.

1. **Po podłączeniu** → **Ręcznie**
2. **Dla tego woluminu** → **Odczyt i zapis** → **Zachowaj**

**Wyjątki**

Te woluminy mają własne ustawienia. Wybierz „Użyj domyślnego”, aby usunąć wyjątek. Zmiany zaczną obowiązywać przy kolejnym podłączeniu.

Po zamknięciu okna MountPoint pozostaje na pasku menu. Wybierz **Uruchamianie MountPoint** → **Przy logowaniu**, aby uruchamiać aplikację w tle, oraz **Język** → **Jak w macOS**, aby używać języka systemu.

## Bezpieczne wysuwanie

Zamknij pliki. Kliknij ⏏ w Finderze lub **Wysuń** w MountPoint. Poczekaj na komunikat **Można odłączyć dysk**. Jeśli wolumin pojawi się ponownie tylko do odczytu, wysuń go jeszcze raz. Jeśli inne partycje są aktywne, wysuń całe urządzenie w Narzędziu dyskowym.

## Uaktualnienia

Gdy MountPoint działa, codziennie sprawdza stabilne wydania na GitHubie. Opcję **Sprawdzaj uaktualnienia codziennie** znajdziesz na pasku menu. Kliknij wersję w lewym dolnym rogu lub wybierz **Sprawdź uaktualnienia…**. Niebieska strzałka oznacza dostępne uaktualnienie. Opcja **Później** ukrywa automatyczne przypomnienie dla tej wersji.

Jeśli dysk był używany, wysuń go i sprawdź ponownie. Podczas kompilacji nowe połączenia są wstrzymane. Jeśli anulujesz przed kliknięciem **Dalej**, aplikacja i usługa będą nadal działać.

> Jeśli Homebrew nadal oferuje starszą wersję, spróbuj później. Przed uaktualnieniem zachowaj bieżący pakiet usuwania.

Wysuń dyski i wybierz **Uaktualnij przez Homebrew**. Po kompilacji przycisk **Dalej** wyrejestruje usługę i zamknie aplikację. Dokończ instalację, otwórz MountPoint i sprawdź uprawnienia. Jeśli brakuje Homebrew lub sumy kontrolnej, wybierz **Otwórz w GitHub**, aby zainstalować ręcznie.

Aby uaktualnić w Terminalu, najpierw wybierz **Przygotuj do uaktualnienia** na pasku menu. Dokończ instalację i otwórz MountPoint.

```sh
brew update
brew upgrade NeverStock/mountpoint/mountpoint
mountpoint-setup install
```

## Rozwiązywanie problemów

- Jeśli macOS blokuje usługę, sprawdź pełny dostęp do dysku tylko dla `local.mountpoint.sdaccess`. Sama aplikacja nie wymaga tak szerokiego dostępu. Na jedną sesję wybierz **Poproś o dostęp**, jeśli opcja jest dostępna.
- Usługa nie odpowiedziała obu sterownikom. Sprawdź konto instalacji oraz aktywność w tle. Po uaktualnieniu może być konieczne ponowne zarejestrowanie usługi.
- Nie udało się podłączyć woluminu. Sprawdź, czy w Ustawieniach systemowych włączono fuse-t w rozszerzeniach systemu plików.
- Dysk jest chroniony przed zapisem. Sprawdź przełącznik Lock.
- Dysk jest zajęty. Zamknij otwarte na nim pliki i spróbuj ponownie.
- Błąd weryfikacji NTFS. Jeśli system Windows był w stanie hibernacji, wyłącz go całkowicie. Sprawdź dysk w Windows i bezpiecznie go wysuń.
- Dysk odłączono przed potwierdzeniem zapisu. Po ponownym podłączeniu sprawdź ostatnie pliki.

## Usuwanie MountPoint

Wysuń dyski i wybierz **Przygotuj do usunięcia** na pasku menu. Uruchom `mountpoint-setup remove` lub otwórz odpowiedni pakiet usuwania. Dokończ usuwanie w instalatorze, zanim wykonasz poniższe polecenie Homebrew. Ustawienia i wspólne składniki FUSE-T pozostaną na Macu.

```sh
brew uninstall NeverStock/mountpoint/mountpoint
```

[MountPoint](../../README.md) / [GitHub](https://github.com/NeverStock/MountPoint/releases/latest) / [Homebrew](https://github.com/NeverStock/homebrew-mountpoint) / [BUILD.md](../../BUILD.md) / [SECURITY.md](../../SECURITY.md) / [Linux / ZFS](../../src/Linux/README.md)
