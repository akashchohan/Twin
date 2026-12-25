#import <Foundation/Foundation.h>
#include <pwd.h>
#include <sys/stat.h>
#include <unistd.h>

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

static void runSecurityTool(NSArray<NSString *> *args, NSString *isolatedHome) {
    NSTask *task = [[NSTask alloc] init];
    task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/security"];
    task.arguments = args;

    NSMutableDictionary<NSString *, NSString *> *env = [NSMutableDictionary dictionaryWithDictionary:[[NSProcessInfo processInfo] environment]];
    env[@"HOME"] = isolatedHome;
    env[@"CFFIXED_USER_HOME"] = isolatedHome;
    task.environment = env;

    // Silence stdout/stderr so GUI launch stays clean.
    NSPipe *nullOut = [NSPipe pipe];
    task.standardOutput = nullOut;
    task.standardError = nullOut;

    NSError *err = nil;
    if ([task launchAndReturnError:&err]) {
        [task waitUntilExit];
    }
}

static void ensureIsolatedKeychain(NSString *homeDir) {
    if (homeDir.length == 0) {
        return;
    }
    NSString *resolvedHome = [homeDir stringByResolvingSymlinksInPath];
    NSString *resolvedReal = [realUserHome() stringByResolvingSymlinksInPath];
    // Hard safety guard: never touch the user's real login keychain.
    if ([resolvedHome isEqualToString:resolvedReal]) {
        return;
    }

    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *keychainsDir = [resolvedHome stringByAppendingPathComponent:@"Library/Keychains"];
    ensureDir(fm, keychainsDir);
    ensureDir(fm, [resolvedHome stringByAppendingPathComponent:@"Library/Preferences"]);

    NSString *kcPath = [keychainsDir stringByAppendingPathComponent:@"login.keychain-db"];
    if (![fm fileExistsAtPath:kcPath]) {
        runSecurityTool(@[@"create-keychain", @"-p", @"", kcPath], resolvedHome);
        if ([fm fileExistsAtPath:kcPath]) {
            chmod(kcPath.fileSystemRepresentation, 0600);
            runSecurityTool(@[@"set-keychain-settings", kcPath], resolvedHome);
        }
    }
    if ([fm fileExistsAtPath:kcPath]) {
        runSecurityTool(@[@"default-keychain", @"-d", @"user", @"-s", kcPath], resolvedHome);
        runSecurityTool(@[@"list-keychains", @"-d", @"user", @"-s", kcPath], resolvedHome);
    }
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
        ensureIsolatedKeychain(homeDir);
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
            NSMutableArray<NSString *> *openArgs = [NSMutableArray arrayWithObjects:@"-n", nil];
            if (isolateHome && homeDir.length > 0) {
                [openArgs addObjectsFromArray:@[
                    @"--env", [NSString stringWithFormat:@"HOME=%@", homeDir],
                    @"--env", [NSString stringWithFormat:@"CFFIXED_USER_HOME=%@", homeDir],
                    @"--env", [NSString stringWithFormat:@"XDG_CONFIG_HOME=%@", xdgConfig],
                    @"--env", [NSString stringWithFormat:@"XDG_DATA_HOME=%@", xdgData],
                    @"--env", [NSString stringWithFormat:@"XDG_CACHE_HOME=%@", xdgCache],
                    @"--env", [NSString stringWithFormat:@"TMPDIR=%@", tmpDir ?: NSTemporaryDirectory()],
                    @"--env", [NSString stringWithFormat:@"TWIN_APP_ID=%@", twinId],
                    @"--env", [NSString stringWithFormat:@"TWIN_DISPLAY_NAME=%@", displayName]
                ]];
            }
            [openArgs addObjectsFromArray:@[@"-a", targetApp]];
            if (engineArgs.count > 0) {
                [openArgs addObject:@"--args"];
                [openArgs addObjectsFromArray:engineArgs];
            }

            NSTask *task = [[NSTask alloc] init];
            task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/open"];
            task.arguments = openArgs;
            NSError *launchErr = nil;
            if (![task launchAndReturnError:&launchErr]) {
                fprintf(stderr, "TwinLauncher: Failed to launch open: %s\n", launchErr.localizedDescription.UTF8String);
                return 3;
            }
            [task waitUntilExit];
            return task.terminationStatus;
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
