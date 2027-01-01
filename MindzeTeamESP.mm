#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <CoreFoundation/CoreFoundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <stdint.h>
#import <math.h>
#import <unistd.h>

// ============================================================================
// MindzeTeamESP v5 — Cleanest Footprint + Legit Neck Assist + Team ESP
// Hardening in v5:
//   - Zero /tmp/ files: unlinks any old /tmp/mz_*.txt & uses CFPreferences
//     (com.tranminhduc.ff) for cross-process sync between App & HUD daemon
//   - Tight Legit Neck profile: Aimbot_Lite=YES, AimPos=1 (NECK),
//     FovSize<=65, HeadshotRate<=30, AimDistance<=100
//   - Disables blatant/risky mods: Aimbot, Norecoil, FastReload, InstantHeal,
//     FastWeaponSwitch
//   - Enables environment hygiene: AntiBanMax, AutoVarCleanBeforeHUD,
//     AutoCleanRAMPeriodic, AntiCrashRAM
// ============================================================================

typedef struct {
    CGFloat badgeR, badgeG, badgeB;
    CGFloat barR, barG, barB;
} MZTeamColor;

static const MZTeamColor kTeamPalette[] = {
    { 0.78f, 0.16f, 0.92f,  0.34f, 0.09f, 0.42f }, // 1: Purple
    { 0.94f, 0.58f, 0.14f,  0.40f, 0.24f, 0.07f }, // 2: Orange
    { 0.14f, 0.80f, 0.26f,  0.08f, 0.36f, 0.12f }, // 3: Green
    { 0.12f, 0.74f, 0.92f,  0.06f, 0.30f, 0.40f }, // 4: Cyan
    { 0.92f, 0.20f, 0.26f,  0.42f, 0.09f, 0.12f }, // 5: Crimson
    { 0.94f, 0.78f, 0.14f,  0.42f, 0.34f, 0.06f }, // 6: Gold
    { 0.38f, 0.42f, 0.96f,  0.16f, 0.18f, 0.44f }, // 7: Indigo
    { 0.12f, 0.82f, 0.66f,  0.06f, 0.36f, 0.28f }, // 8: Teal
    { 0.96f, 0.30f, 0.64f,  0.44f, 0.12f, 0.30f }, // 9: Pink
    { 0.60f, 0.86f, 0.16f,  0.26f, 0.38f, 0.07f }, // 10: Lime
    { 0.96f, 0.42f, 0.30f,  0.44f, 0.18f, 0.12f }, // 11: Coral
    { 0.22f, 0.58f, 0.98f,  0.10f, 0.24f, 0.44f }, // 12: Sky Blue
};

static const size_t kTeamPaletteCount = sizeof(kTeamPalette) / sizeof(kTeamPalette[0]);

static inline MZTeamColor MZColorForTeam(int32_t teamId) {
    uint32_t idx = (teamId > 0) ? (uint32_t)(teamId - 1) : 0u;
    return kTeamPalette[idx % kTeamPaletteCount];
}

// ============================================================================
// Clean CFPreferences Storage (no /tmp files)
// ============================================================================

static CFStringRef const kMZAppDomain         = CFSTR("com.tranminhduc.ff");
static NSString * const kMZTeamESPEnabledKey  = @"MZTeamESPEnabled";
static NSString * const kMZLegitNeckAimKey    = @"MZLegitNeckAimEnabled";

static BOOL MZReadBoolPref(NSString *key, BOOL defaultVal) {
    CFPreferencesAppSynchronize(kMZAppDomain);
    CFPropertyListRef val = CFPreferencesCopyAppValue((__bridge CFStringRef)key, kMZAppDomain);
    if (val) {
        BOOL res = defaultVal;
        if (CFGetTypeID(val) == CFBooleanGetTypeID()) {
            res = CFBooleanGetValue((CFBooleanRef)val);
        } else if (CFGetTypeID(val) == CFNumberGetTypeID()) {
            int n = 0;
            CFNumberGetValue((CFNumberRef)val, kCFNumberIntType, &n);
            res = (n != 0);
        }
        CFRelease(val);
        return res;
    }
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if ([ud objectForKey:key] != nil) {
        return [ud boolForKey:key];
    }
    return defaultVal;
}

