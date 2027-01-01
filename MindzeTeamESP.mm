#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <stdint.h>

// ============================================================================
// MindzeTeamESP — Team Badge + Team-Colored Nameplate Overlay for Mindze
// Targets: _0x91ced25 (MindzeESPCanvasView) in Mindze 1.3.9 (ARM64)
// Uses pure ObjC runtime swizzling (no Substrate required; sideload-safe).
// ============================================================================

typedef struct {
    CGFloat badgeR, badgeG, badgeB;
    CGFloat barR, barG, barB;
} MZTeamColor;

static const MZTeamColor kTeamPalette[] = {
    // Team 1: Purple (matches reference screenshot left)
    { 0.76f, 0.16f, 0.90f,  0.34f, 0.09f, 0.40f },
    // Team 2: Orange/Amber (matches reference screenshot middle)
    { 0.92f, 0.56f, 0.14f,  0.38f, 0.23f, 0.07f },
    // Team 3: Green (matches reference screenshot right)
    { 0.14f, 0.78f, 0.26f,  0.08f, 0.34f, 0.12f },
    // Team 4: Cyan
    { 0.12f, 0.74f, 0.92f,  0.06f, 0.30f, 0.40f },
    // Team 5: Crimson
    { 0.90f, 0.20f, 0.26f,  0.40f, 0.09f, 0.12f },
    // Team 6: Gold
    { 0.92f, 0.78f, 0.14f,  0.40f, 0.33f, 0.06f },
    // Team 7: Indigo
    { 0.36f, 0.40f, 0.94f,  0.15f, 0.17f, 0.42f },
    // Team 8: Teal
    { 0.12f, 0.80f, 0.66f,  0.06f, 0.34f, 0.28f },
    // Team 9: Pink
    { 0.94f, 0.30f, 0.62f,  0.42f, 0.12f, 0.28f },
    // Team 10: Lime
    { 0.58f, 0.84f, 0.16f,  0.25f, 0.38f, 0.07f },
    // Team 11: Coral
    { 0.96f, 0.42f, 0.30f,  0.44f, 0.18f, 0.12f },
    // Team 12: Sky Blue
    { 0.22f, 0.56f, 0.96f,  0.10f, 0.24f, 0.44f },
};

static const size_t kTeamPaletteCount = sizeof(kTeamPalette) / sizeof(kTeamPalette[0]);

static inline MZTeamColor MZColorForTeam(int32_t teamId) {
    uint32_t idx = (teamId > 0) ? (uint32_t)(teamId - 1) : 0u;
    return kTeamPalette[idx % kTeamPaletteCount];
}

// ============================================================================
// Reusable CALayer for one enemy nameplate:
//   [ Badge (Team #) |   Player Name (center)   | Distance (right) ]
//   [=================== Thin white bottom bar ====================]
// ============================================================================

@interface MZTeamNameplateLayer : CALayer
@property (nonatomic, strong) CALayer *barBgLayer;
@property (nonatomic, strong) CALayer *badgeBgLayer;
@property (nonatomic, strong) CATextLayer *badgeNumLayer;
@property (nonatomic, strong) CATextLayer *nameLayer;
@property (nonatomic, strong) CATextLayer *distLayer;
@property (nonatomic, strong) CALayer *bottomAccentLayer;
- (void)configureWithTeamId:(int32_t)teamId
                       name:(NSString *)name
                   distance:(NSString *)distText
                     anchor:(CGPoint)topCenter;
@end

@implementation MZTeamNameplateLayer

