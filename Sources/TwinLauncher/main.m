#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#import <Security/Security.h>
#include <fcntl.h>
#include <pwd.h>
#include <sys/stat.h>
#include <unistd.h>

// File-based keychains are deprecated but have no replacement for a private, per-app default keychain.
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

// Must NOT be "login.keychain-db": macOS treats that name as the account's login keychain and also
// tries its password against the user account, so unlocking it always reports a wrong password.
static NSString *const kTwinKeychainFile = @"twin.keychain-db";
static NSString *const kLegacyKeychainFile = @"login.keychain-db";

static void ensureDir(NSFileManager *fm, NSString *path) {
    if (![fm fileExistsAtPath:path]) {
        [fm createDirectoryAtPath:path
      withIntermediateDirectories:YES
                       attributes:nil
                            error:nil];
    }
}

static void ensureSymlink(NSFileManager *fm, NSString *linkPath, NSString *targetPath) {
    if (![fm fileExistsAtPath:targetPath]) {
        return;
    }
    NSDictionary *attrs = [fm attributesOfItemAtPath:linkPath error:nil];
    if (attrs != nil) {
        return;
    }
    [fm createSymbolicLinkAtPath:linkPath withDestinationPath:targetPath error:nil];
}

static NSString *realUserHome(void) {
    struct passwd *pw = getpwuid(getuid());
    if (pw && pw->pw_dir) {
        return [NSString stringWithUTF8String:pw->pw_dir];
    }
    return NSHomeDirectory();
}

static BOOL writePrivateFile(NSString *path, NSString *contents) {
    int fd = open(path.fileSystemRepresentation, O_WRONLY | O_CREAT | O_TRUNC, 0600);
    if (fd < 0) {
        return NO;
    }
    fchmod(fd, 0600);
    NSData *data = [contents dataUsingEncoding:NSUTF8StringEncoding];
    BOOL ok = write(fd, data.bytes, data.length) == (ssize_t)data.length;
    close(fd);
    return ok;
}

static NSString *randomPassword(void) {
    uint8_t bytes[24];
    if (SecRandomCopyBytes(kSecRandomDefault, sizeof(bytes), bytes) != errSecSuccess) {
        return nil;
    }
    NSMutableString *hex = [NSMutableString stringWithCapacity:sizeof(bytes) * 2];
    for (size_t i = 0; i < sizeof(bytes); i++) {
        [hex appendFormat:@"%02x", bytes[i]];
    }
    return hex;
}

/// Points the twin's own preferences at its keychain. Written straight to the file inside the twin's
/// home, so there is no code path that could edit the real account's keychain search list.
static void selectKeychain(NSString *home) {
    NSString *plistPath = [home stringByAppendingPathComponent:@"Library/Preferences/com.apple.security.plist"];
    NSString *dbName = [NSString stringWithFormat:@"~/Library/Keychains/%@", [kTwinKeychainFile stringByDeletingPathExtension]];
    dbName = [dbName stringByAppendingString:@".keychain"];

    NSDictionary *existing = [NSDictionary dictionaryWithContentsOfFile:plistPath];
    NSArray *current = existing[@"DefaultKeychain"];
    if ([current isKindOfClass:[NSArray class]] && [current.firstObject isKindOfClass:[NSDictionary class]]
        && [current.firstObject[@"DbName"] isEqual:dbName]) {
        return;
    }
    NSDictionary *entry = @{
        @"DbName": dbName,
        @"GUID": @"{87191ca3-0fc9-11d4-849a-000502b52122}",
        @"SubserviceType": @6
    };
    NSMutableDictionary *updated = [NSMutableDictionary dictionaryWithDictionary:existing ?: @{}];
    updated[@"DefaultKeychain"] = @[entry];
    updated[@"DLDBSearchList"] = @[entry];
    [updated writeToFile:plistPath atomically:YES];
}

