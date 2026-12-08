#import "Popup.h"
#include <roothide.h>
#import "Screen.h"
#import "Record.h"
#include "Play.h"
#include "AlertBox.h"
#include "Toast.h"
#include "Common.h"
#include "Config.h"
#import <UIKit/UIKit.h>
#import <Photos/Photos.h>

#define BTN_H 40
#define SETTINGS_KEY_REPEAT  @"repeat_times"
#define SETTINGS_KEY_SPEED   @"speed"
#define SETTINGS_KEY_INTERVAL @"interval"
#define SETTINGS_KEY_ENABLED @"settings_enabled"

static UIButton* makeBtn(NSString *title, UIColor *color) {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    b.backgroundColor = [UIColor secondarySystemBackgroundColor];
    b.layer.cornerRadius = 8;
    b.layer.borderColor = color.CGColor;
    b.layer.borderWidth = 1;
    [b setTitleColor:color forState:UIControlStateNormal];
    return b;
}

static UIImage *panelSymbol(NSString *name) {
    if (@available(iOS 13.0, *)) {
        return [UIImage systemImageNamed:name];
    }
    return nil;
}

static void styleIconButton(UIButton *button, NSString *symbolName, UIColor *color) {
    UIImage *image = panelSymbol(symbolName);
    if (image) {
        [button setImage:image forState:UIControlStateNormal];
        button.tintColor = color;
    }
    button.backgroundColor = [UIColor secondarySystemBackgroundColor];
    button.layer.cornerRadius = 8;
}

@implementation PopupWindow
{
    UIWindow            *_window;
    UISegmentedControl  *_tabControl;
    UIScrollView        *_autoScrollView;
    UIScrollView        *_handsFreeScrollView;
    UIScrollView        *_scriptScrollView;
    UIView              *_scriptsContainer;
    UIButton            *_gearBtn;
    // Hands-free accessibility controls
    UISegmentedControl  *_hfAppSeg;
    UISegmentedControl  *_hfSecSeg;
    UISegmentedControl  *_hfDurSeg;
    UILabel             *_hfSummaryLbl;
    // Auto TikTok native controls inside bun bubble
    UIButton            *_autoAlbumBtn;
    NSString            *_selectedAlbumName;
    NSInteger            _selectedAlbumCount;
    UISegmentedControl  *_autoModeSeg;
    UILabel             *_autoStep3Lbl;
    UISegmentedControl  *_autoHourSeg;
    UISegmentedControl  *_autoGapSeg;
    UITextField         *_autoQtyField;
    UIButton            *_autoAllBtn;
    BOOL                 _autoUseAll;
    UISegmentedControl  *_autoAudSeg;
    UISegmentedControl  *_autoRealSeg;
    UILabel             *_autoSummaryLbl;
    int                  _repeatCount;
    float                _speed;
    float                _interval;
    BOOL                 _settingsVisible;  // whether to show settings dialog before playing
    BOOL                 isShown;
}

- (id) init {
    self = [super init];
    if (self) {
        _repeatCount = 0;
        _speed = 1.0f;
        _interval = 0.0f;
        _settingsVisible = NO;
        isShown = NO;
        [self buildWindow];
    }
    return self;
}

