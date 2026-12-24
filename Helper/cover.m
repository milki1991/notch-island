// Writes the cover of what is playing to standard output. macOS only answers its own programs,
// so the app runs this through the system's perl.
#import <Foundation/Foundation.h>
@interface MRNowPlayingRequest : NSObject
+ (id)localNowPlayingPlayerPath;
- (id)initWithPlayerPath:(id)path;
- (void)requestNowPlayingItemArtworkWithCompletion:(void (^)(id, id))done;
@end

__attribute__((visibility("default"))) void cover(void) {
    @autoreleasepool {
        [[NSBundle bundleWithPath:@"/System/Library/PrivateFrameworks/MediaRemote.framework/"] load];
        Class R = NSClassFromString(@"MRNowPlayingRequest");
        if (![R respondsToSelector:@selector(localNowPlayingPlayerPath)] ||
            ![R instancesRespondToSelector:@selector(requestNowPlayingItemArtworkWithCompletion:)]) return;
        dispatch_semaphore_t ready = dispatch_semaphore_create(0);
        @try {
            id request = [[R alloc] initWithPlayerPath:[R localNowPlayingPlayerPath]];
            [request requestNowPlayingItemArtworkWithCompletion:^(id art, id error) {
                @try {
                    NSData *d = [art valueForKey:@"imageData"];
                    if ([d isKindOfClass:NSData.class]) [NSFileHandle.fileHandleWithStandardOutput writeData:d];
                } @catch (id e) {}
                dispatch_semaphore_signal(ready);
            }];
            dispatch_semaphore_wait(ready, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC));
        } @catch (id e) {}
    }
}
