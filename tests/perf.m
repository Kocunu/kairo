#import <AppKit/AppKit.h>
#import "../native/cloud.h"
#include <assert.h>

extern NSString *KPack(NSString *,NSString *);
extern NSString *KUnpack(NSString *,NSString *);
extern size_t kairo_request(const void *, size_t);
extern void kairo_read(void *, size_t);
extern uint8_t kairo_image(const void *, size_t, void *, size_t);

static double now(void) { return NSProcessInfo.processInfo.systemUptime * 1000; }
static void check(NSString *error) {
    if (error) { NSLog(@"%@",error); exit(1); }
}

int main(void) {
    @autoreleasepool {
        NSFileManager *fm = NSFileManager.defaultManager;
        NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        assert([fm createDirectoryAtPath:root withIntermediateDirectories:NO attributes:nil error:nil]);
        NSString *data = [root stringByAppendingPathComponent:@"data"];
        assert([fm createDirectoryAtPath:data withIntermediateDirectories:NO attributes:nil error:nil]);
        NSString *save = [data stringByAppendingPathComponent:@"save"];
        assert([[NSMutableData dataWithLength:1<<20] writeToFile:save atomically:YES]);
        NSString *scan = [root stringByAppendingPathComponent:@"scan"];
        assert([fm createDirectoryAtPath:scan withIntermediateDirectories:NO attributes:nil error:nil]);
        for (int i=0; i<1000; i++) {
            NSString *file = [scan stringByAppendingPathComponent:[NSString stringWithFormat:@"%d.3ds",i]];
            assert([fm createFileAtPath:file contents:nil attributes:nil]);
        }
        NSData *query = [[@"scan\t" stringByAppendingString:scan] dataUsingEncoding:NSUTF8StringEncoding];
        NSBitmapImageRep *image = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
            pixelsWide:512 pixelsHigh:512 bitsPerSample:8 samplesPerPixel:3 hasAlpha:NO
            isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:1536 bitsPerPixel:24];
        memset(image.bitmapData,0x70,512*1536);
        NSData *png = [image representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
        NSMutableData *out = [NSMutableData dataWithLength:384*384*4];
        for (int rep=0; rep<6; rep++) @autoreleasepool {
            NSString *base = [root stringByAppendingPathComponent:@(rep).stringValue];
            NSString *pack = [base stringByAppendingPathComponent:@"local"];
            NSString *remote = [base stringByAppendingPathComponent:@"replica"];
            NSString *cached = [base stringByAppendingPathComponent:@"cache"];
            double start = now();
            check(KPack(data,pack));
            NSString *hash = KSHA256(pack);
            check(KPublish(pack,remote));
            check(KStage(remote,cached,hash));
            check(KUnpack(cached,[base stringByAppendingPathComponent:@"restored"]));
            double sync = now()-start;
            start = now();
            size_t n = kairo_request(query.bytes,query.length);
            NSMutableData *list = [NSMutableData dataWithLength:n];
            kairo_read(list.mutableBytes,n);
            double scanMs = now()-start;
            assert([[[[NSString alloc] initWithData:list encoding:NSUTF8StringEncoding] componentsSeparatedByString:@"\n"] count]==1000);
            NSMutableArray<NSData *> *keys = [NSMutableArray array];
            for (int i=0; i<20; i++) {
                NSString *path = [base stringByAppendingPathComponent:[NSString stringWithFormat:@"%d.png",i]];
                assert([png writeToFile:path atomically:YES]);
                [keys addObject:[path dataUsingEncoding:NSUTF8StringEncoding]];
            }
            start = now();
            while (keys.count) {
                for (NSData *key in keys.copy)
                    if (kairo_image(key.bytes,key.length,out.mutableBytes,out.length)) [keys removeObject:key];
                assert(now()-start < 10000);
                if (keys.count) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.001]];
            }
            printf("%.3f %.3f %.3f\n",scanMs,sync,now()-start);
        }
        assert([fm removeItemAtPath:root error:nil]);
    }
}
