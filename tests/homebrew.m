#import "cloud.h"
#import <assert.h>
int main(void) {
 @autoreleasepool {
  NSString *folder = [@"~/Library/Mobile Documents/com~apple~CloudDocs" stringByExpandingTildeInPath];
  NSString *name=[@"Kairo-Test-" stringByAppendingString:NSUUID.UUID.UUIDString];
  NSString *root=[folder stringByAppendingPathComponent:name];
  NSString *local=[NSFileManager.defaultManager.currentDirectoryPath stringByAppendingPathComponent:@"build/Kairo-Test-homebrew"];
  NSString *source=[local stringByAppendingPathComponent:@"pong.3dsx"];
  NSString *hash=KSHA256(source);
  NSString *dst=[root stringByAppendingPathComponent:[NSString stringWithFormat:@"Games/%@/Game/pong.3dsx",hash]];
  NSString *cache=[local stringByAppendingPathComponent:[name stringByAppendingString:@".3dsx"]];
  assert([NSFileManager.defaultManager isUbiquitousItemAtURL:[NSURL fileURLWithPath:folder]]);
  assert([hash isEqual:@"5a348d2a6c8281c17fac41132308db9f92107f6f9f1b76ca929c5e525f13ac20"]);
  assert(!KPublish(source,dst));
  NSLog(@"%@ %@ %@",name,hash,KStatus(dst));
  for (int i=0;i<60 && ![KStatus(dst) isEqual:@"Upload bestätigt"];i++) [NSThread sleepForTimeInterval:1];
  NSLog(@"%@",KStatus(dst)); assert([KStatus(dst) isEqual:@"Upload bestätigt"]);
  assert([NSFileManager.defaultManager evictUbiquitousItemAtURL:[NSURL fileURLWithPath:dst] error:nil]);
  for (int i=0;i<20 && ![KStatus(dst) isEqual:@"Nur in iCloud"];i++) [NSThread sleepForTimeInterval:.5];
  NSLog(@"%@",KStatus(dst)); assert([KStatus(dst) isEqual:@"Nur in iCloud"]);
  double t=NSProcessInfo.processInfo.systemUptime;
  assert(!KStage(dst,cache,hash)); assert([KSHA256(cache) isEqual:hash]);
  NSLog(@"PASS %.3f ms %llu bytes",(NSProcessInfo.processInfo.systemUptime-t)*1000,[NSFileManager.defaultManager attributesOfItemAtPath:cache error:nil].fileSize);
 }
}