static OSStatus createKeychain(NSString *path, NSString *keyPath) {
    NSString *password = randomPassword();
    if (!password || !writePrivateFile(keyPath, password)) {
        return errSecIO;
    }
    SecKeychainRef keychain = NULL;
    OSStatus status = SecKeychainCreate(path.fileSystemRepresentation, (UInt32)strlen(password.UTF8String),
                                        password.UTF8String, false, NULL, &keychain);
    if (status == errSecSuccess) {
        // Never lock on sleep or after a timeout.
        SecKeychainSettings settings = { SEC_KEYCHAIN_SETTINGS_VERS1, false, false, INT_MAX };
        SecKeychainSetSettings(keychain, &settings);
        chmod(path.fileSystemRepresentation, 0600);
    }
    if (keychain) {
        CFRelease(keychain);
    }
    return status;
}

static OSStatus unlockKeychain(NSString *path, NSString *password) {
    SecKeychainRef keychain = NULL;
    OSStatus status = SecKeychainOpen(path.fileSystemRepresentation, &keychain);
    if (status == errSecSuccess) {
        status = SecKeychainUnlock(keychain, (UInt32)strlen(password.UTF8String), password.UTF8String, true);
    }
    if (keychain) {
        CFRelease(keychain);
    }
    return status;
}

/// Gives the twin a private keychain and unlocks it. Keychains lock again whenever the Mac restarts,
/// so this has to run on every launch or macOS asks the user for a password they were never given.
static void ensureIsolatedKeychain(NSString *homeDir, NSString *dataDir) {
    NSString *home = [homeDir stringByResolvingSymlinksInPath];
    // Hard safety guard: never touch the user's real keychains.
    if (home.length == 0 || [home isEqualToString:[realUserHome() stringByResolvingSymlinksInPath]]) {
        return;
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *keychainsDir = [home stringByAppendingPathComponent:@"Library/Keychains"];
    ensureDir(fm, keychainsDir);
    ensureDir(fm, [home stringByAppendingPathComponent:@"Library/Preferences"]);

    NSString *path = [keychainsDir stringByAppendingPathComponent:kTwinKeychainFile];
    NSString *legacyPath = [keychainsDir stringByAppendingPathComponent:kLegacyKeychainFile];
    NSString *keyPath = [dataDir stringByAppendingPathComponent:@"keychain.key"];

    // Security.framework resolves "~" and the default keychain from HOME, so point it at the twin first.
    const char *oldHome = getenv("HOME");
    const char *oldFixedHome = getenv("CFFIXED_USER_HOME");
    NSString *savedHome = oldHome ? @(oldHome) : nil;
    NSString *savedFixedHome = oldFixedHome ? @(oldFixedHome) : nil;
    setenv("HOME", home.fileSystemRepresentation, 1);
    setenv("CFFIXED_USER_HOME", home.fileSystemRepresentation, 1);
    SecKeychainSetUserInteractionAllowed(false);

    // Twin 1.0 used the reserved name with an empty password. Rename it so saved sign-ins survive.
    if (![fm fileExistsAtPath:path] && [fm fileExistsAtPath:legacyPath]
        && [fm moveItemAtPath:legacyPath toPath:path error:nil]) {
        writePrivateFile(keyPath, @"");
    }

    OSStatus status = errSecSuccess;
    if (![fm fileExistsAtPath:path]) {
        status = createKeychain(path, keyPath);
    }
    selectKeychain(home);
    if (status == errSecSuccess) {
        NSString *password = [NSString stringWithContentsOfFile:keyPath encoding:NSUTF8StringEncoding error:nil] ?: @"";
        status = unlockKeychain(path, password);
        if (status == errSecAuthFailed) {
            // The key no longer matches. Keep the old file but start fresh: the twin has to sign in
            // again, which beats a password prompt that nobody can answer.
            NSString *stamp = [NSString stringWithFormat:@"%.0f", [NSDate date].timeIntervalSince1970];
            NSString *backup = [keychainsDir stringByAppendingPathComponent:[NSString stringWithFormat:@"unreadable-%@.keychain-db", stamp]];
            if ([fm moveItemAtPath:path toPath:backup error:nil]) {
                status = createKeychain(path, keyPath);
            }
        }
    }
    if (status != errSecSuccess) {
        fprintf(stderr, "TwinLauncher: keychain setup failed (%d)\n", (int)status);
    }

    SecKeychainSetUserInteractionAllowed(true);
    savedHome ? setenv("HOME", savedHome.fileSystemRepresentation, 1) : unsetenv("HOME");
    savedFixedHome ? setenv("CFFIXED_USER_HOME", savedFixedHome.fileSystemRepresentation, 1) : unsetenv("CFFIXED_USER_HOME");
}

/// Starts the original app with the twin's profile and records its pid, because the running process
/// carries the original's bundle ID and Twin could not otherwise tell the two apart.
static int launchDirectProfile(NSString *appPath, NSArray<NSString *> *args, NSDictionary<NSString *, NSString *> *env, NSString *dataDir) {
    NSWorkspaceOpenConfiguration *configuration = [NSWorkspaceOpenConfiguration configuration];
    configuration.createsNewApplicationInstance = YES;
    configuration.activates = YES;
    configuration.arguments = args;
    configuration.environment = env;

    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block int result = 3;
    [[NSWorkspace sharedWorkspace] openApplicationAtURL:[NSURL fileURLWithPath:appPath]
                                          configuration:configuration
                                      completionHandler:^(NSRunningApplication *app, NSError *error) {
        if (app) {
            NSString *pid = [NSString stringWithFormat:@"%d", app.processIdentifier];
            writePrivateFile([dataDir stringByAppendingPathComponent:@"running.pid"], pid);
            result = 0;
        } else {
            fprintf(stderr, "TwinLauncher: could not open app: %s\n", error.localizedDescription.UTF8String);
        }
        dispatch_semaphore_signal(done);
    }];
    dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC));
    return result;
}