- (void) buildWindow {
    dispatch_async(dispatch_get_main_queue(), ^{
        CGRect sb = [UIScreen mainScreen].bounds;
        CGFloat shortSide = MIN(sb.size.width, sb.size.height);
        CGFloat longSide  = MAX(sb.size.width, sb.size.height);
        CGFloat pw = shortSide * 0.80f;
        pw = MAX(pw, 286); pw = MIN(pw, 360);
        CGFloat ph = longSide * 0.62f;
        ph = MAX(ph, 380); ph = MIN(ph, 500);
        CGFloat cx = CGRectGetMidX(sb) - pw/2;
        CGFloat cy = CGRectGetMidY(sb) - ph/2;

        UIWindowScene *scene = (UIWindowScene *)[[UIApplication sharedApplication].connectedScenes anyObject];
        if (scene) {
            _window = [[UIWindow alloc] initWithWindowScene:scene];
            _window.frame = CGRectMake(cx, cy, pw, ph);
        } else {
            _window = [[UIWindow alloc] initWithFrame:CGRectMake(cx, cy, pw, ph)];
        }
        _window.windowLevel = UIWindowLevelAlert + 1;
        _window.autoresizingMask = UIViewAutoresizingNone; // prevent auto-stretch on rotation

        UIViewController *rvc = [[UIViewController alloc] init];
        rvc.view.backgroundColor = [UIColor systemBackgroundColor];
        rvc.view.layer.cornerRadius = 14;
        rvc.view.layer.borderColor = [UIColor separatorColor].CGColor;
        rvc.view.layer.borderWidth = 1;
        rvc.view.clipsToBounds = YES;
        _window.rootViewController = rvc;
        UIView *cv = rvc.view;

        // Header
        UILabel *ttl = [[UILabel alloc] initWithFrame:CGRectMake(12,8,pw-104,30)];
        ttl.text = @"bunAuto"; ttl.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
        ttl.textColor = [UIColor colorWithRed:1.0 green:0.353 blue:0.431 alpha:1.0]; [cv addSubview:ttl];

        // ⚙️ toggle — tap to enable/disable "ask settings before play"
        _gearBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        [_gearBtn setTitle:@"⚙️" forState:UIControlStateNormal];
        _gearBtn.frame = CGRectMake(pw-80, 6, 36, 36);
        [_gearBtn setTitle:@"" forState:UIControlStateNormal];
        styleIconButton(_gearBtn, @"slider.horizontal.3", [UIColor colorWithRed:1.0 green:0.353 blue:0.431 alpha:1.0]);
        [_gearBtn addAction:[UIAction actionWithTitle:@"" image:nil identifier:nil handler:^(__kindof UIAction *a) {
            _settingsVisible = !_settingsVisible;
            [self updateSettingsButtonAppearance];
            [self saveSettings:_repeatCount speed:_speed interval:_interval enabled:_settingsVisible];
        }] forControlEvents:UIControlEventTouchUpInside];
        [cv addSubview:_gearBtn];

        // Close button
        UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        [closeBtn setTitle:@"✕" forState:UIControlStateNormal];
        closeBtn.frame = CGRectMake(pw-42, 6, 36, 36);
        [closeBtn setTitle:@"" forState:UIControlStateNormal];
        styleIconButton(closeBtn, @"xmark", [UIColor secondaryLabelColor]);
        [closeBtn addAction:[UIAction actionWithTitle:@"" image:nil identifier:nil handler:^(__kindof UIAction *a) {
            [self hide];
        }] forControlEvents:UIControlEventTouchUpInside];
        [cv addSubview:closeBtn];

        [cv addSubview:[self makeSepAt:CGRectMake(0,46,pw,1)]];

        // 3-Tab switcher: Auto TikTok | Hỗ trợ xem | Kịch bản
        _tabControl = [[UISegmentedControl alloc] initWithItems:@[@"Auto TikTok", @"Hỗ trợ xem", @"Kịch bản"]];
        _tabControl.frame = CGRectMake(8, 52, pw - 16, 30);
        _tabControl.selectedSegmentIndex = 0;
        [_tabControl addAction:[UIAction actionWithTitle:@"" image:nil identifier:nil handler:^(__kindof UIAction *a) {
            NSInteger idx = _tabControl.selectedSegmentIndex;
            _autoScrollView.hidden = (idx != 0);
            _handsFreeScrollView.hidden = (idx != 1);
            _scriptsContainer.hidden = (idx != 2);
        }] forControlEvents:UIControlEventValueChanged];
        [cv addSubview:_tabControl];

        CGFloat bodyTop = 88;
        CGFloat bodyH = ph - bodyTop - 6;

        // === TAB 1: BẢNG AUTO TIKTOK NATIVE TRONG BONG BÓNG BUN ===
        _autoScrollView = [[UIScrollView alloc] initWithFrame:CGRectMake(0, bodyTop, pw, bodyH)];
        _autoScrollView.backgroundColor = [UIColor clearColor];
        [self buildAutoTikTokTabWithWidth:pw];
        [cv addSubview:_autoScrollView];

        // === TAB 2: HỖ TRỢ XEM RẢNH TAY (ACCESSIBILITY AUTO-SWIPE) ===
        _handsFreeScrollView = [[UIScrollView alloc] initWithFrame:CGRectMake(0, bodyTop, pw, bodyH)];
        _handsFreeScrollView.backgroundColor = [UIColor clearColor];
        _handsFreeScrollView.hidden = YES;
        [self buildHandsFreeTabWithWidth:pw];
        [cv addSubview:_handsFreeScrollView];

        // === TAB 3: KỊCH BẢN (GHI / DỪNG + DANH SÁCH CŨ) ===
        _scriptsContainer = [[UIView alloc] initWithFrame:CGRectMake(0, bodyTop, pw, bodyH)];
        _scriptsContainer.hidden = YES;
        [cv addSubview:_scriptsContainer];

        CGFloat btnW = (pw - 24) / 2;
        UIButton *recBtn = makeBtn(@"⏺  REC", [UIColor systemRedColor]);
        recBtn.frame = CGRectMake(8, 2, btnW, BTN_H);
        [recBtn setTitle:@"Ghi" forState:UIControlStateNormal];
        [recBtn setImage:panelSymbol(@"record.circle.fill") forState:UIControlStateNormal];
        recBtn.tintColor = [UIColor systemRedColor];
        recBtn.backgroundColor = [UIColor.systemRedColor colorWithAlphaComponent:0.12];
        [recBtn addAction:[UIAction actionWithTitle:@"" image:nil identifier:nil handler:^(__kindof UIAction *a) {
            [self recordingStart];
        }] forControlEvents:UIControlEventTouchUpInside];
        [_scriptsContainer addSubview:recBtn];

        UIButton *stopBtn = makeBtn(@"Dừng", [UIColor secondaryLabelColor]);
        stopBtn.frame = CGRectMake(pw/2+4, 2, btnW, BTN_H);
        [stopBtn setImage:panelSymbol(@"stop.fill") forState:UIControlStateNormal];
        stopBtn.tintColor = [UIColor secondaryLabelColor];
        [stopBtn addAction:[UIAction actionWithTitle:@"" image:nil identifier:nil handler:^(__kindof UIAction *a) {
            [self stopAction];
        }] forControlEvents:UIControlEventTouchUpInside];
        [_scriptsContainer addSubview:stopBtn];

        [_scriptsContainer addSubview:[self makeSepAt:CGRectMake(0, BTN_H+8, pw, 1)]];

        UILabel *sl = [[UILabel alloc] initWithFrame:CGRectMake(12, BTN_H+12, pw-20, 18)];
        sl.text = @"Kịch bản"; sl.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
        sl.textColor = [UIColor secondaryLabelColor]; [_scriptsContainer addSubview:sl];

        CGFloat scrollTop = BTN_H + 34;
        _scriptScrollView = [[UIScrollView alloc] initWithFrame:CGRectMake(0, scrollTop, pw, bodyH - scrollTop)];
        _scriptScrollView.backgroundColor = [UIColor clearColor];
        [_scriptsContainer addSubview:_scriptScrollView];

        // Reposition on rotation
        [[NSNotificationCenter defaultCenter] addObserverForName:UIDeviceOrientationDidChangeNotification
            object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *n) {
                if (isShown) [self repositionWindow];
            }];
    });
}

- (UIView*) makeSepAt:(CGRect)r {
    UIView *s = [[UIView alloc] initWithFrame:r];
    s.backgroundColor = [UIColor separatorColor];
    return s;
}

- (UILabel*) makeAutoLabel:(NSString*)text frame:(CGRect)f {
    UILabel *l = [[UILabel alloc] initWithFrame:f];
    l.text = text;
    l.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
    l.textColor = [UIColor secondaryLabelColor];
    return l;
}

