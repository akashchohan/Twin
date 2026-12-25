<p align="center">
  <img src="docs/logo.svg" width="240" alt="Twin logo">
</p>

<h1 align="center">Twin by Cauta <sup><code>public beta</code></sup></h1>

<p align="center">Use two accounts of the same Mac app at the same time.</p>

<p align="center">
  <a href="https://github.com/akashchohan/Twin/releases/latest/download/Twin-by-Cauta.dmg"><img src="docs/download.svg" width="260" alt="Download Twin for Mac"></a>
</p>

<p align="center">
  Free and open source. Mac only: Apple silicon (M1 or later), macOS 14 or later.<br>
  <a href="#install">How to install</a> ·
  <a href="https://github.com/akashchohan/Twin/releases/latest">What's new</a> ·
  <a href="https://github.com/akashchohan/Twin/issues">Report a problem</a> ·
  <a href="#about">About</a>
</p>

<p align="center">
  <a href="docs/demo.mp4"><img src="docs/demo.webp" width="520" alt="Demo: a second copy of VS Code is made in Twin, then both copies open side by side with separate sign-ins"></a>
</p>

<p align="center"><a href="docs/demo.mp4">Watch the full-quality video</a> (33 seconds, no sound)</p>

**After the download:** drag Twin into Applications and open it. macOS shows a warning the first time. Click **Done**, then open **System Settings → Privacy & Security**, scroll down and click **Open Anyway**. [All the steps, and a way without the warning](#install).

Twin makes a second copy of an app, with its own sign-in, settings and icon. Your work account stays open in one and your personal account in the other, so you never have to switch. It works with websites too.

> **Public beta.** Twin works for its author every day and needs testers. If something breaks, [open an issue](https://github.com/akashchohan/Twin/issues) with the app, its version and your macOS version.

## What it does

- **Separate sign-ins.** Each twin keeps its own data and its own keychain. The original app is never changed.
- **Browser sign-ins come back to the right place.** If a twin signs you in through your browser, the result returns to that twin and not to the original.
- **Your most-used apps, ready to copy.** The home screen lists the apps you open most. Twin works this out on your Mac and never sends it anywhere.
- **Picks up where you left off.** Twin opens on the screen you last used and offers to reopen the twins that were open.
- **Icons you can tell apart.** Tint, split, invert or badge the icon, or use your own picture.
- **Memory and storage in view.** See what each twin uses, quit them all at once, or have Twin quit the ones you are not using.
- **Clean delete.** One click shows what will be removed, then removes the twin, its data and its sign-ins.
- **Five themes**, light and dark, led by Cauta’s green glow, with Liquid Glass on macOS 26 and later.

<p>
  <img src="docs/dashboard.png" width="49%" alt="Twin's home screen with five twins, two of them running">
  <img src="docs/side-by-side.png" width="49%" alt="Two copies of VS Code open at the same time: Work in a project, Personal asking for its own sign-in">
  <img src="docs/create.png" width="49%" alt="Making a twin of GitHub Desktop and choosing its icon, name and tag">
  <img src="docs/light.png" width="49%" alt="Memory and storage used by each twin, in light mode">
</p>

## Install

You need a Mac with Apple silicon and macOS 14 or later.

### Easiest: one line, no warning

1. Open **Terminal** (press ⌘ Space, type `Terminal`, press Return).
2. Paste this line and press Return:

```bash
curl -fsSL https://raw.githubusercontent.com/akashchohan/Twin/main/install.sh | bash
```

Twin installs and opens by itself. Run the same line again to update. It asks for no password and changes no security settings, and you can [read the script](install.sh) first.

### Or use the DMG

1. [Download the DMG](https://github.com/akashchohan/Twin/releases/latest/download/Twin-by-Cauta.dmg) and open it.
2. Drag **Twin by Cauta** onto **Applications**.
3. Open Twin by Cauta from Applications. macOS shows a warning. Click **Done**, not Move to Trash.
4. Open **System Settings**, go to **Privacy & Security**, and scroll to the bottom.
5. Next to Twin by Cauta, click **Open Anyway** and confirm.

You do this only once. The warning appears because Twin is not notarized by Apple, which requires a paid developer account. If you don't see Open Anyway, do step 3 again first: the button appears only after macOS has shown the warning.

<p align="center"><img src="docs/install.png" width="560" alt="The DMG window, with the steps to install and open Twin"></p>

### First run

On first run, Twin creates a folder for your twins and checks your keychain. It needs no macOS permission to make, open or delete twins, so you will not see it listed under App Management.

### Build it yourself

You need Xcode 26 or later.

```bash
git clone https://github.com/akashchohan/Twin.git
cd Twin
./scripts/build_app.sh
cp -R "build/Twin by Cauta.app" /Applications/
```

`./scripts/make_dmg.sh` builds the DMG.

## Three kinds of twin

| Kind | How it works | Good for |
| --- | --- | --- |
| Separate copy | Copies the app and gives the copy its own home folder and keychain | Most apps |
| Separate profile | Opens the original app with a second profile | Browsers, and apps that refuse to run as a copy |
| Web version | Opens a website in its own window with its own sign-in | WhatsApp, Gmail, Slack and other web apps |

Twin suggests one for each app. You can change it under More options.

## Good to know

- Keep Twin open while you sign in through a browser. It is what sends the sign-in back to the twin.
- This works for apps that return through their own link type, such as `claude://`. Apps that return through an ordinary `https` link, and "Separate profile" twins, still go to the original.
- Apple's own apps, such as Calculator, cannot be copied. macOS does not let the copies open.
- Twins share your Desktop, Documents and Downloads folders unless you turn that off under More options.
- A copy stays at the version it was made from. Make a new twin to move to a newer version.
- Copies are signed on your Mac and not by the app's developer, so features tied to that signature, such as iCloud sync, may not work in them.
- Some services limit how many accounts you may use. Check their terms.

It has been tested on macOS 27 with Claude, GitHub Desktop, Spotify, Visual Studio Code, Chrome, balenaEtcher and WhatsApp Web. If an app does not work, please [open an issue](https://github.com/akashchohan/Twin/issues) with its name and version.

## Is it better than the others?

Other apps do this job too, such as [Parall](https://parall.app/), [MacDupl](https://macdupl.app/), [Mitosis](https://mitosis.theavni.studio/) and [Parallel Spaces](https://parallelspaces.app/). We make no claim until it is measured. The [benchmark](docs/BENCHMARK.md) says how they will be tested, and every result will be shown, also where Twin loses.

## How it was made

I built the first version in a day, so I could stop switching between accounts. I used it myself, then spent some free time over Christmas polishing it for everyone else.

It is written in Swift and SwiftUI, with a small Objective-C launcher that starts each copy in its own home folder.

```bash
swift test
```

| Folder | Contents |
| --- | --- |
| `Sources/TwinApp` | The app and its windows |
| `Sources/TwinCore` | Making, opening, updating and deleting twins |
| `Sources/TwinLauncher` | Starts a copy with its own home folder and keychain |
| `Sources/TwinWebHost` | The window used by web twins |
| `Tests` | Tests for twins, keychains, links and the most-used list |

## About

**Akash Chohan**, founder. Engineer working on intelligent sensing, embedded electronics and on-device AI.
[GitHub](https://github.com/akashchohan) · [LinkedIn](https://www.linkedin.com/in/akashchohan/) · [Website](https://www.akashchohan.com/)

**CautaLabs** is Akash’s independent research lab, and not a company. It builds new human abilities and tests whether people can learn them. Twin is a small tool made along the way, and Cauta is the lab’s own AI.
[CautaLabs on GitHub](https://github.com/akashchohan/cautalabs)

## License

Twin is free and open source under the [MIT License](LICENSE).
