# Benchmark: running one Mac app with two accounts

**Status: planned. Nothing has been measured yet, so there are no charts.**

Twin is made by the author of this test. That is why the method is fixed first, the scripts and raw data will be public, and results where Twin loses are shown in the same chart.

## What is compared

| Tool | How it works, by its own page | Price seen on 2026-12-25 |
| --- | --- | --- |
| Twin | Copy, second profile, or web window | Free, open source (MIT) |
| [Parall](https://parall.app/) | Small launcher that starts the installed app again | $10.99 |
| [MacDupl](https://macdupl.app/) | Separate copy for each account | $29 once, for one Mac |
| [Mitosis](https://mitosis.theavni.studio/) | Separate copy for each account | Free, source available |
| [Parallel Spaces](https://apps.apple.com/app/id6772172563) by Satnam Singh, [parallelspaces.app](https://parallelspaces.app/) | Separate copy for each account | $4.99 once, Mac App Store |
| macOS alone | `open -n`, or a second macOS user | Free |

[MacDualSpace](https://www.macdualspace.com/) joins if a version can be tested.
The prices of Parall, MacDupl and Mitosis were checked on their makers' own pages on 2026-12-25. Check each maker's page on the day of the test.

## Apps

Twenty apps, chosen before the first run: 8 built on Electron, 4 browsers, 4 native Mac apps, 4 from the App Store. The list, with versions, is written here first.

## Tests

| # | Question | Measure |
| --- | --- | --- |
| 1 | Do two accounts stay signed in? | Of 20 apps: both signed in after a restart of the Mac |
| 2 | Does a browser sign-in return to the right copy? | Right copy, original, or lost, 10 tries for each app that signs in this way |
| 3 | Is the data really separate? | Files changed in the original's folders while only the copy is used |
| 4 | How long until the second account is ready? | Seconds and clicks from opening the tool to the sign-in page, 10 runs |
| 5 | What does it cost the Mac? | Extra memory after 5 minutes, and extra disk space really used |
| 6 | What happens after an app update? | Copy still opens, keeps its sign-in, and gets the new version |
| 7 | Is it gone after deleting? | Files, keychain entries and link types left behind |

## Rules

- Same Mac, same macOS, a new user account for each tool, network on.
- Each tool is set up as its own instructions say.
- Timed tests: at least 10 runs. Show the middle value and the spread.
- Written down for each run: tool version, app version, macOS version, date.
- Only accounts made for the test. No personal accounts, and no way around a service's account limits.
- The makers of the other tools are invited to check their row before it is published.

## Results

None yet.
