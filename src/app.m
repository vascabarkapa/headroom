#import <Cocoa/Cocoa.h>
#if __has_include(<UserNotifications/UserNotifications.h>)
#import <UserNotifications/UserNotifications.h>
#define HAS_UN 1
#endif
#include "mac.h"
#include <fcntl.h>
#include <sys/file.h>
#include <unistd.h>

static Core core;
static Raw raw[MAX_RAW];
static volatile sig_atomic_t gotTerm;
static void onTerm(int s) { (void)s; gotTerm = 1; }
static double nowT(void) { return [[NSProcessInfo processInfo] systemUptime]; }
static NSString *gb(uint64_t b) {
  double g = (double)b / (1024.0 * (double)MB);
  return g >= 1 ? [NSString stringWithFormat:@"%.1f GB", g] : [NSString stringWithFormat:@"%.0f MB", (double)b / (double)MB];
}
static NSString *label(const Proc *p) { NSString *s = [NSString stringWithUTF8String:p->label]; return s ? s : @"?"; }
static NSString *supportDir(void) {
  NSString *d = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/Headroom"];
  [[NSFileManager defaultManager] createDirectoryAtPath:d withIntermediateDirectories:YES attributes:nil error:NULL];
  return d;
}
static NSString *stateFile(void) { return [supportDir() stringByAppendingPathComponent:@"actions.txt"]; }
static NSString *stateName(void) { return core.state == 2 ? @"critical" : core.state == 1 ? @"tight" : @"OK"; }
static NSString *logFile(void) { return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Logs/Headroom.log"]; }

static NSString *loginFile(void) { return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/LaunchAgents/local.headroom.plist"]; }

static void logLine(NSString *s) {
  static NSDateFormatter *f;
  if (!f) { f = [[NSDateFormatter alloc] init]; [f setDateFormat:@"yyyy-MM-dd HH:mm:ss"]; }
  FILE *h = fopen([logFile() fileSystemRepresentation], "a");
  if (h) { fprintf(h, "%s  %s\n", [[f stringFromDate:[NSDate date]] UTF8String], [s UTF8String]); fclose(h); }
}

// List of what we slowed/paused. If Headroom crashes, the next launch puts everything back to normal.
static bool hold;   // true while a batch that is already written down is being carried out
static void saveState(void) {
  static NSString *last;
  if (hold) return;
  NSMutableString *s = [NSMutableString string];
  for (int i = 0; i < core.n; i++) {
    Proc *p = &core.p[i];
    if (p->paused || p->plan == 'P') [s appendFormat:@"P %d %llu\n", p->pid, (unsigned long long)p->start];
    if (p->slowed || p->plan == 'S') [s appendFormat:@"S %d %llu\n", p->pid, (unsigned long long)p->start];
  }
  if (last && [s isEqualToString:last]) return;   // nothing new, so leave the disk alone
  if ([s writeToFile:stateFile() atomically:YES encoding:NSUTF8StringEncoding error:NULL]) last = [s copy];
}
static void recoverState(void) {
  NSString *s = [NSString stringWithContentsOfFile:stateFile() encoding:NSUTF8StringEncoding error:NULL];
  for (NSString *l in [s componentsSeparatedByString:@"\n"]) {
    char k; int pid; unsigned long long st;
    if (sscanf([l UTF8String], "%c %d %llu", &k, &pid, &st) != 3) continue;
    if (k == 'P' && mac_signal(pid, st, SIGCONT)) logLine([NSString stringWithFormat:@"Recovery: resumed %d", pid]);
    if (k == 'S') mac_slow(pid, st, false);
  }
  [@"" writeToFile:stateFile() atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}

static bool doSlow(Proc *p, bool on) {
  bool was = p->slowed; p->slowed = on; if (on) saveState();
  bool ok = mac_slow(p->pid, p->start, on);
  if (!ok) p->slowed = on ? false : was;
  saveState(); return ok;
}
static bool doPause(Proc *p, bool manual) {
  if (p->paused) { p->manual = p->manual || manual; return true; }
  p->paused = true; p->manual = manual; p->pausedAt = nowT(); saveState();   // write it down first, only then pause
  bool ok = mac_signal(p->pid, p->start, SIGSTOP);
  if (!ok) { p->paused = p->manual = false; saveState(); }
  return ok;
}
static bool doResume(Proc *p, double spare) {
  if (!mac_signal(p->pid, p->start, SIGCONT)) return false;
  p->paused = p->manual = false; p->stopped = false;
  p->resumedAt = nowT(); p->spareUntil = nowT() + spare; saveState(); return true;
}
static void releaseAll(void) {
  bool slow = false;
  for (int i = 0; i < core.n; i++) slow = slow || core.p[i].slowed;
  for (int i = 0; i < core.n; i++) {
    Proc *p = &core.p[i];
    if (p->paused) { mac_signal(p->pid, p->start, SIGCONT); p->paused = p->manual = false; }
    if (slow && p->owner) { mac_slow(p->pid, p->start, false); p->slowed = false; }
  }
  saveState();
}

// Icon: the ring fills with used memory, and the center shows what Headroom is doing (dot, dash, pause).
static NSColor *rgb(int h) { return [NSColor colorWithSRGBRed:((h >> 16) & 255) / 255.0 green:((h >> 8) & 255) / 255.0 blue:(h & 255) / 255.0 alpha:1]; }
static NSColor *stateColor(int k) { return k == 0 ? [NSColor systemGreenColor] : k == 1 ? [NSColor systemOrangeColor] : k == 2 ? [NSColor systemRedColor] : [NSColor grayColor]; }
static void ring(double cx, double cy, double r, double w, double part, NSColor *c) {
  NSBezierPath *p = [NSBezierPath bezierPath];
  [p appendBezierPathWithArcWithCenter:NSMakePoint(cx, cy) radius:r startAngle:90 endAngle:90 - 360 * MIN(part, .9999) clockwise:YES];
  [p setLineWidth:w]; [p setLineCapStyle:NSRoundLineCapStyle]; [c setStroke]; [p stroke];
}
static void glyph(double cx, double cy, double u, int k) {   // u is 1/36 of the icon width
  if (k == 1) [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(cx - 6.5 * u, cy - 2 * u, 13 * u, 4 * u) xRadius:2 * u yRadius:2 * u] fill];
  else if (k == 2) for (int i = 0; i < 2; i++) [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(cx + (i ? 1.6 : -5.6) * u, cy - 6.2 * u, 4 * u, 12.4 * u) xRadius:1.6 * u yRadius:1.6 * u] fill];
  else if (k == 0) [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(cx - 5 * u, cy - 5 * u, 10 * u, 10 * u)] fill];
}
static void appIcon(double S) {   // app icon, drawn on a 512 x 512 canvas
  NSAffineTransform *t = [NSAffineTransform transform]; [t scaleBy:S / 512]; [t concat];
  NSBezierPath *b = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(50, 50, 412, 412) xRadius:94 yRadius:94];
  NSGradient *g = [[NSGradient alloc] initWithColorsAndLocations:rgb(0x3F5FAE), 0.0, rgb(0x14203A), 0.55, rgb(0x0A1226), 1.0, nil];
  [g drawInBezierPath:b angle:-68];
  [[NSColor colorWithSRGBRed:1 green:1 blue:1 alpha:.16] setStroke]; [b setLineWidth:3]; [b stroke];
  NSGradient *h = [[NSGradient alloc] initWithStartingColor:[rgb(0x4FD18B) colorWithAlphaComponent:.36] endingColor:[rgb(0x4FD18B) colorWithAlphaComponent:0]];
  [h drawFromCenter:NSMakePoint(256, 256) radius:0 toCenter:NSMakePoint(256, 256) radius:175 options:0];
  ring(256, 256, 120, 47, 1, [rgb(0x0A1226) colorWithAlphaComponent:.72]);
  ring(256, 256, 120, 47, .74, rgb(0x4FD18B));
  NSGradient *k = [[NSGradient alloc] initWithColorsAndLocations:rgb(0xF2F5FA), 0.0, rgb(0x70DAA1), 0.4, rgb(0x40A376), 1.0, nil];
  [k drawInBezierPath:[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(209, 209, 94, 94)] relativeCenterPosition:NSMakePoint(-.3, .4)];
}
static int writeIcons(NSString *dir) {
  // Larger sizes would make the app several times bigger, and Finder scales these well.
  static const int px[] = {16, 32, 64, 128, 256}; static const char *nm[] = {"16x16", "16x16@2x", "32x32@2x", "128x128", "128x128@2x"};
  for (int i = 0; i < 5; i++) {
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:px[i] pixelsHigh:px[i] bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    NSGraphicsContext *c = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep]; if (!c) return 1;
    [NSGraphicsContext saveGraphicsState]; [NSGraphicsContext setCurrentContext:c]; appIcon(px[i]); [NSGraphicsContext restoreGraphicsState];
    NSData *d = [rep representationUsingType:NSPNGFileType properties:@{}];
    if (![d writeToFile:[dir stringByAppendingPathComponent:[NSString stringWithFormat:@"icon_%s.png", nm[i]]] atomically:YES]) return 1;
  }
  return 0;
}

