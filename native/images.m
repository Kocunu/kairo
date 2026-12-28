#import <AppKit/AppKit.h>
#import <ImageIO/ImageIO.h>

// Decode only on background queues. Key prefixes encode the destination geometry.
// All dimensions are backing pixels and all rows are tightly packed RGBA8.
static NSData *render(NSString *key,size_t count) {
    NSRange sep=[key rangeOfString:@"|"];
    NSString *mode=sep.location==NSNotFound ? @"" : [key substringToIndex:sep.location];
    NSString *path=sep.location==NSNotFound ? key : [key substringFromIndex:sep.location+1];
    BOOL hero=[mode hasPrefix:@"hero"], poster=[mode isEqual:@"poster"], square=[mode isEqual:@"square"];
    size_t width=hero?1920:([mode isEqual:@"wide"]?960:(poster || square?600:384));
    size_t height=count/4/width;
    if (!height || width*height*4!=count || height>1080) return nil;
    CGImageSourceRef src=CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path],NULL);
    if (!src) return nil;
    NSDictionary *opt=@{(__bridge id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,(__bridge id)kCGImageSourceThumbnailMaxPixelSize:@(hero?2400:1200),(__bridge id)kCGImageSourceCreateThumbnailWithTransform:@YES};
    CGImageRef pic=CGImageSourceCreateThumbnailAtIndex(src,0,(__bridge CFDictionaryRef)opt);
    CFRelease(src);
    if (!pic) return nil;
    NSMutableData *data=[NSMutableData dataWithLength:count];
    CGColorSpaceRef space=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx=CGBitmapContextCreate(data.mutableBytes,width,height,8,width*4,space,(CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    if (!ctx) { CGImageRelease(pic); CGColorSpaceRelease(space); return nil; }
    CGFloat w=CGImageGetWidth(pic), h=CGImageGetHeight(pic), W=width,H=height;
    // Sample a single low-resolution swatch in the image's own color space.
    uint8_t sample[4]={0};
    CGContextRef avg=CGBitmapContextCreate(sample,1,1,8,4,space,(CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGContextSetInterpolationQuality(avg,kCGInterpolationHigh);
    CGContextDrawImage(avg,CGRectMake(0,0,1,1),pic); CGContextRelease(avg);
    CGFloat r=.038+sample[0]/940.,g=.04+sample[1]/940.,b=.058+sample[2]/940.;
    CGContextSetInterpolationQuality(ctx,kCGInterpolationHigh);
    CGFloat radius=hero?40:32;
    CGPathRef mask=CGPathCreateWithRoundedRect(CGRectMake(0,0,W,H),radius,radius,NULL);
    CGContextAddPath(ctx,mask); CGContextClip(ctx); CGPathRelease(mask);
    CGContextSetRGBFillColor(ctx,r,g,b,1); CGContextFillRect(ctx,CGRectMake(0,0,W,H));
    BOOL tiny=MAX(w,h)<140;
    CGFloat fit=MIN(W/w,H/h);
    if (hero) fit=MAX(W*.79/w,H/h);
    if ([mode isEqual:@"wide"]) fit=MIN(W/w,H/h);
    if (tiny) fit=MIN(2,fit);
    CGFloat left=hero?W-w*fit:(W-w*fit)/2;
    if (tiny && hero) left=W*.76-w*fit/2;
    CGContextDrawImage(ctx,CGRectMake(left,(H-h*fit)*(hero && !tiny ? .63 : .5),w*fit,h*fit),pic);
    if (hero) {
        CGFloat stops[]={0,.37,.523,.64,1};
        CGFloat colors[]={r,g,b,1,r,g,b,1,r,g,b,1,r,g,b,.08,r,g,b,0};
        CGGradientRef fade=CGGradientCreateWithColorComponents(space,colors,stops,5);
        CGContextDrawLinearGradient(ctx,fade,CGPointZero,CGPointMake(W,0),0);
        CGGradientRelease(fade);
    }
    CGContextRelease(ctx); CGColorSpaceRelease(space); CGImageRelease(pic);
    return data;
}

uint8_t kairo_image(const void *p,size_t n,void *out,size_t len) {
    @autoreleasepool {
        static NSCache *images; static NSMutableSet *loading;
        if (!images) { images=[NSCache new]; images.totalCostLimit=40*1024*1024; images.countLimit=48; loading=[NSMutableSet set]; }
        NSString *key=[[NSString alloc] initWithBytes:p length:n encoding:NSUTF8StringEncoding];
        if (!key.length || !len || len>1920*1080*4) return 0;
        NSData *bytes=[images objectForKey:key];
        if (bytes.length==len) { memcpy(out,bytes.bytes,len); return 1; }
        if (bytes || [loading containsObject:key] || loading.count>=5) return 0;
        [loading addObject:key];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
            @autoreleasepool {
                NSData *data=render(key,len) ?: NSData.data;
                dispatch_async(dispatch_get_main_queue(), ^{
                    [images setObject:data forKey:key cost:data.length]; [loading removeObject:key];
                });
            }
        });
        return 0;
    }
}
