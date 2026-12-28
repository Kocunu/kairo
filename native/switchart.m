#import <Foundation/Foundation.h>
#import <sys/stat.h>

extern NSData *KSwitchJSON(NSString *);
extern NSString *KSwitchImage(NSString *,NSString *);

static NSString *text(id value) {
    if (![value isKindOfClass:NSString.class] || [value length]>4096) return @"";
    return [[[value componentsSeparatedByCharactersInSet:NSCharacterSet.controlCharacterSet]
             componentsJoinedByString:@" "] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
}

static BOOL hex(NSString *s,NSUInteger count) {
    return [s isKindOfClass:NSString.class] && s.length==count &&
        [s rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"].invertedSet].location==NSNotFound;
}

static NSDictionary *object(id value) {
    return [value isKindOfClass:NSDictionary.class] ? value : nil;
}

static NSDictionary *json(NSData *data) {
    return data ? object([NSJSONSerialization JSONObjectWithData:data options:0 error:nil]) : nil;
}

static BOOL regular(NSString *path,off_t maximum) {
    struct stat s;
    return lstat(path.fileSystemRepresentation,&s)==0 && S_ISREG(s.st_mode) && s.st_size>0 && s.st_size<=maximum;
}

static NSString *assetPath(NSString *dir,id name) {
    if (!hex(name,32)) return @"";
    NSString *path=[dir stringByAppendingPathComponent:name];
    return regular(path,18<<20) ? path : @"";
}

// Even original URLs must stay in the same publisher's EU media tree.
static NSString *image(NSString *dir,NSString *url) {
    if (![url hasPrefix:@"https://www.nintendo.com/eu/media/images/"] || [url containsString:@".."]) return nil;
    NSString *full=[[url stringByReplacingOccurrencesOfString:@"_image500w" withString:@""]
                         stringByReplacingOccurrencesOfString:@"_banner_image_wishlist_640w" withString:@""];
    NSString *name=KSwitchImage(dir,full);
    if (!name && ![full isEqual:url]) name=KSwitchImage(dir,url);
    return name;
}

static NSDictionary *record(NSDictionary *reply,NSString *tid) {
    NSDictionary *response=object(reply[@"response"]);
    id list=response[@"docs"];
    if (![response[@"numFound"] isEqual:@1] || ![list isKindOfClass:NSArray.class] || [list count]!=1) return nil;
    NSDictionary *doc=object([list firstObject]);
    if (![text(doc[@"application_id_s"]).lowercaseString isEqual:tid] || !text(doc[@"title"]).length) return nil;
    NSString *route=text(doc[@"url"]);
    if (![route hasPrefix:@"/de-de/Spiele/Nintendo-Switch-Spiele/"] &&
        ![route hasPrefix:@"/de-de/Spiele/Nintendo-Switch-2-Spiele/"]) return nil;
    return doc;
}

static NSDictionary *load(NSString *dir, NSString *tid) {
    NSString *url=[NSString stringWithFormat:@"https://search.nintendo-europe.com/de/select?q=application_id_s:%@&fq=type:GAME&rows=10&wt=json",tid];
    NSDictionary *doc=record(json(KSwitchJSON(url)),tid);
    if (!doc) return nil;
    NSMutableArray *genres=[NSMutableArray new];
    if ([doc[@"pretty_game_categories_txt"] isKindOfClass:NSArray.class])
        for (id genre in doc[@"pretty_game_categories_txt"]) if (text(genre).length) [genres addObject:text(genre)];
    NSString *date=text(doc[@"date_from"]);
    if ([date rangeOfString:@"^[0-9]{4}-[0-9]{2}-[0-9]{2}T" options:NSRegularExpressionSearch].length==11)
        date=[date substringToIndex:10];
    else date=@"";
    NSString *hero=text(doc[@"image_url_h2x1_s"]);
    if (!hero.length) hero=text(doc[@"wishlist_email_banner640w_image_url_s"]);
    return @{@"id":tid,@"title":text(doc[@"title"]),@"genre":[genres componentsJoinedByString:@" · "],
        @"release":date,@"summary":text(doc[@"product_catalog_description_s"]),@"publisher":text(doc[@"publisher"]),
        @"platform":[text(doc[@"url"]) hasPrefix:@"/de-de/Spiele/Nintendo-Switch-2-Spiele/"] ? @"Nintendo Switch 2" : @"Nintendo Switch",
        @"cover":image(dir,text(doc[@"image_url_sq_s"])) ?: @"", @"hero":image(dir,hero) ?: @""};
}

// A worker invokes one fetch per explicit import or refresh. info is disk-only.
// The fourth argument may be a locally edited title. Never send or match it.
NSString *KSwitchArt(NSString *root,NSArray *parts) {
    if (!root.isAbsolutePath || parts.count!=4 || ![parts[0] isEqual:@"switchArt"] ||
        ![parts[2] isKindOfClass:NSString.class]) return nil;
    NSString *op=parts[1], *tid=[parts[2] lowercaseString];
    BOOL fetch=[op isEqual:@"fetch"];
    if ((!fetch && ![op isEqual:@"info"]) || !hex(tid,16) ||
        (![tid hasPrefix:@"01"] && ![tid hasPrefix:@"04"])) return nil;
    NSString *dir=root;
    for (NSString *component in @[@"Catalog",@"Switch",tid]) {
        dir=[dir stringByAppendingPathComponent:component];
        struct stat st;
        if (lstat(dir.fileSystemRepresentation,&st) && (!fetch || mkdir(dir.fileSystemRepresentation,0700))) return nil;
        if (lstat(dir.fileSystemRepresentation,&st) || !S_ISDIR(st.st_mode)) return nil;
    }
    NSString *path=[dir stringByAppendingPathComponent:@"record.json"];
    NSDictionary *doc=regular(path,65536) ? json([NSData dataWithContentsOfFile:path]) : nil;
    if (![doc[@"id"] isEqual:tid]) doc=nil;
    if (fetch) {
        NSMutableDictionary *next=[load(dir,tid) mutableCopy];
        if (next) {
            for (NSString *slot in @[@"cover",@"hero"])
                if (!text(next[slot]).length && assetPath(dir,doc[slot]).length) next[slot]=doc[slot];
            NSData *data=[NSJSONSerialization dataWithJSONObject:next options:0 error:nil];
            if (data.length<=65536 && [data writeToFile:path options:NSDataWritingAtomic error:nil]) doc=next;
        }
    }
    if (!text(doc[@"title"]).length) return nil;
    return [@[text(doc[@"title"]),assetPath(dir,doc[@"cover"]),assetPath(dir,doc[@"hero"]),@"",@"Nintendo DE",
        text(doc[@"genre"]),text(doc[@"release"]),text(doc[@"summary"]),text(doc[@"platform"]),text(doc[@"publisher"]),@"DE"]
        componentsJoinedByString:@"\t"];
}