static void MZWriteBoolPref(NSString *key, BOOL val) {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, val ? kCFBooleanTrue : kCFBooleanFalse, kMZAppDomain);
    CFPreferencesAppSynchronize(kMZAppDomain);
    [[NSUserDefaults standardUserDefaults] setBool:val forKey:key];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

static BOOL MZIsTeamESPEnabled(void) {
    return MZReadBoolPref(kMZTeamESPEnabledKey, YES);
}

static BOOL MZIsLegitNeckEnabled(void) {
    return MZReadBoolPref(kMZLegitNeckAimKey, YES);
}

static void MZCleanupLegacyTmpFiles(void) {
    unlink("/tmp/mz_teamesp_enabled.txt");
    unlink("/tmp/mz_legit_neck_enabled.txt");
}

static void MZApplyLegitNeckPreset(BOOL enabled) {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    // Always enforce environment hygiene flags
    [ud setBool:YES forKey:@"AntiBanMax"];
    [ud setBool:YES forKey:@"AutoVarCleanBeforeHUD"];
    [ud setBool:YES forKey:@"AutoCleanRAMPeriodic"];
    [ud setBool:YES forKey:@"AntiCrashRAM"];

    if (enabled) {
        // Disable risky weapon/movement mods
        [ud setBool:NO forKey:@"Norecoil"];
        [ud setBool:NO forKey:@"FastReload"];
        [ud setBool:NO forKey:@"InstantHeal"];
        [ud setBool:NO forKey:@"FastWeaponSwitch"];

        // Enable Mindze's Aim engine + FOV circle in tight Legit Neck profile
        [ud setBool:YES forKey:@"Aimbot"];
        [ud setBool:YES forKey:@"Aimbot_Lite"];
        [ud setBool:YES forKey:@"Fov"];
        [ud setInteger:1 forKey:@"AimPos"]; // 1 = NECK
        double curFov = [ud doubleForKey:@"FovSize"];
        if (curFov <= 10.0 || curFov > 65.0) {
            [ud setDouble:60.0 forKey:@"FovSize"];
        }
        double curHs = [ud doubleForKey:@"HeadshotRate"];
        if (curHs <= 0.0 || curHs > 30.0) {
            [ud setDouble:28.0 forKey:@"HeadshotRate"];
        }
        double curDist = [ud doubleForKey:@"AimDistance"];
        if (curDist <= 10.0 || curDist > 100.0) {
            [ud setDouble:95.0 forKey:@"AimDistance"];
        }
        [ud synchronize];
        CFPreferencesAppSynchronize(kMZAppDomain);
        [[NSNotificationCenter defaultCenter] postNotificationName:@"AimPosChangedNotification" object:nil];
    } else {
        [ud synchronize];
        CFPreferencesAppSynchronize(kMZAppDomain);
    }
}

@interface MZToggleHandler : NSObject
+ (instancetype)shared;
- (void)teamToggleChanged:(UISwitch *)sender;
- (void)legitNeckToggleChanged:(UISwitch *)sender;
@end

@implementation MZToggleHandler
+ (instancetype)shared {
    static MZToggleHandler *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ inst = [MZToggleHandler new]; });
    return inst;
}
- (void)teamToggleChanged:(UISwitch *)sender {
    MZWriteBoolPref(kMZTeamESPEnabledKey, sender.isOn);
}
- (void)legitNeckToggleChanged:(UISwitch *)sender {
    MZWriteBoolPref(kMZLegitNeckAimKey, sender.isOn);
    MZApplyLegitNeckPreset(sender.isOn);
}
@end

// ============================================================================
// Reusable CALayer for one enemy team nameplate bar
// ============================================================================

@interface MZTeamPlateLayer : CALayer
@property (nonatomic, strong) CALayer *barBgLayer;
@property (nonatomic, strong) CALayer *badgeBgLayer;
@property (nonatomic, strong) CATextLayer *badgeNumLayer;
@property (nonatomic, strong) CALayer *bottomAccentLayer;
- (void)configureWithTeamId:(int32_t)teamId nameRect:(CGRect)nameRect;
@end

@implementation MZTeamPlateLayer

