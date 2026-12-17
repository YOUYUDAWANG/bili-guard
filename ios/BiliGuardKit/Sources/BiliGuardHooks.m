#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import "BiliGuardKit-Swift.h"

// Helper for safe dynamic swizzling
static BOOL BGSwizzleInstanceMethod(Class cls, SEL origSel, IMP newImp, IMP *origImpOut) {
    if (!cls) return NO;
    Method origMethod = class_getInstanceMethod(cls, origSel);
    if (!origMethod) return NO;
    const char *types = method_getTypeEncoding(origMethod);
    IMP prev = method_getImplementation(origMethod);
    if (class_addMethod(cls, origSel, newImp, types)) {
        if (origImpOut) *origImpOut = prev;
        return YES;
    }
    if (origImpOut) *origImpOut = prev;
    method_setImplementation(origMethod, newImp);
    return YES;
}

static void BGSwizzleOrAddInstanceMethod(Class cls, SEL sel, IMP newImp, const char *fallbackTypes, IMP *origImpOut) {
    if (!cls) return;
    if (!BGSwizzleInstanceMethod(cls, sel, newImp, origImpOut)) {
        if (origImpOut) *origImpOut = NULL;
        class_addMethod(cls, sel, newImp, fallbackTypes);
    }
}

// ============================================================================
// 1. Player Hooks (BBPlayerPlayback & BBPlayerSeekbarWidgetV2) -> SponsorBlock
// ============================================================================

static IMP orig_playWithItem3 = NULL;
static void bg_playWithItem3(id self, SEL _cmd, id item, BOOL shouldSetFocus, BOOL shutdownCurrent) {
    if (orig_playWithItem3) {
        ((void (*)(id, SEL, id, BOOL, BOOL))orig_playWithItem3)(self, _cmd, item, shouldSetFocus, shutdownCurrent);
    }
    if (item && [item respondsToSelector:@selector(oid)]) {
        long long oid = ((long long (*)(id, SEL))objc_msgSend)(item, @selector(oid));
        long long cid = [item respondsToSelector:@selector(cid)]
            ? ((long long (*)(id, SEL))objc_msgSend)(item, @selector(cid))
            : 0;
        [[BiliSponsorBlockManager shared] onPlaybackItemChanged:self oid:oid cid:cid];
    }
}

static IMP orig_timeUpdate = NULL;
static void bg_timeUpdate(id self, SEL _cmd) {
    if (orig_timeUpdate) {
        ((void (*)(id, SEL))orig_timeUpdate)(self, _cmd);
    }
    double currentTime = [self respondsToSelector:@selector(currentTime)]
        ? ((double (*)(id, SEL))objc_msgSend)(self, @selector(currentTime))
        : -1;
    double duration = [self respondsToSelector:@selector(duration)]
        ? ((double (*)(id, SEL))objc_msgSend)(self, @selector(duration))
        : 0;
    if (currentTime >= 0) {
        [[BiliSponsorBlockManager shared] onPlaybackTimeUpdate:self currentTime:currentTime duration:duration];
    }
}

static IMP orig_seekbarUpdatePlayed = NULL;
static void bg_seekbarUpdatePlayed(id self, SEL _cmd, double time) {
    if (orig_seekbarUpdatePlayed) {
        ((void (*)(id, SEL, double))orig_seekbarUpdatePlayed)(self, _cmd, time);
    }
    if ([self respondsToSelector:@selector(trackView)]) {
        UIView *track = ((id (*)(id, SEL))objc_msgSend)(self, @selector(trackView));
        double duration = [self respondsToSelector:@selector(duration)]
            ? ((double (*)(id, SEL))objc_msgSend)(self, @selector(duration))
            : 0;
        if ([track isKindOfClass:[UIView class]] && duration > 0) {
            [[BiliSponsorBlockManager shared] onSeekbarUpdated:track duration:duration];
        }
    }
}

// ============================================================================
// 2. Comment Guard Hooks (BFCCommentBaseListVM & BFCCommentBaseTableVC)
// ============================================================================

static NSString *BGExtractOid(id vm) {
    if (!vm) return @"default";
    if ([vm respondsToSelector:@selector(oid)]) {
        id val = ((id (*)(id, SEL))objc_msgSend)(vm, @selector(oid));
        if ([val isKindOfClass:[NSString class]] && ((NSString *)val).length > 0) return val;
        if ([val respondsToSelector:@selector(description)]) return [val description];
    }
    return [NSString stringWithFormat:@"vm_%p", vm];
}