- (instancetype)init {
    self = [super init];
    if (self) {
        CGFloat scale = [UIScreen mainScreen].scale;
        self.contentsScale = scale;
        self.masksToBounds = YES;
        self.cornerRadius = 2.0;

        _barBgLayer = [CALayer layer];
        _barBgLayer.contentsScale = scale;
        [self addSublayer:_barBgLayer];

        _badgeBgLayer = [CALayer layer];
        _badgeBgLayer.contentsScale = scale;
        [self addSublayer:_badgeBgLayer];

        _badgeNumLayer = [CATextLayer layer];
        _badgeNumLayer.contentsScale = scale;
        _badgeNumLayer.alignmentMode = kCAAlignmentCenter;
        _badgeNumLayer.foregroundColor = [UIColor whiteColor].CGColor;
        _badgeNumLayer.font = (__bridge CFTypeRef)[UIFont boldSystemFontOfSize:10.0];
        _badgeNumLayer.fontSize = 10.0;
        [self addSublayer:_badgeNumLayer];

        _nameLayer = [CATextLayer layer];
        _nameLayer.contentsScale = scale;
        _nameLayer.alignmentMode = kCAAlignmentCenter;
        _nameLayer.truncationMode = kCATruncationEnd;
        _nameLayer.foregroundColor = [UIColor whiteColor].CGColor;
        _nameLayer.font = (__bridge CFTypeRef)[UIFont systemFontOfSize:10.0 weight:UIFontWeightSemibold];
        _nameLayer.fontSize = 10.0;
        [self addSublayer:_nameLayer];

        _distLayer = [CATextLayer layer];
        _distLayer.contentsScale = scale;
        _distLayer.alignmentMode = kCAAlignmentRight;
        _distLayer.foregroundColor = [UIColor colorWithWhite:0.95 alpha:1.0].CGColor;
        _distLayer.font = (__bridge CFTypeRef)[UIFont monospacedDigitSystemFontOfSize:9.0 weight:UIFontWeightMedium];
        _distLayer.fontSize = 9.0;
        [self addSublayer:_distLayer];

        _bottomAccentLayer = [CALayer layer];
        _bottomAccentLayer.backgroundColor = [UIColor whiteColor].CGColor;
        [self addSublayer:_bottomAccentLayer];
    }
    return self;
}

- (void)configureWithTeamId:(int32_t)teamId
                       name:(NSString *)name
                   distance:(NSString *)distText
                     anchor:(CGPoint)topCenter {
    MZTeamColor tc = MZColorForTeam(teamId);
    CGFloat barH = 18.0;
    CGFloat badgeW = 18.0;
    CGFloat distW = (distText.length > 0) ? 30.0 : 0.0;
    CGFloat nameW = MAX(62.0, MIN(112.0, (CGFloat)name.length * 6.2 + 12.0));
    CGFloat totalW = badgeW + nameW + distW + 6.0;

    self.frame = CGRectMake(round(topCenter.x - totalW * 0.5),
                            round(topCenter.y - barH - 2.0),
                            totalW,
                            barH);

    self.barBgLayer.frame = CGRectMake(badgeW, 0, totalW - badgeW, barH - 2.0);
    self.barBgLayer.backgroundColor = [UIColor colorWithRed:tc.barR green:tc.barG blue:tc.barB alpha:0.84].CGColor;

    self.badgeBgLayer.frame = CGRectMake(0, 0, badgeW, barH - 2.0);
    self.badgeBgLayer.backgroundColor = [UIColor colorWithRed:tc.badgeR green:tc.badgeG blue:tc.badgeB alpha:0.96].CGColor;

    self.badgeNumLayer.frame = CGRectMake(0, 2.0, badgeW, barH - 4.0);
    self.badgeNumLayer.string = [NSString stringWithFormat:@"%d", teamId > 0 ? teamId : 1];

    self.nameLayer.frame = CGRectMake(badgeW + 3.0, 2.0, nameW, barH - 4.0);
    self.nameLayer.string = name ?: @"";

    self.distLayer.hidden = (distText.length == 0);
    if (!self.distLayer.hidden) {
        self.distLayer.frame = CGRectMake(totalW - distW - 4.0, 2.5, distW, barH - 4.0);
        self.distLayer.string = distText;
    }

    self.bottomAccentLayer.frame = CGRectMake(0, barH - 2.0, totalW, 2.0);
    self.hidden = NO;
}

@end

// ============================================================================
// Associated pool storage on _0x91ced25 (MindzeESPCanvasView)
// ============================================================================

static char kTeamPoolKey;
static char kTeamActiveCountKey;