- (instancetype)init {
    self = [super init];
    if (self) {
        CGFloat scale = [UIScreen mainScreen].scale;
        self.contentsScale = scale;
        self.masksToBounds = YES;
        self.cornerRadius = 2.0;
        self.actions = @{
            @"position": [NSNull null],
            @"bounds": [NSNull null],
            @"frame": [NSNull null],
            @"hidden": [NSNull null],
            @"backgroundColor": [NSNull null],
            @"contents": [NSNull null]
        };

        _barBgLayer = [CALayer layer];
        _barBgLayer.contentsScale = scale;
        _barBgLayer.actions = self.actions;
        [self addSublayer:_barBgLayer];

        _badgeBgLayer = [CALayer layer];
        _badgeBgLayer.contentsScale = scale;
        _badgeBgLayer.actions = self.actions;
        [self addSublayer:_badgeBgLayer];

        _badgeNumLayer = [CATextLayer layer];
        _badgeNumLayer.contentsScale = scale;
        _badgeNumLayer.alignmentMode = kCAAlignmentCenter;
        _badgeNumLayer.foregroundColor = [UIColor whiteColor].CGColor;
        _badgeNumLayer.font = (__bridge CFTypeRef)@"HelveticaNeue-Bold";
        _badgeNumLayer.fontSize = 10.0;
        _badgeNumLayer.actions = self.actions;
        [self addSublayer:_badgeNumLayer];

        _bottomAccentLayer = [CALayer layer];
        _bottomAccentLayer.backgroundColor = [UIColor whiteColor].CGColor;
        _bottomAccentLayer.actions = self.actions;
        [self addSublayer:_bottomAccentLayer];
    }
    return self;
}

- (void)configureWithTeamId:(int32_t)teamId nameRect:(CGRect)nameRect {
    MZTeamColor tc = MZColorForTeam(teamId);
    CGFloat barH = MAX(16.0, nameRect.size.height + 3.0);
    CGFloat badgeW = barH;
    CGFloat mainW = MAX(44.0, nameRect.size.width + 14.0);
    CGFloat totalW = badgeW + mainW;

    CGFloat barX = round(CGRectGetMidX(nameRect) - mainW * 0.5);
    CGFloat frameX = barX - badgeW;
    CGFloat frameY = round(CGRectGetMidY(nameRect) - barH * 0.5);

    self.frame = CGRectMake(frameX, frameY, totalW, barH + 2.0);

    self.badgeBgLayer.frame = CGRectMake(0, 0, badgeW, barH);
    self.badgeBgLayer.backgroundColor = [UIColor colorWithRed:tc.badgeR green:tc.badgeG blue:tc.badgeB alpha:0.96].CGColor;

    self.badgeNumLayer.frame = CGRectMake(0, floor((barH - 12.0) * 0.5), badgeW, 13.0);
    self.badgeNumLayer.string = [NSString stringWithFormat:@"%d", teamId > 0 ? teamId : 1];

    self.barBgLayer.frame = CGRectMake(badgeW, 0, mainW, barH);
    self.barBgLayer.backgroundColor = [UIColor colorWithRed:tc.barR green:tc.barG blue:tc.barB alpha:0.88].CGColor;

    self.bottomAccentLayer.frame = CGRectMake(0, barH, totalW, 2.0);
    self.hidden = NO;
}

@end

// ============================================================================
// CGPath subpath rectangle extractor
// ============================================================================

static void MZExtractRectsFromPath(CGPathRef path, BOOL horizontalOnly, NSMutableArray<NSValue *> *outRects) {
    if (!path) return;
    __block BOOL hasSubpath = NO;
    __block CGFloat minX = 0, minY = 0, maxX = 0, maxY = 0;

    void (^includePoint)(CGPoint) = ^(CGPoint p) {
        if (!hasSubpath) {
            minX = maxX = p.x;
            minY = maxY = p.y;
            hasSubpath = YES;
        } else {
            if (p.x < minX) minX = p.x;
            if (p.x > maxX) maxX = p.x;
            if (p.y < minY) minY = p.y;
            if (p.y > maxY) maxY = p.y;
        }
    };

    void (^flushSubpath)(void) = ^{
        if (!hasSubpath) return;
        CGFloat w = maxX - minX;
        CGFloat h = maxY - minY;
        if (horizontalOnly) {
            if (w >= 8.0 && h >= 5.0 && h <= 60.0 && w > h) {
                [outRects addObject:[NSValue valueWithCGRect:CGRectMake(minX, minY, w, h)]];
            }
        } else {
            if (w >= 6.0 && h >= 12.0) {
                [outRects addObject:[NSValue valueWithCGRect:CGRectMake(minX, minY, w, h)]];
            }
        }
        hasSubpath = NO;
    };

    CGPathApplyWithBlock(path, ^(const CGPathElement *element) {
        switch (element->type) {
            case kCGPathElementMoveToPoint:
                flushSubpath();
                includePoint(element->points[0]);
                break;
            case kCGPathElementAddLineToPoint:
                includePoint(element->points[0]);
                break;
            case kCGPathElementAddQuadCurveToPoint:
                includePoint(element->points[0]);
                includePoint(element->points[1]);
                break;
            case kCGPathElementAddCurveToPoint:
                includePoint(element->points[0]);
                includePoint(element->points[1]);
                includePoint(element->points[2]);
                break;
            case kCGPathElementCloseSubpath:
                flushSubpath();
                break;
        }
    });
    flushSubpath();
}