- (NSInteger) videoCountForCollection:(PHAssetCollection*)col {
    PHFetchOptions *opt = [[PHFetchOptions alloc] init];
    opt.predicate = [NSPredicate predicateWithFormat:@"mediaType = %d", PHAssetMediaTypeVideo];
    if (col) {
        return [PHAsset fetchAssetsInAssetCollection:col options:opt].count;
    }
    return [PHAsset fetchAssetsWithOptions:opt].count;
}

- (void) showAlbumPicker {
    NSMutableArray<NSDictionary *> *albums = [NSMutableArray array];
    NSInteger allVideos = [self videoCountForCollection:nil];
    [albums addObject:@{@"name": @"Gần đây", @"count": @(allVideos)}];

    PHFetchResult<PHAssetCollection *> *res =
        [PHAssetCollection fetchAssetCollectionsWithType:PHAssetCollectionTypeAlbum
                                                 subtype:PHAssetCollectionSubtypeAny
                                                 options:nil];
    BOOL hasBunAuto = NO;
    for (PHAssetCollection *col in res) {
        if (col.localizedTitle.length > 0) {
            NSInteger cnt = [self videoCountForCollection:col];
            [albums addObject:@{@"name": col.localizedTitle, @"count": @(cnt)}];
            if ([[col.localizedTitle lowercaseString] isEqualToString:@"bunauto"]) {
                hasBunAuto = YES;
            }
        }
    }
    if (!hasBunAuto) {
        [albums insertObject:@{@"name": @"bunAuto", @"count": @30} atIndex:0];
    }

    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Chọn Album bộ sưu tập"
                                                                   message:@"Chọn kho video muốn lên lịch TikTok"
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSDictionary *entry in albums) {
        NSString *name = entry[@"name"];
        NSInteger cnt = [entry[@"count"] integerValue];
        NSString *label = [NSString stringWithFormat:@"%@ (%ld video)", name, (long)cnt];
        [sheet addAction:[UIAlertAction actionWithTitle:label style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            _selectedAlbumName = name;
            _selectedAlbumCount = cnt;
            [_autoAlbumBtn setTitle:[NSString stringWithFormat:@"📁 %@ (%ld video) ▾", name, (long)cnt]
                           forState:UIControlStateNormal];
            [self syncAutoFlowUI];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
    if (sheet.popoverPresentationController && _autoAlbumBtn) {
        sheet.popoverPresentationController.sourceView = _autoAlbumBtn;
        sheet.popoverPresentationController.sourceRect = _autoAlbumBtn.bounds;
    }
    [_window.rootViewController presentViewController:sheet animated:YES completion:nil];
}

- (int) effectiveVideoCount {
    BOOL is30Days = (_autoModeSeg.selectedSegmentIndex == 0);
    int maxAllowed = is30Days ? 60 : 24;
    if (_autoUseAll) {
        int base = (_selectedAlbumCount > 0) ? (int)_selectedAlbumCount : (is30Days ? 30 : 5);
        return MIN(base, maxAllowed);
    }
    int typed = [_autoQtyField.text intValue];
    if (typed <= 0) typed = is30Days ? 30 : 5;
    return MIN(typed, maxAllowed);
}

- (void) syncAutoFlowUI {
    BOOL is30Days = (_autoModeSeg.selectedSegmentIndex == 0);
    _autoHourSeg.hidden = !is30Days;
    _autoGapSeg.hidden = is30Days;
    _autoStep3Lbl.text = is30Days ? @"3. Chọn giờ đồng bộ (30 ngày)" : @"3. Chọn thời gian cách nhau";

    NSString *allTitle = is30Days ? (_autoUseAll ? @"✓ Tất cả (≤60)" : @"Tất cả (≤60)")
                                  : (_autoUseAll ? @"✓ Tất cả Album" : @"Tất cả Album");
    [_autoAllBtn setTitle:allTitle forState:UIControlStateNormal];
    _autoAllBtn.backgroundColor = _autoUseAll
        ? [UIColor colorWithRed:0.145 green:0.957 blue:0.933 alpha:1.0]
        : [UIColor secondarySystemBackgroundColor];
    [_autoAllBtn setTitleColor:(_autoUseAll ? [UIColor blackColor] : [UIColor systemTealColor])
                      forState:UIControlStateNormal];

    if (_autoUseAll) {
        _autoQtyField.text = [NSString stringWithFormat:@"%d", [self effectiveVideoCount]];
    }
    [self updateAutoSummary];
}

- (void) updateAutoSummary {
    if (!_autoSummaryLbl) return;
    NSArray *hours  = @[@"08:00", @"11:00", @"14:00", @"18:00", @"20:00"];
    NSArray *gaps   = @[@1, @2, @3, @4, @6];
    BOOL is30Days = (_autoModeSeg.selectedSegmentIndex == 0);
    int cnt = [self effectiveVideoCount];
    NSString *hr = hours[_autoHourSeg.selectedSegmentIndex];
    int gap = [gaps[_autoGapSeg.selectedSegmentIndex] intValue];
    NSString *alb = _selectedAlbumName.length ? _selectedAlbumName : @"bunAuto";
    if (is30Days) {
        NSDate *now = [NSDate date];
        NSDate *end = [now dateByAddingTimeInterval:29 * 86400];
        NSDateFormatter *df = [[NSDateFormatter alloc] init];
        df.dateFormat = @"dd/MM";
        _autoSummaryLbl.text = [NSString stringWithFormat:@"%@→%@ lúc %@ · %d video (%@) · >30 quay ngày 1 +6h",
            [df stringFromDate:now], [df stringFromDate:end], hr, cnt, alb];
    } else {
        _autoSummaryLbl.text = [NSString stringWithFormat:@"Hôm nay · %d video (%@) · cách nhau %dh/video",
            cnt, alb, gap];
    }
}

- (void) buildAutoTikTokTabWithWidth:(CGFloat)pw {
    CGFloat x = 10, w = pw - 20, y = 4;
    if (!_selectedAlbumName.length) _selectedAlbumName = @"bunAuto";
    if (_selectedAlbumCount <= 0) _selectedAlbumCount = 30;
    _autoUseAll = YES;

    [_autoScrollView addSubview:[self makeAutoLabel:@"1. Chọn Album có sẵn (Bộ sưu tập)" frame:CGRectMake(x, y, w, 16)]];
    y += 18;
    _autoAlbumBtn = makeBtn([NSString stringWithFormat:@"📁 %@ (%ld video) ▾", _selectedAlbumName, (long)_selectedAlbumCount],
                            [UIColor systemTealColor]);
    _autoAlbumBtn.frame = CGRectMake(x, y, w, 34);
    [_autoAlbumBtn addAction:[UIAction actionWithTitle:@"" image:nil identifier:nil handler:^(__kindof UIAction *a) {
        [self showAlbumPicker];
    }] forControlEvents:UIControlEventTouchUpInside];
    [_autoScrollView addSubview:_autoAlbumBtn];
    y += 40;

    [_autoScrollView addSubview:[self makeAutoLabel:@"2. Chế độ chạy" frame:CGRectMake(x, y, w, 16)]];
    y += 18;
    _autoModeSeg = [[UISegmentedControl alloc] initWithItems:@[@"Lên lịch 30 ngày", @"Chạy trong ngày"]];
    _autoModeSeg.frame = CGRectMake(x, y, w, 28);
    _autoModeSeg.selectedSegmentIndex = 0;
    [_autoModeSeg addAction:[UIAction actionWithTitle:@"" image:nil identifier:nil handler:^(__kindof UIAction *a) {
        [self syncAutoFlowUI];
    }] forControlEvents:UIControlEventValueChanged];
    [_autoScrollView addSubview:_autoModeSeg];
    y += 34;

    _autoStep3Lbl = [self makeAutoLabel:@"3. Chọn giờ đồng bộ (30 ngày)" frame:CGRectMake(x, y, w, 16)];
    [_autoScrollView addSubview:_autoStep3Lbl];
    y += 18;

    // 2 control nằm cùng vị trí y, tự ẩn/hiện theo luồng đã chọn
    _autoHourSeg = [[UISegmentedControl alloc] initWithItems:@[@"08:00", @"11:00", @"14:00", @"18:00", @"20:00"]];
    _autoHourSeg.frame = CGRectMake(x, y, w, 28);
    _autoHourSeg.selectedSegmentIndex = 1;
    [_autoHourSeg addAction:[UIAction actionWithTitle:@"" image:nil identifier:nil handler:^(__kindof UIAction *a) {
        [self updateAutoSummary];
    }] forControlEvents:UIControlEventValueChanged];
    [_autoScrollView addSubview:_autoHourSeg];

    _autoGapSeg = [[UISegmentedControl alloc] initWithItems:@[@"1h", @"2h", @"3h", @"4h", @"6h"]];
    _autoGapSeg.frame = CGRectMake(x, y, w, 28);
    _autoGapSeg.selectedSegmentIndex = 1;
    _autoGapSeg.hidden = YES;
    [_autoGapSeg addAction:[UIAction actionWithTitle:@"" image:nil identifier:nil handler:^(__kindof UIAction *a) {
        [self updateAutoSummary];
    }] forControlEvents:UIControlEventValueChanged];
    [_autoScrollView addSubview:_autoGapSeg];
    y += 34;

    [_autoScrollView addSubview:[self makeAutoLabel:@"4. Số video muốn đăng (tối đa 60)" frame:CGRectMake(x, y, w, 16)]];
    y += 18;
    CGFloat allBtnW = 112;
    _autoQtyField = [[UITextField alloc] initWithFrame:CGRectMake(x, y, w - allBtnW - 6, 32)];
    _autoQtyField.keyboardType = UIKeyboardTypeNumberPad;
    _autoQtyField.borderStyle = UITextBorderStyleRoundedRect;
    _autoQtyField.font = [UIFont systemFontOfSize:13 weight:UIFontWeightBold];
    _autoQtyField.text = @"30";
    _autoQtyField.placeholder = @"Nhập số...";
    [_autoQtyField addAction:[UIAction actionWithTitle:@"" image:nil identifier:nil handler:^(__kindof UIAction *a) {
        _autoUseAll = NO;
        [self syncAutoFlowUI];
    }] forControlEvents:UIControlEventEditingChanged];
    [_autoScrollView addSubview:_autoQtyField];

    _autoAllBtn = makeBtn(@"✓ Tất cả (≤60)", [UIColor systemTealColor]);
    _autoAllBtn.frame = CGRectMake(x + w - allBtnW, y, allBtnW, 32);
    _autoAllBtn.titleLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightBold];
    [_autoAllBtn addAction:[UIAction actionWithTitle:@"" image:nil identifier:nil handler:^(__kindof UIAction *a) {
        _autoUseAll = !_autoUseAll;
        [_autoQtyField resignFirstResponder];
        [self syncAutoFlowUI];
    }] forControlEvents:UIControlEventTouchUpInside];
    [_autoScrollView addSubview:_autoAllBtn];
    y += 38;

    [_autoScrollView addSubview:[self makeAutoLabel:@"5. Quyền xem & Chế độ chạy" frame:CGRectMake(x, y, w, 16)]];
    y += 18;
    _autoAudSeg = [[UISegmentedControl alloc] initWithItems:@[@"Mọi người", @"Bạn bè"]];
    _autoAudSeg.frame = CGRectMake(x, y, w, 28);
    _autoAudSeg.selectedSegmentIndex = 0;
    [_autoAudSeg addAction:[UIAction actionWithTitle:@"" image:nil identifier:nil handler:^(__kindof UIAction *a) {
        [self updateAutoSummary];
    }] forControlEvents:UIControlEventValueChanged];
    [_autoScrollView addSubview:_autoAudSeg];
    y += 32;

    _autoRealSeg = [[UISegmentedControl alloc] initWithItems:@[@"Lưu nháp thử", @"Lên lịch thật"]];
    _autoRealSeg.frame = CGRectMake(x, y, w, 28);
    _autoRealSeg.selectedSegmentIndex = 0;
    [_autoRealSeg addAction:[UIAction actionWithTitle:@"" image:nil identifier:nil handler:^(__kindof UIAction *a) {
        [self updateAutoSummary];
    }] forControlEvents:UIControlEventValueChanged];
    [_autoScrollView addSubview:_autoRealSeg];
    y += 34;

    _autoSummaryLbl = [[UILabel alloc] initWithFrame:CGRectMake(x, y, w, 34)];
    _autoSummaryLbl.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
    _autoSummaryLbl.textColor = [UIColor systemTealColor];
    _autoSummaryLbl.numberOfLines = 2;
    [_autoScrollView addSubview:_autoSummaryLbl];
    [self syncAutoFlowUI];
    y += 38;

    CGFloat halfW = (w - 8) / 2;
    UIButton *runBtn = makeBtn(@"▶ Chạy Auto", [UIColor whiteColor]);
    runBtn.frame = CGRectMake(x, y, halfW, 38);
    runBtn.backgroundColor = [UIColor colorWithRed:0.996 green:0.173 blue:0.333 alpha:1.0];
    runBtn.layer.borderWidth = 0;
    [runBtn addAction:[UIAction actionWithTitle:@"" image:nil identifier:nil handler:^(__kindof UIAction *a) {
        [_autoQtyField resignFirstResponder];
        [self runAutoTikTokFromBubble];
    }] forControlEvents:UIControlEventTouchUpInside];
    [_autoScrollView addSubview:runBtn];

    UIButton *haltBtn = makeBtn(@"⏹ Dừng", [UIColor systemOrangeColor]);
    haltBtn.frame = CGRectMake(x + halfW + 8, y, halfW, 38);
    [haltBtn addAction:[UIAction actionWithTitle:@"" image:nil identifier:nil handler:^(__kindof UIAction *a) {
        [@"1" writeToFile:@"/var/mobile/Library/ZXTouch/dung_auto.flag" atomically:YES encoding:NSUTF8StringEncoding error:nil];
        [self stopAction];
    }] forControlEvents:UIControlEventTouchUpInside];
    [_autoScrollView addSubview:haltBtn];
    y += 46;

    _autoScrollView.contentSize = CGSizeMake(pw, y + 8);
}

- (void) runAutoTikTokFromBubble {
    NSArray *hours  = @[@"08:00", @"11:00", @"14:00", @"18:00", @"20:00"];
    NSArray *gaps   = @[@1, @2, @3, @4, @6];
    BOOL is30Days = (_autoModeSeg.selectedSegmentIndex == 0);
    int cnt = [self effectiveVideoCount];
    NSString *hr = hours[_autoHourSeg.selectedSegmentIndex];
    int gap = [gaps[_autoGapSeg.selectedSegmentIndex] intValue];
    NSString *aud = (_autoAudSeg.selectedSegmentIndex == 0) ? @"Mọi người" : @"Bạn bè";
    BOOL publishReal = (_autoRealSeg.selectedSegmentIndex == 1);
    NSString *alb = _selectedAlbumName.length ? _selectedAlbumName : @"bunAuto";

    NSDictionary *cfg = @{
        @"from_bubble": @YES,
        @"mode": is30Days ? @"range" : @"today",
        @"count": @(cnt),
        @"days": is30Days ? @30 : @1,
        @"per_day": is30Days ? @1 : @(cnt),
        @"gap_hours": @(gap),
        @"start_hour": is30Days ? hr : @"",
        @"audience": aud,
        @"publish_real": @(publishReal),
        @"album_name": alb
    };
    NSData *jsonData = [NSJSONSerialization dataWithJSONObject:cfg options:NSJSONWritingPrettyPrinted error:nil];
    if (jsonData) {
        [jsonData writeToFile:@"/var/mobile/Library/ZXTouch/auto_tiktok_cfg.json" atomically:YES];
    }

    NSString *scriptPath = [getScriptsFolder() stringByAppendingPathComponent:@"Auto_Len_Lich_TikTok_Doc_Lap.bdl"];
    [self hide];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSError *err = nil;
        playScriptWithSettings((UInt8*)[scriptPath UTF8String], 0, 1.0f, 0.0f, &err);
        if (err) showAlertBox(@"Lỗi", [err localizedDescription], 999);
    });
}

