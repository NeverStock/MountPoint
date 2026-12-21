int publish_volume(int fd, const char *base, int readonly);
int open_volume(const char *disk, unsigned long long token, unsigned long long length, int readonly, int service);
int guest_status(const char *disk);
