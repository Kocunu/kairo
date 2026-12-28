// Read-only 3DS cartridge header and embedded SMDH artwork. No key or decryption support.
#import <AppKit/AppKit.h>
#import <fcntl.h>
#import <sys/stat.h>
#import <unistd.h>

static uint32_t word32(const uint8_t *p) {
    return p[0] | p[1] << 8 | p[2] << 16 | (uint32_t)p[3] << 24;
}

static void writeIcon(int fd, off_t base, NSString *output) {
    uint8_t entries[512], smdh[0x36c0];
    if (pread(fd, entries, sizeof entries, base) != sizeof entries) return;
    for (int i = 0; i < 10; ++i) {
        const uint8_t *p = entries + i * 16;
        if (memcmp(p, "icon\0\0\0", 8) || word32(p + 12) < sizeof smdh) continue;
        if (pread(fd, smdh, sizeof smdh, base + 512 + word32(p + 8)) != sizeof smdh ||
            memcmp(smdh, "SMDH", 4)) return;

        NSBitmapImageRep *image = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
            pixelsWide:48 pixelsHigh:48 bitsPerSample:8 samplesPerPixel:3 hasAlpha:NO
            isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:144 bitsPerPixel:24];
        uint8_t *rgb = image.bitmapData;
        if (!rgb) return;
        // The large icon is tiled into 8x8 RGB565 blocks in Morton order.
        for (int y = 0; y < 48; ++y) {
            for (int x = 0; x < 48; ++x) {
                int pixel = ((y / 8) * 6 + x / 8) * 64;
                for (int bit = 0; bit < 3; ++bit) {
                    pixel += ((x >> bit) & 1) << (bit * 2);
                    pixel += ((y >> bit) & 1) << (bit * 2 + 1);
                }
                const uint8_t *pair = smdh + 0x24c0 + 2 * pixel;
                int value = pair[0] + (pair[1] << 8);
                *rgb++ = (value >> 11) * 255 / 31;
                *rgb++ = ((value >> 5) & 63) * 255 / 63;
                *rgb++ = (value & 31) * 255 / 31;
            }
        }
        NSData *png = [image representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
        [png writeToFile:output options:NSDataWritingWithoutOverwriting error:nil];
        return;
    }
}

NSString *KROM(NSString *path, NSString *pngPath) {
    if (!path.length) return nil;
    int fd = open(path.fileSystemRepresentation, O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW);
    if (fd < 0) return nil;
    NSString *titleID = nil;
    struct stat st;
    uint8_t header[512];
    if (fstat(fd, &st) == 0 && S_ISREG(st.st_mode) &&
        pread(fd, header, sizeof header, 0) == sizeof header) {
        off_t base = !memcmp(header + 0x100, "NCSD", 4) ? 512LL * word32(header + 0x120) : 0;
        if (pread(fd, header, sizeof header, base) == sizeof header &&
            !memcmp(header + 0x100, "NCCH", 4)) {
            uint32_t hi = word32(header + 0x11c), lo = word32(header + 0x118);
            if (hi || lo) titleID = [NSString stringWithFormat:@"%08x%08x", hi, lo];
            uint32_t units = word32(header + 0x1a0);
            if (units && pngPath.length) writeIcon(fd, base + 512LL * units, pngPath);
        }
    }
    close(fd);
    return titleID;
}