static IMP orig_vmAddObjects = NULL;
static void bg_vmAddObjects(id self, SEL _cmd, NSArray *arr) {
    NSArray *filtered = arr;
    if ([arr isKindOfClass:[NSArray class]] && arr.count > 0) {
        filtered = [[BiliGuardEngine shared] filterCommentModels:arr oid:BGExtractOid(self)];
    }
    if (orig_vmAddObjects) {
        ((void (*)(id, SEL, id))orig_vmAddObjects)(self, _cmd, filtered);
    }
}

static IMP orig_vmAddObjectsDedup = NULL;
static void bg_vmAddObjectsDedup(id self, SEL _cmd, NSArray *arr, BOOL dedup) {
    NSArray *filtered = arr;
    if ([arr isKindOfClass:[NSArray class]] && arr.count > 0) {
        filtered = [[BiliGuardEngine shared] filterCommentModels:arr oid:BGExtractOid(self)];
    }
    if (orig_vmAddObjectsDedup) {
        ((void (*)(id, SEL, id, BOOL))orig_vmAddObjectsDedup)(self, _cmd, filtered, dedup);
    }
}

static IMP orig_vmSetObjects = NULL;
static void bg_vmSetObjects(id self, SEL _cmd, NSArray *arr) {
    NSArray *filtered = arr;
    if ([arr isKindOfClass:[NSArray class]] && arr.count > 0) {
        filtered = [[BiliGuardEngine shared] filterCommentModels:arr oid:BGExtractOid(self)];
    }
    if (orig_vmSetObjects) {
        ((void (*)(id, SEL, id))orig_vmSetObjects)(self, _cmd, filtered);
    }
}

static NSString *BGCommentVCOid(UIViewController *vc) {
    if ([vc respondsToSelector:@selector(viewModel)]) {
        id vm = ((id (*)(id, SEL))objc_msgSend)(vc, @selector(viewModel));
        if (vm) return BGExtractOid(vm);
    }
    return @"default";
}

static IMP orig_commentVCLayout = NULL;
static void bg_commentVCLayout(UIViewController *self, SEL _cmd) {
    if (orig_commentVCLayout) {
        ((void (*)(id, SEL))orig_commentVCLayout)(self, _cmd);
    }
    [[BiliGuardCommentBannerHelper shared] updateBannerFor:self oid:BGCommentVCOid(self)];
}

static IMP orig_commentPageReload = NULL;
static void bg_commentPageReload(UIViewController *self, SEL _cmd) {
    if (orig_commentPageReload) {
        ((void (*)(id, SEL))orig_commentPageReload)(self, _cmd);
    }
    [[BiliGuardCommentBannerHelper shared] updateBannerFor:self oid:BGCommentVCOid(self)];
}

// ============================================================================
// 3. Danmaku Guard Hooks (BBPlayerDanmakuBlockService) -> 串子弹幕零延迟过滤
// ============================================================================

static IMP orig_dmBlockedRegExpr = NULL;
static NSSet *bg_dmBlockedRegExpr(id self, SEL _cmd) {
    NSSet *orig = orig_dmBlockedRegExpr ? ((id (*)(id, SEL))orig_dmBlockedRegExpr)(self, _cmd) : nil;
    NSMutableSet *merged = orig ? [orig mutableCopy] : [NSMutableSet set];
    id sample = [orig anyObject];
    if ([sample isKindOfClass:[NSString class]]) {
        [merged unionSet:[[BiliGuardEngine shared] extraDanmakuPatterns]];
    } else {
        [merged unionSet:[[BiliGuardEngine shared] extraDanmakuRegexObjects]];
    }
    return merged;
}

static IMP orig_dmBlockedRegPattern = NULL;
static NSSet *bg_dmBlockedRegPattern(id self, SEL _cmd) {
    NSSet *orig = orig_dmBlockedRegPattern ? ((id (*)(id, SEL))orig_dmBlockedRegPattern)(self, _cmd) : nil;
    NSMutableSet *merged = orig ? [orig mutableCopy] : [NSMutableSet set];
    [merged unionSet:[[BiliGuardEngine shared] extraDanmakuPatterns]];
    return merged;
}

static IMP orig_dmBlockedKeywords = NULL;
static NSSet *bg_dmBlockedKeywords(id self, SEL _cmd) {
    NSSet *orig = orig_dmBlockedKeywords ? ((id (*)(id, SEL))orig_dmBlockedKeywords)(self, _cmd) : nil;
    NSMutableSet *merged = orig ? [orig mutableCopy] : [NSMutableSet set];
    [merged unionSet:[[BiliGuardEngine shared] extraDanmakuKeywords]];
    return merged;
}

