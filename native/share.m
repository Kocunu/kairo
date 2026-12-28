#import "cloud.h"
#import <CommonCrypto/CommonDigest.h>
#import <ImageIO/ImageIO.h>
#include <sys/stat.h>

extern BOOL KSafePath(NSString *);
#define FM NSFileManager.defaultManager
static NSString *const invalid=@"Bibliotheksdaten nicht verifiziert";
static NSString *const missing=@"Versionsverlauf unvollständig";
static NSString *const forked=@"Synchronisationskonflikt";
static NSString *const blocked=@"Abweichende Version · Zuerst Vorschau prüfen";
static NSString *const unsafe=@"Unzulässige Freigabe";
static NSString *join(NSString *a,NSString *b){return [a stringByAppendingPathComponent:b];}
static BOOL clean(NSString *s) {
    return s.isAbsolutePath && ![s.pathComponents containsObject:@".."] &&
        ![s.pathComponents containsObject:@"."] &&
        [s rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location==NSNotFound && KSafePath(s);
}
static BOOL under(NSString *path,NSString *parent) {
    return [path.stringByResolvingSymlinksInPath.lowercaseString
        hasPrefix:[parent.stringByResolvingSymlinksInPath.lowercaseString stringByAppendingString:@"/"]];
}
static BOOL folder(NSString *path) {
    BOOL dir=NO;
    return clean(path) && [FM fileExistsAtPath:path isDirectory:&dir] && dir;
}
static BOOL regular(NSString *path,off_t maximum) {
    struct stat s;
    return clean(path) && !lstat(path.fileSystemRepresentation,&s) && S_ISREG(s.st_mode)
        && s.st_size>0 && s.st_size<=maximum && s.st_nlink==1;
}
static BOOL key(id s) {
    return [s isKindOfClass:NSString.class] && [s length]==64 &&
        [s rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"].invertedSet].location==NSNotFound;
}
static BOOL token(id s) {
    return [s isKindOfClass:NSString.class] && [s length] && [s length]<=64 &&
        [s rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz_-"].invertedSet].location==NSNotFound;
}
static NSString *hash(NSData *data) {
    unsigned char bytes[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes,(CC_LONG)data.length,bytes);
    NSMutableString *s=[NSMutableString stringWithCapacity:64];
    for(size_t i=0;i<sizeof(bytes);++i)[s appendFormat:@"%02x",bytes[i]];
    return s;
}
static BOOL artwork(NSString *kind) {
    return [@[@"cover",@"hero",@"logo"] containsObject:kind];
}
static BOOL validValue(NSString *kind,id value) {
    if(![value isKindOfClass:NSString.class])return NO;
    NSString *s=value;
    if(artwork(kind))return key(s);
    if([kind isEqual:@"favorite"])return [s isEqual:@"0"] || [s isEqual:@"1"];
    if([kind isEqual:@"seconds"])return s.longLongValue>=0 && [@(s.longLongValue).stringValue isEqual:s];
    if(![kind isEqual:@"title"] || !s.length || s.length>512 ||
       ![s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length ||
       [s rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location!=NSNotFound)return NO;
    return ![s containsString:@"/"] &&
        ![s containsString:@"\\"] && ![s.lowercaseString containsString:@"file:"];
}
// Encode a single bounded bitmap. The source path, EXIF, GPS, extended
// attributes, embedded thumbnails and trailing data never cross devices.
static NSData *bitmap(NSString *path) {
    if(!regular(path,64<<20))return nil;
    CGImageSourceRef src=CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path],NULL);
    if(!src)return nil;
    NSDictionary *meta=CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(src,0,NULL));
    NSInteger w=[meta[(id)kCGImagePropertyPixelWidth] integerValue];
    NSInteger h=[meta[(id)kCGImagePropertyPixelHeight] integerValue];
    CGImageRef image=NULL;
    if(w>0 && h>0 && w<=8192 && h<=8192 && w*h<=12000000 && CGImageSourceGetCount(src)==1) {
        NSDictionary *opts=@{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,
            (id)kCGImageSourceCreateThumbnailWithTransform:@YES,
            (id)kCGImageSourceThumbnailMaxPixelSize:@4096};
        image=CGImageSourceCreateThumbnailAtIndex(src,0,(__bridge CFDictionaryRef)opts);
    }
    CFRelease(src);
    if(!image)return nil;
    CGColorSpaceRef rgb=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    size_t width=CGImageGetWidth(image),height=CGImageGetHeight(image);
    CGContextRef ctx=CGBitmapContextCreate(NULL,width,height,8,0,rgb,(CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    if(!ctx){CGImageRelease(image);return nil;}
    CGContextDrawImage(ctx,CGRectMake(0,0,width,height),image);
    CGImageRelease(image);
    CGImageRef pixels=CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    if(!pixels)return nil;
    NSMutableData *data=[NSMutableData data];
    CGImageDestinationRef dest=CGImageDestinationCreateWithData((__bridge CFMutableDataRef)data,CFSTR("public.png"),1,NULL);
    if(dest)CGImageDestinationAddImage(dest,pixels,NULL);
    BOOL ok=dest && CGImageDestinationFinalize(dest);
    if(dest)CFRelease(dest);
    CGImageRelease(pixels);
    return ok && data.length && data.length<=64<<20 ? data:nil;
}
static BOOL immutable(NSData *data,NSString *path,NSString *digest) {
    if(!clean(path) || ![FM createDirectoryAtPath:path.stringByDeletingLastPathComponent
        withIntermediateDirectories:YES attributes:nil error:nil])return NO;
    if(![FM fileExistsAtPath:path] && ![data writeToFile:path options:NSDataWritingWithoutOverwriting error:nil]) return NO;
    return regular(path,64<<20) && [KSHA256(path) isEqual:digest];
}
static NSString *manifestPath(NSString *base,NSString *name) {
    return join(join(base,@"Records"),[name stringByAppendingString:@".json"]);
}
static NSString *imagePath(NSString *base,NSString *name) {
    return join(join(base,@"Images"),[name stringByAppendingString:@".png"]);
}
// Content-addressed single-parent chains. A second tip represents a true
// fork. Missing cloud files never become permission to replace a cursor.
static NSString *collect(NSString *base,NSString *game,NSString *kind,NSMutableDictionary *all,NSString **head) {
    NSString *records=join(base,@"Records");
    if(!clean(records))return unsafe;
    NSError *error=nil;
    NSArray *names=[FM contentsOfDirectoryAtPath:records error:&error];
    if(!names && error.code==NSFileReadNoSuchFileError)return nil;
    if(!names || names.count>4096)return missing;
    NSMutableSet *parents=[NSMutableSet set];
    for(NSString *file in names)@autoreleasepool {
        if([file isEqual:@".DS_Store"] || [file hasPrefix:@".kairo-"])continue;
        NSString *name=file.stringByDeletingPathExtension;
        if(!key(name) || ![file.pathExtension isEqual:@"json"])return invalid;
        NSString *path=manifestPath(base,name);
        if(!clean(path))return unsafe;
        NSString *issue=KFetch(path);
        if(issue)return issue;
        if(!regular(path,8192))return invalid;
        NSData *bytes=[NSData dataWithContentsOfFile:path];
        if(!bytes || ![hash(bytes) isEqual:name])return invalid;
        NSDictionary *m=[NSJSONSerialization JSONObjectWithData:bytes options:0 error:nil];
        if(![m isKindOfClass:NSDictionary.class] || ![m[@"schema"] isEqual:@1] ||
           ![m[@"game"] isEqual:game] || ![m[@"category"] isEqual:kind] ||
           !token(m[@"device"]) || !validValue(kind,m[@"value"]))return invalid;
        id parent=m[@"parent"];
        if(![parent isEqual:@"-"]){
            if(!key(parent))return invalid;
            [parents addObject:parent];
        }
        all[name]=m;
    }
    if(!all.count)return nil;
    NSMutableSet *tips=[NSMutableSet setWithArray:all.allKeys];
    if(![parents isSubsetOfSet:tips])return missing;
    [tips minusSet:parents];
    if(tips.count!=1)return forked;
    *head=tips.anyObject;
    NSUInteger visited=0;
    for(NSString *cursor=*head; ![cursor isEqual:@"-"]; cursor=all[cursor][@"parent"])
        if(++visited>all.count)return invalid;
    return visited==all.count?nil:missing;
}
static NSString *state(NSString *base,NSString *head,NSString *image){
    NSString *record=KStatus(manifestPath(base,head));
    if(!image)return record;
    NSString *asset=KStatus(imagePath(base,image));
    if([asset isEqual:record])return record;
    if([asset isEqual:@"Upload bestätigt"])return record;
    if([record isEqual:@"Upload bestätigt"])return asset;
    return [NSString stringWithFormat:@"Bild %@ · Version %@",asset,record];
}
// UTF-8 TSV worker boundary. No path from a remote record is used as input.
NSString *KShare(NSString *root,NSArray<NSString *> *parts){
    if(parts.count!=7 || ![parts[0] isEqual:@"share"])return unsafe;
    NSString *op=parts[1], *cloud=parts[2], *game=parts[3], *device=parts[4], *kind=parts[5], *input=parts[6];
    if(!folder(root) || !folder(cloud) || !key(game) || !token(device) ||
       [root.stringByResolvingSymlinksInPath.lowercaseString isEqual:cloud.stringByResolvingSymlinksInPath.lowercaseString] ||
       under(root,cloud) || under(cloud,root) ||
       ![@[@"title",@"seconds",@"favorite",@"cover",@"hero",@"logo"] containsObject:kind] ||
       ![@[@"peek",@"push",@"accept"] containsObject:op])return unsafe;
    NSString *base=join(join(join(join(cloud,@"Games"),game),@"Library"),kind);
    NSString *scope=hash([base dataUsingEncoding:NSUTF8StringEncoding]);
    NSString *cache=join(join(root,@"Sharing"),scope), *cursor=join(cache,@"Current");
    if(!clean(base)||!clean(cursor))return unsafe;
    NSString *seen=nil;
    if([FM fileExistsAtPath:cursor]){
        if(!regular(cursor,64))return invalid;
        seen=[NSString stringWithContentsOfFile:cursor encoding:NSUTF8StringEncoding error:nil];
        if(!key(seen))return invalid;
    }
    NSMutableDictionary *all=[NSMutableDictionary dictionary];
    NSString *head=nil;
    NSString *issue=collect(base,game,kind,all,&head);
    if(issue)return issue;
    if(seen && !all[seen])return missing;
    NSString *current=head?all[head][@"value"]:nil;
    BOOL art=artwork(kind);
    BOOL pushing=[op isEqual:@"push"];
    if(!pushing){
        if(!head)return [op isEqual:@"peek"]?@"":missing;
        NSString *value=current;
        if(art){
            NSString *source=imagePath(base,current);
            if(!clean(source))return unsafe;
            issue=KFetch(source);
            if(issue)return issue;
            if(!regular(source,64<<20) || ![KSHA256(source) isEqual:current])return invalid;
            NSString *local=imagePath(cache,current);
            if(!clean(local) || KStage(source,local,current))return invalid;
            NSData *pixels=bitmap(local);
            if(!pixels)return invalid;
            NSString *digest=hash(pixels);
            value=join(join(root,@"Artwork/Shared"),[digest stringByAppendingString:@".png"]);
            if(!immutable(pixels,value,digest))return invalid;
        }
        if([op isEqual:@"peek"])return [NSString stringWithFormat:@"%@\t%@",state(base,head,art?current:nil),value];
        if(![value isEqual:input])return blocked;
    }else{
        NSString *value=input;
        NSData *pixels=nil;
        if(art){
            if(!clean(input) || !(under(input,join(root,@"Artwork")) || under(input,join(root,@"Catalog")) ||
                    under(input,join(root,@"NXIcons"))))return unsafe;
            pixels=bitmap(input);
            if(!pixels)return invalid;
            value=hash(pixels);
        }
        if(!validValue(kind,value))return unsafe;
        if(head && ![current isEqual:value] && ![seen isEqual:head])return blocked;
        if(art){
            NSString *src=imagePath(cache,value), *target=imagePath(base,value);
            if(!clean(target) || !immutable(pixels,src,value))return invalid;
            issue=KPublishVerified(src,target,value);
            if(issue)return issue;
        }
        if(![value isEqual:current]){
            if(all.count>=4096)return @"Verlauf zu groß";
            NSDictionary *record=@{@"schema":@1,@"category":kind,@"game":game,@"value":value,
                @"device":device,@"parent":head?:@"-",@"created":@(NSDate.date.timeIntervalSince1970)};
            NSData *bytes=[NSJSONSerialization dataWithJSONObject:record options:NSJSONWritingSortedKeys error:nil];
            if(!bytes)return invalid;
            head=hash(bytes);
            NSString *src=manifestPath(cache,head), *target=manifestPath(base,head);
            if(!clean(target) || !immutable(bytes,src,head))return invalid;
            issue=KPublishVerified(src,target,head);
            if(issue)return issue;
            current=value;
        }
    }
    if(![FM createDirectoryAtPath:cache withIntermediateDirectories:YES attributes:nil error:nil] ||
       ![head writeToFile:cursor atomically:YES encoding:NSUTF8StringEncoding error:nil])return @"Lokaler Verlauf gesperrt";
    return pushing?state(base,head,art?current:nil):nil;
}
