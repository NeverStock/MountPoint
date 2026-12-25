# MountPoint 1.3.0 — Guía de uso

[Deutsch](de.md) / [English](../guide.md) / **Español** / [Français](fr.md) / [Italiano](it.md) / [Polski](pl.md) / [Português](pt.md) / [Türkçe](tr.md) / [Русский](ru.md) / [Українська](uk.md) / [Հայերեն](hy.md) / [हिन्दी](hi.md) / [简体中文](zh-Hans.md) / [繁體中文](zh-Hant.md) / [日本語](ja.md) / [한국어](ko.md)

MountPoint abre un volumen a la vez. Empieza con un disco de confianza y haz una copia de seguridad de tus archivos importantes.

## Instalación

Necesitas un Mac con chip de Apple y macOS 26 o posterior, [Homebrew](https://brew.sh/) y las herramientas de línea de comandos de Apple. Deja varios GB libres y ejecuta estos comandos en Terminal.

```sh
brew tap NeverStock/mountpoint
brew install NeverStock/mountpoint/mountpoint
brew test NeverStock/mountpoint/mountpoint
mountpoint-setup install
```

Completa la instalación con la cuenta que usará MountPoint. Ejecuta `mountpoint-setup path` y guarda ambos paquetes fuera de Homebrew. Para desinstalar necesitarás el paquete de esa misma compilación.

> Homebrew compila los paquetes en tu Mac. Carecen de firma Developer ID y de certificación notarial de Apple.

## Primer inicio

1. Abre MountPoint desde Aplicaciones. Para repetir la configuración, pulsa el icono de la barra de menús y elige **Configurar MountPoint**.
2. Activa fuse-t en Ítems de inicio y extensiones → Extensiones del sistema de archivos y vuelve a comprobarlo.
3. Si se abre FUSE-T, espera a que se inicie. Cuando se te solicite, selecciona solo la carpeta `s` dentro de `6DY7Z4SVDZ.org.fuset.fskit-srv`. Si no existe, conserva el nombre y la ubicación y pulsa **Crear**.
4. Elige **Preguntar siempre** para confirmar cada sesión o **Activar servicio** para evitar introducir la contraseña cada vez. Para usar el servicio, permite la actividad en segundo plano de MountPoint en **Ítems de inicio** y pulsa **Volver a comprobar**.

> macOS puede tratar el volumen NTFS local como un volumen de red. El permiso también abarca otros volúmenes de red.

## Trabajar en Finder

Conecta el disco y selecciona el volumen. Para NTFS, cierra los archivos del disco, pulsa **Activar escritura** y confirma. Espera a que aparezca **Lectura y escritura** antes de guardar. Pulsa **Mostrar en el Finder** o usa ⇧⌘C en Finder.

Si ya aparece **Lectura y escritura**, abre el volumen en Ubicaciones en Finder. Copia archivos o guárdalos desde otra app. macOS suele abrir los discos NTFS en modo de solo lectura.

**ext2 / ext3 / ext4 / Btrfs / XFS / ZFS**

Empieza con **Solo lectura**. La escritura es experimental. Usa una sola partición de datos. Btrfs requiere un único dispositivo y ZFS un grupo en buen estado, sin cifrar y con un solo sistema de archivos. No se admiten LUKS, LVM ni matrices de discos.

## Conexión automática

Al principio se usa el modo manual. Para la conexión automática, abre la app y activa el servicio. El servicio por sí solo no habilita la escritura.

Usa estos ajustes para activar la escritura automática solo en un volumen de confianza. Si eliges **Lectura y escritura** como opción general, se aplicará también a discos nuevos.

1. **Al conectar** → **Manualmente**
2. **Para este volumen** → **Lectura y escritura** → **Guardar**

**Excepciones**

Estos volúmenes tienen ajustes propios. Elige «Usar valor general» para eliminar una excepción. Los cambios se aplicarán la próxima vez que conectes el disco.

Al cerrar la ventana, MountPoint sigue en la barra de menús. Elige **Inicio de MountPoint** → **Al iniciar sesión** para iniciarlo en segundo plano y **Idioma** → **Idioma de macOS** para seguir el idioma del sistema.

## Expulsar el disco

Cierra los archivos. Pulsa ⏏ en Finder o **Expulsar** en MountPoint. Espera el mensaje **Ya puedes desconectar el disco**. Si el volumen reaparece en modo de solo lectura, expúlsalo de nuevo. Si quedan particiones activas, expulsa el dispositivo completo en Utilidad de Discos.

## Buscar actualizaciones

Mientras está en ejecución, MountPoint busca versiones estables en GitHub a diario. Ajusta **Buscar actualizaciones a diario** en la barra de menús. Pulsa la versión abajo a la izquierda o elige **Buscar actualizaciones…**. La flecha azul indica que hay una actualización. **Más tarde** oculta el aviso automático de esa versión.

Si había un disco en uso, expúlsalo y vuelve a comprobarlo. Durante la compilación se pausan las conexiones nuevas. Si cancelas antes de pulsar **Continuar**, la app y el servicio siguen activos.

> Si Homebrew aún ofrece la versión anterior, inténtalo más tarde. Antes de actualizar, guarda el desinstalador actual.

Expulsa los discos y pulsa **Actualizar con Homebrew**. Tras la compilación, **Continuar** anula el registro del servicio y cierra la app. Completa la instalación, vuelve a abrir MountPoint y revisa los permisos. Si falta Homebrew o la suma de verificación, usa **Ver en GitHub** para instalar manualmente.

Para actualizar desde Terminal, elige primero **Preparar actualización** en la barra de menús. Completa la instalación y abre MountPoint de nuevo.

```sh
brew update
brew upgrade NeverStock/mountpoint/mountpoint
mountpoint-setup install
```

## Solución de problemas

- Si macOS bloquea el servicio, revisa el acceso total al disco solo para `local.mountpoint.sdaccess`. La app no necesita este permiso amplio. Para una sola sesión, usa **Pedir autorización** si está disponible.
- El servicio no respondió a ambos controladores. Comprueba la cuenta de instalación y la actividad en segundo plano. Tras una actualización, puede ser necesario volver a registrar el servicio.
- No se ha podido montar el volumen. Comprueba que «fuse-t» esté activado en las extensiones del sistema de archivos de Ajustes del Sistema.
- El disco está protegido contra escritura. Comprueba la posición del interruptor Lock.
- El disco está en uso. Cierra los archivos abiertos en él y vuelve a intentarlo.
- La comprobación de NTFS ha fallado. Si Windows estaba en hibernación, apágalo por completo. Comprueba el disco en Windows y expúlsalo de forma segura.
- Se ha perdido la conexión con el disco. Es posible que la escritura no haya terminado. Comprueba los últimos archivos al volver a conectarlo.

## Desinstalar MountPoint

Expulsa los discos y elige **Preparar desinstalación** en la barra de menús. Ejecuta `mountpoint-setup remove` o abre el paquete de desinstalación correspondiente. Termina el proceso en el instalador antes de ejecutar el siguiente comando de Homebrew. Se conservan los ajustes y los componentes compartidos de FUSE-T.

```sh
brew uninstall NeverStock/mountpoint/mountpoint
```

[MountPoint](../../README.md) / [GitHub](https://github.com/NeverStock/MountPoint/releases/latest) / [Homebrew](https://github.com/NeverStock/homebrew-mountpoint) / [BUILD.md](../../BUILD.md) / [SECURITY.md](../../SECURITY.md) / [Linux / ZFS](../../src/Linux/README.md)