static IMP orig_dmBlockedHashes = NULL;
static NSSet *bg_dmBlockedHashes(id self, SEL _cmd) {
    NSSet *orig = orig_dmBlockedHashes ? ((id (*)(id, SEL))orig_dmBlockedHashes)(self, _cmd) : nil;
    NSMutableSet *merged = orig ? [orig mutableCopy] : [NSMutableSet set];
    [merged unionSet:[[BiliGuardEngine shared] extraDanmakuBlockedHashes]];
    return merged;
}

// ============================================================================
// 4. Settings Entry Hook (BBPhoneSettingMainVC) -> Coexists cleanly w/ BiliBiliMApp
// ============================================================================

static BOOL BGIsMainSettingVC(UIViewController *vc) {
    return [vc.navigationItem.title isEqualToString:@"设置"];
}

static NSInteger BGLastSection(UIViewController *vc, UITableView *tableView) {
    if ([vc respondsToSelector:@selector(numberOfSectionsInTableView:)]) {
        NSInteger secs = ((NSInteger (*)(id, SEL, id))objc_msgSend)(vc, @selector(numberOfSectionsInTableView:), tableView);
        return MAX(0, secs - 1);
    }
    return 0;
}

static IMP orig_settingNumRows = NULL;
static NSInteger bg_settingNumRows(UIViewController *self, SEL _cmd, UITableView *tableView, NSInteger section) {
    NSInteger base = orig_settingNumRows ? ((NSInteger (*)(id, SEL, id, NSInteger))orig_settingNumRows)(self, _cmd, tableView, section) : 0;
    if (BGIsMainSettingVC(self) && section == BGLastSection(self, tableView)) {
        return base + 1;
    }
    return base;
}

static IMP orig_settingCellForRow = NULL;
static UITableViewCell *bg_settingCellForRow(UIViewController *self, SEL _cmd, UITableView *tableView, NSIndexPath *indexPath) {
    if (BGIsMainSettingVC(self) && indexPath.section == BGLastSection(self, tableView)) {
        NSInteger base = orig_settingNumRows ? ((NSInteger (*)(id, SEL, id, NSInteger))orig_settingNumRows)(self, @selector(tableView:numberOfRowsInSection:), tableView, indexPath.section) : 0;
        if (indexPath.row == base) {
            static NSString *const kBGSettingCellId = @"BiliGuardSettingEntryCell";
            UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:kBGSettingCellId];
            if (!cell) {
                cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:kBGSettingCellId];
            }
            cell.textLabel.text = @"空降助手与守护";
            cell.detailTextLabel.text = @"bsb.prts.cc";
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            return cell;
        }
    }
    return orig_settingCellForRow ? ((id (*)(id, SEL, id, id))orig_settingCellForRow)(self, _cmd, tableView, indexPath) : [[UITableViewCell alloc] init];
}

static IMP orig_settingHeightForRow = NULL;
static CGFloat bg_settingHeightForRow(UIViewController *self, SEL _cmd, UITableView *tableView, NSIndexPath *indexPath) {
    if (BGIsMainSettingVC(self) && indexPath.section == BGLastSection(self, tableView)) {
        NSInteger base = orig_settingNumRows ? ((NSInteger (*)(id, SEL, id, NSInteger))orig_settingNumRows)(self, @selector(tableView:numberOfRowsInSection:), tableView, indexPath.section) : 0;
        if (indexPath.row == base) {
            return 48.0;
        }
    }
    return orig_settingHeightForRow ? ((CGFloat (*)(id, SEL, id, id))orig_settingHeightForRow)(self, _cmd, tableView, indexPath) : 44.0;
}

static IMP orig_settingDidSelect = NULL;
static void bg_settingDidSelect(UIViewController *self, SEL _cmd, UITableView *tableView, NSIndexPath *indexPath) {
    if (BGIsMainSettingVC(self) && indexPath.section == BGLastSection(self, tableView)) {
        NSInteger base = orig_settingNumRows ? ((NSInteger (*)(id, SEL, id, NSInteger))orig_settingNumRows)(self, @selector(tableView:numberOfRowsInSection:), tableView, indexPath.section) : 0;
        if (indexPath.row == base) {
            [tableView deselectRowAtIndexPath:indexPath animated:YES];
            [BiliGuardSettingsViewController presentFrom:self];
            return;
        }
    }
    if (orig_settingDidSelect) {
        ((void (*)(id, SEL, id, id))orig_settingDidSelect)(self, _cmd, tableView, indexPath);
    }
}

