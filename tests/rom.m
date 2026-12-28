#import <AppKit/AppKit.h>
#import <assert.h>

NSString *KROM(NSString *, NSString *);

int main(void) {
    @autoreleasepool {
        NSFileManager *fm = NSFileManager.defaultManager;
        NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        assert([fm createDirectoryAtPath:dir withIntermediateDirectories:NO attributes:nil error:nil]);
        NSString *rom = [dir stringByAppendingPathComponent:@"test.3ds"];
        NSString *icon = [dir stringByAppendingPathComponent:@"test.png"];
        assert(!KROM(rom,icon));
        assert(!KROM(dir,icon));
        NSMutableData *data = [NSMutableData dataWithLength:0x4000];
        uint8_t *b = data.mutableBytes;
        memcpy(b + 0x100, "NCSD", 4);
        b[0x120] = 1;
        memcpy(b + 0x300, "NCCH", 4);
        b[0x318] = 0xfe;
        b[0x31e] = 4;
        b[0x3a0] = 1;
        memcpy(b + 0x400, "icon", 4);
        b[0x40c] = 0xc0;
        b[0x40d] = 0x36;
        memcpy(b + 0x600, "SMDH", 4);
        b[0x600 + 0x24c0 + 1] = 0xf8;
        assert([data writeToFile:rom atomically:YES]);
        assert([KROM(rom,icon) isEqual:@"00040000000000fe"]);
        NSBitmapImageRep *image = [NSBitmapImageRep imageRepWithData:[NSData dataWithContentsOfFile:icon]];
        assert(image.pixelsWide == 48 && image.pixelsHigh == 48);
        assert([image colorAtX:0 y:0].redComponent > 0.99);
        assert([image colorAtX:1 y:0].redComponent < 0.01);
        NSData *custom = [@"keep" dataUsingEncoding:NSUTF8StringEncoding];
        assert([custom writeToFile:icon atomically:YES]);
        assert([KROM(rom,icon) isEqual:@"00040000000000fe"]);
        assert([[NSData dataWithContentsOfFile:icon] isEqual:custom]);
        assert([[data subdataWithRange:NSMakeRange(512,512)] writeToFile:rom atomically:YES]);
        assert([KROM(rom,icon) isEqual:@"00040000000000fe"]);
        assert([[data subdataWithRange:NSMakeRange(0,511)] writeToFile:rom atomically:YES]);
        assert(!KROM(rom,icon));
        assert([fm removeItemAtPath:dir error:nil]);
        puts("ROM metadata and icon tests passed");
    }
}
