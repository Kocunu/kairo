#import <Foundation/Foundation.h>

// Synchronous worker operations, except "credentials" which requires the main thread.
// info is local-only. fetch accepts a local cartridge path. It reads a fixed header,
// never sends paths, title IDs, cartridge contents or file hashes over the network.
// Callers choose which asset to use. No library rows are modified by this adapter.
NSString *KCatalog(NSString *root, NSString *tid, NSString *op, NSString *value);
