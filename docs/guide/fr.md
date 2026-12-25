# MountPoint 1.3.0 — Guide d’utilisation

[Deutsch](de.md) / [English](../guide.md) / [Español](es.md) / **Français** / [Italiano](it.md) / [Polski](pl.md) / [Português](pt.md) / [Türkçe](tr.md) / [Русский](ru.md) / [Українська](uk.md) / [Հայերեն](hy.md) / [हिन्दी](hi.md) / [简体中文](zh-Hans.md) / [繁體中文](zh-Hant.md) / [日本語](ja.md) / [한국어](ko.md)

MountPoint ouvre un seul volume à la fois. Utilisez un disque de confiance et sauvegardez vos fichiers importants.

## Installation

Il vous faut un Mac avec puce Apple sous macOS 26 ou version ultérieure, [Homebrew](https://brew.sh/) et les outils en ligne de commande Apple. Prévoyez plusieurs Go d’espace libre et exécutez ces commandes dans Terminal.

```sh
brew tap NeverStock/mountpoint
brew install NeverStock/mountpoint/mountpoint
brew test NeverStock/mountpoint/mountpoint
mountpoint-setup install
```

Terminez l’installation avec le compte qui utilisera MountPoint. Exécutez `mountpoint-setup path` et conservez les deux paquets en dehors de Homebrew. La désinstallation nécessite le paquet issu de la même compilation.

> Homebrew compile les paquets sur votre Mac. Ils ne portent pas de signature Developer ID et ne sont pas notariés par Apple.

## Premier lancement

1. Ouvrez MountPoint dans Applications. Pour relancer la configuration, cliquez sur l’icône dans la barre des menus et choisissez **Configurer MountPoint**.
2. Activez fuse-t dans « Ouverture et extensions » → « Extensions de système de fichiers », puis relancez la vérification.
3. Si FUSE-T s’ouvre, attendez la fin du démarrage. Sélectionnez uniquement le dossier `s` dans `6DY7Z4SVDZ.org.fuset.fskit-srv`. S’il manque, gardez le nom et l’emplacement proposés et cliquez sur **Créer**.
4. Choisissez **Toujours demander** pour autoriser chaque session ou **Activer le service** pour éviter de ressaisir le mot de passe. Pour utiliser le service, autorisez l’activité en arrière-plan de MountPoint dans **Ouverture**, puis cliquez sur **Vérifier à nouveau**.

> macOS peut considérer le volume NTFS local comme un volume réseau. Cette autorisation couvre aussi les autres volumes réseau.

## Utilisation du Finder

Branchez le disque et sélectionnez le volume. Pour NTFS, fermez les fichiers du disque, cliquez sur **Activer l’écriture** et confirmez. Attendez que **Lecture et écriture** s’affiche avant d’enregistrer. Cliquez sur **Afficher dans le Finder** ou appuyez sur ⇧⌘C dans le Finder.

Si **Lecture et écriture** s’affiche déjà, ouvrez le volume sous « Emplacements » dans le Finder. Copiez des fichiers ou enregistrez-les depuis une autre app. Par défaut, macOS ouvre les volumes NTFS en lecture seule.

**ext2 / ext3 / ext4 / Btrfs / XFS / ZFS**

Commencez par **Lecture seule**. L’écriture est expérimentale. Utilisez une seule partition de données. Btrfs nécessite un seul périphérique et ZFS un pool sain, non chiffré, avec un seul système de fichiers. LUKS, LVM et les grappes de disques ne sont pas pris en charge.

## Montage automatique

Le mode initial est manuel. Le montage automatique exige que l’app soit ouverte et le service disponible. Le service seul n’active pas l’écriture.

Ces réglages activent automatiquement l’écriture pour un seul volume de confiance. Le réglage général **Lecture et écriture** s’applique aussi aux nouveaux disques.

1. **À la connexion** → **Manuellement**
2. **Pour ce volume** → **Lecture et écriture** → **Enregistrer**

**Exceptions**

Ces volumes ont leurs propres réglages. Choisissez « Par défaut » pour supprimer une exception. Les changements prendront effet à la prochaine connexion.

Après la fermeture de la fenêtre, MountPoint reste dans la barre des menus. Choisissez **Lancement de MountPoint** → **À la connexion** pour le lancement en arrière-plan et **Langue** → **Langue de macOS** pour utiliser la langue du système.

## Éjecter le disque

Fermez les fichiers. Cliquez sur ⏏ dans le Finder ou sur **Éjecter** dans MountPoint. Attendez le message **Vous pouvez débrancher le disque**. Si le volume réapparaît en lecture seule, éjectez-le à nouveau. Si d’autres partitions restent montées, éjectez tout le disque dans Utilitaire de disque.

## Mises à jour

Tant que MountPoint fonctionne, il recherche chaque jour les versions stables sur GitHub. Réglez **Rechercher les mises à jour chaque jour** dans la barre des menus. Cliquez sur la version en bas à gauche ou choisissez **Rechercher les mises à jour…**. Une flèche bleue signale une mise à jour. **Plus tard** masque le rappel automatique pour cette version.

Si un disque était actif, éjectez-le et vérifiez à nouveau. Les nouvelles connexions sont suspendues pendant la compilation. Si vous annulez avant **Continuer**, l’app et le service restent actifs.

> Si Homebrew propose encore l’ancienne version, réessayez plus tard. Conservez le paquet de désinstallation actuel avant toute mise à jour.

Éjectez les disques et choisissez **Mettre à jour avec Homebrew**. Après la compilation, **Continuer** désinscrit le service et ferme l’app. Terminez l’installation, rouvrez MountPoint et vérifiez les autorisations. Si Homebrew ou la somme de contrôle manque, choisissez **Voir sur GitHub** pour une installation manuelle.

Pour une mise à jour dans Terminal, choisissez d’abord **Préparer la mise à jour** dans la barre des menus. Terminez l’installation et rouvrez MountPoint.

```sh
brew update
brew upgrade NeverStock/mountpoint/mountpoint
mountpoint-setup install
```

## Dépannage

- Si macOS bloque le service, vérifiez l’accès complet au disque uniquement pour `local.mountpoint.sdaccess`. L’app n’a pas besoin de cette autorisation étendue. Pour une session, utilisez **Avec autorisation** si cette option est disponible.
- Le service n’a pas répondu aux deux pilotes. Vérifiez le compte d’installation et l’activité en arrière-plan. Après une mise à jour, il peut être nécessaire de réenregistrer le service.
- Montage impossible. Vérifiez que « fuse-t » est activé dans les extensions de système de fichiers des Réglages Système.
- Le disque est protégé en écriture. Vérifiez la position du loquet Lock.
- Le disque est occupé. Fermez les fichiers ouverts sur le disque et réessayez.
- La vérification NTFS a échoué. Si Windows était en veille prolongée, arrêtez-le complètement. Vérifiez le disque sous Windows et éjectez-le en toute sécurité.
- La connexion au disque a été interrompue. L’écriture est peut-être incomplète. Vérifiez vos derniers fichiers à la prochaine connexion.

## Désinstaller MountPoint

Éjectez les disques et choisissez **Préparer la désinstallation** dans la barre des menus. Exécutez `mountpoint-setup remove` ou ouvrez le paquet de désinstallation correspondant. Terminez la désinstallation avant d’exécuter la commande Homebrew ci-dessous. Les composants partagés de FUSE-T et les réglages sont conservés.

```sh
brew uninstall NeverStock/mountpoint/mountpoint
```

[MountPoint](../../README.md) / [GitHub](https://github.com/NeverStock/MountPoint/releases/latest) / [Homebrew](https://github.com/NeverStock/homebrew-mountpoint) / [BUILD.md](../../BUILD.md) / [SECURITY.md](../../SECURITY.md) / [Linux / ZFS](../../src/Linux/README.md)