// ============================================================================
// Bootstrap
// ============================================================================

static void BGInstallAllHooks(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        // Touch singletons so config/engine are ready
        (void)[BiliGuardConfigStore shared];
        (void)[BiliGuardEngine shared];
        (void)[BiliSponsorBlockManager shared];

        // 1. Player
        Class playbackCls = NSClassFromString(@"BBPlayerPlayback");
        BGSwizzleInstanceMethod(playbackCls, @selector(playWithItem:shouldSetFocus:shutdownCurrentItem:), (IMP)bg_playWithItem3, &orig_playWithItem3);
        BGSwizzleInstanceMethod(playbackCls, @selector(timeUpdate), (IMP)bg_timeUpdate, &orig_timeUpdate);

        Class seekbarCls = NSClassFromString(@"BBPlayerSeekbarWidgetV2");
        BGSwizzleInstanceMethod(seekbarCls, @selector(updatePlayedTrackView:), (IMP)bg_seekbarUpdatePlayed, &orig_seekbarUpdatePlayed);

        // 2. Comments
        Class commentVMCls = NSClassFromString(@"BFCCommentBaseListVM");
        BGSwizzleInstanceMethod(commentVMCls, @selector(addObjectsFromArray:), (IMP)bg_vmAddObjects, &orig_vmAddObjects);
        BGSwizzleInstanceMethod(commentVMCls, @selector(addObjectsFromArray:removeDuplicate:), (IMP)bg_vmAddObjectsDedup, &orig_vmAddObjectsDedup);
        BGSwizzleInstanceMethod(commentVMCls, @selector(setObjects:), (IMP)bg_vmSetObjects, &orig_vmSetObjects);

        Class commentVCCls = NSClassFromString(@"BFCCommentBaseTableVC");
        BGSwizzleInstanceMethod(commentVCCls, @selector(viewWillLayoutSubviews), (IMP)bg_commentVCLayout, &orig_commentVCLayout);
        Class commentPageCls = NSClassFromString(@"BFCCommentPageTableVC");
        BGSwizzleInstanceMethod(commentPageCls, @selector(reloadTableView), (IMP)bg_commentPageReload, &orig_commentPageReload);

        // 3. Danmaku
        Class dmBlockCls = NSClassFromString(@"BBPlayerDanmakuBlockService");
        BGSwizzleInstanceMethod(dmBlockCls, @selector(blockedRegExpression), (IMP)bg_dmBlockedRegExpr, &orig_dmBlockedRegExpr);
        BGSwizzleInstanceMethod(dmBlockCls, @selector(blockedRegPattern), (IMP)bg_dmBlockedRegPattern, &orig_dmBlockedRegPattern);
        BGSwizzleInstanceMethod(dmBlockCls, @selector(blockedKeywords), (IMP)bg_dmBlockedKeywords, &orig_dmBlockedKeywords);
        BGSwizzleInstanceMethod(dmBlockCls, @selector(blockedUserHashes), (IMP)bg_dmBlockedHashes, &orig_dmBlockedHashes);

        // 4. Settings (install slightly delayed so BiliBiliMDDylib's Logos hooks finish first)
        Class settingCls = NSClassFromString(@"BBPhoneSettingMainVC");
        BGSwizzleInstanceMethod(settingCls, @selector(tableView:numberOfRowsInSection:), (IMP)bg_settingNumRows, &orig_settingNumRows);
        BGSwizzleInstanceMethod(settingCls, @selector(tableView:cellForRowAtIndexPath:), (IMP)bg_settingCellForRow, &orig_settingCellForRow);
        BGSwizzleInstanceMethod(settingCls, @selector(tableView:heightForRowAtIndexPath:), (IMP)bg_settingHeightForRow, &orig_settingHeightForRow);
        BGSwizzleOrAddInstanceMethod(settingCls, @selector(tableView:didSelectRowAtIndexPath:), (IMP)bg_settingDidSelect, "v@:@@", &orig_settingDidSelect);

        NSLog(@"[BiliGuardKit] Installed all open-source SponsorBlock + Comment/Danmaku Guard hooks.");
    });
}

__attribute__((constructor))
static void BiliGuardBootstrap(void) {
    // Delay until UIApplicationDidFinishLaunchingNotification so libBiliBiliMDDylib Logos hooks install first
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidFinishLaunchingNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(__unused NSNotification *note) {
        BGInstallAllHooks();
    }];
}