- (void) updateHandsFreeSummary {
    if (!_hfSummaryLbl) return;
    NSArray *apps = @[@"TikTok", @"YouTube", @"Facebook", @"Đang mở"];
    NSArray *secs = @[@15, @25, @40, @60];
    NSArray *durs = @[@"15 phút", @"30 phút", @"60 phút", @"Không giới hạn"];
    NSString *app = apps[_hfAppSeg.selectedSegmentIndex];
    int sec = [secs[_hfSecSeg.selectedSegmentIndex] intValue];
    NSString *dur = durs[_hfDurSeg.selectedSegmentIndex];
    _hfSummaryLbl.text = [NSString stringWithFormat:@"Tự mở %@ · xem %ds rồi vuốt tiếp · nghỉ sau %@", app, sec, dur];
}

- (void) buildHandsFreeTabWithWidth:(CGFloat)pw {
    CGFloat x = 10, w = pw - 20, y = 6;

    [_handsFreeScrollView addSubview:[self makeAutoLabel:@"1. Ứng dụng tự mở khi xem rảnh tay" frame:CGRectMake(x, y, w, 16)]];
    y += 18;
    _hfAppSeg = [[UISegmentedControl alloc] initWithItems:@[@"TikTok", @"YouTube", @"Facebook", @"Đang mở"]];
    _hfAppSeg.frame = CGRectMake(x, y, w, 30);
    _hfAppSeg.selectedSegmentIndex = 0;
    [_hfAppSeg addAction:[UIAction actionWithTitle:@"" image:nil identifier:nil handler:^(__kindof UIAction *a) {
        [self updateHandsFreeSummary];
    }] forControlEvents:UIControlEventValueChanged];
    [_handsFreeScrollView addSubview:_hfAppSeg];
    y += 38;

    [_handsFreeScrollView addSubview:[self makeAutoLabel:@"2. Thời gian xem mỗi video trước khi tự vuốt" frame:CGRectMake(x, y, w, 16)]];
    y += 18;
    _hfSecSeg = [[UISegmentedControl alloc] initWithItems:@[@"15 giây", @"25 giây", @"40 giây", @"60 giây"]];
    _hfSecSeg.frame = CGRectMake(x, y, w, 30);
    _hfSecSeg.selectedSegmentIndex = 1;
    [_hfSecSeg addAction:[UIAction actionWithTitle:@"" image:nil identifier:nil handler:^(__kindof UIAction *a) {
        [self updateHandsFreeSummary];
    }] forControlEvents:UIControlEventValueChanged];
    [_handsFreeScrollView addSubview:_hfSecSeg];
    y += 38;

    [_handsFreeScrollView addSubview:[self makeAutoLabel:@"3. Hẹn giờ tự thoát app & tắt màn hình nghỉ" frame:CGRectMake(x, y, w, 16)]];
    y += 18;
    _hfDurSeg = [[UISegmentedControl alloc] initWithItems:@[@"15p", @"30p", @"60p", @"∞"]];
    _hfDurSeg.frame = CGRectMake(x, y, w, 30);
    _hfDurSeg.selectedSegmentIndex = 1;
    [_hfDurSeg addAction:[UIAction actionWithTitle:@"" image:nil identifier:nil handler:^(__kindof UIAction *a) {
        [self updateHandsFreeSummary];
    }] forControlEvents:UIControlEventValueChanged];
    [_handsFreeScrollView addSubview:_hfDurSeg];
    y += 38;

    _hfSummaryLbl = [[UILabel alloc] initWithFrame:CGRectMake(x, y, w, 34)];
    _hfSummaryLbl.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightMedium];
    _hfSummaryLbl.textColor = [UIColor systemTealColor];
    _hfSummaryLbl.numberOfLines = 2;
    [_handsFreeScrollView addSubview:_hfSummaryLbl];
    [self updateHandsFreeSummary];
    y += 40;

    CGFloat halfW = (w - 8) / 2;
    UIButton *startHf = makeBtn(@"▶ Bắt đầu xem", [UIColor whiteColor]);
    startHf.frame = CGRectMake(x, y, halfW, 40);
    startHf.backgroundColor = [UIColor systemGreenColor];
    startHf.layer.borderWidth = 0;
    [startHf addAction:[UIAction actionWithTitle:@"" image:nil identifier:nil handler:^(__kindof UIAction *a) {
        [self runHandsFreeFromBubble];
    }] forControlEvents:UIControlEventTouchUpInside];
    [_handsFreeScrollView addSubview:startHf];

    UIButton *stopHf = makeBtn(@"⏹ Dừng", [UIColor systemOrangeColor]);
    stopHf.frame = CGRectMake(x + halfW + 8, y, halfW, 40);
    [stopHf addAction:[UIAction actionWithTitle:@"" image:nil identifier:nil handler:^(__kindof UIAction *a) {
        [@"1" writeToFile:@"/var/mobile/Library/ZXTouch/dung_auto.flag" atomically:YES encoding:NSUTF8StringEncoding error:nil];
        [self stopAction];
    }] forControlEvents:UIControlEventTouchUpInside];
    [_handsFreeScrollView addSubview:stopHf];
    y += 50;

    _handsFreeScrollView.contentSize = CGSizeMake(pw, y + 6);
}