static void prepareIsolation(NSDictionary *config) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *dataDir = config[@"dataDir"];
    NSString *homeDir = config[@"homeDir"];
    NSString *userDataDir = config[@"userDataDir"];
    NSString *cacheDir = config[@"cacheDir"];
    NSString *profileDir = config[@"profileDir"];
    NSString *tmpDir = config[@"tmpDir"];
    BOOL symlinkFolders = [config[@"symlinkUserFolders"] boolValue];

    if (dataDir.length == 0 || homeDir.length == 0) {
        return;
    }

    NSArray<NSString *> *subDirs = @[
        dataDir,
        homeDir,
        [homeDir stringByAppendingPathComponent:@"Library/Application Support"],
        [homeDir stringByAppendingPathComponent:@"Library/Caches"],
        [homeDir stringByAppendingPathComponent:@"Library/Preferences"],
        [homeDir stringByAppendingPathComponent:@"Library/HTTPStorages"],
        [homeDir stringByAppendingPathComponent:@"Library/Cookies"],
        [homeDir stringByAppendingPathComponent:@"Library/WebKit"],
        [homeDir stringByAppendingPathComponent:@"Library/Logs"],
        [homeDir stringByAppendingPathComponent:@"Library/Saved Application State"],
        [homeDir stringByAppendingPathComponent:@"Library/Containers"],
        [homeDir stringByAppendingPathComponent:@"Library/Group Containers"],
        [homeDir stringByAppendingPathComponent:@"Library/Keychains"],
        [homeDir stringByAppendingPathComponent:@"Library/Application Scripts"],
        [homeDir stringByAppendingPathComponent:@".config"],
        [homeDir stringByAppendingPathComponent:@".local/share"],
        [homeDir stringByAppendingPathComponent:@".cache"],
        userDataDir ?: [dataDir stringByAppendingPathComponent:@"UserData"],
        cacheDir ?: [dataDir stringByAppendingPathComponent:@"Cache"],
        profileDir ?: [dataDir stringByAppendingPathComponent:@"Profile"],
        tmpDir ?: [dataDir stringByAppendingPathComponent:@"tmp"]
    ];

    for (NSString *dir in subDirs) {
        ensureDir(fm, dir);
    }
    chmod(dataDir.fileSystemRepresentation, 0700);

    BOOL isolateHome = config[@"isolateHome"] ? [config[@"isolateHome"] boolValue] : YES;
    if (isolateHome) {
        ensureIsolatedKeychain(homeDir, dataDir);
    }

    if (symlinkFolders) {
        NSString *realHome = realUserHome();
        NSArray<NSString *> *folders = @[@"Desktop", @"Documents", @"Downloads", @"Pictures", @"Movies", @"Music"];
        for (NSString *folder in folders) {
            NSString *linkPath = [homeDir stringByAppendingPathComponent:folder];
            NSString *targetPath = [realHome stringByAppendingPathComponent:folder];
            ensureSymlink(fm, linkPath, targetPath);
        }
        ensureSymlink(fm,
                      [homeDir stringByAppendingPathComponent:@"Library/Fonts"],
                      [realHome stringByAppendingPathComponent:@"Library/Fonts"]);
    }
}

