#import <Foundation/Foundation.h>

// Synchronous worker-thread operations. Use absolute paths.
// Nil means success except for KStatus (always text) and KSHA256 (nil means failure).
NSString *KStage(NSString *source, NSString *dest, NSString *expectedSHA256);
NSString *KPublish(NSString *source, NSString *dest);
NSString *KStatus(NSString *path);
NSString *KSHA256(NSString *path);
NSString *KFetch(NSString *source);