- (void) runHandsFreeFromBubble {
    NSArray *bundles = @[@"com.ss.iphone.ugc.Ame", @"com.google.ios.youtube", @"com.facebook.Facebook", @""];
    NSArray *names   = @[@"TikTok", @"YouTube", @"Facebook", @"Đang mở"];
    NSArray *secs    = @[@15, @25, @40, @60];
    NSArray *durs    = @[@15, @30, @60, @0];
    NSInteger aIdx = _hfAppSeg.selectedSegmentIndex;
    NSDictionary *cfg = @{
        @"from_bubble": @YES,
        @"bundle_id": bundles[aIdx],
        @"app_name": names[aIdx],
        @"video_seconds": secs[_hfSecSeg.selectedSegmentIndex],
        @"duration_minutes": durs[_hfDurSeg.selectedSegmentIndex],
        @"sleep_when_done": @YES
    };
    NSData *jsonData = [NSJSONSerialization dataWithJSONObject:cfg options:NSJSONWritingPrettyPrinted error:nil];
    if (jsonData) {
        [jsonData writeToFile:@"/var/mobile/Library/ZXTouch/handsfree_cfg.json" atomically:YES];
    }
    NSString *scriptPath = [getScriptsFolder() stringByAppendingPathComponent:@"Auto_Ho_Tro_Xem_Ranh_Tay.bdl"];
    [self hide];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSError *err = nil;
        playScriptWithSettings((UInt8*)[scriptPath UTF8String], 0, 1.0f, 0.0f, &err);
        if (err) showAlertBox(@"Lỗi", [err localizedDescription], 999);
    });
}

