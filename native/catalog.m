#import "catalog.h"
#import <AppKit/AppKit.h>
#import <Security/Security.h>
#import <ImageIO/ImageIO.h>
#import <CommonCrypto/CommonDigest.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

static NSString *text(id x) {
    if (![x isKindOfClass:NSString.class]) return @"";
    return [[[x componentsSeparatedByCharactersInSet:NSCharacterSet.controlCharacterSet]
             componentsJoinedByString:@" "] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
}

static NSArray *items(id x) { return [x isKindOfClass:NSArray.class] ? x : @[]; }
static NSDictionary *object(id x) { return [x isKindOfClass:NSDictionary.class] ? x : @{}; }
static NSDictionary *json(NSData *d) {
    return d ? object([NSJSONSerialization JSONObjectWithData:d options:0 error:NULL]) : @{};
}

static BOOL matches(NSString *s, NSString *pattern) {
    return [s rangeOfString:pattern options:NSRegularExpressionSearch].length==s.length && s.length;
}

static NSString *product(NSString *path, NSString *tid) {
    if (!path.isAbsolutePath) return nil;
    NSURL *url=[NSURL fileURLWithPath:path];
    NSString *status=nil;
    [url getResourceValue:&status forKey:NSURLUbiquitousItemDownloadingStatusKey error:NULL];
    if ([status isEqual:NSURLUbiquitousItemDownloadingStatusNotDownloaded]) return nil;
    int fd=open(path.fileSystemRepresentation,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC);
    if (fd<0) return nil;
    struct stat st;
    uint8_t bytes[512];
    BOOL ok=fstat(fd,&st)==0 && S_ISREG(st.st_mode) && pread(fd,bytes,sizeof bytes,0)==sizeof bytes;
    if (ok && !memcmp(bytes+0x100,"NCSD",4)) {
        uint32_t units;
        memcpy(&units,bytes+0x120,sizeof units);
        ok=pread(fd,bytes,sizeof bytes,512LL*CFSwapInt32LittleToHost(units))==sizeof bytes;
    }
    close(fd);
    if (!ok || memcmp(bytes+0x100,"NCCH",4) || memcmp(bytes+0x150,"CTR-P-",6)) return nil;
    uint64_t raw;
    memcpy(&raw,bytes+0x118,sizeof raw);
    if (![[NSString stringWithFormat:@"%016llx",CFSwapInt64LittleToHost(raw)] isEqual:tid]) return nil;
    NSString *code=[[NSString alloc] initWithBytes:bytes+0x156 length:4 encoding:NSASCIIStringEncoding];
    return matches(code,@"[A-Z0-9]{4}")?code:nil;
}

// Ephemeral system TLS, no cookies, no redirects and no unbounded response buffers.
@interface KCatalogTransfer : NSObject <NSURLSessionDataDelegate>
@property(nonatomic,strong) NSMutableData *data;
@property(nonatomic,strong) dispatch_semaphore_t done;
@property(nonatomic) NSInteger code;
@property(nonatomic) NSUInteger limit;
@end
@implementation KCatalogTransfer
- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)t willPerformHTTPRedirection:(NSHTTPURLResponse *)r
        newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))completion {
    completion(nil);
}
- (void)URLSession:(NSURLSession *)s dataTask:(NSURLSessionDataTask *)t didReceiveResponse:(NSURLResponse *)r
 completionHandler:(void (^)(NSURLSessionResponseDisposition))completion {
    self.code=[(NSHTTPURLResponse *)r statusCode];
    completion(self.code==200 && r.expectedContentLength<=(int64_t)self.limit ? NSURLSessionResponseAllow : NSURLSessionResponseCancel);
}
- (void)URLSession:(NSURLSession *)s dataTask:(NSURLSessionDataTask *)t didReceiveData:(NSData *)d {
    if (d.length>self.limit-self.data.length) { [t cancel]; return; }
    [self.data appendData:d];
}
- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)t didCompleteWithError:(NSError *)error {
    if (error || self.code!=200) self.data=nil;
    dispatch_semaphore_signal(self.done);
}
@end

