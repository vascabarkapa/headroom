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
static bool english;   // jezik: prati Mac, a može i ručno u podešavanjima
#define L(sr, en) (english ? (en) : (sr))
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
static NSString *stateFile(void) { return [supportDir() stringByAppendingPathComponent:@"zahvati.txt"]; }
static NSString *stateName(void) { return core.state == 2 ? L(@"kritično", @"critical") : core.state == 1 ? L(@"tesno", @"tight") : L(@"u redu", @"OK"); }
static NSString *logFile(void) { return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Logs/Headroom.log"]; }

static void logLine(NSString *s) {
  static NSDateFormatter *f;
  if (!f) { f = [[NSDateFormatter alloc] init]; [f setDateFormat:@"yyyy-MM-dd HH:mm:ss"]; }
  FILE *h = fopen([logFile() fileSystemRepresentation], "a");
  if (h) { fprintf(h, "%s  %s\n", [[f stringFromDate:[NSDate date]] UTF8String], [s UTF8String]); fclose(h); }
}

// Spisak onoga što smo usporili/pauzirali. Ako se Headroom sruši, pri sledećem pokretanju sve vraća u normalu.
static void saveState(void) {
  NSMutableString *s = [NSMutableString string];
  for (int i = 0; i < core.n; i++) {
    Proc *p = &core.p[i];
    if (p->paused) [s appendFormat:@"P %d %llu\n", p->pid, (unsigned long long)p->start];
    if (p->slowed) [s appendFormat:@"S %d %llu\n", p->pid, (unsigned long long)p->start];
  }
  [s writeToFile:stateFile() atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}
static void recoverState(void) {
  NSString *s = [NSString stringWithContentsOfFile:stateFile() encoding:NSUTF8StringEncoding error:NULL];
  for (NSString *l in [s componentsSeparatedByString:@"\n"]) {
    char k; int pid; unsigned long long st;
    if (sscanf([l UTF8String], "%c %d %llu", &k, &pid, &st) != 3) continue;
    if (k == 'P' && mac_signal(pid, st, SIGCONT)) logLine([NSString stringWithFormat:@"Oporavak: nastavljen %d", pid]);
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
  p->paused = true; p->manual = manual; p->pausedAt = nowT(); saveState();   // prvo zapiši, pa tek onda pauziraj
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

// Ikonica: prsten se puni memorijom, a sredina pokazuje šta Headroom radi (tačka, crta, pauza).
static NSColor *rgb(int h) { return [NSColor colorWithSRGBRed:((h >> 16) & 255) / 255.0 green:((h >> 8) & 255) / 255.0 blue:(h & 255) / 255.0 alpha:1]; }
static NSColor *stateColor(int k) { return k == 0 ? [NSColor systemGreenColor] : k == 1 ? [NSColor systemOrangeColor] : k == 2 ? [NSColor systemRedColor] : [NSColor grayColor]; }
static void ring(double cx, double cy, double r, double w, double part, NSColor *c) {
  NSBezierPath *p = [NSBezierPath bezierPath];
  [p appendBezierPathWithArcWithCenter:NSMakePoint(cx, cy) radius:r startAngle:90 endAngle:90 - 360 * MIN(part, .9999) clockwise:YES];
  [p setLineWidth:w]; [p setLineCapStyle:NSRoundLineCapStyle]; [c setStroke]; [p stroke];
}
static void glyph(double cx, double cy, double u, int k) {   // u je 1/36 širine ikonice
  if (k == 1) [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(cx - 6.5 * u, cy - 2 * u, 13 * u, 4 * u) xRadius:2 * u yRadius:2 * u] fill];
  else if (k == 2) for (int i = 0; i < 2; i++) [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(cx + (i ? 1.6 : -5.6) * u, cy - 6.2 * u, 4 * u, 12.4 * u) xRadius:1.6 * u yRadius:1.6 * u] fill];
  else if (k == 0) [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(cx - 5 * u, cy - 5 * u, 10 * u, 10 * u)] fill];
}
static void appIcon(double S) {   // ikonica aplikacije, nacrtana u polju 512 x 512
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
  static const int px[] = {16, 32, 32, 64, 128, 256, 256, 512, 512, 1024}; static const char *nm[] = {"16x16", "16x16@2x", "32x32", "32x32@2x", "128x128", "128x128@2x", "256x256", "256x256@2x", "512x512", "512x512@2x"};
  for (int i = 0; i < 10; i++) {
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
  NSStatusItem *item; NSMenu *menu;
  Mem mem; int iconKind, iconPct; bool iconEnglish; BOOL menuOpen; double offUntil, lastStuck, lastObs, lastScan; BOOL notify;
}

- (void)applicationDidFinishLaunching:(NSNotification *)n {
  (void)n;
  [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
  NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
  [d registerDefaults:@{@"rezim": @2, @"osetljivost": @1, @"claude": @YES, @"codex": @YES, @"javljaj": @NO, @"jezik": @0}];
  [self loadSettings];
  lastStuck = lastObs = -1e9; iconKind = -1; mem = mac_memory();
  item = [[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength];
  menu = [[NSMenu alloc] init]; [menu setDelegate:self]; [menu setAutoenablesItems:NO]; [item setMenu:menu];
  lastScan = -1e9;
  logLine(L(@"Headroom pokrenut", @"Headroom started"));
  [self updateIcon];
  [self next:1];
}
- (void)next:(double)s {
  NSTimer *t = [NSTimer timerWithTimeInterval:s target:self selector:@selector(tick:) userInfo:nil repeats:NO];
  [t setTolerance:s * 0.3];   // macOS sme da spoji buđenja i tako čuva bateriju
  [[NSRunLoop mainRunLoop] addTimer:t forMode:NSRunLoopCommonModes];
}
- (void)applicationWillTerminate:(NSNotification *)n { (void)n; releaseAll(); logLine(L(@"Headroom je zatvoren, sve je vraćeno u normalu", @"Headroom quit, everything is back to normal")); }

- (void)loadSettings {
  NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
  NSInteger j = [d integerForKey:@"jezik"];
  NSString *own = [[NSLocale preferredLanguages] count] ? [[NSLocale preferredLanguages] objectAtIndex:0] : @"en";
  english = j == 2 || (j == 0 && ![own hasPrefix:@"sr"] && ![own hasPrefix:@"hr"] && ![own hasPrefix:@"bs"]);
  NSInteger m = [d integerForKey:@"rezim"]; core.mode = m == 2 ? MODE_FULL : m == 1 ? MODE_SLOW : MODE_OBSERVE;
  NSInteger s = [d integerForKey:@"osetljivost"];
  core.tight = s == 0 ? 30 : s == 2 ? 12 : 20; core.crit = s == 0 ? 15 : s == 2 ? 6 : 10;
  core.watch[1] = [d boolForKey:@"claude"]; core.watch[2] = [d boolForKey:@"codex"]; notify = [d boolForKey:@"javljaj"];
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
  // Mirno: jedno čitanje na 3 s. Čim ima posla: svake sekunde.
  [self next:[self calm] && !menuOpen ? 3 : 1];
}
- (BOOL)calm {
  if (core.state || mem.level > 1 || mem.avail <= core.tight + 20) return NO;
  for (int i = 0; i < core.n; i++) if (core.p[i].paused || core.p[i].slowed) return NO;
  return YES;
}
- (void)work {
  if (gotTerm) { [NSApp terminate:nil]; return; }
  if (menuOpen) [self performSelector:@selector(refreshMenu) withObject:nil afterDelay:0 inModes:@[NSRunLoopCommonModes]];
  double now = nowT();
  if (offUntil > 0 && now >= offUntil) { offUntil = 0; logLine(L(@"Headroom je ponovo uključen", @"Headroom is back on")); }
  mem = mac_memory();
  // Dok memorije ima, procese ne gledamo (samo povremeno, da znamo ko je koga pokrenuo).
  if (![self calm] || menuOpen || now - lastScan >= 15) [self scan];
  if (offUntil > 0) { [self updateIcon]; return; }

  static Action a[MAX_PROC * 2];
  int k = core_decide(&core, mem, now, a, MAX_PROC * 2);
  NSMutableArray *would = [NSMutableArray array], *paused = [NSMutableArray array];
  for (int i = 0; i < k; i++) {
    Proc *p = &core.p[a[i].idx];
    NSString *what = [NSString stringWithFormat:L(@"%@, %@, slobodno %.0f%% [%d]", @"%@, %@, %.0f%% free [%d]"), label(p), gb(p->mem), mem.avail, p->pid];
    if (core.mode == MODE_OBSERVE && a[i].kind == ACT_SLOW) { logLine([L(@"Usporio bih ", @"Would slow ") stringByAppendingString:what]); continue; }
    if (core.mode == MODE_OBSERVE && a[i].kind == ACT_PAUSE) { logLine([L(@"Pauzirao bih ", @"Would pause ") stringByAppendingString:what]); [would addObject:label(p)]; continue; }
    switch (a[i].kind) {
      case ACT_SLOW: if (doSlow(p, true)) logLine([L(@"Usporen ", @"Slowed ") stringByAppendingString:what]); break;
      case ACT_UNSLOW: { bool was = p->slowed; if (doSlow(p, false) && was) logLine([L(@"Puna brzina ", @"Full speed ") stringByAppendingString:what]); break; }
      case ACT_PAUSE: if (doPause(p, false)) { logLine([L(@"Pauziran ", @"Paused ") stringByAppendingString:what]); [paused addObject:label(p)]; } break;
      case ACT_RESUME: if (doResume(p, 4)) logLine([L(@"Nastavljen ", @"Resumed ") stringByAppendingString:what]); break;
    }
  }
  if ([would count] && now - lastObs > 300) {
    lastObs = now;
    [self say:L(@"Memorija je kritična", @"Memory is critical") text:[NSString stringWithFormat:L(@"Probni režim: sada bih pauzirao %@.", @"Test mode: I would now pause %@."), [would componentsJoinedByString:@", "]]];
  }
  if (notify && [paused count]) [self say:L(@"Headroom je pauzirao procese", @"Headroom paused some processes") text:[paused componentsJoinedByString:@", "]];
  if (core.stuck && now - lastStuck > 300) {
    lastStuck = now;
    [self say:L(@"Memorija se ne oslobađa", @"Memory is not freeing up") text:L(@"Teški procesi su pauzirani, ali je i dalje tesno. Klikni na Headroom i izaberi koji da se ugasi.", @"The heavy processes are paused, but memory is still tight. Click Headroom and choose one to quit.")];
  }
  [self updateIcon];
}

- (void)scan {
  int n = mac_list(raw, MAX_RAW); core_update(&core, raw, n); lastScan = nowT();
}

// 0 miran, 1 usporava, 2 pauzirano, 3 isključen
- (void)updateIcon {
  int k = core.state;
  for (int i = 0; i < core.n; i++) { if (core.p[i].paused) k = 2; else if (core.p[i].slowed && k < 1) k = 1; }
  if (offUntil > 0) k = 3;
  int pct = mem.total ? (int)(100.0 * (double)mem.used / (double)mem.total) / 4 * 4 : 0;   // crtamo ponovo tek na 4%
  if (k == iconKind && pct == iconPct && !english == !iconEnglish) return;
  iconKind = k; iconPct = pct; iconEnglish = english;
  NSImage *im = [NSImage imageWithSize:NSMakeSize(18, 18) flipped:NO drawingHandler:^BOOL(NSRect r) {
    (void)r;
    ring(9, 9, 7, 2.25, 1, [[NSColor labelColor] colorWithAlphaComponent:k == 3 ? .5 : .28]);
    if (k == 3) return YES;
    ring(9, 9, 7, 2.25, pct / 100.0, stateColor(k)); [stateColor(k) setFill]; glyph(9, 9, .5, k);
    return YES;
  }];
  NSString *tip = @[L(@"Headroom: memorija je u redu", @"Headroom: memory is OK"), L(@"Headroom: memorija je tesna", @"Headroom: memory is tight"),
    L(@"Headroom: kritično ili ima pauziranih procesa", @"Headroom: critical, or some processes are paused"), L(@"Headroom je isključen", @"Headroom is off")][(NSUInteger)k];
  [im setAccessibilityDescription:tip];
  [[item button] setImage:im]; [[item button] setToolTip:tip];
}

#pragma mark - Meni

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

- (NSString *)headline { return [NSString stringWithFormat:L(@"Memorija: %@ (%@ od %@)", @"Memory: %@ (%@ of %@)"), stateName(), gb(mem.used), gb(mem.total)]; }
- (void)dress:(NSMenuItem *)i as:(const Proc *)p {   // znak stanja, ime, pa memorija i stanje u kolonama
  int k = p->paused ? 2 : p->slowed ? 1 : p->handsoff ? 3 : 0;
  NSString *w = @[L(@"radi", @"running"), L(@"usporen", @"slowed"), L(@"pauziran", @"paused"), L(@"ne diram", @"left alone")][(NSUInteger)k];
  NSMutableParagraphStyle *st = [[NSMutableParagraphStyle alloc] init];
  [st setTabStops:@[[[NSTextTab alloc] initWithTextAlignment:NSRightTextAlignment location:250 options:@{}], [[NSTextTab alloc] initWithTextAlignment:NSRightTextAlignment location:325 options:@{}]]];
  NSString *nm = label(p); if ([nm length] > 26) nm = [[nm substringToIndex:25] stringByAppendingString:@"…"];
  [i setAttributedTitle:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"%@\t%@\t%@", nm, gb(p->mem), w]
    attributes:@{NSParagraphStyleAttributeName: st, NSFontAttributeName: [NSFont monospacedDigitSystemFontOfSize:13 weight:NSFontWeightRegular]}]];
  [i setImage:[NSImage imageWithSize:NSMakeSize(14, 14) flipped:NO drawingHandler:^BOOL(NSRect r) {
    (void)r; [stateColor(k) setFill]; [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(1, 1, 12, 12)] fill];
    [[NSColor colorWithSRGBRed:0 green:0 blue:0 alpha:.7] setFill]; if (k == 1 || k == 2) glyph(7, 7, .48, k); return YES; }]];
}
- (void)menuWillOpen:(NSMenu *)m { if (m == menu) menuOpen = YES; }
- (void)menuDidClose:(NSMenu *)m { if (m == menu) menuOpen = NO; }
- (void)refreshMenu {   // dok je meni otvoren, brojevi i stanja idu uživo
  if ([menu numberOfItems]) [[menu itemAtIndex:0] setTitle:[self headline]];
  for (NSMenuItem *i in [menu itemArray]) if ([i hasSubmenu] && [i representedObject]) { Proc *p = [self from:i]; if (p) [self dress:i as:p]; else [i setEnabled:NO]; }
}

- (void)menuNeedsUpdate:(NSMenu *)m {
  if (m != menu) return;
  mem = mac_memory(); [self scan];
  [menu removeAllItems];
  [self add:[self headline] to:menu sel:NULL obj:nil];
  if (offUntil > 0) [self add:[NSString stringWithFormat:L(@"Isključen još %d min", @"Off for %d more min"), (int)((offUntil - nowT()) / 60) + 1] to:menu sel:NULL obj:nil];
  else if (core.mode == MODE_OBSERVE) {
    [self add:L(@"Probni režim: samo beleži, ništa ne dira", @"Test mode: only takes notes") to:menu sel:NULL obj:nil];
    [self add:L(@"Uključi da sam rešava", @"Turn on automatic mode") to:menu sel:@selector(goAuto:) obj:nil];
  }
  [menu addItem:[NSMenuItem separatorItem]];

  int idx[MAX_PROC], n = 0;
  for (int i = 0; i < core.n; i++) if (core_candidate(&core, &core.p[i]) && (core.p[i].mem >= 50 * MB || core.p[i].paused)) idx[n++] = i;
  for (int a = 0; a < n; a++) for (int b = a + 1; b < n; b++)
    if (core.p[idx[b]].mem > core.p[idx[a]].mem) { int t = idx[a]; idx[a] = idx[b]; idx[b] = t; }
  if (!n) [self add:L(@"Claude i Codex trenutno ne rade ništa teško", @"Claude and Codex are not running anything heavy") to:menu sel:NULL obj:nil];
  for (int a = 0; a < n && a < 12; a++) {
    Proc *p = &core.p[idx[a]];
    NSArray *o = @[@(p->pid), @(p->start)];
    NSMenu *x = [self sub:label(p) of:menu]; NSMenuItem *top = [menu itemAtIndex:[menu numberOfItems] - 1]; [top setRepresentedObject:o]; [self dress:top as:p];
    if (p->paused) [self add:L(@"Nastavi", @"Resume") to:x sel:@selector(resumeOne:) obj:o]; else [self add:L(@"Pauziraj", @"Pause") to:x sel:@selector(pauseOne:) obj:o];
    [[self add:L(@"Ne diraj ovaj proces", @"Leave this process alone") to:x sel:@selector(handsOff:) obj:o] setState:p->handsoff ? NSControlStateValueOn : NSControlStateValueOff];
    [x addItem:[NSMenuItem separatorItem]];
    [self add:L(@"Ugasi…", @"Quit process…") to:x sel:@selector(killOne:) obj:o];
  }
  if (n > 12) [self add:[NSString stringWithFormat:L(@"i još %d", @"and %d more"), n - 12] to:menu sel:NULL obj:nil];
  [menu addItem:[NSMenuItem separatorItem]];
  if (n) { [self add:L(@"Pauziraj sve", @"Pause all") to:menu sel:@selector(pauseAll:) obj:nil]; [self add:L(@"Nastavi sve", @"Resume all") to:menu sel:@selector(resumeAll:) obj:nil]; }
  [self add:offUntil > 0 ? L(@"Uključi ponovo", @"Turn back on") : L(@"Isključi na 1 sat", @"Turn off for 1 hour") to:menu sel:@selector(toggleOff:) obj:nil];

  NSMenu *s = [self sub:L(@"Podešavanja", @"Settings") of:menu];
  [self choice:@"rezim" names:@[L(@"Samo beleži (probni režim)", @"Only take notes (test mode)"), L(@"Samo usporavaj", @"Only slow down"), L(@"Automatski (usporava i pauzira)", @"Automatic (slows and pauses)")] in:s];
  [s addItem:[NSMenuItem separatorItem]];
  [self choice:@"osetljivost" names:@[L(@"Reaguj ranije", @"React early"), L(@"Reaguj normalno", @"React normally"), L(@"Reaguj kasnije", @"React late")] in:s];
  [s addItem:[NSMenuItem separatorItem]];
  [self toggle:@"claude" name:L(@"Prati Claude", @"Watch Claude") in:s]; [self toggle:@"codex" name:L(@"Prati Codex", @"Watch Codex") in:s];
  [s addItem:[NSMenuItem separatorItem]];
  [self toggle:@"javljaj" name:L(@"Javi kad nešto pauziraš", @"Notify me about pauses") in:s];
  [s addItem:[NSMenuItem separatorItem]];
  [self choice:@"jezik" names:@[L(@"Jezik kao na Macu", @"Same language as this Mac"), @"Srpski", @"English"] in:s];
  [self add:L(@"Otvori dnevnik", @"Open log") to:menu sel:@selector(openLog:) obj:nil];
  [menu addItem:[NSMenuItem separatorItem]];
  [self add:L(@"Zatvori Headroom", @"Quit Headroom") to:menu sel:@selector(quit:) obj:nil];
}

- (Proc *)from:(NSMenuItem *)i {
  NSArray *o = [i representedObject]; int pid = [o[0] intValue]; uint64_t st = [o[1] unsignedLongLongValue];
  for (int k = 0; k < core.n; k++) if (core.p[k].pid == pid && core.p[k].start == st) return &core.p[k];
  return NULL;
}
- (void)pauseOne:(NSMenuItem *)i { Proc *p = [self from:i]; if (p && doPause(p, true)) logLine([L(@"Ručno pauziran ", @"Paused by hand ") stringByAppendingString:label(p)]); [self updateIcon]; }
- (void)resumeOne:(NSMenuItem *)i { Proc *p = [self from:i]; if (p && doResume(p, 300)) logLine([L(@"Ručno nastavljen ", @"Resumed by hand ") stringByAppendingString:label(p)]); [self updateIcon]; }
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
  [a setMessageText:[NSString stringWithFormat:L(@"Ugasiti %@?", @"Quit %@?"), nm]];
  [a setInformativeText:L(@"Ono što taj proces trenutno radi biće prekinuto.", @"Whatever it is doing right now will be cut off.")];
  [a addButtonWithTitle:L(@"Odustani", @"Cancel")]; [a addButtonWithTitle:L(@"Ugasi", @"Quit")];
  [NSApp activateIgnoringOtherApps:YES];
  if ([a runModal] != NSAlertSecondButtonReturn) return;
  if (mac_signal(pid, st, SIGTERM)) { mac_signal(pid, st, SIGCONT); logLine([L(@"Ručno ugašen ", @"Quit by hand ") stringByAppendingString:nm]); }
}
- (void)pauseAll:(id)x { (void)x; for (int i = 0; i < core.n; i++) { Proc *p = &core.p[i]; if (core_candidate(&core, p) && !p->handsoff && p->mem >= 50 * MB) doPause(p, true); } logLine(L(@"Ručno pauzirano sve", @"Paused all by hand")); [self updateIcon]; }
- (void)resumeAll:(id)x { (void)x; for (int i = 0; i < core.n; i++) if (core.p[i].paused) doResume(&core.p[i], 60); logLine(L(@"Ručno nastavljeno sve", @"Resumed all by hand")); [self updateIcon]; }
- (void)toggleOff:(id)x {
  (void)x;
  if (offUntil > 0) offUntil = 0; else { offUntil = nowT() + 3600; releaseAll(); }
  logLine(offUntil > 0 ? L(@"Isključen na 1 sat", @"Off for 1 hour") : L(@"Headroom je ponovo uključen", @"Headroom is back on")); [self updateIcon];
}
- (void)applySettings { NSInteger old = core.mode; bool a = core.watch[1], b = core.watch[2]; [self loadSettings];
  if ((NSInteger)core.mode != old || a != core.watch[1] || b != core.watch[2]) releaseAll(); [self updateIcon]; }
