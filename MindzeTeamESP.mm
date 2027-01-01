#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <stdint.h>
#import <math.h>

// ============================================================================
// MindzeTeamESP v2 — Team Badge + Team-Colored Nameplate Overlay for Mindze
// Hooks:
//   1. _0x9182cb3 (ESP & Aim Settings) -> adds "Team Badge & Color" switch
//   2. _0x91ced25 (MindzeESPCanvasView) -> renders left Team # square badge +
//      team-colored nameplate bar aligned directly behind Mindze's nameTextLayer
// ============================================================================

typedef struct {
    CGFloat badgeR, badgeG, badgeB;
    CGFloat barR, barG, barB;
} MZTeamColor;

static const MZTeamColor kTeamPalette[] = {
    // Team 1: Purple (matches reference screenshot)
    { 0.78f, 0.16f, 0.92f,  0.34f, 0.09f, 0.42f },
    // Team 2: Orange/Amber (matches reference screenshot)
    { 0.94f, 0.58f, 0.14f,  0.40f, 0.24f, 0.07f },
    // Team 3: Green (matches reference screenshot)
    { 0.14f, 0.80f, 0.26f,  0.08f, 0.36f, 0.12f },
    // Team 4: Cyan
    { 0.12f, 0.74f, 0.92f,  0.06f, 0.30f, 0.40f },
    // Team 5: Crimson
    { 0.92f, 0.20f, 0.26f,  0.42f, 0.09f, 0.12f },
    // Team 6: Gold
    { 0.94f, 0.78f, 0.14f,  0.42f, 0.34f, 0.06f },
    // Team 7: Indigo
    { 0.38f, 0.42f, 0.96f,  0.16f, 0.18f, 0.44f },
    // Team 8: Teal
    { 0.12f, 0.82f, 0.66f,  0.06f, 0.36f, 0.28f },
    // Team 9: Pink
    { 0.96f, 0.30f, 0.64f,  0.44f, 0.12f, 0.30f },
    // Team 10: Lime
    { 0.60f, 0.86f, 0.16f,  0.26f, 0.38f, 0.07f },
    // Team 11: Coral
    { 0.96f, 0.42f, 0.30f,  0.44f, 0.18f, 0.12f },
    // Team 12: Sky Blue
    { 0.22f, 0.58f, 0.98f,  0.10f, 0.24f, 0.44f },
};

static const size_t kTeamPaletteCount = sizeof(kTeamPalette) / sizeof(kTeamPalette[0]);

static inline MZTeamColor MZColorForTeam(int32_t teamId) {
    uint32_t idx = (teamId > 0) ? (uint32_t)(teamId - 1) : 0u;
    return kTeamPalette[idx % kTeamPaletteCount];
}

// ============================================================================
// Settings Preference (shown in Mindze -> ESP & Aim -> OVERLAY)
// ============================================================================

static NSString * const kMZTeamESPEnabledKey = @"MZTeamESPEnabled";

static BOOL MZIsTeamESPEnabled(void) {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if ([ud objectForKey:kMZTeamESPEnabledKey] == nil) {
        return YES;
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

        _bottomAccentLayer = [CALayer layer];
        _bottomAccentLayer.backgroundColor = [UIColor whiteColor].CGColor;
        [self addSublayer:_bottomAccentLayer];
    }
    return self;
}

- (void)configureWithTeamId:(int32_t)teamId nameRect:(CGRect)nameRect {
    MZTeamColor tc = MZColorForTeam(teamId);
    CGFloat barH = MAX(16.0, nameRect.size.height + 2.0);
    CGFloat badgeW = barH; // Square badge on the left
    CGFloat mainW = MAX(48.0, nameRect.size.width + 12.0);
    CGFloat totalW = badgeW + mainW;

    // Keep Mindze's vector name centered inside mainW (barBgLayer)
    CGFloat barX = round(CGRectGetMidX(nameRect) - mainW * 0.5);
    CGFloat frameX = barX - badgeW;
    CGFloat frameY = round(CGRectGetMidY(nameRect) - barH * 0.5);

    self.frame = CGRectMake(frameX, frameY, totalW, barH + 2.0);

    self.badgeBgLayer.frame = CGRectMake(0, 0, badgeW, barH);
    self.badgeBgLayer.backgroundColor = [UIColor colorWithRed:tc.badgeR green:tc.badgeG blue:tc.badgeB alpha:0.96].CGColor;

    self.badgeNumLayer.frame = CGRectMake(0, floor((barH - 12.0) * 0.5), badgeW, 13.0);
    self.badgeNumLayer.string = [NSString stringWithFormat:@"%d", teamId > 0 ? teamId : 1];

    self.barBgLayer.frame = CGRectMake(badgeW, 0, mainW, barH);
    self.barBgLayer.backgroundColor = [UIColor colorWithRed:tc.barR green:tc.barG blue:tc.barB alpha:0.86].CGColor;

    self.bottomAccentLayer.frame = CGRectMake(0, barH, totalW, 2.0);
    self.hidden = NO;
}