static NSMutableArray<MZTeamNameplateLayer *> *MZGetPool(id canvasView) {
    NSMutableArray *pool = objc_getAssociatedObject(canvasView, &kTeamPoolKey);
    if (!pool) {
        pool = [NSMutableArray arrayWithCapacity:32];
        objc_setAssociatedObject(canvasView, &kTeamPoolKey, pool, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return pool;
}

static void MZResetPool(id canvasView) {
    NSMutableArray<MZTeamNameplateLayer *> *pool = MZGetPool(canvasView);
    NSNumber *prev = objc_getAssociatedObject(canvasView, &kTeamActiveCountKey);
    NSUInteger active = prev.unsignedIntegerValue;
    for (NSUInteger i = 0; i < pool.count; i++) {
        if (i >= active) {
            pool[i].hidden = YES;
        }
    }
    objc_setAssociatedObject(canvasView, &kTeamActiveCountKey, @(0), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void MZHideAllPool(id canvasView) {
    NSMutableArray<MZTeamNameplateLayer *> *pool = MZGetPool(canvasView);
    for (MZTeamNameplateLayer *layer in pool) {
        layer.hidden = YES;
    }
    objc_setAssociatedObject(canvasView, &kTeamActiveCountKey, @(0), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static int32_t MZResolveTeamIdFromTextOrFallback(NSString *rawText, NSString **outCleanName, NSString **outDist) {
    // Expected Mindze text patterns: "Name [52m]", "Name 52m", "[T2] Name 52m", or plain "Name"
    // FILL: If you hook Mindze's remote player reader directly (COW.GamePlay.Player -> MatchTeam -> GetTeamID),
    // store the exact int32 teamId per player address in a dictionary and look it up here.
    NSString *clean = rawText ?: @"";
    NSString *dist = @"";
    int32_t teamId = 0;

    // Extract trailing distance like "52m"
    NSRegularExpression *distRe = [NSRegularExpression regularExpressionWithPattern:@"\\s*\\[?(\\d+m)\\]?$"
                                                                            options:NSRegularExpressionCaseInsensitive
                                                                              error:nil];
    NSTextCheckingResult *m = [distRe firstMatchInString:clean options:0 range:NSMakeRange(0, clean.length)];
    if (m && m.numberOfRanges >= 2) {
        dist = [clean substringWithRange:[m rangeAtIndex:1]];
        clean = [[clean substringToIndex:m.range.location] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    }

    // Extract explicit "[1]" or "T1 " prefix if present
    NSRegularExpression *teamRe = [NSRegularExpression regularExpressionWithPattern:@"^(?:\\[?T?(\\d{1,2})\\]?\\s+)"
                                                                            options:0
                                                                              error:nil];
    NSTextCheckingResult *tm = [teamRe firstMatchInString:clean options:0 range:NSMakeRange(0, clean.length)];
    if (tm && tm.numberOfRanges >= 2) {
        teamId = [[clean substringWithRange:[tm rangeAtIndex:1]] intValue];
        clean = [clean substringFromIndex:tm.range.length];
    } else {
        // Deterministic fallback bucket (1..12) from player name prefix when raw teamId is absent
        uint32_t h = 2166136261u;
        const char *utf8 = clean.UTF8String ?: "";
        for (size_t i = 0; utf8[i] != '\0' && i < 6; i++) {
            h ^= (uint8_t)utf8[i];
            h *= 16777619u;
        }
        teamId = (int32_t)((h % 12u) + 1u);
    }

    if (outCleanName) *outCleanName = clean;
    if (outDist) *outDist = dist;
    return teamId;
}

// ============================================================================
// Settings Preference (shown in Mindze -> ESP & Aim -> OVERLAY)
// ============================================================================

static NSString * const kMZTeamESPEnabledKey = @"MZTeamESPEnabled";

static BOOL MZIsTeamESPEnabled(void) {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if ([ud objectForKey:kMZTeamESPEnabledKey] == nil) {
        return YES; // enabled by default
    }
    return [ud boolForKey:kMZTeamESPEnabledKey];
}

@interface MZTeamToggleHandler : NSObject
+ (instancetype)shared;
- (void)toggleChanged:(UISwitch *)sender;
@end

@implementation MZTeamToggleHandler
+ (instancetype)shared {
    static MZTeamToggleHandler *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ inst = [MZTeamToggleHandler new]; });
    return inst;
}
- (void)toggleChanged:(UISwitch *)sender {
    [[NSUserDefaults standardUserDefaults] setBool:sender.isOn forKey:kMZTeamESPEnabledKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}
@end

// ============================================================================
// Runtime Hooks on _0x9182cb3 (ESP & Aim Settings UITableViewController)
// Adds "Team Badge & Color" toggle at the bottom of Section 1 (OVERLAY)
// ============================================================================

static NSInteger (*orig_numRows)(id, SEL, UITableView *, NSInteger) = NULL;
static NSInteger hooked_numRows(id self, SEL _cmd, UITableView *tableView, NSInteger section) {
    NSInteger count = orig_numRows ? orig_numRows(self, _cmd, tableView, section) : 0;
    if (section == 1) {
        return count + 1;
    }
    return count;
}

static UITableViewCell *(*orig_cellForRow)(id, SEL, UITableView *, NSIndexPath *) = NULL;
static UITableViewCell *hooked_cellForRow(id self, SEL _cmd, UITableView *tableView, NSIndexPath *indexPath) {
    if (indexPath.section == 1 && orig_numRows) {
        NSInteger baseCount = orig_numRows(self, sel_registerName("tableView:numberOfRowsInSection:"), tableView, 1);
        if (indexPath.row == baseCount) {
            static NSString * const kReuseId = @"MZTeamESPToggleCell";
            UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:kReuseId];
            if (!cell) {
                cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:kReuseId];
                cell.selectionStyle = UITableViewCellSelectionStyleNone;
                cell.backgroundColor = [UIColor colorWithRed:0.10 green:0.09 blue:0.11 alpha:1.0];
                cell.textLabel.text = @"Team Badge & Color";
                cell.textLabel.textColor = [UIColor whiteColor];
                cell.textLabel.font = [UIFont systemFontOfSize:16.0 weight:UIFontWeightRegular];

                UISwitch *sw = [[UISwitch alloc] init];
                sw.onTintColor = [UIColor colorWithRed:0.93 green:0.53 blue:0.70 alpha:1.0];
                [sw addTarget:[MZTeamToggleHandler shared]
                       action:@selector(toggleChanged:)
             forControlEvents:UIControlEventValueChanged];
                cell.accessoryView = sw;
            }
            if ([cell.accessoryView isKindOfClass:[UISwitch class]]) {
                ((UISwitch *)cell.accessoryView).on = MZIsTeamESPEnabled();
            }
            return cell;
        }
    }
    return orig_cellForRow ? orig_cellForRow(self, _cmd, tableView, indexPath) : [UITableViewCell new];
}

// ============================================================================
// Runtime Hooks on _0x91ced25 (MindzeESPCanvasView)
// ============================================================================

static void (*orig_hideMenu)(id, SEL) = NULL;
static void hooked_hideMenu(id self, SEL _cmd) {
    MZHideAllPool(self);
    if (orig_hideMenu) orig_hideMenu(self, _cmd);
}

static void (*orig_drawText)(id, SEL, NSString *, CGRect, UIColor *, CGFloat, BOOL) = NULL;
static void hooked_drawText(id self, SEL _cmd, NSString *text, CGRect frame, UIColor *color, CGFloat fontSize, BOOL flag) {
    // Only replace enemy nameplate text when Team ESP toggle is ON
    if (MZIsTeamESPEnabled() && text.length >= 2 && frame.size.width >= 30.0) {
        UIView *canvas = nil;
        SEL canvasSel = sel_registerName("secureCanvas");
        if ([self respondsToSelector:canvasSel]) {
            canvas = ((UIView *(*)(id, SEL))objc_msgSend)(self, canvasSel);
        }
        if (!canvas && [self isKindOfClass:[UIView class]]) {
            canvas = (UIView *)self;
        }

        if (canvas) {
            [CATransaction begin];
            [CATransaction setDisableActions:YES];

            NSMutableArray<MZTeamNameplateLayer *> *pool = MZGetPool(self);
            NSUInteger idx = [objc_getAssociatedObject(self, &kTeamActiveCountKey) unsignedIntegerValue];
            MZTeamNameplateLayer *plate = nil;
            if (idx < pool.count) {
                plate = pool[idx];
            } else {
                plate = [MZTeamNameplateLayer layer];
                plate.zPosition = 999.0;
                [canvas.layer addSublayer:plate];
                [pool addObject:plate];
            }
            objc_setAssociatedObject(self, &kTeamActiveCountKey, @(idx + 1), OBJC_ASSOCIATION_RETAIN_NONATOMIC);

            NSString *cleanName = nil;
            NSString *distText = nil;
            int32_t teamId = MZResolveTeamIdFromTextOrFallback(text, &cleanName, &distText);
            CGPoint anchor = CGPointMake(CGRectGetMidX(frame), CGRectGetMaxY(frame));
            [plate configureWithTeamId:teamId name:cleanName distance:distText anchor:anchor];

            [CATransaction commit];
            return; // Suppress original plain text layer for this nameplate
        }
    }

    if (orig_drawText) {
        orig_drawText(self, _cmd, text, frame, color, fontSize, flag);
    }
}

static void (*orig_frameTick)(id, SEL) = NULL;
static void hooked_frameTick(id self, SEL _cmd) {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    MZResetPool(self);
    [CATransaction commit];

    if (orig_frameTick) orig_frameTick(self, _cmd);
}

__attribute__((constructor))
static void MZTeamESPInit(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        // 1. Hook ESP & Aim Settings VC (_0x9182cb3) to show "Team Badge & Color" switch
        Class settingsCls = objc_getClass("_0x9182cb3");
        if (settingsCls) {
            Method mNumRows = class_getInstanceMethod(settingsCls, sel_registerName("tableView:numberOfRowsInSection:"));
            if (mNumRows) {
                orig_numRows = (NSInteger (*)(id, SEL, UITableView *, NSInteger))method_getImplementation(mNumRows);
                method_setImplementation(mNumRows, (IMP)hooked_numRows);
            }
            Method mCell = class_getInstanceMethod(settingsCls, sel_registerName("tableView:cellForRowAtIndexPath:"));
            if (mCell) {
                orig_cellForRow = (UITableViewCell *(*)(id, SEL, UITableView *, NSIndexPath *))method_getImplementation(mCell);
                method_setImplementation(mCell, (IMP)hooked_cellForRow);
            }
        }

        // 2. Hook ESP Canvas View (_0x91ced25)
        Class espCls = objc_getClass("_0x91ced25");
        if (!espCls) return;

        Method mHide = class_getInstanceMethod(espCls, sel_registerName("hideMenu"));
        if (mHide) {
            orig_hideMenu = (void (*)(id, SEL))method_getImplementation(mHide);
            method_setImplementation(mHide, (IMP)hooked_hideMenu);
        }

        // _0x92b1935:frame:color:fontSize:_0x92a4cb8: @ 0x10023d834
        Method mDrawText = class_getInstanceMethod(espCls, sel_registerName("_0x92b1935:frame:color:fontSize:_0x92a4cb8:"));
        if (mDrawText) {
            orig_drawText = (void (*)(id, SEL, NSString *, CGRect, UIColor *, CGFloat, BOOL))method_getImplementation(mDrawText);
            method_setImplementation(mDrawText, (IMP)hooked_drawText);
        }

        // _0x922cb23 @ 0x10023de78 (frame update entry)
        Method mTick = class_getInstanceMethod(espCls, sel_registerName("_0x922cb23"));
        if (mTick) {
            orig_frameTick = (void (*)(id, SEL))method_getImplementation(mTick);
            method_setImplementation(mTick, (IMP)hooked_frameTick);
        }
    });
}