@interface Headroom : NSObject <NSApplicationDelegate, NSMenuDelegate>
@end

@implementation Headroom {
  NSStatusItem *item; NSMenu *menu; NSTimer *timer; dispatch_source_t pressure;
  Mem mem; int iconKind, iconPct; BOOL menuOpen; double offUntil, lastStuck, lastObs, lastScan; BOOL notify;
}

- (void)applicationDidFinishLaunching:(NSNotification *)n {
  (void)n;
  [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
  NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
  NSMutableDictionary *first = [@{@"mode": @2, @"sensitivity": @1, @"notify": @NO} mutableCopy];
  for (int i = 1; i < AGENT_COUNT; i++) first[@(agent_key(i))] = @YES;
  [d registerDefaults:first];
  [self loadSettings];
  lastStuck = lastObs = -1e9; iconKind = -1; mem = mac_memory();
  [self place];
  item = [[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength]; [item setAutosaveName:@"Headroom"];
  menu = [[NSMenu alloc] init]; [menu setDelegate:self]; [menu setAutoenablesItems:NO]; [item setMenu:menu];
  lastScan = -1e9;
  logLine(@"Headroom started");
  [self updateIcon];
  [self next:1];
  // macOS wakes us the moment memory pressure changes, so the timer can be slow while nothing is going on.
  pressure = dispatch_source_create(DISPATCH_SOURCE_TYPE_MEMORYPRESSURE, 0, DISPATCH_MEMORYPRESSURE_NORMAL | DISPATCH_MEMORYPRESSURE_WARN | DISPATCH_MEMORYPRESSURE_CRITICAL, dispatch_get_main_queue());
  if (pressure) { dispatch_source_set_event_handler(pressure, ^{ [self->timer setFireDate:[NSDate date]]; }); dispatch_resume(pressure); }
}
// The first time, puts the ring just to the right of the keyboard menu, or else next to Wi-Fi, ahead of other apps.
// Positions count from the right edge of the screen. After that macOS remembers wherever the user drags it.
- (void)place {
  NSString *key = @"NSStatusItem Preferred Position Headroom"; NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
  if ([d objectForKey:key]) return;
  id kb = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("NSStatusItem Preferred Position Item-0"), CFSTR("com.apple.TextInputMenuAgent")));
  id wifi = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("NSStatusItem Preferred Position WiFi"), CFSTR("com.apple.controlcenter")));
  double at = [kb isKindOfClass:[NSNumber class]] ? [kb doubleValue] - 1 : [wifi isKindOfClass:[NSNumber class]] ? [wifi doubleValue] + 1 : 0;
  if (at > 0) [d setDouble:at forKey:key];
}
- (void)next:(double)s {
  timer = [NSTimer timerWithTimeInterval:s target:self selector:@selector(tick:) userInfo:nil repeats:NO];
  [timer setTolerance:s * 0.3];   // lets macOS group wakeups to save battery
  [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
}
- (void)applicationWillTerminate:(NSNotification *)n { (void)n; releaseAll(); logLine(@"Headroom quit, everything is back to normal"); }

- (void)loadSettings {
  NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
  NSInteger m = [d integerForKey:@"mode"]; core.mode = m == 2 ? MODE_FULL : m == 1 ? MODE_SLOW : MODE_OBSERVE;
  NSInteger s = [d integerForKey:@"sensitivity"];
  core.tight = s == 0 ? 30 : s == 2 ? 12 : 20; core.crit = s == 0 ? 15 : s == 2 ? 6 : 10;
  for (int i = 1; i < AGENT_COUNT; i++) core.watch[i] = [d boolForKey:@(agent_key(i))];
  notify = [d boolForKey:@"notify"];
}

- (void)say:(NSString *)title text:(NSString *)text {
#ifdef HAS_UN
  UNMutableNotificationContent *c = [[UNMutableNotificationContent alloc] init]; c.title = title; c.body = text;
  UNNotificationRequest *r = [UNNotificationRequest requestWithIdentifier:[[NSUUID UUID] UUIDString] content:c trigger:nil];
  UNUserNotificationCenter *u = [UNUserNotificationCenter currentNotificationCenter];
  [u requestAuthorizationWithOptions:UNAuthorizationOptionAlert completionHandler:^(BOOL g, NSError *e) {
    (void)e; if (g) [u addNotificationRequest:r withCompletionHandler:^(NSError *e2) { (void)e2; }];
  }];
#endif
  logLine([NSString stringWithFormat:@"%@: %@", title, text]);
}

- (void)tick:(NSTimer *)t {
  (void)t;
  @autoreleasepool { [self work]; }
  // Calm: one reading every 3 s, or 6 s if no agent is running anything. When memory is tight: every second, if there is anything to act on.
  BOOL busy = NO; for (int i = 0; i < core.n && !busy; i++) busy = core_candidate(&core, &core.p[i]);
  [self next:menuOpen ? 1 : [self calm] ? (busy ? 3 : 6) : busy ? 1 : 3];
}
- (BOOL)calm {
  if (core.state || mem.level > 1 || mem.avail <= core.tight + 15) return NO;   // core_decide does nothing above this
  for (int i = 0; i < core.n; i++) if (core.p[i].paused || core.p[i].slowed) return NO;
  return YES;
}
- (void)work {
  if (gotTerm) { [NSApp terminate:nil]; return; }
  if (menuOpen) [self performSelector:@selector(refreshMenu) withObject:nil afterDelay:0 inModes:@[NSRunLoopCommonModes]];
  double now = nowT();
  if (offUntil > 0 && now >= offUntil) { offUntil = 0; logLine(@"Headroom is back on"); }
  mem = mac_memory();
  // While there is enough memory, processes are not checked (only now and then, to know who started whom).
  if (![self calm] || menuOpen || now - lastScan >= 15) [self scan:![self calm] || menuOpen];
  if (offUntil > 0) { [self updateIcon]; return; }

  static Action a[MAX_PROC * 2];
  int k = core_decide(&core, mem, now, a, MAX_PROC * 2);
  // Write the whole plan down once, before touching anything, so a crash in the middle leaves nothing paused for good.
  if (k && core.mode != MODE_OBSERVE) {
    for (int i = 0; i < k; i++) if (a[i].kind == ACT_SLOW || a[i].kind == ACT_PAUSE) core.p[a[i].idx].plan = a[i].kind == ACT_SLOW ? 'S' : 'P';
    saveState(); hold = true;
  }
  NSMutableArray *would = [NSMutableArray array], *paused = [NSMutableArray array];
  for (int i = 0; i < k; i++) {
    Proc *p = &core.p[a[i].idx];
    NSString *what = [NSString stringWithFormat:@"%@, %@, %.0f%% free [%d]", label(p), gb(p->mem), mem.avail, p->pid];
    if (core.mode == MODE_OBSERVE && a[i].kind == ACT_SLOW) { logLine([@"Would slow " stringByAppendingString:what]); continue; }
    if (core.mode == MODE_OBSERVE && a[i].kind == ACT_PAUSE) { logLine([@"Would pause " stringByAppendingString:what]); [would addObject:label(p)]; continue; }
    switch (a[i].kind) {
      case ACT_SLOW: if (doSlow(p, true)) logLine([@"Slowed " stringByAppendingString:what]); break;
      case ACT_UNSLOW: { bool was = p->slowed; if (doSlow(p, false) && was) logLine([@"Full speed " stringByAppendingString:what]); break; }
      case ACT_PAUSE: if (doPause(p, false)) { logLine([@"Paused " stringByAppendingString:what]); [paused addObject:label(p)]; } break;
      case ACT_RESUME: if (doResume(p, 4)) logLine([@"Resumed " stringByAppendingString:what]); break;
    }
  }
  if (hold) { hold = false; for (int i = 0; i < core.n; i++) core.p[i].plan = 0; saveState(); }
  if ([would count] && now - lastObs > 300) {
    lastObs = now;
    [self say:@"Memory is critical" text:[NSString stringWithFormat:@"Test mode: I would now pause %@.", [would componentsJoinedByString:@", "]]];
  }
  if (notify && [paused count]) [self say:@"Headroom paused some processes" text:[paused componentsJoinedByString:@", "]];
  if (core.stuck && now - lastStuck > 300) {
    lastStuck = now;
    [self say:@"Memory is not freeing up" text:@"The heavy processes are paused, but memory is still tight. Click Headroom and choose one to quit."];
  }
  [self updateIcon];
}

- (void)scan:(BOOL)sizes {
  int n = mac_list(raw, MAX_RAW); core_update(&core, raw, n); lastScan = nowT();
  if (!sizes) return;   // sizes matter only when we may act or someone is looking
  for (int i = 0; i < core.n; i++) if (core_candidate(&core, &core.p[i])) core.p[i].mem = mac_footprint(core.p[i].pid);
}

// 0 calm, 1 slowing, 2 paused, 3 off
- (void)updateIcon {
  int k = core.state;
  for (int i = 0; i < core.n; i++) { if (core.p[i].paused) k = 2; else if (core.p[i].slowed && k < 1) k = 1; }
  if (offUntil > 0) k = 3;
  int pct = mem.total ? (int)(100.0 * (double)mem.used / (double)mem.total) : 0;
  if (k == iconKind && abs(pct - iconPct) < 4) return;   // redraw only when the difference is visible
  iconKind = k; iconPct = pct;
  NSImage *im = [NSImage imageWithSize:NSMakeSize(18, 18) flipped:NO drawingHandler:^BOOL(NSRect r) {
    (void)r;
    ring(9, 9, 7, 2.25, 1, [[NSColor labelColor] colorWithAlphaComponent:k == 3 ? .5 : .28]);
    if (k == 3) return YES;
    ring(9, 9, 7, 2.25, pct / 100.0, stateColor(k)); [stateColor(k) setFill]; glyph(9, 9, .5, k);
    return YES;
  }];
  NSString *tip = @[@"Headroom: memory is OK", @"Headroom: memory is tight",
    @"Headroom: critical, or some processes are paused", @"Headroom is off"][(NSUInteger)k];
  [im setAccessibilityDescription:tip];
  [[item button] setImage:im]; [[item button] setToolTip:tip];
}

#pragma mark - Menu

- (NSMenuItem *)add:(NSString *)t to:(NSMenu *)m sel:(SEL)s obj:(id)o {
  NSMenuItem *i = [[NSMenuItem alloc] initWithTitle:t action:s keyEquivalent:@""];
  [i setTarget:self]; [i setRepresentedObject:o]; [i setEnabled:s != NULL]; [m addItem:i]; return i;
}
- (NSMenu *)sub:(NSString *)t of:(NSMenu *)m {
  NSMenuItem *i = [[NSMenuItem alloc] initWithTitle:t action:NULL keyEquivalent:@""];
  NSMenu *s = [[NSMenu alloc] init]; [s setAutoenablesItems:NO]; [i setSubmenu:s]; [m addItem:i]; return s;
}
- (void)choice:(NSString *)key names:(NSArray *)names in:(NSMenu *)m {
  NSInteger cur = [[NSUserDefaults standardUserDefaults] integerForKey:key];
  for (NSUInteger i = 0; i < [names count]; i++)
    [[self add:names[i] to:m sel:@selector(setChoice:) obj:@[key, @(i)]] setState:(NSInteger)i == cur ? NSControlStateValueOn : NSControlStateValueOff];
}
- (void)toggle:(NSString *)key name:(NSString *)name in:(NSMenu *)m {
  [[self add:name to:m sel:@selector(flip:) obj:key]
    setState:[[NSUserDefaults standardUserDefaults] boolForKey:key] ? NSControlStateValueOn : NSControlStateValueOff];
}

- (NSString *)headline { return [NSString stringWithFormat:@"Memory: %@ (%@ of %@)", stateName(), gb(mem.used), gb(mem.total)]; }
- (void)dress:(NSMenuItem *)i as:(const Proc *)p {   // status mark, name, then memory and status in columns
  int k = p->paused ? 2 : p->slowed ? 1 : p->handsoff ? 3 : 0;
  NSString *w = @[@"running", @"slowed", @"paused", @"left alone"][(NSUInteger)k];
  NSMutableParagraphStyle *st = [[NSMutableParagraphStyle alloc] init];
  [st setTabStops:@[[[NSTextTab alloc] initWithTextAlignment:NSRightTextAlignment location:250 options:@{}], [[NSTextTab alloc] initWithTextAlignment:NSRightTextAlignment location:325 options:@{}]]];
  NSString *nm = label(p); if ([nm length] > 26) nm = [[nm substringToIndex:25] stringByAppendingString:@"…"];
  [i setAttributedTitle:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"%@\t%@\t%@", nm, gb(p->mem), w]
    attributes:@{NSParagraphStyleAttributeName: st, NSFontAttributeName: [NSFont monospacedDigitSystemFontOfSize:13 weight:NSFontWeightRegular]}]];
  [i setImage:[NSImage imageWithSize:NSMakeSize(14, 14) flipped:NO drawingHandler:^BOOL(NSRect r) {
    (void)r; [stateColor(k) setFill]; [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(1, 1, 12, 12)] fill];
    [[NSColor colorWithSRGBRed:0 green:0 blue:0 alpha:.7] setFill]; if (k == 1 || k == 2) glyph(7, 7, .48, k); return YES; }]];
  // macOS 27 hides images in menus unless asked. Set by name, so this also builds with older SDKs.
  if ([i respondsToSelector:NSSelectorFromString(@"setPreferredImageVisibility:")]) [i setValue:@1 forKey:@"preferredImageVisibility"];
}
- (void)menuWillOpen:(NSMenu *)m { if (m == menu) menuOpen = YES; }
- (void)menuDidClose:(NSMenu *)m { if (m == menu) menuOpen = NO; }
- (void)refreshMenu {   // while the menu is open, numbers and statuses update live
  if ([menu numberOfItems]) [[menu itemAtIndex:0] setTitle:[self headline]];
  for (NSMenuItem *i in [menu itemArray]) if ([i hasSubmenu] && [i representedObject]) { Proc *p = [self from:i]; if (p) [self dress:i as:p]; else [i setEnabled:NO]; }
}