/// Returns the path with the twin's data folder replaced by its short link, or unchanged without one.
static NSString *shortened(NSString *path, NSString *dataDir, NSString *shortDir) {
    if (shortDir.length == 0 || ![path hasPrefix:[dataDir stringByAppendingString:@"/"]]) {
        return path;
    }
    return [shortDir stringByAppendingString:[path substringFromIndex:dataDir.length]];
}

/// Makes the short link. Anything there that is not a link is left alone, and the long paths are used.
static BOOL ensureShortLink(NSString *shortDir, NSString *dataDir) {
    if (shortDir.length == 0) {
        return NO;
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *target = [fm destinationOfSymbolicLinkAtPath:shortDir error:nil];
    if ([target isEqualToString:dataDir]) {
        return YES;
    }
    if (target) {
        unlink(shortDir.fileSystemRepresentation);
    }
    [fm createDirectoryAtPath:shortDir.stringByDeletingLastPathComponent withIntermediateDirectories:YES
                   attributes:@{NSFilePosixPermissions: @0700} error:nil];
    return [fm createSymbolicLinkAtPath:shortDir withDestinationPath:dataDir error:nil];
}

static BOOL isChromiumLike(NSString *engine) {
    return [engine isEqualToString:@"electron"] || [engine isEqualToString:@"chromium"];
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSBundle *mainBundle = [NSBundle mainBundle];
        NSString *configPath = [mainBundle pathForResource:@"twin-config" ofType:@"json"];
        if (!configPath) {
            fprintf(stderr, "TwinLauncher: Missing twin-config.json\n");
            return 1;
        }

        NSData *configData = [NSData dataWithContentsOfFile:configPath];
        if (!configData) {
            fprintf(stderr, "TwinLauncher: Could not read twin-config.json\n");
            return 1;
        }

        NSError *jsonError = nil;
        NSDictionary *config = [NSJSONSerialization JSONObjectWithData:configData options:0 error:&jsonError];
        if (![config isKindOfClass:[NSDictionary class]]) {
            fprintf(stderr, "TwinLauncher: Invalid twin-config.json: %s\n", jsonError.localizedDescription.UTF8String);
            return 1;
        }

        prepareIsolation(config);

        NSString *mode = config[@"mode"] ?: @"nativeClone";
        NSString *engine = config[@"engine"] ?: @"native";
        NSString *targetExec = config[@"targetExecutablePath"];
        NSString *targetApp = config[@"targetAppPath"];
        NSString *homeDir = config[@"homeDir"];
        NSString *userDataDir = config[@"userDataDir"];
        NSString *cacheDir = config[@"cacheDir"];
        NSString *profileDir = config[@"profileDir"];
        NSString *tmpDir = config[@"tmpDir"];
        NSString *twinId = config[@"twinId"] ?: @"";
        NSString *displayName = config[@"displayName"] ?: @"Twin App";
        BOOL isolateHome = config[@"isolateHome"] ? [config[@"isolateHome"] boolValue] : YES;
        BOOL useMockKeychain = config[@"useMockKeychain"] ? [config[@"useMockKeychain"] boolValue] : YES;
        NSArray *extraArgs = [config[@"extraArgs"] isKindOfClass:[NSArray class]] ? config[@"extraArgs"] : @[];

        NSString *dataDir = config[@"dataDir"];
        NSString *shortDir = config[@"shortDir"];
        if (dataDir.length > 0 && [shortDir isKindOfClass:[NSString class]] && ensureShortLink(shortDir, dataDir)) {
            userDataDir = shortened(userDataDir, dataDir, shortDir);
            tmpDir = shortened(tmpDir, dataDir, shortDir);
        }

        NSMutableArray<NSString *> *engineArgs = [NSMutableArray array];
        if (isChromiumLike(engine)) {
            if (userDataDir.length > 0) {
                [engineArgs addObject:[NSString stringWithFormat:@"--user-data-dir=%@", userDataDir]];
            }
            if (cacheDir.length > 0) {
                [engineArgs addObject:[NSString stringWithFormat:@"--disk-cache-dir=%@", cacheDir]];
            }
            if (useMockKeychain) {
                [engineArgs addObject:@"--use-mock-keychain"];
            }
        } else if ([engine isEqualToString:@"firefox"]) {
            [engineArgs addObject:@"-no-remote"];
            if (profileDir.length > 0) {
                [engineArgs addObject:@"-profile"];
                [engineArgs addObject:profileDir];
            }
        }

        for (id arg in extraArgs) {
            if ([arg isKindOfClass:[NSString class]] && [(NSString *)arg length] > 0) {
                [engineArgs addObject:(NSString *)arg];
            }
        }

        // Forward any extra CLI arguments passed to the launcher (skip macOS -psn_* tags).
        for (int i = 1; i < argc; i++) {
            NSString *arg = [NSString stringWithUTF8String:argv[i]];
            if (arg.length > 0 && ![arg hasPrefix:@"-psn_"]) {
                [engineArgs addObject:arg];
            }
        }

        NSString *xdgConfig = [homeDir stringByAppendingPathComponent:@".config"];
        NSString *xdgData = [homeDir stringByAppendingPathComponent:@".local/share"];
        NSString *xdgCache = [homeDir stringByAppendingPathComponent:@".cache"];

        if ([mode isEqualToString:@"directProfile"]) {
            if (targetApp.length == 0) {
                fprintf(stderr, "TwinLauncher: Missing targetAppPath\n");
                return 2;
            }
            NSMutableDictionary<NSString *, NSString *> *env = [NSMutableDictionary dictionary];
            if (isolateHome && homeDir.length > 0) {
                env[@"HOME"] = homeDir;
                env[@"CFFIXED_USER_HOME"] = homeDir;
                env[@"XDG_CONFIG_HOME"] = xdgConfig;
                env[@"XDG_DATA_HOME"] = xdgData;
                env[@"XDG_CACHE_HOME"] = xdgCache;
                env[@"TMPDIR"] = tmpDir ?: NSTemporaryDirectory();
            }
            env[@"TWIN_APP_ID"] = twinId;
            env[@"TWIN_DISPLAY_NAME"] = displayName;
            return launchDirectProfile(targetApp, engineArgs, env, dataDir);
        }

        // Native Clone: isolate environment and execv target binary in-place (preserves PID & Dock icon!)
        if (targetExec.length == 0) {
            fprintf(stderr, "TwinLauncher: Missing targetExecutablePath\n");
            return 2;
        }

        if (isolateHome && homeDir.length > 0) {
            setenv("HOME", homeDir.fileSystemRepresentation, 1);
            setenv("CFFIXED_USER_HOME", homeDir.fileSystemRepresentation, 1);
            setenv("XDG_CONFIG_HOME", xdgConfig.fileSystemRepresentation, 1);
            setenv("XDG_DATA_HOME", xdgData.fileSystemRepresentation, 1);
            setenv("XDG_CACHE_HOME", xdgCache.fileSystemRepresentation, 1);
            if (tmpDir.length > 0) {
                setenv("TMPDIR", tmpDir.fileSystemRepresentation, 1);
            }
        }
        setenv("TWIN_APP_ID", twinId.UTF8String, 1);
        setenv("TWIN_DISPLAY_NAME", displayName.UTF8String, 1);

        NSMutableArray<NSString *> *fullArgv = [NSMutableArray arrayWithObject:targetExec];
        [fullArgv addObjectsFromArray:engineArgs];

        size_t count = fullArgv.count;
        char **cArgs = (char **)calloc(count + 1, sizeof(char *));
        if (!cArgs) {
            return 4;
        }
        for (size_t i = 0; i < count; i++) {
            cArgs[i] = strdup(fullArgv[i].fileSystemRepresentation);
        }
        cArgs[count] = NULL;

        execv(targetExec.fileSystemRepresentation, cArgs);
        perror("TwinLauncher execv failed");
        return 127;
    }
}
