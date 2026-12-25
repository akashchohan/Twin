<p align="center">
  <img src="docs/logo.svg" width="240" alt="Twin logo">
</p>

<h1 align="center">Twin</h1>

<p align="center">Use two accounts of the same Mac app at the same time.</p>

Twin makes a second copy of an app, with its own sign-in, settings and icon. Your work account stays open in one and your personal account in the other, so you never have to switch. It works with websites too.

![The Twin window with four twins](docs/dashboard.png)

## What it does

- **Separate sign-ins.** Each twin keeps its own data and its own keychain. The original app is never changed.
- **Browser sign-ins come back to the right place.** If a twin signs you in through your browser, the result returns to that twin and not to the original.
- **Icons you can tell apart.** Tint, split, invert or badge the icon, or use your own picture.
- **Memory and storage in view.** See what each twin uses, quit them all at once, or have Twin quit the ones you are not using.
- **Clean delete.** One click shows what will be removed, then removes the twin, its data and its sign-ins.
- **Five themes**, light and dark, with Liquid Glass on macOS 26 and later.

<p>
  <img src="docs/create.png" width="49%" alt="Making a twin and choosing its icon">
  <img src="docs/web.png" width="49%" alt="Making a twin of a website">
</p>

## Install

You need a Mac with Apple silicon, macOS 14 or later, and Xcode 26 or later to build it.

```bash
git clone https://github.com/akashchohan/Twin.git
cd Twin
./scripts/build_app.sh
cp -R build/Twin.app /Applications/
open /Applications/Twin.app
```

There is no ready-made download yet. macOS blocks downloaded apps that Apple has not notarized, and an app you build yourself does not have that problem.

### First run

Twin opens with a short setup check. It creates the folder for your twins, checks your keychain, and explains the one permission macOS may ask for: **App Management**. Choose Allow, because Twin needs it to make its copies. You can run the check again from the Help menu.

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

## How it was made

I built the first version in a day, a few weeks before Christmas, so I could stop switching between accounts. I used it myself, then spent some free time over Christmas polishing it for everyone else.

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
| `Tests` | Tests for making, opening and deleting twins, keychains and links |

## License

Twin is free and open source under the [MIT License](LICENSE).