- (void)goAuto:(id)x { (void)x; [[NSUserDefaults standardUserDefaults] setInteger:2 forKey:@"rezim"]; [self applySettings]; logLine(L(@"Uključen automatski rad", @"Automatic mode on")); }
- (void)setChoice:(NSMenuItem *)i { NSArray *o = [i representedObject]; [[NSUserDefaults standardUserDefaults] setInteger:[o[1] integerValue] forKey:o[0]]; [self applySettings]; }
- (void)flip:(NSMenuItem *)i { NSUserDefaults *d = [NSUserDefaults standardUserDefaults]; NSString *k = [i representedObject]; [d setBool:![d boolForKey:k] forKey:k]; [self applySettings]; }
- (void)openLog:(id)x { (void)x; [[NSWorkspace sharedWorkspace] openURL:[NSURL fileURLWithPath:logFile()]]; }
- (void)quit:(id)x { (void)x; [NSApp terminate:nil]; }
@end

// Provera na pravom sistemu, na bezazlenom procesu "sleep". Pokreće je instalacija pre nego što bilo šta postavi.
static int proba(void) {
  int bad = 0;
#define CHECK(c, t) do { bool o_ = (c); printf("  %s %s\n", o_ ? "ok   " : "GREŠKA", t); if (!o_) bad++; } while (0)
  Mem m = mac_memory();
  printf("  memorija: %.1f od %.1f GB, slobodno %.0f%%, pritisak %d\n", (double)m.used / 1024 / (double)MB, (double)m.total / 1024 / (double)MB, m.avail, m.level);
  CHECK(m.total > 0 && m.used > 0 && m.avail > 0 && m.avail <= 100, "čitanje memorije");
  NSTask *t = [[NSTask alloc] init]; [t setLaunchPath:@"/bin/sleep"]; [t setArguments:@[@"30"]]; [t launch];
  int pid = [t processIdentifier]; usleep(300000);
  bool s = false; uint64_t st = mac_start(pid, &s);
  CHECK(st > 0 && !s, "prepoznavanje procesa");
  int n = mac_list(raw, MAX_RAW), f = -1; for (int i = 0; i < n; i++) if (raw[i].pid == pid) f = i;
  CHECK(f >= 0 && !strcmp(raw[f].path, "/bin/sleep") && strstr(raw[f].args, "\n30") && raw[f].mem > 0, "spisak procesa");
  CHECK(mac_slow(pid, st, true), "usporavanje"); CHECK(mac_slow(pid, st, false), "vraćanje brzine");
  CHECK(!mac_signal(pid, st + 1, SIGSTOP), "zaštita od pogrešnog procesa");
  mac_signal(pid, st, SIGSTOP); usleep(300000); mac_start(pid, &s); CHECK(s, "pauziranje");
  mac_signal(pid, st, SIGCONT); usleep(300000); mac_start(pid, &s); CHECK(!s, "nastavljanje");
  [t terminate];
  return bad ? 1 : 0;
}

int main(int argc, const char **argv) {
  @autoreleasepool {
    if (argc > 1 && !strcmp(argv[1], "--proba")) return proba();
    if (argc > 2 && !strcmp(argv[1], "--ikona")) return writeIcons([NSString stringWithUTF8String:argv[2]]);
    int lock = open([[supportDir() stringByAppendingPathComponent:@"lock"] fileSystemRepresentation], O_CREAT | O_RDWR | O_CLOEXEC, 0600);
    if (lock >= 0 && flock(lock, LOCK_EX | LOCK_NB)) return 0;   // već radi
    signal(SIGTERM, onTerm); signal(SIGINT, onTerm);
    core_init(&core); recoverState();
    static Headroom *app; app = [[Headroom alloc] init];
    [NSApplication sharedApplication]; [NSApp setDelegate:app]; [NSApp run];
  }
  return 0;
}