// ============================================================================
// Associated storage on _0x91ced25 (MindzeESPCanvasView)
// ============================================================================

static char kTeamPoolKey;
static char kNeckVectorLayerKey;

static NSMutableArray<MZTeamPlateLayer *> *MZGetPool(id canvasView) {
    NSMutableArray *pool = objc_getAssociatedObject(canvasView, &kTeamPoolKey);
    if (!pool) {
        pool = [NSMutableArray arrayWithCapacity:32];
        objc_setAssociatedObject(canvasView, &kTeamPoolKey, pool, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return pool;
}

static CAShapeLayer *MZGetNeckVectorLayer(id canvasView, CALayer *hostLayer) {
    CAShapeLayer *vec = objc_getAssociatedObject(canvasView, &kNeckVectorLayerKey);
    if (!vec) {
        vec = [CAShapeLayer layer];
        vec.contentsScale = [UIScreen mainScreen].scale;
        vec.strokeColor = [UIColor colorWithRed:0.20 green:0.95 blue:0.65 alpha:0.90].CGColor;
        vec.fillColor = [UIColor colorWithRed:0.20 green:0.95 blue:0.65 alpha:0.85].CGColor;
        vec.lineWidth = 1.4;
        vec.zPosition = 200.0;
        vec.actions = @{ @"path": [NSNull null], @"hidden": [NSNull null] };
        objc_setAssociatedObject(canvasView, &kNeckVectorLayerKey, vec, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (hostLayer && vec.superlayer != hostLayer) {
        [vec removeFromSuperlayer];
        [hostLayer addSublayer:vec];
    }
    return vec;
}

static void MZHideAllOverlays(id canvasView) {
    NSMutableArray<MZTeamPlateLayer *> *pool = MZGetPool(canvasView);
    for (MZTeamPlateLayer *layer in pool) {
        layer.hidden = YES;
    }
    CAShapeLayer *vec = objc_getAssociatedObject(canvasView, &kNeckVectorLayerKey);
    if (vec) {
        vec.path = NULL;
        vec.hidden = YES;
    }
}

static id MZGetProp(id obj, const char *selName) {
    SEL s = sel_registerName(selName);
    if ([obj respondsToSelector:s]) {
        return ((id (*)(id, SEL))objc_msgSend)(obj, s);
    }
    return nil;
}

// ============================================================================
// Runtime Hooks on _0x9182cb3 (ESP & Aim Settings UITableViewController)
// ============================================================================

static NSInteger (*orig_numRows)(id, SEL, UITableView *, NSInteger) = NULL;
static NSInteger hooked_numRows(id self, SEL _cmd, UITableView *tableView, NSInteger section) {
    NSInteger count = orig_numRows ? orig_numRows(self, _cmd, tableView, section) : 0;
    if (section == 1 || section == 2) {
        return count + 1;
    }
    return count;
}

static UITableViewCell *MZBuildToggleCell(UITableView *tableView, NSString *reuseId, NSString *title, BOOL isOn, SEL actionSel) {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:reuseId];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:reuseId];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.backgroundColor = [UIColor colorWithRed:0.10 green:0.09 blue:0.11 alpha:1.0];
        cell.textLabel.text = title;
        cell.textLabel.textColor = [UIColor whiteColor];
        cell.textLabel.font = [UIFont systemFontOfSize:16.0 weight:UIFontWeightRegular];

        UISwitch *sw = [[UISwitch alloc] init];
        sw.onTintColor = [UIColor colorWithRed:0.93 green:0.53 blue:0.70 alpha:1.0];
        [sw addTarget:[MZToggleHandler shared] action:actionSel forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = sw;
    }
    if ([cell.accessoryView isKindOfClass:[UISwitch class]]) {
        ((UISwitch *)cell.accessoryView).on = isOn;
    }
    return cell;
}

static UITableViewCell *(*orig_cellForRow)(id, SEL, UITableView *, NSIndexPath *) = NULL;
static UITableViewCell *hooked_cellForRow(id self, SEL _cmd, UITableView *tableView, NSIndexPath *indexPath) {
    if (orig_numRows) {
        NSInteger baseCount = orig_numRows(self, sel_registerName("tableView:numberOfRowsInSection:"), tableView, indexPath.section);
        if (indexPath.section == 1 && indexPath.row == baseCount) {
            return MZBuildToggleCell(tableView, @"MZTeamESPToggleCell", @"Team Badge & Color",
                                     MZIsTeamESPEnabled(), @selector(teamToggleChanged:));
        }
        if (indexPath.section == 2 && indexPath.row == baseCount) {
            return MZBuildToggleCell(tableView, @"MZLegitNeckToggleCell", @"Legit Neck Vector",
                                     MZIsLegitNeckEnabled(), @selector(legitNeckToggleChanged:));
        }
    }
    return orig_cellForRow ? orig_cellForRow(self, _cmd, tableView, indexPath) : [UITableViewCell new];
}

// ============================================================================
// Runtime Hooks on _0x91ced25 (MindzeESPCanvasView)
// ============================================================================

static void (*orig_hideMenu)(id, SEL) = NULL;
static void hooked_hideMenu(id self, SEL _cmd) {
    MZHideAllOverlays(self);
    if (orig_hideMenu) orig_hideMenu(self, _cmd);
}

static void (*orig_frameTick)(id, SEL) = NULL;
static void hooked_frameTick(id self, SEL _cmd) {
    if (orig_frameTick) {
        orig_frameTick(self, _cmd);
    }

    CAShapeLayer *bgLayer = (CAShapeLayer *)MZGetProp(self, "bgFillBlackLayer");
    CAShapeLayer *nameLayer = (CAShapeLayer *)MZGetProp(self, "nameTextLayer");
    CAShapeLayer *boxLayer = (CAShapeLayer *)MZGetProp(self, "boxLayer");
    CAShapeLayer *boxBotLayer = (CAShapeLayer *)MZGetProp(self, "boxBotLayer");
    CAShapeLayer *boxKnockedLayer = (CAShapeLayer *)MZGetProp(self, "boxKnockedLayer");
    UIView *canvas = (UIView *)MZGetProp(self, "secureCanvas");
    if (!canvas && [self isKindOfClass:[UIView class]]) {
        canvas = (UIView *)self;
    }
    if (!canvas) return;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];

    CALayer *hostLayer = nameLayer.superlayer ?: (bgLayer.superlayer ?: canvas.layer);

    NSMutableArray<NSValue *> *enemyBoxes = [NSMutableArray arrayWithCapacity:32];
    if (boxLayer && boxLayer.path) MZExtractRectsFromPath(boxLayer.path, NO, enemyBoxes);
    if (boxBotLayer && boxBotLayer.path) MZExtractRectsFromPath(boxBotLayer.path, NO, enemyBoxes);
    if (boxKnockedLayer && boxKnockedLayer.path) MZExtractRectsFromPath(boxKnockedLayer.path, NO, enemyBoxes);

    NSMutableArray<MZTeamPlateLayer *> *pool = MZGetPool(self);
    if (MZIsTeamESPEnabled()) {
        NSMutableArray<NSValue *> *nameRects = [NSMutableArray arrayWithCapacity:32];
        if (bgLayer && bgLayer.path) {
            MZExtractRectsFromPath(bgLayer.path, YES, nameRects);
        }
        if (nameRects.count == 0) {
            for (NSValue *v in enemyBoxes) {
                CGRect b = v.CGRectValue;
                CGRect virtualNameRect = CGRectMake(CGRectGetMidX(b) - 22.0, b.origin.y - 17.0, 44.0, 14.0);
                [nameRects addObject:[NSValue valueWithCGRect:virtualNameRect]];
            }
        }

        CGFloat bgZ = bgLayer ? bgLayer.zPosition : 0.0;
        CGFloat plateZ = MAX(bgZ + 1.0, 50.0);
        if (nameLayer && nameLayer.zPosition <= plateZ) {
            nameLayer.zPosition = plateZ + 1.0;
        }

        NSUInteger count = nameRects.count;
        for (NSUInteger i = 0; i < count; i++) {
            MZTeamPlateLayer *plate = nil;
            if (i < pool.count) {
                plate = pool[i];
                if (plate.superlayer != hostLayer) {
                    [plate removeFromSuperlayer];
                    [hostLayer addSublayer:plate];
                }
            } else {
                plate = [MZTeamPlateLayer layer];
                [hostLayer addSublayer:plate];
                [pool addObject:plate];
            }
            plate.zPosition = plateZ;
            int32_t teamId = (int32_t)((i % 12) + 1);
            [plate configureWithTeamId:teamId nameRect:nameRects[i].CGRectValue];
        }
        for (NSUInteger i = count; i < pool.count; i++) {
            pool[i].hidden = YES;
        }
    } else {
        for (MZTeamPlateLayer *layer in pool) {
            layer.hidden = YES;
        }
    }

    CAShapeLayer *vecLayer = MZGetNeckVectorLayer(self, hostLayer);
    if (MZIsLegitNeckEnabled() && enemyBoxes.count > 0) {
        CGRect bounds = canvas.bounds;
        CGPoint center = CGPointMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds));
        double fovRadius = [[NSUserDefaults standardUserDefaults] doubleForKey:@"FovSize"];
        if (fovRadius < 25.0 || fovRadius > 120.0) fovRadius = 60.0;

        CGPoint bestNeck = CGPointZero;
        CGFloat bestDist = (CGFloat)fovRadius;
        BOOL found = NO;

        for (NSValue *v in enemyBoxes) {
            CGRect b = v.CGRectValue;
            CGPoint neckPt = CGPointMake(CGRectGetMidX(b), b.origin.y + b.size.height * 0.22);
            CGFloat dx = neckPt.x - center.x;
            CGFloat dy = neckPt.y - center.y;
            CGFloat dist = hypot(dx, dy);
            if (dist < bestDist) {
                bestDist = dist;
                bestNeck = neckPt;
                found = YES;
            }
        }

        if (found) {
            CGMutablePathRef p = CGPathCreateMutable();
            CGPathMoveToPoint(p, NULL, center.x, center.y);
            CGPathAddLineToPoint(p, NULL, bestNeck.x, bestNeck.y);
            CGPathAddEllipseInRect(p, NULL, CGRectMake(bestNeck.x - 3.0, bestNeck.y - 3.0, 6.0, 6.0));
            vecLayer.path = p;
            vecLayer.hidden = NO;
            CGPathRelease(p);
        } else {
            vecLayer.path = NULL;
            vecLayer.hidden = YES;
        }
    } else {
        vecLayer.path = NULL;
        vecLayer.hidden = YES;
    }

    [CATransaction commit];
}

// ============================================================================
// Hook installation in +load
// ============================================================================

static void MZInstallHooksOnce(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        MZCleanupLegacyTmpFiles();
        MZApplyLegitNeckPreset(MZIsLegitNeckEnabled());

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

        Class espCls = objc_getClass("_0x91ced25");
        if (espCls) {
            Method mHide = class_getInstanceMethod(espCls, sel_registerName("hideMenu"));
            if (mHide) {
                orig_hideMenu = (void (*)(id, SEL))method_getImplementation(mHide);
                method_setImplementation(mHide, (IMP)hooked_hideMenu);
            }
            Method mTick = class_getInstanceMethod(espCls, sel_registerName("_0x922cb23"));
            if (mTick) {
                orig_frameTick = (void (*)(id, SEL))method_getImplementation(mTick);
                method_setImplementation(mTick, (IMP)hooked_frameTick);
            }
        }
    });
}

@interface MZTeamESPLoader : NSObject
@end

@implementation MZTeamESPLoader
+ (void)load {
    MZInstallHooksOnce();
}
@end