- (void)menuNeedsUpdate:(NSMenu *)m {
  if (m != menu) return;
  mem = mac_memory(); [self scan:YES];
  [menu removeAllItems];
  [self add:[self headline] to:menu sel:NULL obj:nil];
  if (offUntil > 0) [self add:[NSString stringWithFormat:@"Off for %d more min", (int)((offUntil - nowT()) / 60) + 1] to:menu sel:NULL obj:nil];
  else if (core.mode == MODE_OBSERVE) {
    [self add:@"Test mode: only takes notes" to:menu sel:NULL obj:nil];
    [self add:@"Turn on automatic mode" to:menu sel:@selector(goAuto:) obj:nil];
  }
  [menu addItem:[NSMenuItem separatorItem]];

  int idx[MAX_PROC], n = 0;
  for (int i = 0; i < core.n; i++) if (core_candidate(&core, &core.p[i]) && (core.p[i].mem >= 50 * MB || core.p[i].paused)) idx[n++] = i;
  for (int a = 0; a < n; a++) for (int b = a + 1; b < n; b++)
    if (core.p[idx[b]].mem > core.p[idx[a]].mem) { int t = idx[a]; idx[a] = idx[b]; idx[b] = t; }
  if (!n) [self add:@"Your AI agents are not running anything heavy" to:menu sel:NULL obj:nil];
  for (int a = 0; a < n && a < 12; a++) {
    Proc *p = &core.p[idx[a]];
    NSArray *o = @[@(p->pid), @(p->start)];
    NSMenu *x = [self sub:label(p) of:menu]; NSMenuItem *top = [menu itemAtIndex:[menu numberOfItems] - 1]; [top setRepresentedObject:o]; [self dress:top as:p];
    [self add:[@"Started by " stringByAppendingString:p->owner == AGENT_OTHER ? @"an AI agent" : @(agent_title(p->owner))] to:x sel:NULL obj:nil];
    if (p->paused) [self add:@"Resume" to:x sel:@selector(resumeOne:) obj:o]; else [self add:@"Pause" to:x sel:@selector(pauseOne:) obj:o];
    [[self add:@"Leave this process alone" to:x sel:@selector(handsOff:) obj:o] setState:p->handsoff ? NSControlStateValueOn : NSControlStateValueOff];
    [x addItem:[NSMenuItem separatorItem]];
    [self add:@"Quit process…" to:x sel:@selector(killOne:) obj:o];
  }
  if (n > 12) [self add:[NSString stringWithFormat:@"and %d more", n - 12] to:menu sel:NULL obj:nil];
  [menu addItem:[NSMenuItem separatorItem]];
  if (n) { [self add:@"Pause all" to:menu sel:@selector(pauseAll:) obj:nil]; [self add:@"Resume all" to:menu sel:@selector(resumeAll:) obj:nil]; }
  [self add:offUntil > 0 ? @"Turn back on" : @"Turn off for 1 hour" to:menu sel:@selector(toggleOff:) obj:nil];

  NSMenu *s = [self sub:@"Settings" of:menu];
  [self choice:@"mode" names:@[@"Only take notes (test mode)", @"Only slow down", @"Automatic (slows and pauses)"] in:s];
  [s addItem:[NSMenuItem separatorItem]];
  [self choice:@"sensitivity" names:@[@"React early", @"React normally", @"React late"] in:s];
  [s addItem:[NSMenuItem separatorItem]];
  NSMenu *w = [self sub:@"AI agents to watch" of:s];
  for (int i = 1; i < AGENT_COUNT; i++) [self toggle:@(agent_key(i)) name:@(agent_title(i)) in:w];
  [s addItem:[NSMenuItem separatorItem]];
  [self toggle:@"notify" name:@"Notify me about pauses" in:s];
  [[self add:@"Start at login" to:s sel:@selector(flipLogin:) obj:nil]
    setState:[[NSFileManager defaultManager] fileExistsAtPath:loginFile()] ? NSControlStateValueOn : NSControlStateValueOff];
  [self add:@"Open log" to:menu sel:@selector(openLog:) obj:nil];
  [menu addItem:[NSMenuItem separatorItem]];
  [self add:@"Quit Headroom" to:menu sel:@selector(quit:) obj:nil];
}