- (void) updateSettingsButtonAppearance {
    if (!_gearBtn) return;
    _gearBtn.backgroundColor = _settingsVisible ?
        [UIColor colorWithRed:0.2 green:0.6 blue:1.0 alpha:0.25] :
        [UIColor secondarySystemBackgroundColor];
}

void applyPanelDarkMode(BOOL dark) {
    extern PopupWindow *popupWindow;
    if (popupWindow) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [popupWindow setDarkMode:dark];
        });
    }
}



- (void) repositionWindow {
    dispatch_async(dispatch_get_main_queue(), ^{
        CGRect sb = [UIScreen mainScreen].bounds;
        CGFloat shortSide = MIN(sb.size.width, sb.size.height);
        CGFloat longSide  = MAX(sb.size.width, sb.size.height);
        CGFloat pw = shortSide * 0.80f;
        pw = MAX(pw, 286); pw = MIN(pw, 360);
        CGFloat ph = longSide * 0.62f;
        ph = MAX(ph, 380); ph = MIN(ph, 500);
        CGFloat cx = CGRectGetMidX(sb) - pw/2;
        CGFloat cy = CGRectGetMidY(sb) - ph/2;
        _window.frame = CGRectMake(cx, cy, pw, ph);
        // Resize scrollview to fill to the bottom of the new window height
        if (_scriptScrollView) {
            CGFloat scrollTop = _scriptScrollView.frame.origin.y;
            _scriptScrollView.frame = CGRectMake(0, scrollTop, pw, ph - scrollTop - 8);
        }
    });
}

