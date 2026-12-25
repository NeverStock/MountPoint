# MountPoint 1.3.0 — 사용 설명서

[Deutsch](de.md) / [English](../guide.md) / [Español](es.md) / [Français](fr.md) / [Italiano](it.md) / [Polski](pl.md) / [Português](pt.md) / [Türkçe](tr.md) / [Русский](ru.md) / [Українська](uk.md) / [Հայերեն](hy.md) / [हिन्दी](hi.md) / [简体中文](zh-Hans.md) / [繁體中文](zh-Hant.md) / [日本語](ja.md) / <strong>한국어</strong>

MountPoint는 한 번에 볼륨 하나를 엽니다. 중요한 파일을 백업하고 신뢰할 수 있는 드라이브부터 사용하세요.

## 설치하기

Apple Silicon이 탑재된 Mac과 macOS 26 이상이 필요합니다. [Homebrew](https://brew.sh/)와 Apple 명령어 라인 도구를 설치하고 여유 공간을 몇 GB 확보한 뒤 터미널에서 다음 명령을 실행하세요.

```sh
brew tap NeverStock/mountpoint
brew install NeverStock/mountpoint/mountpoint
brew test NeverStock/mountpoint/mountpoint
mountpoint-setup install
```

MountPoint를 사용할 계정에서 설치를 마치세요. `mountpoint-setup path`를 실행하고 두 패키지 모두 Homebrew 폴더 밖에 보관하세요. 삭제할 때 같은 빌드의 제거 패키지가 필요합니다.

> Homebrew가 Mac에서 패키지를 빌드합니다. Developer ID 서명과 Apple 공증은 없습니다.

## 처음 실행하기

1. 응용 프로그램 폴더에서 MountPoint를 여세요. 다시 설정하려면 메뉴 막대 아이콘을 클릭하고 <strong>MountPoint 설정</strong> 항목을 선택하세요.
2. 로그인 항목 및 확장 프로그램 → 파일 시스템 확장 프로그램에서 fuse-t를 켠 후 다시 확인하세요.
3. FUSE-T가 열리면 초기화가 끝날 때까지 기다리세요. 요청이 나타나면 `6DY7Z4SVDZ.org.fuset.fskit-srv` 안에 있는 `s` 폴더만 선택하세요. 폴더가 없으면 제안된 이름과 위치를 그대로 두고 <strong>생성</strong> 버튼을 클릭하세요.
4. 매번 승인하려면 <strong>매번 묻기</strong> 항목을, 암호 입력을 반복하지 않으려면 <strong>서비스 켜기</strong> 항목을 선택하세요. 서비스를 사용하려면 <strong>로그인 항목</strong>에서 MountPoint의 백그라운드 실행을 허용하고 <strong>다시 확인</strong> 버튼을 클릭하세요.

> macOS에서 로컬 NTFS 볼륨을 네트워크 볼륨으로 인식할 수 있습니다. 이 권한은 다른 네트워크 볼륨에도 적용됩니다.

## Finder에서 사용하기

드라이브를 연결하고 볼륨을 선택하세요. NTFS의 경우 드라이브의 파일을 닫고 <strong>쓰기 활성화</strong> 버튼을 클릭한 후 확인하세요. <strong>읽기 및 쓰기</strong> 상태가 표시된 후 저장하세요. <strong>Finder에서 보기</strong> 버튼을 클릭하거나 Finder에서 ⇧⌘C를 누르세요.

이미 <strong>읽기 및 쓰기</strong> 상태이면 Finder의 위치에서 볼륨을 여세요. 파일을 복사하거나 다른 앱에서 저장할 수 있습니다. macOS는 보통 NTFS를 읽기 전용으로 엽니다.

<strong>ext2 / ext3 / ext4 / Btrfs / XFS / ZFS</strong>

먼저 <strong>읽기 전용</strong> 모드를 사용하세요. 쓰기는 실험적 기능입니다. 데이터 파티션 하나만 사용하세요. Btrfs는 단일 기기, ZFS는 파일 시스템이 하나인 정상 상태의 암호화되지 않은 풀만 지원합니다. LUKS, LVM, 디스크 어레이는 지원하지 않습니다.

## 자동 연결

처음에는 수동 모드입니다. 자동 연결을 위해 앱을 실행하고 서비스를 활성화하세요. 서비스만 켜면 쓰기는 활성화되지 않습니다.

신뢰하는 볼륨 하나에만 자동으로 쓰기를 허용하려면 아래와 같이 설정하세요. 기본값을 <strong>읽기 및 쓰기</strong> 모드로 지정하면 새 드라이브에도 적용됩니다.

1. <strong>연결 시</strong> → <strong>수동</strong>
2. <strong>이 볼륨에 적용</strong> → <strong>읽기 및 쓰기</strong> → <strong>저장</strong>

<strong>예외</strong>

개별 설정이 있는 볼륨입니다. ‘기본값 사용’을 선택하면 예외가 제거됩니다. 변경 사항은 다음 연결부터 적용됩니다.

윈도우를 닫아도 MountPoint는 메뉴 막대에 남습니다. 백그라운드에서 시작하려면 <strong>MountPoint 실행</strong> → <strong>로그인 시</strong> 경로를, 시스템 언어를 사용하려면 <strong>언어</strong> → <strong>시스템 설정 따르기</strong> 경로를 선택하세요.

## 안전하게 추출하기

파일을 닫으세요. Finder에서 ⏏ 또는 MountPoint에서 <strong>추출</strong> 버튼을 클릭하세요. <strong>디스크를 안전하게 분리할 수 있습니다</strong> 메시지가 나올 때까지 기다리세요. 읽기 전용 볼륨이 다시 나타나면 한 번 더 추출하세요. 다른 파티션이 연결되어 있으면 디스크 유틸리티에서 기기 전체를 추출하세요.

## 업데이트 확인

MountPoint는 실행 중 매일 GitHub에서 안정 버전을 확인합니다. 메뉴 막대에서 <strong>매일 업데이트 확인</strong> 설정을 변경하세요. 왼쪽 아래 버전을 클릭하거나 <strong>업데이트 확인…</strong> 항목을 선택하세요. 파란색 화살표는 업데이트가 있음을 의미합니다. <strong>나중에</strong> 버튼을 누르면 해당 버전의 자동 알림이 숨겨집니다.

드라이브를 사용 중이었다면 추출하고 다시 확인하세요. 빌드 중에는 새 연결이 일시 중지됩니다. <strong>계속</strong> 버튼을 누르기 전에 취소하면 앱과 서비스가 계속 실행됩니다.

> Homebrew가 아직 이전 버전을 제공하면 나중에 다시 시도하세요. 업데이트 전에 현재 빌드의 제거 패키지를 보관하세요.

드라이브를 추출하고 <strong>Homebrew로 업데이트</strong> 버튼을 클릭하세요. 빌드 후 <strong>계속</strong> 버튼을 누르면 서비스 등록이 해제되고 앱이 종료됩니다. 설치를 마치고 MountPoint를 다시 열어 권한을 확인하세요. Homebrew 또는 체크섬이 없으면 <strong>GitHub에서 보기</strong> 항목을 선택해 수동으로 설치하세요.

터미널에서 업데이트하려면 먼저 메뉴 막대에서 <strong>업데이트 준비</strong> 항목을 선택하세요. 설치를 마치고 MountPoint를 다시 여세요.

```sh
brew update
brew upgrade NeverStock/mountpoint/mountpoint
mountpoint-setup install
```

## 문제 해결

- macOS가 서비스를 차단하면 `local.mountpoint.sdaccess`의 전체 디스크 접근 권한만 확인하세요. 앱 자체에는 이 광범위한 권한이 필요하지 않습니다. 한 번만 승인하려면 <strong>승인 요청</strong> 버튼이 표시될 때 사용하세요.
- 두 드라이버 모두에 서비스가 응답했는지 확인할 수 없습니다. 설치 계정과 백그라운드 활동을 확인하세요. 업데이트 후 서비스를 다시 등록해야 할 수 있습니다.
- 볼륨을 마운트할 수 없습니다. 시스템 설정의 파일 시스템 확장 프로그램에서 fuse-t가 켜져 있는지 확인하세요.
- 쓰기 방지 상태입니다. Lock 스위치를 확인하세요.
- 디스크가 사용 중입니다. 디스크에서 연 파일을 닫고 다시 시도하세요.
- NTFS 검사에 실패했습니다. Windows가 최대 절전 모드라면 완전히 종료하세요. Windows에서 디스크를 검사한 후 안전하게 꺼내세요.
- 쓰기 완료를 확인하기 전에 연결이 끊겼습니다. 다시 연결한 후 최근 파일을 확인하세요.

## MountPoint 삭제

드라이브를 추출하고 메뉴 막대에서 <strong>제거 준비</strong> 항목을 선택하세요. `mountpoint-setup remove` 명령을 실행하거나 해당 빌드의 제거 패키지를 여세요. 설치 프로그램에서 제거를 마친 뒤 아래 Homebrew 명령을 실행하세요. 공유 FUSE-T 구성 요소와 설정은 유지됩니다.

```sh
brew uninstall NeverStock/mountpoint/mountpoint
```

[MountPoint](../../README.md) / [GitHub](https://github.com/NeverStock/MountPoint/releases/latest) / [Homebrew](https://github.com/NeverStock/homebrew-mountpoint) / [BUILD.md](../../BUILD.md) / [SECURITY.md](../../SECURITY.md) / [Linux / ZFS](../../src/Linux/README.md)