- (Proc *)from:(NSMenuItem *)i {
  NSArray *o = [i representedObject]; int pid = [o[0] intValue]; uint64_t st = [o[1] unsignedLongLongValue];
  for (int k = 0; k < core.n; k++) if (core.p[k].pid == pid && core.p[k].start == st) return &core.p[k];
  return NULL;
}
- (void)pauseOne:(NSMenuItem *)i { Proc *p = [self from:i]; if (p && doPause(p, true)) logLine([@"Paused by hand " stringByAppendingString:label(p)]); [self updateIcon]; }
- (void)resumeOne:(NSMenuItem *)i { Proc *p = [self from:i]; if (p && doResume(p, 300)) logLine([@"Resumed by hand " stringByAppendingString:label(p)]); [self updateIcon]; }
- (void)handsOff:(NSMenuItem *)i {
  Proc *p = [self from:i]; if (!p) return;
  p->handsoff = !p->handsoff;
  if (p->handsoff) { if (p->paused) doResume(p, 0); if (p->slowed) doSlow(p, false); }
  [self updateIcon];
}
- (void)killOne:(NSMenuItem *)i {
  Proc *p = [self from:i]; if (!p) return;
  int pid = p->pid; uint64_t st = p->start; NSString *nm = label(p);
  NSAlert *a = [[NSAlert alloc] init];
  [a setMessageText:[NSString stringWithFormat:@"Quit %@?", nm]];
  [a setInformativeText:@"Whatever it is doing right now will be cut off."];
  [a addButtonWithTitle:@"Cancel"]; [a addButtonWithTitle:@"Quit"];
  [NSApp activateIgnoringOtherApps:YES];
  if ([a runModal] != NSAlertSecondButtonReturn) return;
  if (mac_signal(pid, st, SIGTERM)) { mac_signal(pid, st, SIGCONT); logLine([@"Quit by hand " stringByAppendingString:nm]); }
}
- (void)pauseAll:(id)x { (void)x; for (int i = 0; i < core.n; i++) { Proc *p = &core.p[i]; if (core_candidate(&core, p) && !p->handsoff && p->mem >= 50 * MB) doPause(p, true); } logLine(@"Paused all by hand"); [self updateIcon]; }
- (void)resumeAll:(id)x { (void)x; for (int i = 0; i < core.n; i++) if (core.p[i].paused) doResume(&core.p[i], 60); logLine(@"Resumed all by hand"); [self updateIcon]; }
- (void)toggleOff:(id)x {
  (void)x;
  if (offUntil > 0) offUntil = 0; else { offUntil = nowT() + 3600; releaseAll(); }
  logLine(offUntil > 0 ? @"Off for 1 hour" : @"Headroom is back on"); [self updateIcon];
}
- (void)applySettings { NSInteger old = core.mode; bool was[AGENT_COUNT]; memcpy(was, core.watch, sizeof was); [self loadSettings];
  if ((NSInteger)core.mode != old || memcmp(was, core.watch, sizeof was)) releaseAll(); [self updateIcon]; }