static NSData *request(NSString *path,NSString *key,NSUInteger limit) {
    NSURL *url=[NSURL URLWithString:path];
    if (![url.scheme isEqual:@"https"] || url.user || url.password || url.port) return nil;
    if (![@[@"search.nintendo-europe.com",@"www.nintendo.com",@"art.gametdb.com",@"www.gametdb.com",
            @"www.steamgriddb.com",@"cdn2.steamgriddb.com",@"cdn.steamgriddb.com"] containsObject:url.host]) return nil;
    if (key && ![url.host isEqual:@"www.steamgriddb.com"]) return nil;
    static NSMutableSet *blocked;
    if (!blocked) blocked=[NSMutableSet new];
    if ([blocked containsObject:url.host]) return nil;
    [NSThread sleepForTimeInterval:key ? .55 : .18];
    NSMutableURLRequest *req=[NSMutableURLRequest requestWithURL:url];
    [req setValue:@"Kairo/0.2 (https://github.com/Kocunu/kairo)" forHTTPHeaderField:@"User-Agent"];
    if (key) [req setValue:[@"Bearer " stringByAppendingString:key] forHTTPHeaderField:@"Authorization"];
    KCatalogTransfer *transfer=[KCatalogTransfer new];
    transfer.data=[NSMutableData data]; transfer.limit=limit;
    transfer.done=dispatch_semaphore_create(0);
    NSURLSessionConfiguration *cfg=NSURLSessionConfiguration.ephemeralSessionConfiguration;
    cfg.HTTPCookieStorage=nil; cfg.URLCredentialStorage=nil; cfg.URLCache=nil;
    cfg.timeoutIntervalForRequest=5; cfg.timeoutIntervalForResource=12;
    NSURLSession *session=[NSURLSession sessionWithConfiguration:cfg delegate:transfer delegateQueue:nil];
    [[session dataTaskWithRequest:req] resume];
    long timedOut=dispatch_semaphore_wait(transfer.done,dispatch_time(DISPATCH_TIME_NOW,13*NSEC_PER_SEC));
    [session invalidateAndCancel];
    if (timedOut || transfer.code==429 || transfer.code==401 || transfer.code==403 || !transfer.code)
        [blocked addObject:url.host];
    return timedOut ? nil : transfer.data;
}

static NSString *asset(NSString *dir,NSString *url) {
    if (!url.length) return nil;
    NSData *encoded=[url dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(encoded.bytes,(CC_LONG)encoded.length,hash);
    NSMutableString *name=[NSMutableString string];
    for (unsigned i=0;i<16;++i) [name appendFormat:@"%02x",hash[i]];
    NSString *path=[dir stringByAppendingPathComponent:name];
    struct stat cached;
    if (lstat(path.fileSystemRepresentation,&cached)==0)
        return S_ISREG(cached.st_mode) && cached.st_size>0 ? name : nil;
    NSData *data=request(url,nil,18<<20);
    if (!data) return nil;
    CGImageSourceRef src=CGImageSourceCreateWithData((__bridge CFDataRef)data,NULL);
    if (!src) return nil;
    NSDictionary *meta=CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(src,0,NULL));
    unsigned long long w=[meta[(id)kCGImagePropertyPixelWidth] unsignedLongLongValue];
    unsigned long long h=[meta[(id)kCGImagePropertyPixelHeight] unsignedLongLongValue];
    BOOL ok=NO;
    if (w>=64 && h>=32 && w<=8192 && h<=8192 && w*h<=32000000 && CGImageSourceGetCount(src)==1) {
        NSDictionary *opts=@{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,(id)kCGImageSourceThumbnailMaxPixelSize:@64};
        CGImageRef preview=CGImageSourceCreateThumbnailAtIndex(src,0,(__bridge CFDictionaryRef)opts);
        if (preview) { ok=YES; CGImageRelease(preview); }
    }
    CFRelease(src);
    return ok && [data writeToFile:path options:NSDataWritingAtomic error:NULL]?name:nil;
}

