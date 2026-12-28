// Build-time vector artwork for the macOS icon set.
#import <AppKit/AppKit.h>
int main(void) {
 @autoreleasepool {
    for (int size=16;size<=512;size*=2) {
        if (size==64) continue;
        for (int scale=1;scale<=2;scale++) {
            int n=size*scale;
            NSBitmapImageRep *bmp=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:n pixelsHigh:n bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
            [NSGraphicsContext saveGraphicsState];
            NSGraphicsContext.currentContext=[NSGraphicsContext graphicsContextWithBitmapImageRep:bmp];
            NSAffineTransform *t=[NSAffineTransform transform];
            [t scaleBy:n/100.0]; [t concat];
            NSBezierPath *shape=[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(7,7,86,86) xRadius:20 yRadius:20];
            NSGradient *blue=[[NSGradient alloc] initWithStartingColor:[NSColor colorWithSRGBRed:.23 green:.53 blue:1 alpha:1] endingColor:[NSColor colorWithSRGBRed:.14 green:.22 blue:.76 alpha:1]];
            [blue drawInBezierPath:shape angle:-72];
            NSBezierPath *mark=[NSBezierPath bezierPath];
            mark.lineWidth=10; mark.lineCapStyle=NSLineCapStyleRound; mark.lineJoinStyle=NSLineJoinStyleRound;
            [mark moveToPoint:NSMakePoint(32,27)]; [mark lineToPoint:NSMakePoint(32,73)];
            [mark moveToPoint:NSMakePoint(66,73)]; [mark lineToPoint:NSMakePoint(43,50)]; [mark lineToPoint:NSMakePoint(66,27)];
            [NSColor.whiteColor setStroke]; [mark stroke];
            [[NSColor colorWithSRGBRed:.52 green:.95 blue:1 alpha:1] setFill];
            [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(61,44,12,12)] fill];
            [NSGraphicsContext restoreGraphicsState];
            NSString *file=[NSString stringWithFormat:@"build/Kairo.iconset/icon_%dx%d%@.png",size,size,scale==2?@"@2x":@""];
            if (![[bmp representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:file atomically:YES]) return 1;
        }
    }
 }
}
