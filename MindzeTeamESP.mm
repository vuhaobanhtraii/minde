#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <stdint.h>
#import <math.h>

// ============================================================================
// MindzeTeamESP v3 — Team Badge + Team-Colored Nameplate Overlay for Mindze
// Fixes in v3:
//   - Installs hooks in +load (synchronous, no dispatch_after race in HUD proc)
//   - Syncs toggle via both NSUserDefaults and /tmp/mz_teamesp_enabled.txt
//   - Uses valid CATextLayer font name (@"HelveticaNeue-Bold") instead of UIFont*
//   - Handles all CGPathElement types (incl. curves) & relaxed rect bounds
//   - Enforces zPosition ordering: bgFillBlackLayer < TeamPlate < nameTextLayer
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
// Cross-process Settings Preference (Main App <-> HUD Daemon)
// ============================================================================

static NSString * const kMZTeamESPEnabledKey = @"MZTeamESPEnabled";
static NSString * const kMZTeamESPFlagPath = @"/tmp/mz_teamesp_enabled.txt";

static BOOL MZIsTeamESPEnabled(void) {
    NSString *flag = [NSString stringWithContentsOfFile:kMZTeamESPFlagPath encoding:NSUTF8StringEncoding error:nil];
    if (flag.length > 0) {
        return [flag hasPrefix:@"1"];
    }
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if ([ud objectForKey:kMZTeamESPEnabledKey] != nil) {
        return [ud boolForKey:kMZTeamESPEnabledKey];
    }
    return YES;
}

static void MZSetTeamESPEnabled(BOOL enabled) {
    [[NSUserDefaults standardUserDefaults] setBool:enabled forKey:kMZTeamESPEnabledKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [(enabled ? @"1" : @"0") writeToFile:kMZTeamESPFlagPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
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
    MZSetTeamESPEnabled(sender.isOn);
}
@end

// ============================================================================
// Reusable CALayer for one enemy team nameplate bar:
//   [ Bright Team # Square | Dark Team-Colored Bar (under Mindze nameTextLayer) ]
//   [======================== Thin white bottom accent =========================]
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
// CGPath subpath rectangle extractor (handles ALL element types)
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
                CGRect virtualNameRect = CGRectMake(minX + w * 0.5 - 22.0, minY - 17.0, 44.0, 14.0);
                [outRects addObject:[NSValue valueWithCGRect:virtualNameRect]];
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
// Associated pool on _0x91ced25 (MindzeESPCanvasView)
// ============================================================================

static char kTeamPoolKey;

static NSMutableArray<MZTeamPlateLayer *> *MZGetPool(id canvasView) {
    NSMutableArray *pool = objc_getAssociatedObject(canvasView, &kTeamPoolKey);
    if (!pool) {
        pool = [NSMutableArray arrayWithCapacity:32];
        objc_setAssociatedObject(canvasView, &kTeamPoolKey, pool, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return pool;
}

static void MZHideAllPool(id canvasView) {
    NSMutableArray<MZTeamPlateLayer *> *pool = MZGetPool(canvasView);
    for (MZTeamPlateLayer *layer in pool) {
        layer.hidden = YES;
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

    if (!MZIsTeamESPEnabled()) {
        MZHideAllPool(self);
        [CATransaction commit];
        return;
    }

    NSMutableArray<NSValue *> *nameRects = [NSMutableArray arrayWithCapacity:32];
    if (bgLayer && bgLayer.path) {
        MZExtractRectsFromPath(bgLayer.path, YES, nameRects);
    }
    if (nameRects.count == 0) {
        if (boxLayer && boxLayer.path) MZExtractRectsFromPath(boxLayer.path, NO, nameRects);
        if (boxBotLayer && boxBotLayer.path) MZExtractRectsFromPath(boxBotLayer.path, NO, nameRects);
        if (boxKnockedLayer && boxKnockedLayer.path) MZExtractRectsFromPath(boxKnockedLayer.path, NO, nameRects);
    }

    CALayer *hostLayer = nameLayer.superlayer ?: (bgLayer.superlayer ?: canvas.layer);
    CGFloat bgZ = bgLayer ? bgLayer.zPosition : 0.0;
    CGFloat plateZ = MAX(bgZ + 1.0, 50.0);
    if (nameLayer && nameLayer.zPosition <= plateZ) {
        nameLayer.zPosition = plateZ + 1.0;
    }

    NSMutableArray<MZTeamPlateLayer *> *pool = MZGetPool(self);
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

        CGRect nr = [nameRects[i] CGRectValue];
        int32_t teamId = (int32_t)((i % 12) + 1);
        [plate configureWithTeamId:teamId nameRect:nr];
    }

    for (NSUInteger i = count; i < pool.count; i++) {
        pool[i].hidden = YES;
    }

    [CATransaction commit];
}

// ============================================================================
// Hook installation in +load (runs immediately before main / HUD boot)
// ============================================================================

static void MZInstallHooksOnce(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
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
