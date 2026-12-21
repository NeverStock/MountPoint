"""Generate localizable macOS Installer pages. No scripts or network resources."""
import html,sys
from pathlib import Path
pages={
'en':(
'Install MountPoint for the signed-in account',
'Eject all MountPoint volumes and quit the app. To update, unregister the old service first. This package installs MountPoint in Applications, its privileged drive service and the FUSE-T FSKit app if missing. It does not install a kernel extension. The included FUSE-T components are for noncommercial use.',
'Open MountPoint in Applications',
'Follow the setup prompts to enable fuse-t and choose whether to allow the service. Only grant access to the requested folder. Start with a trusted drive and a backup. Linux and ZFS writes are experimental.',
'Remove MountPoint',
'First choose Prepare for removal in the MountPoint menu. This removes the matching app and service. Your preferences, drives and shared FUSE-T module are kept.'),
'ru':(
'Установка MountPoint для текущего пользователя',
'Извлеките все тома MountPoint и закройте приложение. Перед обновлением отмените регистрацию старой службы. Установщик добавит MountPoint в «Программы», установит службу доступа к дискам и добавит FUSE-T для FSKit, если его ещё нет. Расширение ядра не требуется. Компоненты FUSE-T предназначены для некоммерческого использования.',
'Откройте MountPoint в папке «Программы»',
'Включите fuse-t и выберите, нужна ли служба доступа. Предоставьте приложению доступ только к указанной папке. Для первой проверки используйте знакомый диск с резервной копией. Запись на тома Linux и ZFS пока экспериментальная.',
'Удаление MountPoint',
'Сначала выберите «Подготовить к удалению» в меню MountPoint. Удалятся приложение и служба этой версии. Настройки, содержимое дисков и общий модуль FUSE-T сохранятся.'),
'de':(
'MountPoint für das angemeldete Konto installieren',
'Werfen Sie alle MountPoint-Volumes aus und beenden Sie die App. Melden Sie vor einem Update den alten Dienst ab. Das Paket installiert MountPoint, den Systemdienst für den Laufwerkszugriff und bei Bedarf die FUSE-T-App für FSKit. Keine Kernel-Erweiterung erforderlich. Die FUSE-T-Komponenten sind für die nicht kommerzielle Nutzung vorgesehen.',
'Öffnen Sie MountPoint unter „Programme“',
'Aktivieren Sie fuse-t und wählen Sie, ob Sie den Dienst erlauben möchten. Geben Sie nur den angeforderten Ordner frei. Nutzen Sie ein vertrautes Laufwerk mit Sicherung. Schreibzugriffe auf Linux und ZFS sind experimentell.',
'MountPoint entfernen',
'Wählen Sie zuerst „Entfernung vorbereiten“ im MountPoint-Menü. Die App und der zugehörige Dienst werden entfernt. Einstellungen, Laufwerksdaten und das gemeinsame FUSE-T-Modul bleiben erhalten.'),
'fr':(
'Installer MountPoint pour le compte connecté',
'Éjectez les volumes MountPoint et quittez l’app. Avant une mise à jour, retirez le service précédent. Le paquet installe MountPoint, son service privilégié et, si nécessaire, FUSE-T pour FSKit. Aucune extension du noyau requise. Les composants FUSE-T sont destinés à un usage non commercial.',
'Ouvrez MountPoint dans Applications',
'Activez fuse-t et choisissez si vous souhaitez autoriser le service. Donnez accès uniquement au dossier indiqué. Utilisez un disque fiable dont les données sont sauvegardées. L’écriture sous Linux et ZFS est expérimentale.',
'Désinstaller MountPoint',
'Choisissez d’abord « Préparer la désinstallation » dans le menu MountPoint. L’app et le service correspondants seront supprimés. Les préférences, les données des disques et le module partagé FUSE-T seront conservés.'),
'es':(
'Instalar MountPoint para la cuenta activa',
'Expulsa los volúmenes de MountPoint y cierra la app. Antes de actualizar, anula el registro del servicio anterior. El paquete instala MountPoint, su servicio con privilegios y, si falta, la app FUSE-T para FSKit. No requiere extensiones del kernel. Los componentes de FUSE-T son para uso no comercial.',
'Abre MountPoint en Aplicaciones',
'Activa fuse-t y decide si quieres autorizar el servicio. Concede acceso solo a la carpeta indicada. Utiliza un disco de confianza con copia de seguridad. La escritura en Linux y ZFS es experimental.',
'Desinstalar MountPoint',
'Elige primero «Preparar desinstalación» en el menú de MountPoint. Se eliminarán la app y su servicio. Se conservarán los ajustes, los datos de los discos y el módulo compartido FUSE-T.'),
'it':(
'Installa MountPoint per l’account in uso',
'Espelli i volumi di MountPoint e chiudi l’app. Prima di aggiornare, annulla la registrazione del vecchio servizio. Il pacchetto installa MountPoint in Applicazioni, il servizio con privilegi e, se manca, FUSE-T per FSKit. Non installa estensioni del kernel. I componenti FUSE-T sono per uso non commerciale.',
'Apri MountPoint da Applicazioni',
'Attiva fuse-t e scegli se autorizzare il servizio. Consenti l’accesso solo alla cartella indicata. Usa un’unità affidabile con un backup. La scrittura su Linux e ZFS è sperimentale.',
'Rimuovi MountPoint',
'Prima scegli “Prepara la rimozione” nel menu di MountPoint. Verranno eliminati l’app e il servizio. Le preferenze, i dati sulle unità e il modulo condiviso FUSE-T resteranno intatti.'),
'pl':(
'Instalacja MountPoint dla zalogowanego użytkownika',
'Wysuń woluminy MountPoint i zamknij aplikację. Przed uaktualnieniem wyrejestruj starą usługę. Pakiet instaluje MountPoint w folderze Aplikacje, usługę z podwyższonymi uprawnieniami i brakującą aplikację FUSE-T dla FSKit. Nie instaluje rozszerzeń jądra. Składniki FUSE-T są przeznaczone do użytku niekomercyjnego.',
'Otwórz MountPoint z folderu Aplikacje',
'Włącz fuse-t i zdecyduj, czy zezwolić na działanie usługi. Przyznaj dostęp tylko do wskazanego folderu. Zacznij od zaufanego dysku z kopią zapasową. Zapis na woluminach Linux i ZFS jest eksperymentalny.',
'Usuń MountPoint',
'Najpierw wybierz „Przygotuj do usunięcia” w menu MountPoint. Aplikacja i usługa zostaną usunięte. Ustawienia, dane na dyskach i wspólny moduł FUSE-T zostaną zachowane.'),
'pt':(
'Instalar o MountPoint para a conta atual',
'Ejete os volumes do MountPoint e feche o app. Antes de atualizar, cancele o registro do serviço anterior. O pacote instala o MountPoint em Aplicativos, o serviço privilegiado e, se necessário, o FUSE-T para FSKit. Não instala extensão de kernel. Os componentes do FUSE-T são para uso não comercial.',
'Abra o MountPoint em Aplicativos',
'Ative fuse-t e decida se deseja autorizar o serviço. Conceda acesso apenas à pasta indicada. Comece com um disco confiável com backup. A gravação em Linux e ZFS é experimental.',
'Remover o MountPoint',
'Primeiro selecione “Preparar remoção” no menu do MountPoint. O app e o serviço serão removidos. Os ajustes, os dados nos discos e o módulo compartilhado do FUSE-T serão mantidos.'),
'tr':(
'MountPoint’i açık oturumun hesabı için yükle',
'MountPoint birimlerini çıkarıp uygulamayı kapatın. Güncellemeden önce eski servis kaydını silin. Paket MountPoint’i Uygulamalar’a, ayrıcalıklı servisi sisteme ve eksikse FSKit için FUSE-T’yi yükler. Çekirdek genişletmesi yüklemez. FUSE-T bileşenleri ticari olmayan kullanım içindir.',
'MountPoint’i Uygulamalar’dan açın',
'fuse-t’yi açıp servise izin verip vermeyeceğinizi seçin. Yalnızca belirtilen klasöre erişim verin. Yedeği olan güvenilir bir diskle başlayın. Linux ve ZFS’ye yazma deneyseldir.',
'MountPoint’i kaldır',
'Önce MountPoint menüsünde “Kaldırmaya hazırla” seçeneğini kullanın. Uygulama ve servis silinir. Ayarlar, disklerdeki veriler ve ortak FUSE-T modülü korunur.'),
'uk':(
'Інсталяція MountPoint для поточного користувача',
'Вилучіть томи MountPoint і закрийте програму. Перед оновленням скасуйте реєстрацію старої служби. Пакет встановить MountPoint у «Програми», службу з підвищеними правами та FUSE-T для FSKit, якщо його немає. Розширення ядра не встановлюється. Компоненти FUSE-T призначені для некомерційного використання.',
'Відкрийте MountPoint у папці «Програми»',
'Увімкніть fuse-t і вирішіть, чи дозволяти роботу служби. Дайте доступ лише до вказаної папки. Почніть із надійного диска з резервною копією. Запис на томи Linux і ZFS експериментальний.',
'Видалення MountPoint',
'Спершу виберіть «Підготувати до видалення» у меню MountPoint. Програму й службу буде видалено. Параметри, дані на дисках і спільний модуль FUSE-T збережуться.'),
'zh-Hans':(
'为当前登录的账户安装 MountPoint',
'请推出所有 MountPoint 宗卷并退出应用。更新前请注销旧服务。安装包会将 MountPoint 安装到“应用程序”中，安装具有高级权限的磁盘服务，并在缺少 FUSE-T 时安装适用于 FSKit 的 FUSE-T 应用。不会安装内核扩展。随附的 FUSE-T 组件仅限非商业用途。',
'从“应用程序”中打开 MountPoint',
'按提示启用 fuse-t 并决定是否允许服务运行。请仅授予对指定文件夹的访问权限。首次使用时请选择已备份的可信磁盘。Linux 和 ZFS 写入功能尚在试验阶段。',
'卸载 MountPoint',
'请先从 MountPoint 菜单选择“准备卸载”。将移除应用和服务，保留偏好设置、磁盘数据和共享的 FUSE-T 模块。'),
'zh-Hant':(
'為目前登入的帳號安裝 MountPoint',
'請退出所有 MountPoint 宗卷並結束應用程式。更新前請取消註冊舊服務。安裝套件會將 MountPoint 安裝到「應用程式」中，安裝具有較高權限的磁碟服務，並在缺少 FUSE-T 時安裝適用於 FSKit 的 FUSE-T App。不會安裝核心延伸功能。隨附的 FUSE-T 元件僅限非商業用途。',
'從「應用程式」中開啟 MountPoint',
'按提示啟用 fuse-t 並決定是否允許服務執行。請僅授予對指定檔案夾的取用權限。首次使用時請選擇已備份的可信磁碟。Linux 和 ZFS 寫入功能尚在試驗階段。',
'解除安裝 MountPoint',
'請先從 MountPoint 選單選擇「準備解除安裝」。將移除App 和服務，保留偏好設定、磁碟資料和共用的 FUSE-T 模組。'),
'ja':(
'現在のアカウントに MountPoint をインストール',
'MountPoint のボリュームを取り出してアプリを終了してください。更新前に旧サービスの登録を解除してください。MountPoint を「アプリケーション」に追加し、特権サービスと、未導入の場合は FSKit 用の FUSE-T をインストールします。カーネル機能拡張はインストールしません。同梱の FUSE-T は非商用に限り利用できます。',
'「アプリケーション」から MountPoint を開く',
'fuse-t を有効にし、サービスを許可するか選択します。指定したフォルダだけにアクセスを許可してください。バックアップ済みの信頼できるディスクでお試しください。Linux と ZFS への書き込みは実験段階です。',
'MountPoint を削除',
'先に MountPoint メニューで「削除の準備」を選択してください。アプリとサービスが削除されます。設定、ディスク上のデータ、共有の FUSE-T モジュールは保持されます。'),
'ko':(
'현재 로그인한 계정에 MountPoint 설치',
'MountPoint 볼륨을 모두 추출하고 앱을 종료하세요. 업데이트 전에 기존 서비스 등록을 해제하세요. 이 패키지는 응용 프로그램에 MountPoint를 설치하고 관리 권한이 있는 디스크 서비스와 필요한 경우 FSKit용 FUSE-T를 설치합니다. 커널 확장 프로그램은 설치하지 않습니다. 포함된 FUSE-T 구성 요소는 비상업적 용도로만 사용할 수 있습니다.',
'응용 프로그램에서 MountPoint 열기',
'fuse-t를 켜고 서비스를 허용할지 선택하세요. 지정한 폴더에만 접근을 허용하세요. 백업이 있는 신뢰할 수 있는 디스크로 시작하세요. Linux 및 ZFS 쓰기는 실험 단계입니다.',
'MountPoint 제거',
'먼저 MountPoint 메뉴에서 ‘제거 준비’를 선택하세요. 앱과 서비스가 삭제됩니다. 설정, 디스크 데이터 및 공유 FUSE-T 모듈은 유지됩니다.'),
'hy':(
'Տեղադրել MountPoint-ը ընթացիկ հաշվի համար',
'Արտահանեք MountPoint-ի հատորները և փակեք հավելվածը։ Թարմացնելուց առաջ չեղարկեք հին ծառայության գրանցումը։ Փաթեթը տեղադրում է MountPoint-ը Applications պանակում, հատուկ իրավունքներով ծառայությունը և անհրաժեշտության դեպքում FUSE-T-ն՝ FSKit-ի համար։ Միջուկի ընդլայնում չի տեղադրվում։ FUSE-T-ի բաղադրիչները ոչ առևտրային օգտագործման համար են։',
'Բացեք MountPoint-ը Applications պանակից',
'Միացրեք fuse-t-ն և որոշեք՝ թույլատրե՞լ ծառայության աշխատանքը։ Մուտք տվեք միայն նշված պանակին։ Սկսեք պահուստային պատճեն ունեցող վստահելի սկավառակից։ Linux և ZFS հատորների վրա գրանցումը փորձնական է։',
'Հեռացնել MountPoint-ը',
'Նախ MountPoint-ի ցանկից ընտրեք «Պատրաստել հեռացման»։ Հավելվածն ու ծառայությունը կջնջվեն։ Կարգավորումները, սկավառակների տվյալները և FUSE-T-ի ընդհանուր մոդուլը կպահպանվեն։'),
'hi':(
'मौजूदा खाते के लिए MountPoint इंस्टॉल करें',
'MountPoint के सभी वॉल्यूम इजेक्ट करके ऐप बंद करें। अपडेट से पहले पुरानी सेवा का रजिस्ट्रेशन हटाएँ। पैकेज ऐप्लिकेशन फ़ोल्डर में MountPoint, विशेष अधिकार वाली डिस्क सेवा और ज़रूरत पड़ने पर FSKit के लिए FUSE-T इंस्टॉल करता है। कोई कर्नेल एक्सटेंशन इंस्टॉल नहीं होता। FUSE-T घटक सिर्फ़ गैर-व्यावसायिक उपयोग के लिए हैं।',
'ऐप्लिकेशन फ़ोल्डर से MountPoint खोलें',
'fuse-t चालू करें और तय करें कि सेवा को अनुमति देनी है या नहीं। सिर्फ़ बताए गए फ़ोल्डर का ऐक्सेस दें। बैकअप वाली भरोसेमंद ड्राइव से शुरू करें। Linux और ZFS पर लिखना प्रयोगात्मक है।',
'MountPoint हटाएँ',
'पहले MountPoint मेनू में “हटाने की तैयारी करें” चुनें। ऐप और सेवा हट जाएँगे। सेटिंग्ज़, ड्राइव का डेटा और साझा FUSE-T मॉड्यूल बने रहेंगे।'),
}
for code,text in pages.items():
    folder=Path(sys.argv[1])/(code+'.lproj')
    folder.mkdir()
    for n,name in enumerate(['welcome','finish','remove']):
        title,body=map(html.escape,text[n*2:n*2+2])
        page=f'<html lang="{code}"><head><meta charset="utf-8"><style>body{{font:14px -apple-system;line-height:1.38}}h2{{font-size:18px}}</style></head><body><h2>{title}</h2><p>{body}</p></body></html>'
        (folder/(name+'.html')).write_text(page,encoding='utf-8')