- (void) populateScrollView:(NSArray<NSDictionary*>*)items {
    for (UIView *v in _scriptScrollView.subviews) [v removeFromSuperview];
    CGFloat pw = _window.frame.size.width;
    if (pw < 10) pw = 260;
    CGFloat y = 4;
    for (NSDictionary *item in items) {
        UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
        [btn setTitle:item[@"label"] forState:UIControlStateNormal];
        btn.titleLabel.font = [UIFont systemFontOfSize:13];
        btn.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        btn.frame = CGRectMake(8, y, pw - 16, BTN_H);
        btn.backgroundColor = [UIColor secondarySystemBackgroundColor];
        btn.layer.cornerRadius = 8;
        btn.layer.borderColor = [UIColor separatorColor].CGColor;
        btn.layer.borderWidth = 1;
        NSString *action = item[@"action"];
        if ([action isEqualToString:@"folder"]) {
            [btn setImage:panelSymbol(@"folder.fill") forState:UIControlStateNormal];
            btn.tintColor = [UIColor colorWithRed:1.0 green:0.353 blue:0.431 alpha:1.0];
            [btn setTitleColor:[UIColor colorWithRed:1.0 green:0.353 blue:0.431 alpha:1.0] forState:UIControlStateNormal];
            NSString *fp = item[@"path"], *fn = item[@"folderName"];
            [btn addAction:[UIAction actionWithTitle:@"" image:nil identifier:nil handler:^(__kindof UIAction *a) {
                [self showFolder:fp name:fn];
            }] forControlEvents:UIControlEventTouchUpInside];
        } else if ([action isEqualToString:@"back"]) {
            [btn setImage:panelSymbol(@"chevron.left") forState:UIControlStateNormal];
            btn.tintColor = [UIColor systemOrangeColor];
            [btn setTitleColor:[UIColor systemOrangeColor] forState:UIControlStateNormal];
            [btn addAction:[UIAction actionWithTitle:@"" image:nil identifier:nil handler:^(__kindof UIAction *a) {
                [self refreshScriptList];
            }] forControlEvents:UIControlEventTouchUpInside];
        } else {
            [btn setImage:panelSymbol(@"play.fill") forState:UIControlStateNormal];
            btn.tintColor = [UIColor labelColor];
            NSString *fullPath = item[@"path"];
            [btn addAction:[UIAction actionWithTitle:@"" image:nil identifier:nil handler:^(__kindof UIAction *a) {
                // Logged because a play button that silently does nothing is
                // otherwise indistinguishable from one whose tap never fired.
                zxAppendRuntimeLog([NSString stringWithFormat:
                    @"ZXTouch: panel play tapped. settingsMode=%@ path=%@",
                    _settingsVisible ? @"on" : @"off", fullPath]);
                if (_settingsVisible) {
                    UIAlertController *alert = [UIAlertController
                        alertControllerWithTitle:@"Cài đặt chạy"
                        message:item[@"label"]
                        preferredStyle:UIAlertControllerStyleAlert];
                    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
                        tf.placeholder = @"Số lần lặp (vd 3)";
                        tf.keyboardType = UIKeyboardTypeNumberPad;
                        tf.text = _repeatCount > 0 ? [NSString stringWithFormat:@"%d", _repeatCount] : @"";
                    }];
                    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
                        tf.placeholder = @"Tốc độ (vd 1.0)";
                        tf.keyboardType = UIKeyboardTypeDecimalPad;
                        tf.text = [NSString stringWithFormat:@"%.1f", _speed];
                    }];
                    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
                        tf.placeholder = @"Nghỉ giữa các lần, giây (vd 0)";
                        tf.keyboardType = UIKeyboardTypeDecimalPad;
                        tf.text = _interval > 0 ? [NSString stringWithFormat:@"%.1f", _interval] : @"";
                    }];
                    [alert addAction:[UIAlertAction actionWithTitle:@"Chạy" style:UIAlertActionStyleDefault handler:^(UIAlertAction *aa) {
                        NSString *repeatStr  = alert.textFields[0].text;
                        NSString *speedStr   = alert.textFields[1].text;
                        NSString *intervalStr = alert.textFields[2].text;
                        int repeat   = (repeatStr.length > 0)   ? [repeatStr intValue]      : 0;
                        float sp     = (speedStr.length > 0)    ? [speedStr floatValue]     : 1.0f;
                        float intv   = (intervalStr.length > 0) ? [intervalStr floatValue]  : 0.0f;
                        if (sp <= 0) sp = 1.0f;
                        _repeatCount = repeat; _speed = sp; _interval = intv;
                        [self hide];
                        [self saveSettings:_repeatCount speed:_speed interval:_interval];
                        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
                            NSError *err = nil;
                            playScriptWithSettings((UInt8*)[fullPath UTF8String], repeat, sp, intv, &err);
                            if (err) showAlertBox(@"Lỗi", [err localizedDescription], 999);
                        });
                    }]];
                    [alert addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
                    dispatch_async(dispatch_get_main_queue(), ^{
                        UIViewController *presenter = _window.rootViewController;
                        zxAppendRuntimeLog([NSString stringWithFormat:
                            @"ZXTouch: presenting play settings. rootVC=%@ windowHidden=%@ alreadyPresenting=%@",
                            presenter ?: @"(nil)",
                            _window.hidden ? @"yes" : @"no",
                            presenter.presentedViewController ? @"yes" : @"no"]);
                        [presenter presentViewController:alert animated:YES completion:^{
                            zxAppendRuntimeLog(@"ZXTouch: play settings dialog presented.");
                        }];
                    });
                } else {
                    // Direct play
                    [self hide];
                    [self saveSettings:_repeatCount speed:_speed interval:_interval enabled:NO];
                    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
                        NSError *err = nil;
                        int rc = playScriptWithSettings((UInt8*)[fullPath UTF8String], 0, 1.0f, 0.0f, &err);
                        zxAppendRuntimeLog([NSString stringWithFormat:
                            @"ZXTouch: panel direct play returned %d%@", rc,
                            err ? [@", error: " stringByAppendingString:[err localizedDescription]] : @""]);
                        if (err) showAlertBox(@"Lỗi", [err localizedDescription], 999);
                    });
                }
            }] forControlEvents:UIControlEventTouchUpInside];
        }
        [_scriptScrollView addSubview:btn];
        y += BTN_H + 6;
    }
    _scriptScrollView.contentSize = CGSizeMake(pw, y + 4);
    [_scriptScrollView setContentOffset:CGPointZero animated:NO];
}

