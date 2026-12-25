# MountPoint 1.3.0 — Kullanım kılavuzu

[Deutsch](de.md) / [English](../guide.md) / [Español](es.md) / [Français](fr.md) / [Italiano](it.md) / [Polski](pl.md) / [Português](pt.md) / **Türkçe** / [Русский](ru.md) / [Українська](uk.md) / [Հայերեն](hy.md) / [हिन्दी](hi.md) / [简体中文](zh-Hans.md) / [繁體中文](zh-Hant.md) / [日本語](ja.md) / [한국어](ko.md)

MountPoint aynı anda tek bir birimi açar. Güvendiğiniz bir diskle başlayın ve önemli dosyalarınızı yedekleyin.

## Kurulum

Apple çipli, macOS 26 veya daha yenisini çalıştıran bir Mac gerekir. [Homebrew](https://brew.sh/) ve Apple komut satırı araçlarını kurun. Birkaç GB boş alan ayırın ve Terminal’de şu komutları çalıştırın.

```sh
brew tap NeverStock/mountpoint
brew install NeverStock/mountpoint/mountpoint
brew test NeverStock/mountpoint/mountpoint
mountpoint-setup install
```

Kurulumu MountPoint’i kullanacağınız hesapta tamamlayın. `mountpoint-setup path` komutunu çalıştırın ve iki paketi de Homebrew dışında saklayın. Kaldırmak için aynı derlemeye ait paket gerekir.

> Homebrew paketleri Mac’inizde oluşturur. Paketlerde Developer ID imzası ve Apple noter onayı yoktur.

## İlk açılış

1. Uygulamalar’dan MountPoint’i açın. Yeniden ayarlamak için menü çubuğundaki simgeye tıklayıp **MountPoint ayarları** seçeneğini seçin.
2. Giriş Öğeleri ve Genişletmeler → Dosya Sistemi Genişletmeleri’nde fuse-t’yi açıp tekrar denetleyin.
3. FUSE-T açılırsa başlamasını bekleyin. İstendiğinde yalnızca `6DY7Z4SVDZ.org.fuset.fskit-srv` içindeki `s` klasörünü seçin. Klasör yoksa adını ve konumunu değiştirmeden **Yarat** düğmesine tıklayın.
4. Her oturumu onaylamak için **Her seferinde sor**, her seferinde parola girmemek için **Servisi aç** seçeneğini kullanın. Servis için **Giriş Öğeleri** altında MountPoint’in arka planda çalışmasına izin verip **Yeniden denetle** düğmesine tıklayın.

> macOS yerel NTFS birimini ağ birimi olarak görebilir. Bu izin diğer ağ birimlerini de kapsar.

## Finder’da çalışma

Diski takın ve birimi seçin. NTFS için diskteki dosyaları kapatın, **Yazmayı aç** düğmesine tıklayıp onaylayın. Kaydetmeden önce **Okuma ve yazma** durumunu bekleyin. **Finder’da göster** düğmesine tıklayın veya Finder’da ⇧⌘C tuşlarına basın.

**Okuma ve yazma** görünüyorsa Finder’da Konumlar altında birimi açın. Dosyaları kopyalayın veya başka uygulamalardan kaydedin. macOS normalde NTFS disklerini salt okunur açar.

**ext2 / ext3 / ext4 / Btrfs / XFS / ZFS**

Önce **Salt okunur** modunu kullanın. Yazma desteği deneyseldir. Tek veri bölümü kullanın. Btrfs tek aygıt, ZFS ise tek dosya sistemli, sağlıklı ve şifrelenmemiş bir havuz gerektirir. LUKS, LVM ve disk dizileri desteklenmez.

## Otomatik bağlama

İlk kurulumda elle bağlantı seçilidir. Otomatik bağlantı için uygulama çalışmalı ve servis erişilebilir olmalıdır. Servis tek başına yazmayı açmaz.

Otomatik yazmayı yalnızca güvendiğiniz bir birim için açmak üzere aşağıdaki ayarları kullanın. **Okuma ve yazma** saptanmış ayar olursa yeni diskleri de kapsar.

1. **Bağlandığında** → **Elle**
2. **Bu birim için** → **Okuma ve yazma** → **Kaydet**

**İstisnalar**

Bu birimlerin ayrı ayarları var. Bir istisnayı silmek için “Saptanmışı kullan” seçeneğini kullanın. Değişiklikler sonraki bağlantıda geçerli olur.

Pencereyi kapattığınızda MountPoint menü çubuğunda kalır. Arka planda başlatmak için **MountPoint’i başlat** → **Oturum açınca**, sistem dilini kullanmak için **Dil** → **macOS dili** yolunu izleyin.

## Güvenli çıkarma

Dosyaları kapatın. Finder’da ⏏ simgesine veya MountPoint’te **Çıkar** düğmesine tıklayın. **Diski çıkarabilirsiniz** iletisini bekleyin. Birim salt okunur olarak yeniden görünürse tekrar çıkarın. Başka bölümler bağlıysa Disk İzlencesi’nde tüm aygıtı çıkarın.

## Güncellemeler

MountPoint çalışırken GitHub’daki kararlı sürümleri her gün denetler. Menü çubuğundan **Her gün güncellemeleri denetle** ayarını değiştirebilirsiniz. Sol alttaki sürüme tıklayın veya **Güncellemeleri denetle…** seçeneğini kullanın. Mavi ok güncellemeyi gösterir. **Daha sonra** bu sürümün otomatik bildirimini gizler.

Etkin diski çıkarıp yeniden denetleyin. Derleme sırasında yeni bağlantılar duraklatılır. **Sürdür** düğmesine basmadan önce iptal ederseniz uygulama ve servis çalışmaya devam eder.

> Homebrew hâlâ eski sürümü sunuyorsa daha sonra tekrar deneyin. Güncellemeden önce mevcut kaldırma paketini saklayın.

Diskleri çıkarın ve **Homebrew ile güncelle** seçeneğini kullanın. Derleme bitince **Sürdür** servis kaydını siler ve uygulamayı kapatır. Kurulumu bitirin, MountPoint’i açıp izinleri denetleyin. Homebrew veya sağlama toplamı yoksa elle kurulum için **GitHub’da görüntüle** seçeneğini kullanın.

Terminal’den güncellemek için önce menü çubuğundan **Güncellemeye hazırla** seçeneğini seçin. Kurulumu tamamlayıp MountPoint’i yeniden açın.

```sh
brew update
brew upgrade NeverStock/mountpoint/mountpoint
mountpoint-setup install
```

## Sorun giderme

- macOS servisi engellerse yalnızca `local.mountpoint.sdaccess` için Tam Disk Erişimi’ni denetleyin. Uygulamanın bu geniş izne ihtiyacı yoktur. Tek oturum için varsa **İzin iste** seçeneğini kullanın.
- Servis her iki sürücüye de yanıt vermedi. Yükleme hesabını ve arka plan etkinliğini denetleyin. Güncellemeden sonra servisi tekrar kaydetmeniz gerekebilir.
- Birim bağlanamadı. Sistem Ayarları’nda Dosya Sistemi Genişletmeleri altında fuse-t’nin açık olduğunu doğrulayın.
- Disk yazmaya karşı korumalı. Lock anahtarını denetleyin.
- Disk kullanımda. Diskte açık olan dosyaları kapatıp tekrar deneyin.
- NTFS denetimi başarısız. Windows hazırda bekletildiyse tamamen kapatın. Diski Windows’ta denetleyip güvenle çıkarın.
- Yazma doğrulanmadan bağlantı kesildi. Diski yeniden bağlayınca son dosyaları denetleyin.

## MountPoint’i kaldırma

Diskleri çıkarıp menü çubuğundan **Kaldırmaya hazırla** seçeneğini seçin. `mountpoint-setup remove` komutunu çalıştırın veya ilgili kaldırma paketini açın. Aşağıdaki Homebrew komutunu çalıştırmadan önce kaldırma işlemini tamamlayın. Paylaşılan FUSE-T bileşenleri ve ayarlar korunur.

```sh
brew uninstall NeverStock/mountpoint/mountpoint
```

[MountPoint](../../README.md) / [GitHub](https://github.com/NeverStock/MountPoint/releases/latest) / [Homebrew](https://github.com/NeverStock/homebrew-mountpoint) / [BUILD.md](../../BUILD.md) / [SECURITY.md](../../SECURITY.md) / [Linux / ZFS](../../src/Linux/README.md)
