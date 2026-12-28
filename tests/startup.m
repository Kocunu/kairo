#import <AppKit/AppKit.h>
#include <libproc.h>
#include <sys/resource.h>
#include <assert.h>
#include <mach/mach_time.h>

static double now(void) { return NSProcessInfo.processInfo.systemUptime; }

static BOOL visible(pid_t pid) {
    @autoreleasepool {
        NSArray *windows = CFBridgingRelease(CGWindowListCopyWindowInfo(
            kCGWindowListOptionOnScreenOnly|kCGWindowListExcludeDesktopElements,kCGNullWindowID));
        for (NSDictionary *window in windows) {
            if ([window[(id)kCGWindowOwnerPID] intValue] != pid ||
                [window[(id)kCGWindowLayer] intValue] != 0) continue;
            NSDictionary *r = window[(id)kCGWindowBounds];
            if ([r[@"Width"] intValue] > 300 && [r[@"Height"] intValue] > 300) return YES;
        }
        return NO;
    }
}

static struct rusage_info_v2 sample(pid_t pid) {
    struct rusage_info_v2 data;
    assert(!proc_pid_rusage(pid,RUSAGE_INFO_V2,(rusage_info_t *)&data));
    return data;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        assert(argc==2);
        NSFileManager *fm=NSFileManager.defaultManager;
        NSString *root=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        assert([fm createDirectoryAtPath:root withIntermediateDirectories:NO attributes:nil error:nil]);
        // The optional fixture is a closed local SQLite snapshot and art cache
        // made by frames.py. Never point Kairo at the original library.
        NSString *fixture=NSProcessInfo.processInfo.environment[@"KAIRO_BENCH_FIXTURE"];
        if (fixture) {
            for (NSString *part in @[@"library.sqlite",@"Catalog"]) {
                NSString *source=[fixture stringByAppendingPathComponent:part];
                if ([fm fileExistsAtPath:source])
                    assert([fm copyItemAtPath:source toPath:[root stringByAppendingPathComponent:part] error:nil]);
            }
        }
        for (int i=0; i<6; i++) {
            NSTask *task=[NSTask new];
            task.executableURL=[NSURL fileURLWithPath:@(argv[1])];
            NSMutableDictionary *env=NSProcessInfo.processInfo.environment.mutableCopy;
            env[@"KAIRO_TEST_ROOT"]=root;
            task.environment=env;
            double start=now();
            assert([task launchAndReturnError:nil]);
            pid_t pid=task.processIdentifier;
            while (task.running && !visible(pid) && now()-start < 10) usleep(5000);
            if (!task.running || now()-start >= 10) {
                if (task.running) [task terminate];
                NSLog(@"No visible Kairo window detected");
                return 1;
            }
            printf("launch %d: %.2f ms\n",i,1000*(now()-start));
            [NSThread sleepForTimeInterval:i==5?2.0:0.35];
            if (i==5) {
                double before=now();
                struct rusage_info_v2 a=sample(pid);
                [NSThread sleepForTimeInterval:5];
                struct rusage_info_v2 b=sample(pid);
                double cpu=((b.ri_user_time-a.ri_user_time)+(b.ri_system_time-a.ri_system_time));
                mach_timebase_info_data_t scale;
                assert(mach_timebase_info(&scale)==KERN_SUCCESS);
                cpu *= (double)scale.numer/scale.denom;
                printf("RSS %.2f MiB, idle CPU %.2f%%\n",b.ri_resident_size/1048576.,cpu/1e7/(now()-before));
            }
            [task terminate];
            [task waitUntilExit];
        }
        assert([fm removeItemAtPath:root error:nil]);
    }
}