- (void) saveSettings:(int)repeat speed:(float)speed interval:(float)interval {
    [self saveSettings:repeat speed:speed interval:interval enabled:_settingsVisible];
}

- (void) saveSettings:(int)repeat speed:(float)speed interval:(float)interval enabled:(BOOL)enabled {
    NSMutableDictionary *config = [NSMutableDictionary dictionary];
    NSDictionary *existing = [[NSDictionary alloc] initWithContentsOfFile:SCRIPT_PLAY_CONFIG_PATH];
    if (existing) [config addEntriesFromDictionary:existing];
    config[@"panelPlaybackInfo"] = @{
        SETTINGS_KEY_REPEAT: @(repeat),
        SETTINGS_KEY_SPEED: @(speed),
        SETTINGS_KEY_INTERVAL: @(interval),
        SETTINGS_KEY_ENABLED: @(enabled)
    };
    [config writeToFile:SCRIPT_PLAY_CONFIG_PATH atomically:YES];
}

- (void) showFolder:(NSString*)folderPath name:(NSString*)name {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *contents = [[fm contentsOfDirectoryAtPath:folderPath error:nil]
                         sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
    NSMutableArray *items = [NSMutableArray array];
    [items addObject:@{@"label": @"← Quay lại", @"action": @"back"}];
    for (NSString *n in contents) {
        if (![n hasSuffix:@".bdl"]) continue;
        NSString *path = [folderPath stringByAppendingPathComponent:n];
        [items addObject:@{@"label": [n substringToIndex:n.length-4], @"path": path, @"action": @"play"}];
    }
    dispatch_async(dispatch_get_main_queue(), ^{ [self populateScrollView:items]; });
}

- (void) refreshScriptList {
    NSString *base = getScriptsFolder();
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *top = [[fm contentsOfDirectoryAtPath:base error:nil]
                    sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
    NSMutableArray *items = [NSMutableArray array];
    for (NSString *name in top) {
        NSString *path = [base stringByAppendingPathComponent:name];
        BOOL isDir = NO; [fm fileExistsAtPath:path isDirectory:&isDir];
        if ([name hasSuffix:@".bdl"]) {
            [items addObject:@{@"label": [name substringToIndex:name.length-4], @"path": path, @"action": @"play"}];
        } else if (isDir) {
            [items addObject:@{@"label": name, @"path": path, @"folderName": name, @"action": @"folder"}];
        }
    }
    dispatch_async(dispatch_get_main_queue(), ^{ [self populateScrollView:items]; });
}

- (void) recordingStart {
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        [self hide];
        NSError *err = nil;
        startRecording(0, &err);
        if (err) showAlertBox(@"Lỗi", [NSString stringWithFormat:@"Không bắt đầu ghi được: %@", [err localizedDescription]], 999);
    });
}

- (void) stopPlaying {
    if (!isScriptPlaying()) {
        // No script running — do nothing silently
        return;
    }
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
        NSError *err = nil;
        stopScriptPlaying(&err);
        // Don't show alert here — volume button handler shows it
    });
}

- (void) stopAction {
    // The Stop button is the only stop affordance in the panel, so it has to
    // mirror the hotkey handler and end a recording as well as a script.
    // It previously called -stopPlaying, which returns silently unless a script
    // is playing, so pressing Stop while recording did nothing at all and the
    // recording could only be ended with the hotkey.
    if (isRecordingStart())
    {
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
            stopRecording();
            showAlertBox(@"bunAuto", @"Đã dừng ghi và lưu.", 1);
        });
        return;
    }

    [self stopPlaying];
}

- (void) setDarkMode:(BOOL)dark {
    dispatch_async(dispatch_get_main_queue(), ^{
        _window.overrideUserInterfaceStyle = dark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    });
}

- (void) show {
    [self refreshScriptList];
    [self repositionWindow];
    dispatch_async(dispatch_get_main_queue(), ^{
        // Apply dark mode from config each time the panel opens
        NSDictionary *cfg = [[NSDictionary alloc] initWithContentsOfFile:SCRIPT_PLAY_CONFIG_PATH];
        NSDictionary *panelInfo = cfg[@"panelPlaybackInfo"];
        if (panelInfo) {
            _repeatCount = [panelInfo[@"repeat_times"] intValue];
            float sp = [panelInfo[@"speed"] floatValue];
            _speed = sp > 0 ? sp : 1.0f;
            _interval = [panelInfo[@"interval"] floatValue];
            _settingsVisible = [panelInfo[SETTINGS_KEY_ENABLED] boolValue];
        } else {
            _settingsVisible = NO;
        }
        [self updateSettingsButtonAppearance];
        NSDictionary *tweakCfg = nil;
        NSString *configFilePath = [NSString stringWithFormat:@"/var/mobile/Library/ZXTouch/config/tweak/config.plist"];
        if ([[NSFileManager defaultManager] fileExistsAtPath:configFilePath])
            tweakCfg = [[NSDictionary alloc] initWithContentsOfFile:configFilePath];
        BOOL dark = tweakCfg[@"dark_mode"] ? [tweakCfg[@"dark_mode"] boolValue] : NO;
        _window.overrideUserInterfaceStyle = dark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
        _window.hidden = NO;
    });
    isShown = YES;
}

- (void) hide {
    dispatch_async(dispatch_get_main_queue(), ^{
        _window.hidden = YES;
    });
    isShown = NO;
}

- (BOOL) isShown { return isShown; }

@end
