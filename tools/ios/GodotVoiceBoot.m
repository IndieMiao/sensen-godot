// SEN-C-886: starts GodotVoiceIOS (Swift has no +load) at the app's first turn of the main loop, before Godot's first
// frame sends VOICE_CAPS. Built in by inject_voice.py beside the voice bridge.
#import <Foundation/Foundation.h>

@interface GodotVoiceBoot : NSObject
@end

@implementation GodotVoiceBoot
+ (void)load {
    dispatch_async(dispatch_get_main_queue(), ^{
        Class voice = NSClassFromString(@"GodotVoiceIOS");
        if (voice) {
            [voice performSelector:@selector(setup)];
        } else {
            NSLog(@"[GodotVoiceBoot] GodotVoiceIOS 类缺失（Swift 文件未编入？）");
        }
    });
}
@end