static BOOL add(NSMutableDictionary *entry, NSString *dir,NSString *kind,NSString *url) {
    NSString *name=asset(dir,url);
    if (!name) return NO;
    NSMutableArray *names=[items(entry[kind]) mutableCopy];
    if (![names containsObject:name]) [names addObject:name];
    entry[kind]=names;
    return YES;
}

static NSArray *variants(NSDictionary *entry,NSString *dir,NSString *kind) {
    NSMutableArray *paths=[NSMutableArray new];
    for (id name in items(entry[kind])) {
        if (![name isKindOfClass:NSString.class] || !matches(name,@"[a-f0-9]{32}")) continue;
        NSString *path=[dir stringByAppendingPathComponent:name];
        struct stat st;
        if (lstat(path.fileSystemRepresentation,&st)==0 && S_ISREG(st.st_mode) && st.st_size>0)
            [paths addObject:path];
    }
    return paths;
}

static NSString *element(NSString *row,NSString *tag) {
    NSRange start=[row rangeOfString:[NSString stringWithFormat:@"<%@>",tag]];
    if (!row || start.location==NSNotFound) return @"";
    NSString *rest=[row substringFromIndex:NSMaxRange(start)];
    NSRange end=[rest rangeOfString:[NSString stringWithFormat:@"</%@>",tag]];
    if (end.location==NSNotFound) return @"";
    return [text([rest substringToIndex:end.location]) stringByReplacingOccurrencesOfString:@"&amp;" withString:@"&"];
}

