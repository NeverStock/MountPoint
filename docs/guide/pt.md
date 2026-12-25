# MountPoint 1.3.0 — Guia do usuário

[Deutsch](de.md) / [English](../guide.md) / [Español](es.md) / [Français](fr.md) / [Italiano](it.md) / [Polski](pl.md) / **Português** / [Türkçe](tr.md) / [Русский](ru.md) / [Українська](uk.md) / [Հայերեն](hy.md) / [हिन्दी](hi.md) / [简体中文](zh-Hans.md) / [繁體中文](zh-Hant.md) / [日本語](ja.md) / [한국어](ko.md)

O MountPoint abre um volume por vez. Comece com um disco confiável e faça uma cópia de segurança dos arquivos importantes.

## Instalação

Use um Mac com chip da Apple e macOS 26 ou posterior. Instale o [Homebrew](https://brew.sh/) e as ferramentas de linha de comando da Apple. Reserve alguns GB e execute estes comandos no Terminal.

```sh
brew tap NeverStock/mountpoint
brew install NeverStock/mountpoint/mountpoint
brew test NeverStock/mountpoint/mountpoint
mountpoint-setup install
```

Conclua a instalação na conta que usará o MountPoint. Execute `mountpoint-setup path` e salve os dois pacotes fora do Homebrew. A remoção exige o pacote da mesma compilação.

> O Homebrew gera os pacotes no seu Mac. Eles não têm assinatura Developer ID nem autenticação notarial da Apple.

## Primeiro uso

1. Abra o MountPoint em Aplicativos. Para repetir a configuração, clique no ícone na barra de menus e escolha **Configurar o MountPoint**.
2. Ative fuse-t em Itens de Início e Extensões → Extensões do Sistema de Arquivos e verifique de novo.
3. Se o FUSE-T abrir, aguarde a inicialização. Quando solicitado, selecione apenas a pasta `s` em `6DY7Z4SVDZ.org.fuset.fskit-srv`. Se ela não existir, mantenha o nome e o local sugeridos e clique em **Criar**.
4. Escolha **Perguntar sempre** para aprovar cada sessão ou **Ativar serviço** para não digitar a senha toda vez. Para usar o serviço, permita a atividade do MountPoint em segundo plano em **Itens de Início** e clique em **Verificar de novo**.

> O macOS pode tratar o volume NTFS local como um volume de rede. A permissão vale também para outros volumes de rede.

## Trabalhar no Finder

Conecte o disco e selecione o volume. Para NTFS, feche os arquivos do disco, clique em **Ativar gravação** e confirme. Antes de salvar, aguarde o status **Leitura e gravação**. Clique em **Mostrar no Finder** ou pressione ⇧⌘C no Finder.

Se já aparecer **Leitura e gravação**, abra o volume em Locais no Finder. Copie arquivos ou salve-os de outro app. Normalmente o macOS abre discos NTFS só para leitura.

**ext2 / ext3 / ext4 / Btrfs / XFS / ZFS**

Comece com **Só leitura**. A gravação é experimental. Use uma única partição de dados. O Btrfs exige um só dispositivo e o ZFS exige um pool íntegro, sem criptografia, com um só sistema de arquivos. Não há suporte para LUKS, LVM ou conjuntos de discos.

## Conexão automática

O modo inicial é manual. A conexão automática exige o app em execução e o serviço disponível. O serviço sozinho não ativa a gravação.

Use os ajustes abaixo para ativar a gravação automática em apenas um volume confiável. A opção geral **Leitura e gravação** também se aplica a discos novos.

1. **Ao conectar** → **Manualmente**
2. **Para este volume** → **Leitura e gravação** → **Salvar**

**Exceções**

Estes volumes têm ajustes próprios. Escolha “Usar padrão” para remover uma exceção. As alterações valem a partir da próxima conexão.

Ao fechar a janela, o MountPoint continua na barra de menus. Escolha **Iniciar MountPoint** → **Ao iniciar sessão** para iniciar em segundo plano e **Idioma** → **Como no macOS** para usar o idioma do sistema.

## Ejeção segura

Feche os arquivos. Clique em ⏏ no Finder ou em **Ejetar** no MountPoint. Aguarde a mensagem **Pode remover o disco**. Se o volume reaparecer apenas para leitura, ejete-o novamente. Se houver outras partições ativas, ejete o dispositivo inteiro no Utilitário de Disco.

## Atualizações

Enquanto estiver aberto, o MountPoint procura versões estáveis no GitHub diariamente. Ajuste **Buscar atualizações diariamente** na barra de menus. Clique na versão no canto inferior esquerdo ou escolha **Buscar atualizações…**. A seta azul indica uma atualização. A opção **Mais tarde** oculta o aviso automático dessa versão.

Se um disco estava em uso, ejete-o e verifique novamente. As novas conexões ficam pausadas durante a compilação. Se cancelar antes de clicar em **Continuar**, o app e o serviço continuarão ativos.

> Se o Homebrew ainda oferecer a versão anterior, tente mais tarde. Guarde o pacote de remoção atual antes de atualizar.

Ejete os discos e escolha **Atualizar com Homebrew**. Após a compilação, **Continuar** cancela o registro do serviço e fecha o app. Conclua a instalação, reabra o MountPoint e verifique as permissões. Se faltar o Homebrew ou a soma de verificação, escolha **Ver no GitHub** para instalar manualmente.

Para atualizar pelo Terminal, primeiro escolha **Preparar atualização** na barra de menus. Conclua a instalação e reabra o MountPoint.

```sh
brew update
brew upgrade NeverStock/mountpoint/mountpoint
mountpoint-setup install
```

## Solução de problemas

- Se o macOS bloquear o serviço, verifique o acesso total ao disco apenas para `local.mountpoint.sdaccess`. O app não precisa dessa permissão ampla. Para uma sessão, use **Solicitar acesso** se estiver disponível.
- O serviço não respondeu a ambos os drivers. Confira a conta de instalação e a atividade em segundo plano. Após atualizar, talvez seja preciso registrar o serviço de novo.
- Falha ao montar o volume. Confira se fuse-t está ativo nas extensões do sistema de arquivos nos Ajustes do Sistema.
- Disco protegido contra gravação. Confira a trava Lock.
- Disco em uso. Feche os arquivos abertos nele e tente de novo.
- Falha na verificação NTFS. Se o Windows estava em hibernação, desligue-o por completo. Verifique o disco no Windows e ejete-o com segurança.
- O disco foi desconectado antes da confirmação da gravação. Confira os arquivos recentes ao reconectar.

## Desinstalar o MountPoint

Ejete os discos e escolha **Preparar remoção** na barra de menus. Execute `mountpoint-setup remove` ou abra o pacote de remoção correspondente. Conclua a remoção no instalador antes de executar o comando do Homebrew abaixo. Os ajustes e os componentes compartilhados do FUSE-T serão mantidos.

```sh
brew uninstall NeverStock/mountpoint/mountpoint
```

[MountPoint](../../README.md) / [GitHub](https://github.com/NeverStock/MountPoint/releases/latest) / [Homebrew](https://github.com/NeverStock/homebrew-mountpoint) / [BUILD.md](../../BUILD.md) / [SECURITY.md](../../SECURITY.md) / [Linux / ZFS](../../src/Linux/README.md)