- (void)goAuto:(id)x { (void)x; [[NSUserDefaults standardUserDefaults] setInteger:2 forKey:@"mode"]; [self applySettings]; logLine(@"Automatic mode on"); }
- (void)setChoice:(NSMenuItem *)i { NSArray *o = [i representedObject]; [[NSUserDefaults standardUserDefaults] setInteger:[o[1] integerValue] forKey:o[0]]; [self applySettings]; }
- (void)flip:(NSMenuItem *)i { NSUserDefaults *d = [NSUserDefaults standardUserDefaults]; NSString *k = [i representedObject]; [d setBool:![d boolForKey:k] forKey:k]; [self applySettings]; }
// Same file that install.sh writes. It takes effect at the next login, so the running app is not affected.
- (void)flipLogin:(id)x {
  (void)x;
  NSFileManager *f = [NSFileManager defaultManager]; NSString *exe = [[NSBundle mainBundle] executablePath]; bool ok;
  if ([f fileExistsAtPath:loginFile()]) ok = [f removeItemAtPath:loginFile() error:NULL];
  else if ([exe containsString:@"/AppTranslocation/"] || [exe hasPrefix:@"/Volumes/"]) {   // a temporary place that is gone after a restart
    NSAlert *a = [[NSAlert alloc] init];
    [a setMessageText:@"Move Headroom to Applications first"];
    [a setInformativeText:@"Quit Headroom, drag it to the Applications folder, open it from there and try again."];
    [NSApp activateIgnoringOtherApps:YES]; [a runModal]; return;
  } else {
    [f createDirectoryAtPath:[loginFile() stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:NULL];
    ok = [@{@"Label": @"local.headroom", @"ProgramArguments": @[exe], @"RunAtLoad": @YES,
      @"KeepAlive": @{@"SuccessfulExit": @NO}, @"ProcessType": @"Interactive"} writeToFile:loginFile() atomically:YES];
  }
  logLine(!ok ? @"Could not change starting at login" : [f fileExistsAtPath:loginFile()] ? @"Start at login on" : @"Start at login off");
}
- (void)openLog:(id)x { (void)x; [[NSWorkspace sharedWorkspace] openURL:[NSURL fileURLWithPath:logFile()]]; }
- (void)quit:(id)x { (void)x; [NSApp terminate:nil]; }
@end

// Check on the real system, using a harmless "sleep" process. The build runs it before anything is installed.
static int selfTest(void) {
  int bad = 0;
#define CHECK(c, t) do { bool o_ = (c); printf("  %s %s\n", o_ ? "ok   " : "FAILED", t); if (!o_) bad++; } while (0)
  Mem m = mac_memory();
  printf("  memory: %.1f of %.1f GB, %.0f%% free, pressure %d\n", (double)m.used / 1024 / (double)MB, (double)m.total / 1024 / (double)MB, m.avail, m.level);
  CHECK(m.total > 0 && m.used > 0 && m.avail > 0 && m.avail <= 100, "reading memory");
  NSTask *t = [[NSTask alloc] init]; [t setLaunchPath:@"/bin/sleep"]; [t setArguments:@[@"30"]]; [t launch];
  int pid = [t processIdentifier]; usleep(300000);
  bool s = false; uint64_t st = mac_start(pid, &s);
  CHECK(st > 0 && !s, "recognizing a process");
  int n = mac_list(raw, MAX_RAW), f = -1; for (int i = 0; i < n; i++) if (raw[i].pid == pid) f = i;
  CHECK(f >= 0 && !strcmp(raw[f].label, "sleep") && raw[f].ppid == getpid() && mac_footprint(pid) > 0, "listing processes");
  CHECK(mac_slow(pid, st, true), "slowing down"); CHECK(mac_slow(pid, st, false), "restoring speed");
  CHECK(!mac_signal(pid, st + 1, SIGSTOP), "protection against the wrong process");
  mac_signal(pid, st, SIGSTOP); usleep(300000); mac_start(pid, &s); CHECK(s, "pausing");
  mac_signal(pid, st, SIGCONT); usleep(300000); mac_start(pid, &s); CHECK(!s, "resuming");
  [t terminate];
  return bad ? 1 : 0;
}

int main(int argc, const char **argv) {
  @autoreleasepool {
    if (argc > 1 && !strcmp(argv[1], "--self-test")) return selfTest();
    if (argc > 2 && !strcmp(argv[1], "--icons")) return writeIcons([NSString stringWithUTF8String:argv[2]]);
    int lock = open([[supportDir() stringByAppendingPathComponent:@"lock"] fileSystemRepresentation], O_CREAT | O_RDWR | O_CLOEXEC, 0600);
    if (lock >= 0 && flock(lock, LOCK_EX | LOCK_NB)) return 0;   // already running
    signal(SIGTERM, onTerm); signal(SIGINT, onTerm);
    core_init(&core); recoverState();
    static Headroom *app; app = [[Headroom alloc] init];
    [NSApplication sharedApplication]; [NSApp setDelegate:app]; [NSApp run];
  }
  return 0;
}