// Cache the public English index locally. Read exactly one fixed member,
// bounded and streamed to memory. Never unpack arbitrary paths from the archive.
static NSString *gameIndex(NSString *root) {
    NSString *cache=[root stringByAppendingPathComponent:@"GameTDB-3ds.xml"];
    struct stat st;
    if (lstat(cache.fileSystemRepresentation,&st)==0 && (!S_ISREG(st.st_mode) || st.st_size>(24<<20))) return nil;
    if ([NSFileManager.defaultManager fileExistsAtPath:cache])
        return [NSString stringWithContentsOfFile:cache encoding:NSUTF8StringEncoding error:NULL];
    NSData *zip=request(@"https://www.gametdb.com/3dstdb.zip?LANG=EN",nil,6<<20);
    NSString *path=[root stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    if (!zip || ![zip writeToFile:path options:NSDataWritingWithoutOverwriting error:NULL]) return nil;
    NSTask *task=[NSTask new];
    task.executableURL=[NSURL fileURLWithPath:@"/usr/bin/unzip"];
    task.arguments=@[@"-p",path,@"3dstdb.xml"];
    task.standardInput=NSFileHandle.fileHandleWithNullDevice;
    task.standardError=NSFileHandle.fileHandleWithNullDevice;
    NSPipe *pipe=NSPipe.pipe; task.standardOutput=pipe;
    BOOL started=[task launchAndReturnError:NULL];
    if (!started) { [NSFileManager.defaultManager removeItemAtPath:path error:NULL]; return nil; }
    NSMutableData *xml=[NSMutableData data];
    NSFileHandle *read=pipe.fileHandleForReading;
    for (;;) {
        NSData *chunk=[read readDataOfLength:65536];
        if (!chunk.length) break;
        if (xml.length+chunk.length>(24<<20)) { [task terminate]; break; }
        [xml appendData:chunk];
    }
    [task waitUntilExit];
    [NSFileManager.defaultManager removeItemAtPath:path error:NULL];
    if (task.terminationStatus!=0) return nil;
    NSString *string=[[NSString alloc] initWithData:xml encoding:NSUTF8StringEncoding];
    if (![string containsString:@"<TDB3DS "]) return nil;
    [xml writeToFile:cache options:NSDataWritingAtomic error:NULL];
    return string;
}

static NSString *game(NSString *index,NSString *code) {
    if (!index.length) return @"";
    NSRange start=[index rangeOfString:[NSString stringWithFormat:@"<id>%@</id>",code]];
    if (start.location==NSNotFound) return @"";
    NSUInteger offset=NSMaxRange(start);
    NSRange end=[index rangeOfString:@"</game>" options:0 range:NSMakeRange(offset,index.length-offset)];
    if (end.location==NSNotFound || end.location-offset>65536) return @"";
    return [index substringWithRange:NSMakeRange(offset,end.location-offset)];
}

static NSString *compact(NSString *s) {
    return [[s.lowercaseString componentsSeparatedByCharactersInSet:NSCharacterSet.alphanumericCharacterSet.invertedSet] componentsJoinedByString:@""];
}

static NSString *region(NSString *code) {
    return @{@"P":@"Europa",@"E":@"USA",@"J":@"Japan",@"K":@"Korea",@"A":@"Weltweit"}[[code substringFromIndex:3]] ?: @"";
}

static void covers(NSMutableDictionary *entry,NSString *dir,NSString *code) {
    NSArray *markets=@{@"P":@[@"DE",@"EN"],@"E":@[@"US"],@"J":@[@"JA"],@"K":@[@"KO"]}[[code substringFromIndex:3]];
    for (NSString *market in markets) {
        add(entry,dir,@"covers",[NSString stringWithFormat:@"https://art.gametdb.com/3ds/coverHQ/%@/%@.jpg",market,code]);
    }
}

static void nintendo(NSMutableDictionary *entry,NSString *dir,NSString *code) {
    NSString *query=[@"CTRP" stringByAppendingString:code];
    NSString *url=[NSString stringWithFormat:@"https://search.nintendo-europe.com/de/select?q=product_code_ss:%@&fq=type:GAME&rows=10&wt=json",query];
    NSDictionary *reply=json(request(url,nil,1<<20));
    NSArray *docs=items(object(reply[@"response"])[@"docs"]);
    if (docs.count!=1) return;
    NSDictionary *doc=object(docs.firstObject);
    if (![items(doc[@"product_code_ss"]) containsObject:query]) return;
    NSString *title=text(doc[@"title"]);
    if (!title.length || (text(entry[@"title"]).length && ![compact(text(entry[@"title"])) isEqual:compact(title)])) return;
    if (!text(entry[@"title"]).length) entry[@"title"]=title;
    if (!text(entry[@"publisher"]).length) entry[@"publisher"]=text(doc[@"publisher"]);
    if (!text(entry[@"developer"]).length) entry[@"developer"]=text(doc[@"developer"]);
    NSString *date=text(doc[@"pretty_date_s"]);
    if ([entry[@"region"] isEqual:@"Europa"] && date.length==10) entry[@"year"]=[date substringFromIndex:6];
    NSMutableArray *genres=[NSMutableArray array];
    for (id genre in items(doc[@"pretty_game_categories_txt"])) if (text(genre).length) [genres addObject:text(genre)];
    if (genres.count) entry[@"genre"]=[genres componentsJoinedByString:@" · "];
    entry[@"summary"]=[text(doc[@"product_catalog_description_s"]) stringByReplacingOccurrencesOfString:@"''" withString:@"\""];
    if ([doc[@"players_to"] isKindOfClass:NSNumber.class]) {
        NSInteger count=[doc[@"players_to"] integerValue];
        if (count>0) entry[@"mode"]=count==1 ? @"Einzelspieler" : [NSString stringWithFormat:@"1–%ld Spieler",(long)count];
    }
    entry[@"source"]=@"Nintendo EU · GameTDB";
    for (NSString *field in @[@"image_url_h2x1_s",@"image_url_sq_s"]) {
        NSString *original=[text(doc[field]) stringByReplacingOccurrencesOfString:@"_image500w" withString:@""];
        if (![original hasPrefix:@"https://www.nintendo.com/eu/"]) continue;
        BOOL wide=[field isEqual:@"image_url_h2x1_s"];
        if (!add(entry,dir,wide?@"heroes":@"covers",original) && !wide) add(entry,dir,@"covers",text(doc[field]));
    }
    NSString *route=text(doc[@"url"]);
    if (![route hasPrefix:@"/de-de/Spiele/Nintendo-3DS-Spiele/"]) return;
    NSData *page=request([@"https://www.nintendo.com" stringByAppendingString:route],nil,4<<20);
    if (!page) return;
    NSString *html=[[NSString alloc] initWithData:page encoding:NSUTF8StringEncoding];
    if (!html) return;
    NSRegularExpression *screens=[NSRegularExpression regularExpressionWithPattern:@"'image_url': '(https://www[.]nintendo[.]com/eu/media/images/06_screenshots/[^']+)'" options:0 error:NULL];
    NSUInteger attempts=0;
    for (NSTextCheckingResult *hit in [screens matchesInString:html options:0 range:NSMakeRange(0,html.length)]) {
        add(entry,dir,@"screens",[html substringWithRange:[hit rangeAtIndex:1]]);
        if (++attempts==3) break;
    }
}

static NSString *credentials(void);
static NSString *grid(NSMutableDictionary *entry,NSString *dir);

NSString *KCatalog(NSString *root,NSString *tid,NSString *op,NSString *value) {
    if ([op isEqual:@"credentials"]) return credentials();
    if (!matches(tid,@"[0-9a-fA-F]{16}") || !root.isAbsolutePath) return @"";
    tid=tid.lowercaseString;
    NSString *base=[root stringByAppendingPathComponent:@"Catalog"];
    NSString *dir=[base stringByAppendingPathComponent:tid];
    NSString *file=[dir stringByAppendingPathComponent:@"index.json"];
    struct stat st;
    for (NSString *path in @[base,dir,file]) {
        if (lstat(path.fileSystemRepresentation,&st)==0 && S_ISLNK(st.st_mode)) return @"";
    }
    NSMutableDictionary *entry=[json([NSData dataWithContentsOfFile:file]) mutableCopy];
    if ([@[@"covers",@"heroes",@"logos",@"screens"] containsObject:op])
        return [variants(entry,dir,op) componentsJoinedByString:@"\n"];
    if ([op isEqual:@"selected"]) {
        // Imported choices are independent managed copies. Compare only regular
        // files in Artwork with variants in this title's local catalog.
        NSString *art=[root stringByAppendingPathComponent:@"Artwork"];
        if (![value.stringByDeletingLastPathComponent isEqual:art] || ![value.pathExtension isEqual:@"image"] ||
            lstat(art.fileSystemRepresentation,&st) || !S_ISDIR(st.st_mode) ||
            lstat(value.fileSystemRepresentation,&st) || !S_ISREG(st.st_mode) ||
            st.st_size<=0 || st.st_size>(18<<20)) return @"";
        for (NSString *kind in @[@"covers",@"heroes",@"logos",@"screens"]) {
            for (NSString *path in variants(entry,dir,kind)) {
                struct stat candidate;
                if (!lstat(path.fileSystemRepresentation,&candidate) && candidate.st_size==st.st_size &&
                    [NSFileManager.defaultManager contentsEqualAtPath:value andPath:path]) return path;
            }
        }
        return @"";
    }
    if ([op isEqual:@"info"]) {
        if (!entry.count) return @"";
        NSMutableArray *out=[NSMutableArray array];
        for (NSString *field in @[@"title",@"year",@"developer",@"publisher",@"genre",@"summary",@"region",@"covers",@"heroes",@"logos",@"source",@"screens",@"mode"]) {
            NSString *v=[entry[field] isKindOfClass:NSArray.class]?variants(entry,dir,field).firstObject:text(entry[field]);
            [out addObject:v ?: @""];
        }
        return [out componentsJoinedByString:@"\t"];
    }
    if (![op isEqual:@"fetch"] && ![op isEqual:@"refresh"]) return @"";
    if ([op isEqual:@"fetch"] && entry.count) return @"Metadaten im Cache";
    NSString *code=product(value,tid);
    if (!code && !value.length) code=text(entry[@"code"]);
    if (!matches(code,@"[A-Z0-9]{4}")) return @"Kein eindeutiger Produktcode";
    if (entry[@"code"] && ![code isEqual:entry[@"code"]]) return @"Produktcode weicht ab";
    if (![NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL])
        return @"Lokaler Katalog nicht verfügbar";
    NSString *index=gameIndex(base);
    NSString *row=game(index,code);
    NSString *title=element(row,@"title");
    if (!title.length && ![code hasSuffix:@"P"]) return @"Kein eindeutiger Treffer";
    if (title.length) {
        entry[@"title"]=title;
        entry[@"developer"]=element(row,@"developer");
        entry[@"publisher"]=element(row,@"publisher");
        entry[@"genre"]=element(row,@"genre");
        entry[@"source"]=@"GameTDB";
        NSRange year=[row rangeOfString:@"<date year=\"[0-9]{4}" options:NSRegularExpressionSearch];
        if (year.location!=NSNotFound) entry[@"year"]=[row substringWithRange:NSMakeRange(NSMaxRange(year)-4,4)];
    }
    entry[@"code"]=code;
    entry[@"region"]=region(code);
    NSString *prefix=[code substringToIndex:3];
    NSString *europe=[prefix stringByAppendingString:@"P"];
    NSString *us=[prefix stringByAppendingString:@"E"];
    covers(entry,dir,code);
    for (NSString *alt in @[europe,us]) {
        if ([alt isEqual:code]) continue;
        NSString *other=game(index,alt);
        if (!title.length || ![compact(element(other,@"title")) isEqual:compact(title)]) continue;
        if (![entry[@"developer"] length]) entry[@"developer"]=element(other,@"developer");
        covers(entry,dir,alt);
    }
    nintendo(entry,dir,europe);
    if (!text(entry[@"title"]).length) return @"Kein eindeutiger Treffer";
    NSString *result=[op isEqual:@"refresh"]?grid(entry,dir):@"Produktcode erkannt";
    NSData *manifest=[NSJSONSerialization dataWithJSONObject:entry options:0 error:NULL];
    if (![manifest writeToFile:file options:NSDataWritingAtomic error:NULL]) return @"Katalog nicht gespeichert";
    return result;
}

// Secret values never cross the Blood protocol or a worker argument.
static NSDictionary *keyQuery(void) {
    return @{(id)kSecClass:(id)kSecClassGenericPassword,
             (id)kSecAttrService:@"com.kocunu.kairo.artwork",
             (id)kSecAttrAccount:@"SteamGridDB"};
}
static OSStatus changeKey(NSString *value) {
    NSDictionary *query=keyQuery();
    if (!value) return SecItemDelete((__bridge CFDictionaryRef)query);
    NSData *encoded=[value dataUsingEncoding:NSUTF8StringEncoding];
    NSDictionary *change=@{(id)kSecValueData:encoded};
    OSStatus status=SecItemUpdate((__bridge CFDictionaryRef)query,(__bridge CFDictionaryRef)change);
    if (status!=errSecItemNotFound) return status;
    NSMutableDictionary *item=[query mutableCopy];
    [item addEntriesFromDictionary:change];
    item[(id)kSecAttrAccessible]=(id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly;
    return SecItemAdd((__bridge CFDictionaryRef)item,NULL);
}
static NSString *credentials(void) {
    if (!NSThread.isMainThread) return @"";
    NSAlert *prompt=[NSAlert new];
    prompt.messageText=@"SteamGridDB";
    prompt.informativeText=@"Den persönlichen API-Schlüssel findest du unter „Preferences“ auf steamgriddb.com. Er bleibt im macOS-Schlüsselbund. Beim Aktualisieren wird der öffentliche Katalogtitel an SteamGridDB gesendet.";
    NSSecureTextField *field=[[NSSecureTextField alloc] initWithFrame:NSMakeRect(0,0,350,28)];
    field.placeholderString=@"API-Schlüssel";
    prompt.accessoryView=field;
    prompt.window.initialFirstResponder=field;
    [prompt addButtonWithTitle:@"Speichern"];
    [prompt addButtonWithTitle:@"Abbrechen"];
    [prompt addButtonWithTitle:@"Schlüssel entfernen"];
    NSModalResponse response=[prompt runModal];
    if (response!=NSAlertFirstButtonReturn && response!=NSAlertThirdButtonReturn) return @"";
    BOOL remove=response==NSAlertThirdButtonReturn;
    NSString *value=remove?nil:[field.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!remove && !matches(value,@"[a-zA-Z0-9._~-]{12,256}")) return @"Ungültiges Schlüsselformat";
    OSStatus status=changeKey(value);
    if (status!=errSecSuccess && !(remove && status==errSecItemNotFound)) return @"Schlüsselbundzugriff fehlgeschlagen";
    return remove?@"Schlüssel entfernt":@"Schlüssel gespeichert";
}

static NSString *grid(NSMutableDictionary *entry,NSString *dir) {
    NSMutableDictionary *query=[keyQuery() mutableCopy];
    query[(id)kSecReturnData]=@YES;
    query[(id)kSecMatchLimit]=(id)kSecMatchLimitOne;
    CFTypeRef ref=NULL;
    OSStatus status=SecItemCopyMatching((__bridge CFDictionaryRef)query,&ref);
    if (status==errSecItemNotFound) return @"Metadaten aktualisiert";
    if (status!=errSecSuccess) return @"SteamGridDB · Schlüssel nicht verfügbar";
    NSString *key=[[NSString alloc] initWithData:CFBridgingRelease(ref) encoding:NSUTF8StringEncoding];
    if (!matches(key,@"[a-zA-Z0-9._~-]{12,256}")) return @"Schlüssel ungültig";
    NSString *prefix=@"https://www.steamgriddb.com/api/v2";
    NSString *title=text(entry[@"title"]);
    NSString *term=[title stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.alphanumericCharacterSet];
    if (!term.length) return @"Kein Titel";
    NSString *queryURL=[NSString stringWithFormat:@"%@/search/autocomplete/%@",prefix,term];
    NSDictionary *reply=json(request(queryURL,key,1<<20));
    if (![reply[@"success"] isEqual:@YES]) return @"SteamGridDB · Suche fehlgeschlagen";
    NSString *gameID=nil;
    for (id result in items(reply[@"data"])) {
        NSDictionary *record=object(result);
        if (![compact(text(record[@"name"])) isEqual:compact(title)]) continue;
        if (![record[@"id"] isKindOfClass:NSNumber.class]) continue;
        NSString *candidate=[record[@"id"] stringValue];
        if (!matches(candidate,@"[0-9]{1,14}")) continue;
        if (gameID) return @"SteamGridDB · Mehrere mögliche Treffer";
        gameID=candidate;
    }
    if (!gameID) return @"SteamGridDB · Kein eindeutiger Treffer";
    NSUInteger downloaded=0;
    for (NSString *group in @[@"grids",@"heroes",@"logos"]) {
        BOOL cover=[group isEqual:@"grids"];
        NSString *dimensions=cover?@"&dimensions=600x900,660x930":@"";
        NSString *url=[NSString stringWithFormat:@"%@/%@/game/%@?types=static&nsfw=false&humor=false&epilepsy=false&limit=3%@",prefix,group,gameID,dimensions];
        NSDictionary *payload=json(request(url,key,2<<20));
        if (![payload[@"success"] isEqual:@YES]) continue;
        NSUInteger count=0;
        for (id asset in items(payload[@"data"])) {
            if (++count>3) break;
            NSDictionary *details=object(asset);
            if ([items(details[@"tags"]) containsObject:@"nsfw"] || [details[@"nsfw"] isEqual:@YES]) continue;
            NSString *location=text(details[@"url"]);
            if (![location hasPrefix:@"https://cdn2.steamgriddb.com/"] &&
                ![location hasPrefix:@"https://cdn.steamgriddb.com/"]) continue;
            if (add(entry,dir,cover?@"covers":group,location)) ++downloaded;
        }
    }
    if (!downloaded) return @"SteamGridDB · Keine neuen Bilder";
    entry[@"source"]=@"Nintendo EU · GameTDB · SteamGridDB";
    return @"Artworks aktualisiert";
}

// Share the worker's bounded transport and ImageIO validation across providers.
// The Switch adapter sends only verified numeric title IDs to Nintendo.
NSData *KSwitchJSON(NSString *url) { return request(url,nil,1<<20); }
NSString *KSwitchImage(NSString *dir,NSString *url) { return asset(dir,url); }