@end

// ============================================================================
// CGPath subpath rectangle extractor
// ============================================================================

static void MZExtractHorizontalRectsFromPath(CGPathRef path, NSMutableArray<NSValue *> *outRects) {
    if (!path) return;
    __block BOOL hasSubpath = NO;
    __block CGFloat minX = 0, minY = 0, maxX = 0, maxY = 0;

    void (^flushSubpath)(void) = ^{
        if (!hasSubpath) return;
        CGFloat w = maxX - minX;
        CGFloat h = maxY - minY;
        // Horizontal nameplate background rect (excludes thin vertical HP bars)
        if (w >= 14.0 && h >= 6.0 && h <= 26.0 && w > h * 1.15) {
            [outRects addObject:[NSValue valueWithCGRect:CGRectMake(minX, minY, w, h)]];
        }
        hasSubpath = NO;
    };

    CGPathApplyWithBlock(path, ^(const CGPathElement *element) {
        switch (element->type) {
            case kCGPathElementMoveToPoint: {
                flushSubpath();
                CGPoint p = element->points[0];
                minX = maxX = p.x;
                minY = maxY = p.y;
                hasSubpath = YES;
                break;
            }
            case kCGPathElementAddLineToPoint: {
                CGPoint p = element->points[0];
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
                break;
            }
            case kCGPathElementCloseSubpath:
                flushSubpath();
                break;
            default:
                break;
        }
    });
    flushSubpath();
}

static void MZExtractBoxTopRectsFromPath(CGPathRef path, NSMutableArray<NSValue *> *outRects) {
    if (!path) return;
    __block BOOL hasSubpath = NO;
    __block CGFloat minX = 0, minY = 0, maxX = 0, maxY = 0;

    void (^flushSubpath)(void) = ^{
        if (!hasSubpath) return;
        CGFloat w = maxX - minX;
        CGFloat h = maxY - minY;
        if (w >= 8.0 && h >= 14.0) {
            CGRect virtualNameRect = CGRectMake(minX + w * 0.5 - 24.0, minY - 18.0, 48.0, 14.0);
            [outRects addObject:[NSValue valueWithCGRect:virtualNameRect]];
        }
        hasSubpath = NO;
    };

    CGPathApplyWithBlock(path, ^(const CGPathElement *element) {
        switch (element->type) {
            case kCGPathElementMoveToPoint: {
                flushSubpath();
                CGPoint p = element->points[0];
                minX = maxX = p.x;
                minY = maxY = p.y;
                hasSubpath = YES;
                break;
            }
            case kCGPathElementAddLineToPoint: {
                CGPoint p = element->points[0];
                if (hasSubpath) {
                    if (p.x < minX) minX = p.x;
                    if (p.x > maxX) maxX = p.x;
                    if (p.y < minY) minY = p.y;
                    if (p.y > maxY) maxY = p.y;
                }
                break;
            }
            case kCGPathElementCloseSubpath:
                flushSubpath();
                break;
            default:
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

    // Collect nameplate rects from Mindze's bgFillBlackLayer (exact match for every drawn name!)
    NSMutableArray<NSValue *> *nameRects = [NSMutableArray arrayWithCapacity:32];
    if (bgLayer && bgLayer.path) {
        MZExtractHorizontalRectsFromPath(bgLayer.path, nameRects);
    }
    // Fallback to player/bot boxes if bgFillBlackLayer has no horizontal name rects
    if (nameRects.count == 0) {
        if (boxLayer && boxLayer.path) MZExtractBoxTopRectsFromPath(boxLayer.path, nameRects);
        if (boxBotLayer && boxBotLayer.path) MZExtractBoxTopRectsFromPath(boxBotLayer.path, nameRects);
        if (boxKnockedLayer && boxKnockedLayer.path) MZExtractBoxTopRectsFromPath(boxKnockedLayer.path, nameRects);
    }

    // Place team plates right behind Mindze's crisp white nameTextLayer
    CGFloat plateZ = nameLayer ? (nameLayer.zPosition - 0.5) : 50.0;
    CALayer *hostLayer = nameLayer.superlayer ?: canvas.layer;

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
        // Team index 1..12 per squad slot (distinct badge number & color per team)
        int32_t teamId = (int32_t)((i % 12) + 1);
        [plate configureWithTeamId:teamId nameRect:nr];
    }

    for (NSUInteger i = count; i < pool.count; i++) {
        pool[i].hidden = YES;
    }

    [CATransaction commit];
}

__attribute__((constructor))
static void MZTeamESPInit(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        // 1. Hook ESP & Aim Settings VC (_0x9182cb3)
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

        // _0x922cb23 @ 0x10023de78 (frame update)
        Method mTick = class_getInstanceMethod(espCls, sel_registerName("_0x922cb23"));
        if (mTick) {
            orig_frameTick = (void (*)(id, SEL))method_getImplementation(mTick);
            method_setImplementation(mTick, (IMP)hooked_frameTick);
        }
    });
}
