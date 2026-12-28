#import <Foundation/Foundation.h>

// Synchronous worker-thread operations. Use absolute paths.
// Nil means success except for KStatus (always text) and KSHA256 (nil means failure).
NSString *KStage(NSString *source, NSString *dest, NSString *expectedSHA256);
NSString *KPublish(NSString *source, NSString *dest);
NSString *KStatus(NSString *path);
NSString *KSHA256(NSString *path);
NSString *KFetch(NSString *source);

// Called only on workers. parts = storage, operation, provider folder,
// content ID, source, expected cache path and operation-specific value.
NSString *KStorage(NSString *root, NSArray<NSString *> *parts);
NSString *KPublishVerified(NSString *source, NSString *dest, NSString *expectedSHA256);
extern void KProgress(NSString *message);
